import SwiftUI
import UniformTypeIdentifiers

struct BMWTestAreaView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    @State private var search = ""
    @State private var showLogExport = false
    @State private var logExportError: String?
    @State private var logDocument = TripLogDocument(data: Data())

    private var allKeys: [String] {
        let keys = Set(BMWDiagnosticCatalogue.descriptors).union(store.diagnostics.telematics.keys)
        return keys.filter { key in
            search.isEmpty || key.localizedCaseInsensitiveContains(search)
                || (store.diagnostics.telematics[key]?.value?.stringValue ?? "").localizedCaseInsensitiveContains(search)
        }.sorted()
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Laufzeit-Log") {
                    Button("Log exportieren (für Fehlersuche)") {
                        do {
                            logDocument = TripLogDocument(data: try store.runtimeLogData())
                            showLogExport = true
                        } catch { logExportError = error.localizedDescription }
                    }
                    Text("Ab dieser Version werden Abrufe, HTTP-Status, Fehler und Zuordnungen lokal protokolliert. Export enthält auch BMW-Rohdaten, FIN, Positionen und Fahrten. Nur bewusst teilen; keine Zugangstokens.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(store.runtimeEvents.suffix(8).reversed())) { event in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(event.date.formatted(date: .omitted, time: .standard)) · \(event.area)").font(.caption2)
                            Text(event.message).font(.caption).textSelection(.enabled)
                        }
                    }
                }
                Section("BMW-Datentest") {
                    if let vin = store.cachedVIN { Text("FIN: \(vin)").font(.caption.monospaced()) }
                    Text("Dieser Bereich zeigt BMW-Werte unverändert – auch INVALID, fehlende Werte und alte Zeitstempel. Abrufzeit ist nicht Messzeit.")
                        .font(.caption)
                    Text("\(store.diagnostics.telematics.count) Datenpunkte geliefert · \(store.remainingDailyQuota) von 50 Abrufen frei")
                    if let date = store.diagnostics.fetchedAt {
                        Text("Letzter Datenabruf: \(date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await store.scanDiagnosticData() }
                    } label: {
                        Label(store.isScanningDiagnostics ? "Datenprüfung läuft …" : "Gesamten Datenkatalog prüfen / fortsetzen", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .disabled(!store.isConnectedToBMW || store.cachedVIN == nil || store.isScanningDiagnostics || store.isRefreshing || store.isLoadingChargingHistory || store.isLoadingVehicles)
                    Text("Maximal 8 API-Abrufe je Klick, mindestens 5 Abrufe bleiben reserviert. Falls BMW eine Gruppe ablehnt, wird sie schrittweise aufgeteilt. Mehrmals Fortsetzen kann nötig sein. Es werden Datencontainer angelegt, keine Fahrzeugfunktionen ausgelöst.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let progress = store.diagnosticProgress { Text(progress).font(.caption) }
                    if store.diagnostics.queue?.isEmpty == true {
                        Button("Katalog erneut prüfen") { store.restartDiagnosticScan() }
                            .disabled(store.isScanningDiagnostics)
                    }
                }
                Section("12-V-Batterie – nicht der Antriebsakku") {
                    LowVoltageBatterySection()
                }
                Section("Vollständige JSON-Antworten") {
                    ForEach(store.diagnostics.rawResponses.keys.sorted(), id: \.self) { key in
                        NavigationLink {
                            ScrollView {
                                Text(store.diagnostics.rawResponses[key] ?? "")
                                    .font(.caption.monospaced()).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding()
                            }
                            .scrollContentBackground(.hidden).background(theme.background).navigationTitle("BMW-Rohantwort").navigationBarTitleDisplayMode(.inline)
                        } label: {
                            Text(key).font(.caption.monospaced())
                        }
                    }
                    if store.diagnostics.rawResponses.isEmpty {
                        Text("Nach dem nächsten BMW-Abruf erscheinen hier die vollständigen JSON-Daten. Keine Zugangstokens oder Authentifizierungsantworten.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Alle Datenpunkte (\(allKeys.count))") {
                    ForEach(allKeys, id: \.self) { key in
                        DiagnosticValueRow(key: key, entry: store.diagnostics.telematics[key],
                            status: store.diagnostics.states[key])
                    }
                }
                Section("Hinweise") {
                    Text("Katalog-Snapshot von BMW CarData. Welche Daten geliefert werden, hängt vom Fahrzeug, dessen Ausstattung, Freigaben und der API ab. Keine Garantie auf Vollständigkeit außerhalb des Katalogs. Rohdaten können FIN, Positionen und Ladeorte enthalten; sie bleiben lokal in der App.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(store.diagnostics.states.keys.filter { $0.hasPrefix("endpoint:") }.sorted(), id: \.self) { key in
                        Text("\(key): \(store.diagnostics.states[key] ?? "")").font(.caption)
                    }
                }
            }
            .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Testbereich")
            .fileExporter(isPresented: $showLogExport, document: logDocument, contentType: .json,
                          defaultFilename: "i3-Laufzeit-Log") { result in
                if case .failure(let error) = result { logExportError = error.localizedDescription }
            }
            .alert("Log-Export", isPresented: Binding(get: { logExportError != nil }, set: { if !$0 { logExportError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(logExportError ?? "") }
            .searchable(text: $search, prompt: "Datenpunkt oder Wert suchen")
        }
    }
}

struct DiagnosticValueRow: View {
    @Environment(\.appTheme) private var theme
    let key: String
    let entry: TelematicDataEntryDto?
    var status: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(key).font(.caption.monospaced()).foregroundStyle(.secondary)
            if let entry {
                Text((entry.value?.stringValue ?? "null") + (entry.unit.map { " \($0)" } ?? ""))
                    .font(.subheadline.weight(.semibold)).textSelection(.enabled)
                if let timestamp = entry.timestamp {
                    Text("BMW-Zeitstempel: \(timestamp)")
                        .font(.caption2).foregroundStyle(.secondary)
                    if let date = entry.parsedDate, !Calendar.current.isDateInToday(date) {
                        Text("Nicht von heute").font(.caption2).foregroundStyle(.orange)
                    }
                } else {
                    Text("Kein Messzeitpunkt geliefert").font(.caption2).foregroundStyle(.orange)
                }
            } else {
                Text(status ?? "Noch nicht geprüft / bisher nicht geliefert")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

struct LowVoltageBatterySection: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    private let fields = [
        ("Spannung", "vehicle.electricalSystem.battery.voltage"),
        ("Ladestand", "vehicle.electricalSystem.battery.stateOfCharge"),
        ("Plausibilität", "vehicle.electricalSystem.battery.stateOfChargePlausibility"),
        ("Gesundheitsstatus (BMW-Code)", "vehicle.electricalSystem.battery.serviceDemand.replace"),
        ("Nachladen erforderlich (1 = ja, 0 = nein)", "vehicle.electricalSystem.battery.serviceDemand.recharge")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("12-V-Batterie", systemImage: "carbattery.fill").font(.headline)
            Text(store.lowVoltageHealthText).font(.subheadline)
            ForEach(fields, id: \.1) { field in
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.0).font(.caption.weight(.semibold))
                    DiagnosticValueRow(key: field.1, entry: store.diagnostics.telematics[field.1])
                }
            }
            Text("BMW-Zustandscodes sind keine SoH-Prozentwerte. Die Spannung allein ist keine zuverlässige Gesundheitsdiagnose.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
    }
}
