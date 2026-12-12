import SwiftUI

struct DiagnosticSettingsSection: View {
    @EnvironmentObject private var store: VehicleStore
    @ObservedObject private var upload = DiagnosticUploadService.shared
    @State private var exportURL: URL?
    @State private var exportError: String?
    var body: some View {
        Section("Testphase · automatische Diagnose") {
            Toggle("Diagnose automatisch senden", isOn: $upload.enabled)
                .onChange(of: upload.enabled) { _, enabled in
                    if enabled { store.scheduleDiagnostics(urgent: true) }
                }
            Text("Absturzdiagnose aktiv · iOS MetricKit + 80 gespeicherte Öffnungsschritte")
                .font(.caption.weight(.semibold))
            Text("Nach einer Absturzmeldung die App normal erneut öffnen. Verfügbare iOS-Berichte mit numerischen Aufrufstapeln werden automatisch mitgesendet, sofern Diagnoseversand aktiv ist. iOS kann Berichte verzögert liefern; ein Neustart allein ist kein Absturzbeweis. Keine Ausnahme-Meldungstexte, Dateipfade oder Mitteilungsinhalte werden übertragen.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Ziel: ki.dronepix.at · dein BMWCockpit-Speicher")
                .font(.caption).foregroundStyle(.secondary)
            Text(upload.status).font(.caption)
            if let date = upload.lastSuccess {
                Text("Zuletzt vom Server bestätigt: " + date.formatted(date: .abbreviated, time: .standard)).font(.caption)
            }
            Button("Diagnose jetzt senden") {
                Task { await store.sendDiagnosticsNow() }
            }.disabled(!upload.enabled)
            Text("Automatisch in Bündeln, normalerweise frühestens alle 5 Minuten, bei Fehlern frühestens nach 1 Minute. Übertragungen werden lokal gepuffert. iOS bestimmt die Ausführung im Hintergrund; bei vollständig beendeter App gibt es keine dauernde Protokollierung.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Enthält Ereigniscodes, Datenzeitpunkte, Abrufstatus, API-Kontingent, Ladeleistungswerte und Eintragsanzahlen. Keine Passwörter, BMW-Tokens, FIN, Kilometerstände, Orte, Fahrtnamen oder vollständigen BMW-Antworten. Eine zufällige Installationskennung verbindet die Pakete. Der Upload verbraucht kein BMW-Kontingent.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Diagnosedatei zum Teilen vorbereiten") {
                do {
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("BMWCockpit-Diagnose.json")
                    try store.diagnosticPacket().encoded().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    exportURL = url; exportError = nil
                } catch { exportError = "Datei konnte nicht erstellt werden." }
            }
            if let exportURL {
                ShareLink(item: exportURL) { Label("Diagnosedatei teilen …", systemImage: "square.and.arrow.up") }
            }
            if let exportError { Text(exportError).font(.caption).foregroundStyle(.red) }
        }
    }
}
