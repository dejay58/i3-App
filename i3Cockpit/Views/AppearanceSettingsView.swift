import SwiftUI

struct AppearanceSettingsView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    var body: some View {
        Form {
            Section("Aufbau & Design · gleiche Funktionen") {
                Picker("Design", selection: Binding(get: { store.design }, set: { store.settings.appDesign = $0 })) {
                    ForEach(AppDesign.allCases) { design in Text(design.title).tag(design) }
                }
                Text(store.design.layoutDescription).font(.subheadline)
                Text("Fünf neue Layouts verändern Aufbau und Navigation, nicht nur Farben. Alle Bereiche, Fahrzeugauswahl und gespeicherten Daten bleiben identisch. Der Wechsel selbst ruft keine BMW-Daten ab.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(AppDesign.allCases.filter { $0.usesStructuralLayout }) { design in
                    Button { store.settings.appDesign = design } label: {
                        HStack(alignment: .top) {
                            Image(systemName: design == store.design ? "checkmark.circle.fill" : "circle")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(design.title).font(.headline)
                                Text(design.layoutDescription).font(.caption).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                    }.buttonStyle(.plain)
                }
            }
            Section("Automatische Anzeigeupdates · OTA") {
                Toggle("Anzeigeupdates automatisch übernehmen", isOn: Binding(get: { store.automaticAppearanceUpdates }, set: { store.automaticAppearanceUpdates = $0 }))
                Text("Aktive Konfiguration: Revision \(store.activeAppearance?.revision ?? 1)").font(.caption)
                Button("Jetzt nach Updates suchen") { Task { await store.checkAppearanceUpdate(onActivation: true) } }
                if let status = store.appearanceUpdateStatus { Text(status).font(.caption) }
                Text("Beim Öffnen und alle 5 Minuten in der geöffneten App. Signierte Texte, Farben und vorbereitete Anzeigeoptionen werden automatisch übernommen, ohne BMW-Abruf. Offline bleibt der letzte geprüfte Stand erhalten. Kein nachgeladener Programmcode: neue Funktionen und Berechnungen brauchen weiterhin TestFlight.")
                    .font(.caption).foregroundStyle(.secondary)
                if let notes = store.activeAppearance?.notes {
                    ForEach(notes, id: \.self) { Text("• " + $0).font(.caption) }
                }
            }
        }.scrollContentBackground(.hidden).background(theme.background).navigationTitle("Design & Updates")
    }
}
