import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var store: VehicleStore
    @State private var selectedTab: Int = 0

    var body: some View {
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

            TripsAndBatteryView()
                .tabItem {
                    Label("Fahrten & Akku", systemImage: "road.lanes")
                }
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
        .tint(.cyan)
        .sheet(item: $store.costSessionToEdit, onDismiss: { store.showNextCostPrompt() }) { session in
            ChargingCostEditor(session: session)
                .environmentObject(store)
                .interactiveDismissDisabled()
        }
    }
}
