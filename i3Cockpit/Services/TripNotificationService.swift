import Foundation
import UserNotifications
import BackgroundTasks

@MainActor
final class TripNotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = TripNotificationService()
    static let refreshIdentifier = "at.dejay58.i3cockpit.tripRefresh"
    var onClassification: ((UUID, String, TripClassification) -> Void)?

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
              let vin = info["vin"] as? String,
              let category = TripClassification(rawValue: response.actionIdentifier) else { return }
        await MainActor.run { self.onClassification?(id, vin, category) }
    }

    func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}

extension VehicleStore {
    func refreshForBackground() async {
        guard isConnectedToBMW, remainingDailyQuota >= 10 else { return }
        await refreshVehicleData()
    }
}
