import SwiftUI

/// Five navigation structures, one shared store and the same feature screens.
struct StructuralAppShell: View {
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.appTheme) private var theme
    @Binding var selection: Int
    @State private var showsMenu = false
    private let titles = ["Cockpit", "Laden", "Fahrten", "Setup", "Testbereich"]
    private let icons = ["bolt.car.fill", "bolt.fill", "road.lanes", "gearshape.fill", "testtube.2"]

    var body: some View {
        Group {
            switch store.design {
            case .gauges:
                HStack(spacing: 0) {
                    VStack(spacing: 20) {
                        Image(systemName: "bolt.car").font(.title2).padding(.top, 16)
                        ForEach(0..<5) { index in navigationButton(index, compact: true) }
                        Spacer(minLength: 0)
                    }.frame(width: 62).background(theme.card)
                    Divider()
                    destination.frame(maxWidth: .infinity)
                }
            case .timeline:
                VStack(spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(0..<5) { index in navigationButton(index, compact: false) }
                        }.padding(.horizontal, 12).padding(.vertical, 8)
                    }.background(theme.card)
                    destination
                }
            case .minimal:
                destination.safeAreaInset(edge: .bottom) {
                    Button { showsMenu = true } label: {
                        HStack { Label(titles[selection], systemImage: icons[selection]); Spacer(); Image(systemName: "square.grid.2x2") }
                            .padding(18).background(theme.card, in: Capsule())
                    }.padding(.horizontal, 24).padding(.bottom, 8)
                }
                .sheet(isPresented: $showsMenu) {
                    NavigationStack {
                        List(0..<5, id: \.self) { index in
                            Button { selection = index; showsMenu = false } label: {
                                Label(titles[index], systemImage: icons[index]).padding(.vertical, 12)
                            }
                        }.navigationTitle("Dein i3")
                            .toolbar { Button("Schließen") { showsMenu = false } }
                    }.presentationDetents([.medium, .large])
                }
            case .vehicle:
                destination.safeAreaInset(edge: .bottom, spacing: 0) {
                    HStack {
                        Button { selection = 0 } label: { Label("Fahrzeug", systemImage: "car.side.fill") }
                        Spacer()
                        Menu {
                            ForEach(1..<5) { index in
                                Button { selection = index } label: { Label(titles[index], systemImage: icons[index]) }
                            }
                        } label: { Label(selection == 0 ? "Bereiche" : titles[selection], systemImage: "line.3.horizontal") }
                    }.font(.headline).padding(20).background(.ultraThinMaterial)
                }
            default:
                destination.safeAreaInset(edge: .bottom) {
                    HStack(spacing: 0) {
                        ForEach(0..<5) { index in navigationButton(index, compact: true).frame(maxWidth: .infinity) }
                    }.padding(12).background(theme.card, in: RoundedRectangle(cornerRadius: 28))
                        .shadow(color: .black.opacity(0.12), radius: 18, y: 6)
                        .padding(.horizontal, 16).padding(.bottom, 4)
                }
            }
        }.background(theme.background)
    }

    @ViewBuilder private var destination: some View {
        switch selection {
        case 1: ChargingHistoryView()
        case 2: TripLogView()
        case 3: SetupAndSettingsView()
        case 4: BMWTestAreaView()
        default: StructuralCockpitView(selection: $selection)
        }
    }

    private func navigationButton(_ index: Int, compact: Bool) -> some View {
        Button { selection = index } label: {
            VStack(spacing: 5) {
                Image(systemName: icons[index]).font(.headline)
                if !compact || selection == index { Text(titles[index]).font(.system(size: 10, weight: .semibold)).lineLimit(1) }
            }
            .foregroundStyle(selection == index ? theme.accent : Color.secondary)
            .padding(.horizontal, compact ? 3 : 12).padding(.vertical, 9)
            .background(selection == index ? theme.accent.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain).accessibilityLabel(titles[index])
            .accessibilityAddTraits(selection == index ? .isSelected : [])
    }
}
