import Foundation
import UserNotifications
import BackgroundTasks

@MainActor
final class TripNotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = TripNotificationService()
    static let refreshIdentifier = "at.dejay58.i3cockpit.tripRefresh"
    private var pendingRoute: NotificationTripRoute?
    private var uiReady = false
    var onClassification: ((UUID, String, TripClassification) -> Void)?
    var onOpenTrip: ((UUID, String) -> Void)?

    func activateRouting() {
        CrashDebugRecorder.shared.mark("root_ready")
        uiReady = true
        deliverPendingRoute()
    }
    private func deliverPendingRoute() {
        guard uiReady, let route = pendingRoute, let open = onOpenTrip else { return }
        CrashDebugRecorder.shared.mark("route_delivering")
        pendingRoute = nil
        if let category = route.classification {
            CrashDebugRecorder.shared.mark("classification_start")
            onClassification?(route.target.tripID, route.target.vin, category)
            CrashDebugRecorder.shared.mark("classification_end")
        }
        CrashDebugRecorder.shared.mark("open_trip_start")
        open(route.target.tripID, route.target.vin)
        CrashDebugRecorder.shared.mark("open_trip_end")
    }

    override private init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let actions = [
            UNNotificationAction(identifier: "personal", title: "Privat", options: [.foreground]),
            UNNotificationAction(identifier: "dronePix", title: "DronePix", options: [.foreground]),
            UNNotificationAction(identifier: "pruefen", title: "Prüfen", options: [.foreground])
        ]
        center.setNotificationCategories([UNNotificationCategory(identifier: "TRIP_CLASSIFICATION", actions: actions, intentIdentifiers: [])])
    }

    func requestPermission() async -> String {
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            return allowed ? "Mitteilungen erlaubt. Sie erscheinen, sobald ein BMW-Abruf einen neuen Abschnitt erkennt."
                : "Mitteilungen sind nicht erlaubt. In den iPhone-Einstellungen kannst du sie freigeben."
        } catch { return error.localizedDescription }
    }

    func notify(trip: RecordedTrip, vin: String) {
        let content = UNMutableNotificationContent()
        content.title = "Neue Fahrt zuordnen"
        content.body = String(format: "%.1f km aus BMW-Daten erkannt. Privat, DronePix oder Prüfen? Zeiten und Orte bitte prüfen.", trip.distanceKm)
        content.categoryIdentifier = "TRIP_CLASSIFICATION"
        content.threadIdentifier = "trips-\(vin)"
        content.sound = .default
        content.userInfo = ["tripID": trip.id.uuidString, "vin": vin]
        let request = UNNotificationRequest(identifier: "trip-\(trip.id.uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        return [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse) async {
        CrashDebugRecorder.shared.mark("notification_received")
        let info = response.notification.request.content.userInfo
        guard let route = NotificationTripRoute.parse(tripID: info["tripID"] as? String,
            vin: info["vin"] as? String, action: response.actionIdentifier,
            isDefaultTap: response.actionIdentifier == UNNotificationDefaultActionIdentifier) else {
                CrashDebugRecorder.shared.mark("notification_invalid"); return
            }
        CrashDebugRecorder.shared.mark("notification_parsed")
        await MainActor.run {
            CrashDebugRecorder.shared.mark("route_queued")
            self.pendingRoute = route
            self.deliverPendingRoute()
        }
    }

    @discardableResult
    func scheduleRefresh() -> String {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshIdentifier)
        request.earliestBeginDate = VehicleRefreshPolicy.nextBackgroundDate(after: Date())
        do {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshIdentifier)
            try BGTaskScheduler.shared.submit(request)
            return "Hintergrundabruf beim System angemeldet"
        } catch {
            return "Hintergrundplanung fehlgeschlagen: iOS hat die Anmeldung abgelehnt"
        }
    }
}

extension VehicleStore {
    func refreshForBackground() async {
        guard isConnectedToBMW, remainingDailyQuota >= 10,
              VehicleRefreshPolicy.allowsAutomatic(at: Date()) else { return }
        await refreshAutomaticallyIfDue()
    }
}
