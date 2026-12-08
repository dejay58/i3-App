import SwiftUI

struct TripClassificationButtons: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    let ids: Set<UUID>

    var vin: String? = nil
    private var entries: [RecordedTrip] {
        let selectedVIN = vin ?? store.cachedVIN
        guard let selectedVIN else { return [] }
        if selectedVIN == store.cachedVIN { return store.trips.filter { ids.contains($0.id) } }
        return ids.compactMap { store.tripForNotification(TripNotificationTarget(tripID: $0, vin: selectedVIN)) }
    }
    private var selected: TripClassification? { TripClassificationSelection.selected(entries: entries, ids: ids) }
    private var business: Bool { selected == .dronePix || selected == .pruefen }
    var body: some View {
        HStack(spacing: 10) {
            Button { assign(.personal) } label: {
                Label("Privat", systemImage: selected == .personal ? "checkmark.circle.fill" : "person.fill")
                    .fontWeight(selected == .personal ? .bold : .regular)
                    .padding(9).background(selected == .personal ? theme.accent.opacity(0.22) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected == .personal ? theme.accent : Color.clear, lineWidth: 2))
            }.accessibilityAddTraits(selected == .personal ? .isSelected : [])
            Menu {
                Button { assign(.dronePix) } label: { Label("DronePix", systemImage: selected == .dronePix ? "checkmark.circle.fill" : "briefcase") }
                Button { assign(.pruefen) } label: { Label("Prüfen", systemImage: selected == .pruefen ? "checkmark.circle.fill" : "briefcase") }
            } label: {
                Label(business ? (selected?.title ?? "Geschäftlich") : "Geschäftlich", systemImage: business ? "checkmark.circle.fill" : "briefcase.fill")
                    .fontWeight(business ? .bold : .regular)
                    .padding(9).background(business ? theme.accent.opacity(0.22) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(business ? theme.accent : Color.clear, lineWidth: 2))
            }.accessibilityAddTraits(business ? .isSelected : [])
        }.font(.caption).buttonStyle(.borderless)
            .disabled((vin ?? store.cachedVIN) == nil || (vin == nil && store.snapshot?.isDemoData == true))
    }

    private func assign(_ category: TripClassification) {
        guard let selectedVIN = vin ?? store.cachedVIN else { return }
        store.classifyTripEntries(ids: ids, vin: selectedVIN, category: category)
    }
}

struct TripLogSettingsView: View {
    @Environment(\.appTheme) private var theme
    @State private var notificationStatus: String?
    var body: some View {
        Form {
            Section("Mitteilungen") {
                Button("Mitteilungen für neue Fahrten erlauben") {
                    Task { notificationStatus = await TripNotificationService.shared.requestPermission() }
                }
                if let notificationStatus { Text(notificationStatus).font(.caption) }
                Text("Lokale Mitteilung nach einem BMW-Abruf. iOS bestimmt Hintergrundabrufe; kein garantierter Echtzeit-Push.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Datenqualität") {
                Text("BMW-basierte Einträge sind Bewegungsabschnitte zwischen Abrufen. Zeiten und Positionen können von der tatsächlichen Fahrt abweichen, Zwischenfahrten können fehlen. Fehlende Angaben bitte ergänzen. Kein als finanzamtkonform zertifiziertes Fahrtenbuch.")
                    .font(.caption)
            }
            Section("Zusammenfassen") {
                Text("Erst nach Tagesende: Nur vollständig privat zugeordnete Tage werden bei passenden Kilometerständen gruppiert, auch über direkt aufeinanderfolgende reine Privattage. Eine geschäftliche oder offene Fahrt sperrt ihren gesamten Tag. Geschäftliches wird nie automatisch gruppiert. Neuberechnung beim Öffnen/Aktualisieren, Originale bleiben erhalten. Geschäftliche Abschnitte lassen sich in den Details manuell teilen.")
                    .font(.caption)
            }
        }.scrollContentBackground(.hidden).background(theme.background).navigationTitle("Fahrtenbuch-Einstellungen").navigationBarTitleDisplayMode(.inline)
    }
}
