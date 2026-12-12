import SwiftUI

struct MainTabView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.openURL) private var openURL
    @State private var selectedTab: Int = 0

    var body: some View {
        Group {
            if store.design.usesStructuralLayout {
                StructuralAppShell(selection: $selectedTab)
            } else { legacyTabs }
        }
        .task { TripNotificationService.shared.activateRouting() }
        .tint(theme.accent)
        .font(theme.bodyFont)
        .alert(store.appearanceUpdate.map { store.appearanceNeedsBuild($0) ? "Neue App-Version" : "Konfigurationsupdate verfügbar" } ?? "Update",
               isPresented: Binding(get: { store.appearanceUpdate != nil }, set: { if !$0 { store.appearanceUpdate = nil } })) {
            if let release = store.appearanceUpdate, store.appearanceNeedsBuild(release) {
                Button("TestFlight öffnen") { openURL(URL(string: "itms-beta://")!); store.appearanceUpdate = nil }
            } else { Button("Übernehmen") { store.applyAppearanceUpdate() } }
            Button("Später", role: .cancel) { store.appearanceUpdate = nil }
        } message: {
            Text((store.appearanceUpdate?.notes ?? []).map { "• " + $0 }.joined(separator: "\n"))
        }
        .sheet(item: presentation, onDismiss: { store.showNextCostPrompt() }) { item in
            switch item {
            case .trip(let target):
                NavigationStack {
                    NotificationTripDetailView(target: target)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Fertig") { store.notificationTripTarget = nil }
                            }
                        }
                }
                .environmentObject(store)
                .environment(\.appTheme, theme)
                .onAppear {
                    CrashDebugRecorder.shared.mark("detail_appeared")
                    store.logRuntime("Mitteilung", "Fahrtdetail aus Mitteilung angezeigt") }
            case .cost(let session):
                ChargingCostEditor(session: session)
                    .environmentObject(store)
                    .interactiveDismissDisabled()
            }
        }
    }
    // One stable presentation owner across all eight layouts. Do not switch tabs
    // and push into a NavigationStack that has not mounted during a cold launch.
    private enum Presentation: Identifiable {
        case trip(TripNotificationTarget)
        case cost(ChargingSessionItem)
        var id: String {
            switch self {
            case .trip(let target): return "trip:" + target.id
            case .cost(let session): return "cost:" + session.id
            }
        }
    }
    private var presentation: Binding<Presentation?> {
        Binding(get: {
            if let target = store.notificationTripTarget { return .trip(target) }
            if let cost = store.costSessionToEdit { return .cost(cost) }
            return nil
        }, set: { item in
            if case nil = item {
                if store.notificationTripTarget != nil { store.notificationTripTarget = nil }
                else { store.costSessionToEdit = nil }
            }
        })
    }

    private var legacyTabs: some View {
        TabView(selection: $selectedTab) {
            CockpitView(switchToSetupTab: { selectedTab = 3 })
                .tabItem {
                    Label("Cockpit", systemImage: "bolt.car.fill")
                }
                .tag(0)

            ChargingHistoryView()
                .tabItem {
                    Label("Laden", systemImage: "bolt.fill")
                }
                .tag(1)

            TripLogView()
                .tabItem {
                    Label("Fahrtenbuch", systemImage: "road.lanes")
                }
                .badge(store.unclassifiedTripsCount)
                .tag(2)

            SetupAndSettingsView()
                .tabItem {
                    Label("Setup", systemImage: "gearshape.fill")
                }
                .tag(3)

            BMWTestAreaView()
                .tabItem { Label("Testbereich", systemImage: "testtube.2") }
                .tag(4)
        }
    }

}
