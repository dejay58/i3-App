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
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await store.refreshAutomaticallyIfDue(onActivation: true)
                    while !Task.isCancelled {
                        await store.refreshAutomaticallyIfDue()
                        do { try await Task.sleep(nanoseconds: 30_000_000_000) }
                        catch { break }
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .background {
                        TripNotificationService.shared.scheduleRefresh()
                    }

                }
        }
        .backgroundTask(.appRefresh("at.dejay58.i3cockpit.tripRefresh")) {
            await store.refreshForBackground()
            await TripNotificationService.shared.scheduleRefresh()
        }
    }

}
