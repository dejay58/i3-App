import SwiftUI

struct TripClassificationButtons: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    let ids: Set<UUID>

    var body: some View {
        HStack(spacing: 12) {
            Button { assign(.personal) } label: { Label("Privat", systemImage: "person.fill") }
                .buttonStyle(.bordered)
            Menu {
                Button("DronePix") { assign(.dronePix) }
                Button("Prüfen") { assign(.pruefen) }
            } label: { Label("Geschäftlich", systemImage: "briefcase.fill") }
                .buttonStyle(.bordered)
        }
        .controlSize(.small)
        .disabled(store.cachedVIN == nil)
    }

    private func assign(_ category: TripClassification) {
        guard let vin = store.cachedVIN else { return }
        for id in ids { store.classifyTrip(id: id, vin: vin, category: category) }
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
                Text("Aufeinanderfolgende, als privat markierte Fahrten desselben Tages werden bei passenden Kilometerständen gruppiert. Geschäftliche und ungeklärte Fahrten unterbrechen die Tagesgruppe. Geschäftliches wird nur manuell zusammengefasst. Originale bleiben erhalten.")
                    .font(.caption)
            }
        }.scrollContentBackground(.hidden).background(theme.background).navigationTitle("Fahrtenbuch-Einstellungen").navigationBarTitleDisplayMode(.inline)
    }
}
