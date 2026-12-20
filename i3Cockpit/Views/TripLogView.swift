import SwiftUI
import UniformTypeIdentifiers

struct TripLogDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct TripLogView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    @State private var filter: TripListFilter = .all
    @State private var selecting = false
    @State private var selected = Set<UUID>()
    @State private var message: String?
    @State private var editingTrip: RecordedTrip?
    @State private var showExport = false
    @State private var exportType = UTType.commaSeparatedText
    @State private var document = TripLogDocument(data: Data())

    private var canEdit: Bool { store.cachedVIN != nil && store.snapshot?.isDemoData != true }
    private var groups: [TripLogGroup] { store.tripLogGroups.filter { filter.includes($0.category) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("BMW-basiertes Fahrtenbuch · \(store.unclassifiedTripsCount) offen")
                        .font(.headline)
                    Picker("Anzeigen", selection: $filter) {
                        ForEach(TripListFilter.allCases) { option in Text(option.title).tag(option) }
                    }.pickerStyle(.segmented)

                }
                if selecting {
                    Section("Zusammenfassen") {
                        Text("Gleiche Zuordnung und direkt aufeinanderfolgende Einträge auswählen. Originale bleiben erhalten. Geschäftliches wird nie automatisch gruppiert.")
                            .font(.caption)
                        Button("\(selected.count) Einzelabschnitte zusammenfassen") {
                            if let error = store.mergeTripEntries(ids: selected) { message = error }
                            else { selecting = false; selected = [] }
                        }.disabled(selected.count < 2 || !canEdit)
                    }
                }
                Section("Fahrten / Tagesgruppen") {
                    if groups.isEmpty { Text("Noch keine passenden Fahrten vorhanden.").foregroundStyle(.secondary) }
                    ForEach(groups) { group in
                        HStack(alignment: .top) {
                            if selecting {
                                let ids = Set(group.entries.map { $0.id })
                                Button {
                                    if ids.isSubset(of: selected) { selected.subtract(ids) } else { selected.formUnion(ids) }
                                } label: {
                                    Image(systemName: ids.isSubset(of: selected) ? "checkmark.circle.fill" : "circle")
                                }.buttonStyle(.borderless)
                            }
                            VStack(alignment: .leading, spacing: 10) {
                                NavigationLink {
                                    TripGroupDetailView(ids: Set(group.entries.map { $0.id }))
                                } label: {
                                    TripGroupRow(group: group)
                                }
                                if !selecting {
                                    TripClassificationButtons(ids: Set(group.entries.map { $0.id }))
                                    if group.entries.count > 1 {
                                        Button {
                                            store.splitTripGroup(ids: Set(group.entries.map(\.id)))
                                        } label: {
                                            Label("Gruppierung aufheben", systemImage: "rectangle.split.1x2")
                                        }
                                        .buttonStyle(.borderless)
                                        .accessibilityHint("Zeigt die vorhandenen Einzelabschnitte und verhindert erneutes automatisches Gruppieren.")
                                    }
                                }
                            }
                        }
                        .listRowBackground(TripListFilter.business.includes(group.category) ? Color.orange.opacity(0.12) : theme.card)
                    }
                }
            }
            .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Fahrtenbuch")
            .task { await store.resolveTripPlaces(limit: 12) }
            .refreshable { await store.refreshVehicleData() }
            .safeAreaInset(edge: .bottom) {
                if let error = store.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red).padding(8)
                        .frame(maxWidth: .infinity).background(.regularMaterial)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(selecting ? "Fertig" : "Auswählen") { selecting.toggle(); selected = [] }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await store.refreshVehicleData() } } label: {
                        Image(systemName: store.isRefreshing ? "hourglass" : "arrow.clockwise")
                    }.disabled(store.isRefreshing || !store.isConnectedToBMW)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Fahrt manuell ergänzen") { editingTrip = manualDraft() }.disabled(!canEdit)
                        Button("CSV – Tagesgruppen / Zusammenfassungen") { prepareExport(grouped: true) }
                        Button("CSV – alle Einzelabschnitte") { prepareExport(grouped: false) }
                        Button("JSON – Originale und Änderungshistorie") { prepareJSON() }
                    } label: { Image(systemName: "square.and.arrow.up") }
                }
            }
            .sheet(item: $editingTrip) { trip in TripEditorView(trip: trip) }
            .alert("Fahrtenbuch", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
            .fileExporter(isPresented: $showExport, document: document, contentType: exportType,
                          defaultFilename: "i3-Fahrtenbuch-\(store.cachedVIN.map { String($0.suffix(7)) } ?? "Export")") { result in
                if case .failure(let error) = result { message = error.localizedDescription }
            }
        }
    }

    private func manualDraft() -> RecordedTrip {
        var draft = RecordedTrip(id: UUID(), timestamp: Date(), startOdometerKm: store.snapshot?.odometerKm ?? 0,
            endOdometerKm: store.snapshot?.odometerKm ?? 0, distanceKm: 0, startSocPercent: 0, endSocPercent: 0,
            estimatedEnergyUsedKWh: 0, consumptionKWhPer100Km: 0)
        draft.beganAt = Date(); draft.endedAt = Date()
        return draft
    }
    private func prepareExport(grouped: Bool) {
        document = TripLogDocument(data: Data(store.tripCSV(grouped: grouped).utf8))
        exportType = .commaSeparatedText; showExport = true
    }
    private func prepareJSON() {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let payload = TripLogArchive(vin: store.cachedVIN, exportedAt: Date(), trips: store.trips)
        do { document = TripLogDocument(data: try encoder.encode(payload)); exportType = .json; showExport = true }
        catch { message = error.localizedDescription }
    }
}

struct TripLogArchive: Codable {
    let vin: String?
    let exportedAt: Date
    let trips: [RecordedTrip]
}

struct TripGroupRow: View {
    @EnvironmentObject private var store: VehicleStore
    let group: TripLogGroup
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(dateLabel)
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.1f km", group.distanceKm)).font(.headline).monospacedDigit()
            }
            if TripListFilter.business.includes(group.category) {
                Label(group.category.title, systemImage: "briefcase.fill")
                    .font(.caption.weight(.bold)).foregroundStyle(.orange)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Color.orange.opacity(0.14), in: Capsule())
            }
            if let name = TripNaming.customTitle(for: group) { Text(name).font(.headline) }
            Text(store.routeSummary(for: group)).font(.subheadline.weight(.semibold)).lineLimit(2)
            HStack(spacing: 6) {
                Text(group.first.startTime.formatted(date: .omitted, time: .shortened) + " – " + group.last.endTime.formatted(date: .omitted, time: .shortened))
                if group.entries.count > 1 { Text("· \(group.entries.count) Abschnitte") }
                Spacer(minLength: 0)
            }.font(.caption).foregroundStyle(.secondary)
            if store.cockpitDisplay.compactTripRows == false {
                Text(String(format: "%.1f → %.1f km", group.first.startOdometerKm, group.last.endOdometerKm))
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                if !TripListFilter.business.includes(group.category) { Text(group.category.title).font(.caption.weight(.medium)) }
                if group.entries.contains(where: { $0.boundsConfirmed != true }) {
                    Text("Angaben prüfen").font(.caption2).foregroundStyle(.orange)
                }
            }
        }.padding(.vertical, 6)
    }
    private var dateLabel: String {
        let start = group.first.startTime.formatted(date: .abbreviated, time: .omitted)
        guard !VehicleRefreshPolicy.viennaCalendar.isDate(group.first.startTime, inSameDayAs: group.last.endTime) else { return start }
        return start + " – " + group.last.endTime.formatted(date: .abbreviated, time: .omitted)
    }
}

struct TripGroupDetailView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    let ids: Set<UUID>
    @State private var editingTrip: RecordedTrip?
    @State private var splittingTrip: RecordedTrip?
    private var entries: [RecordedTrip] { store.trips.filter { ids.contains($0.id) }.sorted { $0.startTime < $1.startTime } }
    var body: some View {
        List {
            if !entries.isEmpty {
                Section("Name & Zuordnung") {
                    Text(TripNaming.title(for: TripLogGroup(entries: entries))).font(.headline)
                    TripNameEditorLink(group: TripLogGroup(entries: entries))
                    TripClassificationButtons(ids: ids)
                }
            }
            if !entries.isEmpty {
                Section("Route & Karte") { TripPlacesMapLink(group: TripLogGroup(entries: entries)) }
            }
            Section(entries.count == 1 ? "Fahrtdaten" : "Einzelabschnitte") {
                ForEach(entries) { trip in
                    VStack(alignment: .leading, spacing: 8) {
                        if entries.count > 1 {
                            TripGroupRow(group: TripLogGroup(entries: [trip]))
                            TripNameEditorLink(group: TripLogGroup(entries: [trip]))
                            TripClassificationButtons(ids: [trip.id])
                        }
                        LabeledContent("Kilometerstand", value: String(format: "%.1f → %.1f km", trip.startOdometerKm, trip.endOdometerKm))
                            .font(.caption)
                        LabeledContent("Verbrauch (geschätzt)", value: String(format: "%.1f kWh/100 km", trip.consumptionKWhPer100Km))
                            .font(.caption)
                        Button { editingTrip = trip } label: { Label("Fahrtdaten bearbeiten", systemImage: "slider.horizontal.3") }
                            .buttonStyle(.borderless)
                        Button { splittingTrip = trip } label: { Label("Fahrt teilen", systemImage: "scissors") }
                            .buttonStyle(.borderless)
                        if trip.splitSourceID != nil {
                            Text("Manuell geteilter Abschnitt · Energie und Zwischen-SoC anteilig geschätzt. Original im JSON-Export erhalten.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        if entries.count > 1 { TripPlacesMapLink(group: TripLogGroup(entries: [trip])) }
                    }
                }
            }
            Section {
                Text("BMW-Abrufabschnitte sind nicht zwingend einzelne Fahrten. Zwischen zwei Abrufen können mehrere Fahrten liegen; Zeiten und Orte bitte prüfen.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if entries.count > 1 {
                Button("Gruppierung aufheben") { store.splitTripGroup(ids: ids) }
            }
        }
        .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Fahrtdetails")
        .sheet(item: $editingTrip) { trip in TripEditorView(trip: trip) }
        .sheet(item: $splittingTrip) { trip in TripSplitView(trip: trip) }
    }
}

struct TripEditorView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.dismiss) private var dismiss
    @State var trip: RecordedTrip
    private var valid: Bool {
        trip.startOdometerKm.isFinite && trip.endOdometerKm.isFinite && trip.startOdometerKm >= 0
            && trip.endOdometerKm > trip.startOdometerKm && trip.endTime >= trip.startTime
            && !(trip.startPlace ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            && !(trip.destination ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Fahrt") {
                    TextField("Fahrtname (leer = Standard)", text: Binding(get: { trip.customName ?? "" }, set: { trip.customName = $0 }))
                    Picker("Zuordnung", selection: Binding(get: { trip.category }, set: { trip.classification = $0 })) {
                        ForEach(TripClassification.allCases) { Text($0.title).tag($0) }
                    }
                    DatePicker("Von", selection: Binding(get: { trip.startTime }, set: { trip.beganAt = $0 }))
                    DatePicker("Bis", selection: Binding(get: { trip.endTime }, set: { trip.endedAt = $0 }))
                    LabeledContent("Kilometerstand Start") {
                        TextField("km", value: $trip.startOdometerKm, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Kilometerstand Ende") {
                        TextField("km", value: $trip.endOdometerKm, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    TextField("Startort", text: Binding(get: { trip.startPlace ?? "" }, set: { trip.startPlace = $0; trip.startPlaceIsManual = true }))
                    TextField("Zielort", text: Binding(get: { trip.destination ?? "" }, set: { trip.destination = $0; trip.endPlaceIsManual = true }))
                    TextField("Zweck / Kunde / Notiz", text: Binding(get: { trip.businessPurpose ?? "" }, set: { trip.businessPurpose = $0 }), axis: .vertical)
                    Toggle("Zeiten und Orte manuell geprüft", isOn: Binding(get: { trip.boundsConfirmed ?? false }, set: { trip.boundsConfirmed = $0 }))
                    Text("BMW-Daten belegen nur die Bewegung zwischen Abrufen. Fehlende Zwischenfahrten bitte separat ergänzen. Originalwerte und Bearbeitungshistorie bleiben im JSON-Export erhalten.")
                        .font(.caption).foregroundStyle(.secondary)
                    if !valid { Text("Start-/Zielort, gültige Zeitspanne und steigende Kilometerstände erforderlich.").font(.caption).foregroundStyle(.orange) }
                }
                if let changes = trip.changeHistory, !changes.isEmpty {
                    Section("Änderungshistorie") {
                        ForEach(Array(changes.enumerated()), id: \.offset) { item in Text(item.element).font(.caption) }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Fahrt bearbeiten")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        trip.distanceKm = trip.endOdometerKm - trip.startOdometerKm
                        store.saveTrip(trip); dismiss()
                    }.disabled(!valid)
                }
            }
        }
    }
}
