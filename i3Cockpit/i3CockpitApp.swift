import SwiftUI

@main
struct i3CockpitApp: App {
    @UIApplicationDelegateAdaptor(DiagnosticAppDelegate.self) private var appDelegate
    @StateObject private var store = VehicleStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .environment(\.appTheme, AppVisualTheme(design: store.design, accentHex: store.activeAppearance?.accentHex))
                .preferredColorScheme(store.design == .paper ? .light : ((store.design == .instrument || store.settings.forceDarkAppearance) ? .dark : nil))
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    CrashDebugRecorder.shared.mark("app_active")
                    store.logRuntime("App", "Vordergrund betreten")
                    store.scheduleDiagnostics(urgent: true)
                    async let appearanceCheck: Void = store.checkAppearanceUpdate(onActivation: true)
                    await store.refreshOnActivation()
                    await appearanceCheck
                    while !Task.isCancelled {
                        await store.refreshAutomaticallyIfDue()
                        await store.checkAppearanceUpdate()
                        store.scheduleDiagnostics()
                        do { try await Task.sleep(nanoseconds: 30_000_000_000) }
                        catch { break }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .crashDiagnosticAvailable)) { _ in
                    store.scheduleDiagnostics(urgent: true)
                }
                .onChange(of: scenePhase, initial: true) { _, newPhase in
                    if newPhase == .active {
                        Task { await store.refreshOnActivation() }
                    }
                    if newPhase == .background {
                        CrashDebugRecorder.shared.mark("app_background")
                        store.logRuntime("App", "Hintergrund betreten")
                        Task { await store.sendDiagnosticsNow() }
                        store.logRuntime("Hintergrund", TripNotificationService.shared.scheduleRefresh())
                    }

                }
        }
        .backgroundTask(.appRefresh("at.dejay58.i3cockpit.tripRefresh")) {
            await store.logRuntime("Hintergrund", "Hintergrundabruf gestartet")
            await store.refreshForBackground()
            await store.sendDiagnosticsNow()
            await store.logRuntime("Hintergrund", TripNotificationService.shared.scheduleRefresh())
        }
    }

}
