import SwiftUI

@main
struct i3CockpitApp: App {
    @StateObject private var store = VehicleStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .preferredColorScheme(store.settings.forceDarkAppearance ? .dark : nil)
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .background {
                        TripNotificationService.shared.scheduleRefresh()
                    }
                    if newPhase == .active {
                        Task {
                            await autoRefreshIfStale()
                        }
                    }
                }
        }
        .backgroundTask(.appRefresh("at.dejay58.i3cockpit.tripRefresh")) {
            await store.refreshForBackground()
            await TripNotificationService.shared.scheduleRefresh()
        }
    }

    /// Aktualisiert beim Öffnen der App automatisch, sofern mindestens 15 Minuten seit dem letzten Abruf vergangen sind (schont das 50/Tag-Limit).
    private func autoRefreshIfStale() async {
        guard store.isConnectedToBMW else { return }
        if let lastFetch = store.snapshot?.fetchedAt,
           Date().timeIntervalSince(lastFetch) < 15 * 60 {
            return
        }
        await store.refreshVehicleData()
    }
}
