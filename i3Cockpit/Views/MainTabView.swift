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
        .safeAreaInset(edge: .top, spacing: 0) {
            if store.unclassifiedTripsCount > 0 && selectedTab != 2 {
                Button { selectedTab = 2 } label: {
                    Label("\(store.unclassifiedTripsCount) Fahrt(en) noch zuordnen", systemImage: "car.badge.gearshape")
                        .font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(8)
                        .background(Color.orange.opacity(0.15))
                }
            }
        }
        .onChange(of: store.notificationTripTarget) { _, target in
            if target != nil { selectedTab = 2 }
            else { store.showNextCostPrompt() }
        }
        .onAppear { if store.notificationTripTarget != nil { selectedTab = 2 } }
        .tint(.cyan)
        .sheet(item: $store.costSessionToEdit, onDismiss: { store.showNextCostPrompt() }) { session in
            ChargingCostEditor(session: session)
                .environmentObject(store)
                .interactiveDismissDisabled()
        }
    }
}
