import SwiftUI

struct TripNameEditorLink: View {
    @EnvironmentObject private var store: VehicleStore
    let group: TripLogGroup
    var vin: String? = nil
    @State private var editing = false
    var body: some View {
        Button { editing = true } label: {
            Label(TripNaming.customTitle(for: group) == nil ? "Namen vergeben" : "Namen bearbeiten", systemImage: "pencil")
                .font(.caption.weight(.semibold))
        }.buttonStyle(.borderless)
            .disabled((vin ?? store.cachedVIN) == nil || (vin == nil && store.snapshot?.isDemoData == true))
            .sheet(isPresented: $editing) {
                if let selectedVIN = vin ?? store.cachedVIN { TripNameEditor(group: group, vin: selectedVIN) }
            }
    }
}

struct TripNameEditor: View {
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.dismiss) private var dismiss
    let group: TripLogGroup
    let vin: String
    @State private var name = ""
    var body: some View {
        NavigationStack {
            Form {
                Section(group.entries.count > 1 ? "Name dieser Zusammenfassung" : "Name dieser Fahrt") {
                    TextField("Kunde / Zweck / Fahrtname", text: $name, axis: .vertical)
                        .textInputAutocapitalization(.sentences)
                    Text("Zum Beispiel: Kunde Huber · Baustellenbesichtigung. Maximal 160 Zeichen. Leer lassen stellt den Standardnamen wieder her.")
                        .font(.caption).foregroundStyle(.secondary)
                    if group.entries.count > 1 {
                        Text("Gilt für die aktuell zusammengefassten \(group.entries.count) Abschnitte. Einzelne Fahrtnamen bleiben erhalten. Ändert sich die Zusammensetzung der Gruppe, gilt wieder der Standardname, bis du die neue Gruppe benennst.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Standardnamen wiederherstellen") { save("") }
                }
            }.navigationTitle("Fahrt benennen")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Speichern") {
                            let unchangedDefault = TripNaming.customTitle(for: group) == nil && name == group.category.title
                            save(unchangedDefault ? "" : name)
                        }
                    }
                }
                .onAppear { name = TripNaming.customTitle(for: group) ?? group.category.title }
        }
    }
    private func save(_ value: String) {
        store.renameTripEntries(ids: Set(group.entries.map { $0.id }), vin: vin, name: value)
        dismiss()
    }
}
