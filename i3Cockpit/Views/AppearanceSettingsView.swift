import SwiftUI

struct AppearanceSettingsView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    var body: some View {
        Form {
            Section("Drei Designs · gleiche Funktionen") {
                Picker("Design", selection: Binding(get: { store.design }, set: { store.settings.appDesign = $0 })) {
                    ForEach(AppDesign.allCases) { design in Text(design.title).tag(design) }
                }
                Text("Electric: dunkles Cockpit mit Ringanzeige. Atelier: warmes Papier, große Typografie und ruhige Flächen. Night Drive: kontrastreiche digitale Instrumente in Limette auf Schwarz.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Konfigurationsupdates") {
                Button("Jetzt nach Updates suchen") { Task { await store.checkAppearanceUpdate(onActivation: true) } }
                if let status = store.appearanceUpdateStatus { Text(status).font(.caption) }
                Text("Beim Öffnen und alle 30 Minuten in der geöffneten App. Kein BMW-Abruf. Nur geprüfte Designparameter, Konfiguration und Release Notes werden nach Bestätigung übernommen – kein nachgeladener Programmcode. Neue native Funktionen benötigen weiterhin TestFlight.")
                    .font(.caption).foregroundStyle(.secondary)
                if let notes = store.activeAppearance?.notes {
                    ForEach(notes, id: \.self) { Text("• " + $0).font(.caption) }
                }
            }
        }.scrollContentBackground(.hidden).background(theme.background).navigationTitle("Design & Updates")
    }
}
