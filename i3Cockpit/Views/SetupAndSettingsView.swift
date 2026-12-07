import SwiftUI
import UIKit

struct SetupAndSettingsView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.openURL) private var openURL
    @State private var showPortalSteps: Bool = true
    @State private var copiedCodeFeedback: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                bmwConnectionSection
                vehicleSelectionSection
                vehicleAndTariffSection
                Section("Weitere Bereiche") {
                    NavigationLink("Design & Konfigurationsupdates") { AppearanceSettingsView() }
                    NavigationLink("Eigene Orte · 100-m-Umkreis") { NamedPlacesView() }
                    NavigationLink("Akku, 12-V-Status & Verbrauch") { TripsAndBatteryView() }
                    NavigationLink("Gemerkte Ladetarife pro Standort") { RememberedTariffsView() }
                    NavigationLink("Fahrtenbuch-Hinweise & Mitteilungen") { TripLogSettingsView() }
                }
                Section("12-V-Batterie · Abrufe") {
                    Toggle("Automatisch einmal täglich", isOn: Binding(
                        get: { store.settings.automaticLowVoltageEnabled ?? true },
                        set: { store.settings.automaticLowVoltageEnabled = $0 }))
                    Text("Höchstens ein Versuch pro Kalendertag und Fahrzeug, bei einer Aktualisierung zwischen 08 und 20 Uhr (Österreich). Ausgeschaltet: nur manuell.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("12-V-Batterie jetzt abrufen") {
                        Task { await store.refreshLowVoltageManually() }
                    }
                    .disabled(!store.isConnectedToBMW || store.isRefreshing || store.isLoadingVehicles || store.isLoadingChargingHistory || store.isScanningDiagnostics || store.remainingDailyQuota == 0)
                    if let date = store.diagnostics.lowVoltageFetchedAt {
                        Text("Zuletzt erfolgreich: " + date.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                    }
                    if let status = store.lowVoltageRefreshStatus { Text(status).font(.caption) }
                    Text("Manuell auch außerhalb des Zeitfensters und mehrfach täglich. Meist 1 API-Abruf; beim erstmaligen Anlegen des Zusatzcontainers 2. Das BMW-Tageskontingent gilt weiterhin.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                DiagnosticSettingsSection()
                diagnosticsSection
            }
            .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Setup & Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 1. BMW CarData Verbindung (OAuth Device Code)

    @ViewBuilder
    private var bmwConnectionSection: some View {
        Section {
            if store.isConnectedToBMW {
                HStack {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Verbunden mit BMW CarData")
                            .font(.subheadline.weight(.semibold))
                        if let vin = store.cachedVIN {
                            Text("FIN: \(vin)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Button {
                    Task {
                        await store.refreshVehicleData(forceMetadataReload: true)
                    }
                } label: {
                    Label("Fahrzeugdaten, Bild & Reifen neu synchronisieren", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(store.isRefreshing || store.isLoadingVehicles || store.isLoadingChargingHistory || store.isScanningDiagnostics)

                Button(role: .destructive) {
                    store.disconnectBMW()
                } label: {
                    Label("BMW-Verbindung trennen", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .disabled(store.isRefreshing || store.isLoadingVehicles || store.isLoadingChargingHistory || store.isScanningDiagnostics)
            } else {
                DisclosureGroup("Einmalige Vorbereitung im MyBMW-Webportal (2 Min.)", isExpanded: $showPortalSteps) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1. Öffne im Browser das MyBMW-Portal unter „Fahrzeugübersicht → BMW CarData“.")
                        Text("2. Klicke unter Technischer Zugang auf „CarData Client erstellen“ und kopiere die angezeigte Client-ID sofort.")
                        Text("3. Klicke darunter auf „Zugriff auf CarData API anfordern“ (Wichtig: NICHT im Portal auf „Gerät authentifizieren“ klicken – das erledigt diese App gleich automatisch!).")
                        Text("4. Warte ca. 60 Sekunden und füge die Client-ID unten ein.")

                        Button {
                            if let url = URL(string: "https://bmw-cardata.bmwgroup.com/customer") {
                                openURL(url)
                            }
                        } label: {
                            Label("BMW CarData Portal im Browser öffnen", systemImage: "safari")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.top, 4)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
                }

                TextField("BMW CarData Client-ID einfügen", text: $store.clientIdInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline.monospaced())

                if let dc = store.pendingDeviceCode {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Bestätigungscode für BMW:")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack {
                            Text(dc.userCode)
                                .font(.title2.weight(.bold).monospaced())
                                .foregroundStyle(theme.accent)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = dc.userCode
                                copiedCodeFeedback = true
                            } label: {
                                Label(copiedCodeFeedback ? "Kopiert" : "Kopieren", systemImage: copiedCodeFeedback ? "checkmark" : "doc.on.doc")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                        }

                        if let verifyURL = dc.resolvedVerificationURL {
                            Button {
                                UIPasteboard.general.string = dc.userCode
                                openURL(verifyURL)
                            } label: {
                                Label("Bei BMW anmelden & Zugriff freigeben", systemImage: "arrow.up.right.square.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(theme.accent)
                        }

                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Warte auf Bestätigung im Browser …")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Abbrechen", role: .cancel) {
                                store.cancelAuthorizationPolling()
                            }
                            .font(.caption)
                        }
                    }
                    .padding(.vertical, 6)
                } else {
                    Button {
                        copiedCodeFeedback = false
                        Task {
                            await store.startBMWAuthorization()
                        }
                    } label: {
                        Label("Mit BMW CarData koppeln", systemImage: "key.radiowaves.forward.fill")
                            .fontWeight(.semibold)
                    }
                    .disabled(store.clientIdInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if store.snapshot?.isDemoData != true {
                    Button {
                        store.activateDemoMode()
                    } label: {
                        Label("Demo-Fahrzeug (BMW i3 120 Ah) laden", systemImage: "wand.and.stars")
                    }
                }
            }

            if let error = store.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("BMW CarData Verbindung")
        } footer: {
            Text("Zugangstokens werden ausschließlich verschlüsselt im lokalen iOS-Schlüsselbund (Keychain) auf deinem iPhone gespeichert – ohne Fremdserver.")
        }
    }

    @ViewBuilder
    private var vehicleSelectionSection: some View {
        if store.isConnectedToBMW {
            Section {
                Button {
                    Task { await store.loadAvailableVehicles() }
                } label: {
                    Label(store.isLoadingVehicles ? "Fahrzeuge werden geladen …" : "Fahrzeuge vom BMW-Konto laden",
                          systemImage: "car.2.fill")
                }
                .disabled(store.isRefreshing || store.isLoadingVehicles || store.isLoadingChargingHistory || store.isScanningDiagnostics)

                ForEach(store.availableVehicles) { vehicle in
                    Button {
                        Task { await store.selectVehicle(vin: vehicle.vin) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(vehicle.vin == store.cachedVIN
                                     ? (store.cachedBasicData?.modelName ?? "Ausgewähltes Fahrzeug")
                                     : "Fahrzeug auswählen")
                                Text("FIN: \(vehicle.vin)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if vehicle.vin == store.cachedVIN {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                        }
                    }
                    .disabled(store.isRefreshing || store.isLoadingVehicles || store.isLoadingChargingHistory || store.isScanningDiagnostics)
                }
            } header: {
                Text("Fahrzeug auswählen")
            } footer: {
                Text("Wähle deinen i3 anhand der FIN. Deine BMW-Verbindung bleibt bestehen; die Auswahl wird gespeichert. Fehlt ein Auto, prüfe dessen CarData-Freigabe im BMW-Portal.")
            }
        }
    }

    // MARK: - 2. Modell & Stromtarife

    private var vehicleAndTariffSection: some View {
        Section("Dein BMW i3 & Strompreise") {
            Picker("BMW i3 Modell", selection: $store.settings.variant) {
                ForEach(I3Variant.allCases) { variant in
                    Text("\(variant.displayName) (\(variant.productionYears))")
                        .tag(variant)
                }
            }

            Picker("Verbauter Akku", selection: Binding<I3BatteryPack?>(
                get: { store.settings.batteryOverride },
                set: {
                    store.settings.batteryOverride = $0
                    store.settings.customBattKapaMaxKWh = nil
                }
            )) {
                Text("Automatisch (BMW-Daten)").tag(Optional<I3BatteryPack>.none)
                ForEach(I3BatteryPack.allCases) { pack in
                    Text(pack.label).tag(Optional(pack))
                }
            }
            if let detected = store.settings.detectedBattery {
                Text("Laut BMW: \(detected.label)")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Akku nicht eindeutig aus BMW-Daten erkennbar. Bitte bei Bedarf manuell wählen; sonst gilt die Modell-Auswahl als Rückfallwert.")
                    .font(.caption).foregroundStyle(.orange)
            }
            if store.settings.batteryOverride != nil {
                Text("Manuelle Akku-Auswahl aktiv, z. B. nach einem Upgrade. Bleibt für dieses Fahrzeug gespeichert und hat Vorrang vor BMW-Daten.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack {
                Text("AC Heim-/Wallbox-Preis")
                Spacer()
                Text(String(format: "%.2f €/kWh", store.settings.acPricePerKWh))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Stepper("", value: $store.settings.acPricePerKWh, in: 0.0...1.20, step: 0.01)
                    .labelsHidden()
            }

            HStack {
                Text("DC CCS-Schnellladepreis")
                Spacer()
                Text(String(format: "%.2f €/kWh", store.settings.dcPricePerKWh))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Stepper("", value: $store.settings.dcPricePerKWh, in: 0.0...1.50, step: 0.01)
                    .labelsHidden()
            }

            Toggle("Dunkles Cockpit-Design erzwingen", isOn: $store.settings.forceDarkAppearance)
        }
    }

    // MARK: - 3. API-Kontingent & Rohdaten-Inspektor

    private var diagnosticsSection: some View {
        Section("Diagnose & API-Kontingent") {
            HStack {
                Text("Heutige BMW API-Abrufe (UTC)")
                Spacer()
                Text("\(store.quotaTracker.activeCount()) / 50")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(store.remainingDailyQuota < 10 ? .orange : .secondary)
            }

            Text("Der normale manuelle Cockpit-Abruf lädt nur Fahrzeugwerte, ohne fällige 12-V-, Historien- oder Bildabfragen anzuhängen. Ersteinrichtung und Fehlerbehebung können mehrere API-Anfragen benötigen. 12 V hier separat, Ladehistorie im Bereich Laden.")
                .font(.caption).foregroundStyle(.secondary)
            if let summary = store.lastRefreshSummary { Text(summary).font(.caption) }

            if let cid = store.cachedContainerId {
                HStack {
                    Text("CarData Container-ID")
                    Spacer()
                    Text(cid)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            NavigationLink {
                RawTelematicsInspectorView()
            } label: {
                Label("Empfangene CarData-Rohdaten ansehen", systemImage: "list.bullet.rectangle.portrait")
            }
        }
    }
}

struct RawTelematicsInspectorView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore

    var body: some View {
        List {
            if let descriptors = store.snapshot?.rawDescriptors, !descriptors.isEmpty {
                ForEach(descriptors) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.key)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        HStack {
                            if let unit = item.unit, !unit.isEmpty {
                                Text("\(item.value) \(unit)")
                                    .font(.subheadline.weight(.semibold))
                            } else {
                                Text(item.value)
                                    .font(.subheadline.weight(.semibold))
                            }
                            Spacer()
                            if let ts = item.timestamp {
                                Text(ts.formatted(date: .numeric, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            } else {
                Text("Noch keine Telematik-Rohdaten vorhanden.")
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Telematik-Rohdaten")
        .navigationBarTitleDisplayMode(.inline)
    }
}
