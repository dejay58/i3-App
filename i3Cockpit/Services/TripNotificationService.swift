import Foundation
import UserNotifications
import BackgroundTasks

@MainActor
final class TripNotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = TripNotificationService()
    static let refreshIdentifier = "at.dejay58.i3cockpit.tripRefresh"
    private var pendingClassification: (UUID, String, TripClassification)?
    private var pendingOpen: (UUID, String)?
    var onClassification: ((UUID, String, TripClassification) -> Void)? {
        didSet {
            if let pending = pendingClassification, let onClassification {
                pendingClassification = nil
                onClassification(pending.0, pending.1, pending.2)
            }
        }
    }
    var onOpenTrip: ((UUID, String) -> Void)? {
        didSet {
            if let pending = pendingOpen, let onOpenTrip {
                pendingOpen = nil
                onOpenTrip(pending.0, pending.1)
            }
        }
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
        let info = response.notification.request.content.userInfo
        guard let idString = info["tripID"] as? String, let id = UUID(uuidString: idString),
              let vin = info["vin"] as? String, !vin.isEmpty else { return }
        let action = response.actionIdentifier
        let shouldOpen = TripNotificationDecision.shouldOpen(action: action,
            isDefaultTap: action == UNNotificationDefaultActionIdentifier)
        guard shouldOpen else { return }
        let category = TripClassification(rawValue: action)
        await MainActor.run {
            if let category, category != .unclassified {
                if let handler = self.onClassification { handler(id, vin, category) }
                else { self.pendingClassification = (id, vin, category) }
            }
            if let handler = self.onOpenTrip { handler(id, vin) }
            else { self.pendingOpen = (id, vin) }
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
