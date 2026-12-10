import Foundation
import SwiftUI
import UIKit

@MainActor
final class VehicleStore: ObservableObject {
    // MARK: - Veröffentlichter App-Zustand
    @Published var settings: UserSettings {
        didSet { saveSettings() }
    }
    @Published var snapshot: VehicleSnapshot?
    @Published var chargingSessions: [ChargingSessionItem] = []
    @Published var trips: [RecordedTrip] = []
    @Published var vehicleImage: UIImage?
    @Published var quotaTracker: DailyQuotaTracker

    // Auth & Setup
    @Published var clientIdInput: String = ""
    @Published var includeStreamingScope: Bool = false
    @Published var authSession: StoredAuthSession?
    @Published var pendingDeviceCode: DeviceCodeResponse?
    @Published var isPollingAuth: Bool = false

    // Ladezustände & Meldungen
    @Published var isRefreshing: Bool = false
    @Published var isLoadingChargingHistory: Bool = false
    @Published var tripArchiveRevision = 0
    @Published var lastRefreshSummary: String?
    @Published var statusBannerMessage: String?
    @Published var errorMessage: String?

    // Gecachte BMW-Metadaten (spart wertvolle API-Calls aus dem 50/Tag-Budget)
    @Published var cachedVIN: String?
    @Published var cachedContainerId: String?
    @Published var cachedBasicData: VehicleBasicDataDto?

    @Published var costSessionToEdit: ChargingSessionItem?
    private var costPromptQueue: [ChargingSessionItem] = []

    @Published var availableVehicles: [VehicleMappingDto] = []
    @Published var isLoadingVehicles = false

    @Published var lowVoltageRefreshStatus: String?
    @Published var namedPlaces: [NamedPlace] = []
    @Published var appearanceUpdate: AppearanceRelease?
    @Published var activeAppearance: AppearanceRelease?
    @Published var appearanceUpdateStatus: String?
    var lastAppearanceCheck: Date?
    var isCheckingAppearance = false
    private var automaticRefreshActive = false
    @Published var notificationTripTarget: TripNotificationTarget?
    @Published var locationTariffs: [RememberedChargingTariff] = []
    @Published var isResolvingTripPlaces = false
    @Published var runtimeEvents: [AppRuntimeEvent] = []
    @Published var lastRefreshAttempt: Date?
    @Published var diagnostics = VehicleDiagnostics()
    @Published var isScanningDiagnostics = false
    @Published var diagnosticProgress: String?
    let client = BMWCarDataClient()
    var activationRefreshTask: Task<Void, Never>?
    var hasRequestedStartupRefresh = false
    private var authPollingTask: Task<Void, Never>?

    private enum StorageKeys {
        static let settings = "i3cockpit.settings.v1"
        static let snapshot = "i3cockpit.snapshot.v1"
        static let charging = "i3cockpit.charging.v1"
        static let trips = "i3cockpit.trips.v1"
        static let quota = "i3cockpit.quota.v1"
        static let cachedVIN = "i3cockpit.vin.v1"
        static let cachedContainerId = "i3cockpit.containerId.v1"
        static let cachedBasicData = "i3cockpit.basicData.v1"
        static let savedClientId = "i3cockpit.clientId.v1"
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: StorageKeys.settings),
           let decoded = try? JSONDecoder().decode(UserSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = UserSettings()
        }

        if let qData = UserDefaults.standard.data(forKey: StorageKeys.quota),
           let decodedQuota = try? JSONDecoder().decode(DailyQuotaTracker.self, from: qData) {
            self.quotaTracker = decodedQuota
        } else {
            self.quotaTracker = DailyQuotaTracker(utcDayKey: DailyQuotaTracker.currentUTCDayKey(), requestCount: 0)
        }

        self.cachedVIN = UserDefaults.standard.string(forKey: StorageKeys.cachedVIN)
        if let vin = self.cachedVIN {
            self.lastRefreshAttempt = UserDefaults.standard.object(forKey: "i3cockpit.lastRefreshAttempt.\(vin)") as? Date
        }
        self.cachedContainerId = UserDefaults.standard.string(forKey: StorageKeys.cachedContainerId)
        let needsClosureMigration = UserDefaults.standard.integer(forKey: "i3cockpit.coreContainerSchema") < 2
        if needsClosureMigration {
            self.cachedContainerId = nil
            UserDefaults.standard.removeObject(forKey: StorageKeys.cachedContainerId)
            UserDefaults.standard.set(2, forKey: "i3cockpit.coreContainerSchema")
        }
        self.clientIdInput = UserDefaults.standard.string(forKey: StorageKeys.savedClientId) ?? ""

        if let bData = UserDefaults.standard.data(forKey: StorageKeys.cachedBasicData) {
            self.cachedBasicData = try? JSONDecoder().decode(VehicleBasicDataDto.self, from: bData)
        }
        if let sData = UserDefaults.standard.data(forKey: StorageKeys.snapshot) {
            self.snapshot = try? JSONDecoder().decode(VehicleSnapshot.self, from: sData)
            if needsClosureMigration, self.snapshot?.isDemoData == false {
                // Frühere Versionen verwendeten für fehlende Fensterdaten „geschlossen“.
                self.snapshot?.allDoorsClosed = nil
                self.snapshot?.allWindowsClosed = nil
                if let migrated = try? JSONEncoder().encode(self.snapshot) {
                    UserDefaults.standard.set(migrated, forKey: StorageKeys.snapshot)
                }
            }
        }
        if let cData = UserDefaults.standard.data(forKey: StorageKeys.charging),
           let sessions = try? JSONDecoder().decode([ChargingSessionItem].self, from: cData) {
            self.chargingSessions = sessions
        }
        if let tData = UserDefaults.standard.data(forKey: StorageKeys.trips),
           let loadedTrips = try? JSONDecoder().decode([RecordedTrip].self, from: tData) {
            self.trips = loadedTrips
        }

        self.authSession = KeychainHelper.loadSession()
        if let session = self.authSession, self.clientIdInput.isEmpty {
            self.clientIdInput = session.clientId
        }

        if let basic = cachedBasicData {
            autoSelectI3VariantIfNeeded(from: basic)
        }
        loadNamedPlaces()
        loadAppearance()
        loadLocationTariffs()
        runtimeEvents = AppRuntimeLog.load()
        client.onRuntimeEvent = { [weak self] message in self?.logRuntime("API", message) }
        client.canMakeQuotaCall = { [weak self] in
            guard let self else { return false }
            if self.automaticRefreshActive {
                return self.remainingDailyQuota > 5 && VehicleRefreshPolicy.allowsAutomatic(at: Date())
            }
            return self.remainingDailyQuota > 0
        }
        logRuntime("App", "Start Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")
        loadDiagnostics()
        TripNotificationService.shared.onClassification = { [weak self] id, vin, category in
            self?.classifyTrip(id: id, vin: vin, category: category)
        }
        TripNotificationService.shared.onOpenTrip = { [weak self] id, vin in
            self?.openTripFromNotification(id: id, vin: vin)
        }
        loadCachedVehicleImage()

        // Beim ersten Start ohne Account direkt anschauliche i3 Demo-Daten zeigen
        if self.authSession == nil && self.snapshot == nil {
            activateDemoMode()
        }
    }

    var isConnectedToBMW: Bool {
        authSession != nil
    }

    var remainingDailyQuota: Int {
        max(0, 50 - quotaTracker.activeCount())
    }

    // MARK: - Demo-Modus

    func activateDemoMode() {
        let demoSnap = DemoDataFactory.makeSnapshot(settings: settings)
        self.snapshot = demoSnap
        self.chargingSessions = DemoDataFactory.makeChargingHistory()
        self.trips = DemoDataFactory.makeTrips()
        self.errorMessage = nil
        self.statusBannerMessage = "Demo-Modus aktiv – verbinde im Tab „Setup“ jederzeit deine BMW CarData Client-ID."
        persistSnapshotAndLists()
    }

    // MARK: - OAuth Device Code Kopplung starten

    func startBMWAuthorization() async {
        let trimmedId = clientIdInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedId.isEmpty else {
            errorMessage = "Bitte gib zuerst deine BMW CarData Client-ID aus dem MyBMW-Portal ein."
            return
        }

        UserDefaults.standard.set(trimmedId, forKey: StorageKeys.savedClientId)
        errorMessage = nil
        statusBannerMessage = nil
        authPollingTask?.cancel()

        let pkce = PKCEHelper.generate()

        do {
            let dc = try await client.requestDeviceCode(
                clientId: trimmedId,
                codeChallenge: pkce.challenge,
                includeStreamingScope: includeStreamingScope
            )
            self.pendingDeviceCode = dc
            self.isPollingAuth = true

            authPollingTask = Task { [weak self] in
                guard let self else { return }
                let pollIntervalSec = UInt64(max(4, dc.interval ?? 5))
                let deadline = Date().addingTimeInterval(TimeInterval(dc.expiresIn ?? 600))

                while !Task.isCancelled && Date() < deadline {
                    try? await Task.sleep(nanoseconds: pollIntervalSec * 1_000_000_000)
                    if Task.isCancelled { break }

                    do {
                        if let newSession = try await self.client.pollDeviceToken(
                            clientId: trimmedId,
                            deviceCode: dc.deviceCode,
                            codeVerifier: pkce.verifier
                        ) {
                            KeychainHelper.saveSession(newSession)
                            self.authSession = newSession
                            self.pendingDeviceCode = nil
                            self.isPollingAuth = false
                            self.statusBannerMessage = "Erfolgreich mit BMW CarData verbunden! Lade Fahrzeugdaten …"
                            await self.refreshVehicleData(forceMetadataReload: true)
                            return
                        }
                    } catch {
                        self.pendingDeviceCode = nil
                        self.isPollingAuth = false
                        self.errorMessage = error.localizedDescription
                        return
                    }
                }

                if !Task.isCancelled {
                    self.pendingDeviceCode = nil
                    self.isPollingAuth = false
                    self.errorMessage = "Zeitüberschreitung bei der BMW-Freigabe. Bitte starte den Vorgang erneut."
                }
            }
        } catch {
            self.isPollingAuth = false
            self.errorMessage = error.localizedDescription
        }
    }

    func cancelAuthorizationPolling() {
        authPollingTask?.cancel()
        isPollingAuth = false
        pendingDeviceCode = nil
    }

    func disconnectBMW() {
        cancelAuthorizationPolling()
        KeychainHelper.deleteSession()
        authSession = nil
        costSessionToEdit = nil
        costPromptQueue = []
        availableVehicles = []
        cachedVIN = nil
        cachedContainerId = nil
        cachedBasicData = nil
        vehicleImage = nil
        UserDefaults.standard.removeObject(forKey: StorageKeys.cachedVIN)
        UserDefaults.standard.removeObject(forKey: StorageKeys.cachedContainerId)
        UserDefaults.standard.removeObject(forKey: StorageKeys.cachedBasicData)
        deleteCachedVehicleImage()
        diagnostics = VehicleDiagnostics()
        client.diagnosticResponses = [:]
        activateDemoMode()
    }

    // MARK: - Fahrzeugauswahl (BMW-Sitzung bleibt erhalten)

    func loadAvailableVehicles() async {
        guard authSession != nil, !isLoadingVehicles, !isRefreshing,
              !isLoadingChargingHistory, !isScanningDiagnostics else { return }
        isLoadingVehicles = true
        defer { isLoadingVehicles = false }
        do {
            let token = try await validAccessToken()
            availableVehicles = try await client.fetchVehicleMappings(accessToken: token) { [weak self] in
                self?.recordQuotaCall()
            }
            if availableVehicles.isEmpty {
                errorMessage = "BMW hat keine freigegebenen Fahrzeuge zurückgegeben. Bitte die CarData-Freigabe im BMW-Portal prüfen."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func changeVehicle(to vin: String) {
        guard vin != cachedVIN else { return }
        let defaults = UserDefaults.standard
        // Lokale Fahrten getrennt je FIN sichern, nie zwischen Autos vermischen.
        if let oldVIN = cachedVIN, snapshot?.isDemoData == false,
           let data = try? JSONEncoder().encode(trips) {
            defaults.set(data, forKey: "i3cockpit.trips.vehicle.\(oldVIN)")
        }
        let savedProfile = defaults.data(forKey: "i3cockpit.batteryProfile.\(vin)")
            .flatMap { try? JSONDecoder().decode(UserSettings.self, from: $0) }
        costSessionToEdit = nil
        costPromptQueue = []
        cachedVIN = vin
        lastRefreshAttempt = defaults.object(forKey: "i3cockpit.lastRefreshAttempt.\(vin)") as? Date
        client.diagnosticResponses = [:]
        loadDiagnostics()
        settings.automaticCapacityKWh = nil
        settings.automaticCapacityTimestamp = nil
        settings.automaticCapacitySource = nil
        settings.variant = savedProfile?.variant ?? .i3_120
        settings.batteryOverride = savedProfile?.batteryOverride
        settings.detectedBattery = savedProfile?.detectedBattery
        settings.customBattKapaMaxKWh = savedProfile?.customBattKapaMaxKWh
        defaults.set(vin, forKey: StorageKeys.cachedVIN)
        cachedBasicData = nil
        vehicleImage = nil
        snapshot = nil
        chargingSessions = defaults.data(forKey: "i3cockpit.chargingArchive.\(vin)")
            .flatMap { try? JSONDecoder().decode([ChargingSessionItem].self, from: $0) } ?? []
        trips = defaults.data(forKey: "i3cockpit.trips.vehicle.\(vin)")
            .flatMap { try? JSONDecoder().decode([RecordedTrip].self, from: $0) } ?? []
        for key in [StorageKeys.cachedBasicData, StorageKeys.snapshot, StorageKeys.charging, StorageKeys.trips] {
            defaults.removeObject(forKey: key)
        }
        deleteCachedVehicleImage()
        persistSnapshotAndLists()
    }

    func selectVehicle(vin: String) async {
        guard !isRefreshing, !isLoadingVehicles, !isLoadingChargingHistory, !isScanningDiagnostics,
              availableVehicles.contains(where: { $0.vin == vin }) else { return }
        changeVehicle(to: vin)
        await refreshVehicleData()
    }

    // MARK: - Fahrzeugdaten aktualisieren (extrem sparsam mit dem 50/Tag-Kontingent!)

    func refreshVehicleData(forceMetadataReload: Bool = false, retryAfterUnauthorized: Bool = true, automatic: Bool = false) async {
        if automatic && !VehicleRefreshPolicy.allowsAutomatic(at: Date()) { return }
        guard authSession != nil else {
            if snapshot?.isDemoData == true {
                snapshot = DemoDataFactory.makeSnapshot(settings: settings)
            }
            return
        }

        guard !isRefreshing, !isLoadingVehicles, !isLoadingChargingHistory, !isScanningDiagnostics else { return }
        guard remainingDailyQuota > 0 else {
            errorMessage = BMWAPIError.quotaExceeded.localizedDescription
            return
        }
        let quotaBefore = quotaTracker.activeCount()
        var refreshOutcome = "Abruf nicht abgeschlossen"
        defer {
            let used = max(0, quotaTracker.activeCount() - quotaBefore)
            lastRefreshSummary = "\(refreshOutcome) · \(used) API-Abruf(e)"
            logRuntime("Abrufbilanz", lastRefreshSummary ?? "")
        }
        let previousAutomaticState = automaticRefreshActive
        automaticRefreshActive = automatic
        defer { automaticRefreshActive = previousAutomaticState }
        isRefreshing = true
        lastRefreshAttempt = Date()
        if let vin = cachedVIN { UserDefaults.standard.set(lastRefreshAttempt, forKey: "i3cockpit.lastRefreshAttempt.\(vin)") }
        logRuntime("Aktualisierung", "Abruf gestartet; Restkontingent \(remainingDailyQuota)")
        errorMessage = nil
        defer { isRefreshing = false }

        do {
            let token = try await validAccessToken()

            // Eine gespeicherte Auswahl auch beim Metadaten-Refresh respektieren.
            let vin: String
            if let existingVIN = cachedVIN, !existingVIN.isEmpty {
                vin = existingVIN
            } else {
                let mappings = try await client.fetchVehicleMappings(accessToken: token) { [weak self] in
                    self?.recordQuotaCall()
                }
                availableVehicles = mappings
                guard !mappings.isEmpty else { throw BMWAPIError.noPrimaryVehicleFound }
                guard mappings.count == 1, let chosen = mappings.first else {
                    statusBannerMessage = "Mehrere Fahrzeuge gefunden. Bitte unter Setup → Fahrzeug auswählen deinen i3 wählen."
                    return
                }
                changeVehicle(to: chosen.vin)
                vin = chosen.vin
            }

            // Auch eine erstmalig gefundene FIN erhält den gemeinsamen Abrufzeitstempel.
            if lastRefreshAttempt == nil { lastRefreshAttempt = Date() }
            UserDefaults.standard.set(lastRefreshAttempt, forKey: "i3cockpit.lastRefreshAttempt.\(vin)")

            // 2. Basisdaten einmalig laden & BMW i3 Variante automatisch erkennen
            if cachedBasicData == nil || forceMetadataReload || (automatic && Date().timeIntervalSince(diagnostics.basicFetchedAt ?? .distantPast) >= 86400) {
                if let basic = try? await client.fetchBasicData(vin: vin, accessToken: token, onQuotaCall: { [weak self] in
                    self?.recordQuotaCall()
                }) {
                    cachedBasicData = basic
                    diagnostics.basicFetchedAt = Date()
                    if let encoded = try? JSONEncoder().encode(basic) {
                        UserDefaults.standard.set(encoded, forKey: StorageKeys.cachedBasicData)
                    }
                    autoSelectI3VariantIfNeeded(from: basic)
                }
            }

            // 3. Fahrzeugbild einmalig laden und lokal auf dem iPhone speichern
            if forceMetadataReload || (automatic && vehicleImage == nil && Date().timeIntervalSince(diagnostics.imageAttemptedAt ?? .distantPast) >= 86400) {
                diagnostics.imageAttemptedAt = Date()
                if let imgData = try? await client.fetchVehicleImage(vin: vin, accessToken: token, onQuotaCall: { [weak self] in
                    self?.recordQuotaCall()
                }), let uiImg = UIImage(data: imgData) {
                    vehicleImage = uiImg
                    saveVehicleImageToDisk(imgData)
                }
            }

            // 4. Container-ID prüfen oder einmalig anlegen
            let containerId: String
            if let existingContainer = cachedContainerId, !existingContainer.isEmpty, !forceMetadataReload {
                containerId = existingContainer
            } else {
                let cid = try await client.findOrCreateContainer(accessToken: token) { [weak self] in
                    self?.recordQuotaCall()
                }
                containerId = cid
                cachedContainerId = cid
                UserDefaults.standard.set(cid, forKey: StorageKeys.cachedContainerId)
            }

            // 5. Haupt-Telematik. Manuell keine fälligen Zusatzdaten anhängen.
            // Ersteinrichtung/Containerreparatur oder Auth-Retry können mehr Calls benötigen.
            let telematics: [String: TelematicDataEntryDto]
            do {
                telematics = try await client.fetchTelematicData(vin: vin, containerId: containerId, accessToken: token) { [weak self] in
                    self?.recordQuotaCall()
                }
            } catch BMWAPIError.serverError(let code, _) where code == 404 || code == 400 {
                // Falls der Container im BMW-Portal gelöscht wurde: einmal neu suchen/anlegen
                let newCid = try await client.findOrCreateContainer(accessToken: token) { [weak self] in
                    self?.recordQuotaCall()
                }
                cachedContainerId = newCid
                UserDefaults.standard.set(newCid, forKey: StorageKeys.cachedContainerId)
                telematics = try await client.fetchTelematicData(vin: vin, containerId: newCid, accessToken: token) { [weak self] in
                    self?.recordQuotaCall()
                }
            }

            captureDiagnosticResponses()
            guard telematics.values.contains(where: { $0.cleanString != nil }) else {
                refreshOutcome = "Keine verwertbaren Fahrzeugwerte geliefert; bisheriger Stand bleibt erhalten"
                throw BMWAPIError.noUsableVehicleData
            }
            let previous = snapshot.flatMap { !$0.isDemoData && $0.vin == vin ? $0 : nil }
            let oldReadings = previous?.rawDescriptors ?? []
            let hasNew = TelematicsFreshness.hasNewData(telematics, previous: oldReadings)
            let socReading = SoCResolver.resolve(telematics, previous: previous?.resolvedSoCReading)
            guard socReading != nil else {
                refreshOutcome = "Keine verwertbare SoC-Quelle geliefert; bisheriger Stand bleibt erhalten"
                throw BMWAPIError.noUsableVehicleData
            }
            let effectiveValues = TelematicsFreshness.merging(telematics, previous: oldReadings)
            diagnostics.telematics.merge(effectiveValues) { _, new in new }
            logRuntime("SoC", "Quelle=\(socReading?.source ?? "fehlt"), Wert=\(socReading?.percent.description ?? "fehlt"), Datenzeit=\(socReading?.timestamp?.description ?? "unbekannt"); gültige Quellwerte in Antwort=\(SoCResolver.sources.filter { telematics[$0]?.doubleValue != nil }.count)")
            if automatic && remainingDailyQuota >= 8 && LowVoltageRefreshPolicy.isDue(
                lastAttempt: lastLowVoltageAttempt, now: Date(), enabled: settings.automaticLowVoltageEnabled ?? true) {
                await fetchLowVoltageData(vin: vin, token: token)
            }
            captureDiagnosticResponses()
            updateAutomaticBatteryHealth()

            // Reifen werden nicht mehr automatisch abgefragt (kein Cockpit-Element).
            let tyreSummary = snapshot?.isDemoData == false ? snapshot?.tireSummary : nil
            let tyreOK = snapshot?.isDemoData == false ? (snapshot?.tireStatusOK ?? true) : true
            let previousRealSnapshot = (snapshot?.isDemoData == false) ? snapshot : nil
            var builtSnapshot = buildSnapshot(
                vin: vin,
                basic: cachedBasicData,
                telematics: effectiveValues,
                tyreSummary: tyreSummary,
                tyreOK: tyreOK
            )

            builtSnapshot.powerReceivedInLastResponse = ChargingPowerResolver.resolve(telematics[ChargingPowerResolver.descriptor], isCharging: builtSnapshot.chargingState == .charging) != nil
            builtSnapshot.socReading = socReading
            builtSnapshot.socPercent = socReading!.percent
            builtSnapshot.lastResponseHadNewData = hasNew
            let receivedSoC = SoCResolver.resolve(telematics)
            let priorSoC = previous?.resolvedSoCReading
            let socUpdated = receivedSoC.map { received in
                guard let priorSoC else { return true }
                if let oldTime = priorSoC.timestamp, (received.timestamp ?? .distantPast) < oldTime { return false }
                return received.percent != priorSoC.percent || (received.timestamp ?? .distantPast) > (priorSoC.timestamp ?? .distantPast)
            } ?? false
            refreshOutcome = socUpdated ? "SoC-Meldung erhalten (Datenzeit beachten)" : "Keine neuere SoC-Meldung erhalten"

            // Automatische Fahrtenbuch-Aufzeichnung bei gestiegenem Kilometerstand
            if let prev = previousRealSnapshot {
                detectAndAppendTripIfMoved(previous: prev, current: builtSnapshot)
            } else if snapshot?.isDemoData == true {
                trips = []
                chargingSessions = []
            }

            let estimatorKey = "i3cockpit.chargePowerEstimator.v2.\(vin)"
            let estimatorData = UserDefaults.standard.data(forKey: estimatorKey)
            var estimator = estimatorData.flatMap { try? JSONDecoder().decode(ChargingPowerEstimatorState.self, from: $0) }
                ?? ChargingPowerEstimatorState()
            // Seed from an already stored charging reading after the app update.
            if estimator.anchor == nil, let previousRealSnapshot {
                estimator.advance(previousRealSnapshot.chargingPowerSample(capacityKWh: settings.effectiveNetCapacityKWh), now: Date())
            }
            estimator.observe(builtSnapshot.chargingPowerSample(capacityKWh: settings.effectiveNetCapacityKWh),
                isCharging: builtSnapshot.chargingState == .charging, now: Date())
            builtSnapshot.estimatedChargingPower = estimator.estimate
            if let data = try? JSONEncoder().encode(estimator) { UserDefaults.standard.set(data, forKey: estimatorKey) }
            self.snapshot = builtSnapshot
            self.statusBannerMessage = hasNew ? nil : "BMW hat keine neueren Fahrzeugdaten geliefert. Der Datenstand bleibt unverändert."
            persistSnapshotAndLists()
            logRuntime("Aktualisierung", "HTTP-Antwort: \(telematics.count) Felder, \(telematics.values.filter { $0.cleanString != nil }.count) mit Wert; neue Fahrzeugdaten=\(hasNew); neuester Feldzeitstempel \(builtSnapshot.lastVehicleTimestamp?.description ?? "fehlt"), km \(builtSnapshot.odometerKm.map { String($0) } ?? "fehlt"), Fahrten \(trips.count)")

            // Historie höchstens alle zwei Stunden, nach Ladeende frühestens nach 30 Min.
            let lastHistory = UserDefaults.standard.object(forKey: "i3cockpit.historyRefresh.\(vin)") as? Date ?? .distantPast
            let chargingEnded = previousRealSnapshot?.chargingState == .charging && builtSnapshot.chargingState != .charging
            if forceMetadataReload || (automatic && VehicleRefreshPolicy.allowsAutomatic(at: Date()) && remainingDailyQuota > 6 &&
                ((chargingEnded && Date().timeIntervalSince(lastHistory) >= 1800) || Date().timeIntervalSince(lastHistory) >= 2 * 3600)) {
                await loadChargingHistory()
            }
        } catch BMWAPIError.quotaExceeded where automatic {
            logRuntime("Automatik", "Weitere Abrufe wegen Zeitfenster oder Kontingentreserve gestoppt")
        } catch BMWAPIError.unauthorized(let originalMessage) {
            if automatic && !VehicleRefreshPolicy.allowsAutomatic(at: Date()) { return }
            // Einmalig Token-Refresh erzwingen
            logRuntime("Fehler", "BMW-Abruf nicht autorisiert; Token-Erneuerung wird geprüft")
            if retryAfterUnauthorized, let currentSession = authSession, currentSession.isRefreshTokenValid {
                do {
                    let refreshed = try await client.refreshSession(currentSession)
                    KeychainHelper.saveSession(refreshed)
                    authSession = refreshed
                    errorMessage = nil
                    isRefreshing = false
                    logRuntime("Aktualisierung", "Token erneuert; wiederhole Fahrzeugabruf einmalig")
                    await refreshVehicleData(forceMetadataReload: forceMetadataReload, retryAfterUnauthorized: false, automatic: automatic)
                } catch {
                    errorMessage = error.localizedDescription
                    logRuntime("Fehler", "Token-Erneuerung fehlgeschlagen")
                }
            } else {
                errorMessage = "BMW lehnt den Fahrzeugabruf ab: \(originalMessage). Bitte BMW-Verbindung unter Setup prüfen."
            }
        } catch {
            errorMessage = error.localizedDescription
            logRuntime("Fehler", "Fahrzeugabruf: \(error.localizedDescription)")
        }
    }

    // MARK: - Ladehistorie abrufen (30 Tage)

    func loadChargingHistory() async {
        guard authSession != nil else { return }
        guard !isLoadingChargingHistory else { return }
        guard !isScanningDiagnostics else { return }
        isLoadingChargingHistory = true
        defer { isLoadingChargingHistory = false }

        do {
            let token = try await validAccessToken()
            guard let vin = cachedVIN, !vin.isEmpty else { return }

            let rawSessions = try await client.fetchChargingHistory(vin: vin, daysBack: 30, accessToken: token) { [weak self] in
                self?.recordQuotaCall()
            }

            let mapped: [ChargingSessionItem] = rawSessions.enumerated().compactMap { index, dto in
                let startSec = TimeInterval(dto.startTime ?? 0)
                let endSec = TimeInterval(dto.endTime ?? dto.startTime ?? 0)
                // BMW nutzt teils Sekunden, teils Millisekunden im Epoch-Feld
                let normalizedStart = startSec > 10_000_000_000 ? (startSec / 1000.0) : startSec
                let normalizedEnd = endSec > 10_000_000_000 ? (endSec / 1000.0) : endSec

                let startDate = normalizedStart > 0 ? Date(timeIntervalSince1970: normalizedStart) : Date()
                let endDate = normalizedEnd > 0 ? Date(timeIntervalSince1970: normalizedEnd) : startDate
                let durationMin = max(1, (dto.totalChargingDurationSec ?? Int(endDate.timeIntervalSince(startDate))) / 60)

                let kwh = dto.energyConsumedFromPowerGridKwh ?? 0.0
                let avgBlockKW = dto.chargingBlocks?.compactMap { $0.averagePowerGridKw }.max()
                let derivedKW = durationMin > 0 ? (kwh / (Double(durationMin) / 60.0)) : nil
                let powerKW = avgBlockKW ?? derivedKW
                let isDC = (powerKW ?? 0.0) > 13.0

                let provider = dto.publicChargingPoint?.potentialChargingPointMatches?.first?.providerName
                let locationTitle: String
                if let addr = dto.chargingLocation?.formattedAddress, !addr.isEmpty {
                    locationTitle = addr
                } else if let city = dto.chargingLocation?.municipality, !city.isEmpty {
                    locationTitle = city
                } else {
                    locationTitle = isDC ? "DC-Schnellladung" : "AC-Ladevorgang"
                }

                var session = ChargingSessionItem(
                    id: "\(dto.startTime ?? Int64(index))-\(dto.displayedSoc ?? 0)",
                    startDate: startDate,
                    endDate: endDate,
                    durationMinutes: durationMin,
                    startSoc: dto.displayedStartSoc ?? 0,
                    endSoc: dto.displayedSoc ?? 0,
                    gridEnergyKWh: kwh,
                    peakOrAvgPowerKW: powerKW,
                    isDCFastCharge: isDC,
                    locationTitle: locationTitle,
                    providerName: provider,
                    mileageKm: dto.mileage,
                    preconditioningUsed: dto.isPreconditioningActivated ?? false
                )
                if let latitude = dto.chargingLocation?.mapMatchedLatitude,
                   let longitude = dto.chargingLocation?.mapMatchedLongitude {
                    let coordinate = GeoCoordinate(latitude: latitude, longitude: longitude)
                    if coordinate.isValid { session.chargingCoordinate = coordinate }
                }
                if let street = dto.chargingLocation?.streetAddress?.trimmingCharacters(in: .whitespacesAndNewlines), !street.isEmpty {
                    session.chargingAddress = [street, dto.chargingLocation?.municipality].compactMap { $0 }.joined(separator: ", ")
                }
                return session
            }.sorted(by: { $0.startDate > $1.startDate })

            guard cachedVIN == vin else { return }
            captureDiagnosticResponses()
            applyCostsAndDiscoverNewSessions(mapped, vin: vin)
            UserDefaults.standard.set(Date(), forKey: "i3cockpit.historyRefresh.\(vin)")
            persistSnapshotAndLists()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    // MARK: - Kosten je Fahrzeug und Ladevorgang dauerhaft speichern

    private func costRecords(vin: String) -> [String: ChargingCost] {
        guard let data = UserDefaults.standard.data(forKey: "i3cockpit.costs.\(vin)") else { return [:] }
        return (try? JSONDecoder().decode([String: ChargingCost].self, from: data)) ?? [:]
    }

    private func applyCostsAndDiscoverNewSessions(_ sessions: [ChargingSessionItem], vin: String) {
        let defaults = UserDefaults.standard
        var records = costRecords(vin: vin)
        let seenKey = "i3cockpit.costsSeen.\(vin)"
        let pendingKey = "i3cockpit.costsPending.\(vin)"
        let storedSeen = defaults.stringArray(forKey: seenKey)
        // Beim ersten Import keine Nachfrage für die gesamte alte Historie.
        var seen = Set(storedSeen ?? chargingSessions.map { $0.costKey })
        let hasBaseline = storedSeen != nil || !chargingSessions.isEmpty
        var pending = Set(defaults.stringArray(forKey: pendingKey) ?? [])
        // Vorhandene manuelle Einträge nachträglich mit dem präziseren BMW-Standort verbinden.
        for session in sessions.sorted(by: { $0.startDate > $1.startDate }) {
            if let cost = records[session.costKey], !cost.isEstimate, cost.rememberForLocation != false,
               rememberedTariff(for: session) == nil, !forgottenTariffMatches(session) {
                rememberTariff(for: session, cost: cost)
            }
        }
        for session in sessions where session.endDate > session.startDate && session.endDate <= Date() {
            if !seen.contains(session.costKey) && hasBaseline { pending.insert(session.costKey) }
            seen.insert(session.costKey)
            if records[session.costKey] == nil {
                records[session.costKey] = estimatedCost(for: session)
            }
        }
        defaults.set(Array(seen), forKey: seenKey)
        defaults.set(Array(pending), forKey: pendingKey)
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: "i3cockpit.costs.\(vin)") }
        let oldData = defaults.data(forKey: "i3cockpit.chargingArchive.\(vin)")
        let archived = oldData.flatMap { try? JSONDecoder().decode([ChargingSessionItem].self, from: $0) } ?? chargingSessions
        var merged = Dictionary(archived.map { ($0.costKey, $0) }, uniquingKeysWith: { _, new in new })
        for session in sessions { merged[session.costKey] = session }
        chargingSessions = merged.values.sorted { $0.startDate > $1.startDate }.map { session in
            var updated = session
            updated.costOverride = records[session.costKey] ?? session.costOverride
            return updated
        }
        costPromptQueue = chargingSessions.filter { pending.contains($0.costKey) }
        showNextCostPrompt()
    }

    func showNextCostPrompt() {
        guard notificationTripTarget == nil, costSessionToEdit == nil, !costPromptQueue.isEmpty else { return }
        costSessionToEdit = costPromptQueue.removeFirst()
    }

    func finishCostEditing(session: ChargingSessionItem, cost: ChargingCost?, rememberLocation: Bool = true) {
        guard let vin = cachedVIN else { costSessionToEdit = nil; return }
        if let cost, cost.amount.isFinite, cost.amount >= 0 {
            var records = costRecords(vin: vin)
            var savedCost = cost
            savedCost.rememberForLocation = rememberLocation
            records[session.costKey] = savedCost
            if !cost.isEstimate && rememberLocation { rememberTariff(for: session, cost: cost) }
            if let data = try? JSONEncoder().encode(records) {
                UserDefaults.standard.set(data, forKey: "i3cockpit.costs.\(vin)")
            }
            if let index = chargingSessions.firstIndex(where: { $0.costKey == session.costKey }) {
                chargingSessions[index].costOverride = savedCost
            }
            persistSnapshotAndLists()
        }
        let key = "i3cockpit.costsPending.\(vin)"
        let pending = (UserDefaults.standard.stringArray(forKey: key) ?? []).filter { $0 != session.costKey }
        UserDefaults.standard.set(pending, forKey: key)
        costPromptQueue.removeAll { $0.costKey == session.costKey }
        costSessionToEdit = nil
    }

    func openTripFromNotification(id: UUID, vin: String) {
        if let cost = costSessionToEdit {
            costPromptQueue.insert(cost, at: 0)
            costSessionToEdit = nil
        }
        notificationTripTarget = TripNotificationTarget(tripID: id, vin: vin)
        logRuntime("Mitteilung", "Öffne angeforderte Fahrt \(id)")
    }

    func tripForNotification(_ target: TripNotificationTarget) -> RecordedTrip? {
        if cachedVIN == target.vin { return trips.first { $0.id == target.tripID } }
        guard let data = UserDefaults.standard.data(forKey: "i3cockpit.trips.vehicle.\(target.vin)"),
              let saved = try? JSONDecoder().decode([RecordedTrip].self, from: data) else { return nil }
        return saved.first { $0.id == target.tripID }
    }

    // MARK: - Hilfsmethoden & Telematik-Auswertung

    func validAccessToken() async throws -> String {
        guard let session = authSession else {
            throw BMWAPIError.unauthorized("Nicht angemeldet.")
        }
        if session.isAccessTokenValid {
            return session.accessToken
        }
        let refreshed = try await client.refreshSession(session)
        KeychainHelper.saveSession(refreshed)
        self.authSession = refreshed
        return refreshed.accessToken
    }

    func recordQuotaCall() {
        quotaTracker.registerCall()
        if let encoded = try? JSONEncoder().encode(quotaTracker) {
            UserDefaults.standard.set(encoded, forKey: StorageKeys.quota)
        }
    }

    private func autoSelectI3VariantIfNeeded(from basic: VehicleBasicDataDto) {
        let detected = I3BatteryPack.detect(from: basic)
        settings.detectedBattery = detected
        guard let detected else { return }
        let model = (basic.modelName ?? "").uppercased()
        let isS = model.contains("I3S")
        let propulsion = (basic.propulsionType ?? "").uppercased()
        let isRex = propulsion.contains("REX") || propulsion.contains("RANGE") || model.contains("REX")
        switch detected {
        case .ah120: settings.variant = isS ? .i3s_120 : .i3_120
        case .ah94: settings.variant = isRex ? .i3_94_rex : (isS ? .i3s_94 : .i3_94)
        case .ah60: settings.variant = isRex ? .i3_60_rex : .i3_60
        }
        // batteryOverride bleibt von automatischer Erkennung immer unberührt.
    }

    private func buildSnapshot(
        vin: String,
        basic: VehicleBasicDataDto?,
        telematics: [String: TelematicDataEntryDto],
        tyreSummary: String?,
        tyreOK: Bool
    ) -> VehicleSnapshot {
        // SoC: Beim BMW i3 aus den 3 möglichen Feldern immer den aktuellsten gültigen Wert wählen!
        let previousSoC = snapshot.flatMap { !$0.isDemoData && $0.vin == vin ? $0.resolvedSoCReading : nil }
        let soc = SoCResolver.resolve(telematics, previous: previousSoC)?.percent ?? 0
        let targetSoc = telematics["vehicle.powertrain.electric.battery.stateOfCharge.target"]?.doubleValue
        let kombiRange = telematics["vehicle.drivetrain.electricEngine.kombiRemainingElectricRange"]?.doubleValue
        let odometer = telematics["vehicle.vehicle.travelledDistance"]?.doubleValue

        let portRaw = telematics["vehicle.body.chargingPort.status"]?.cleanString?.uppercased() ?? ""
        let chgRaw = telematics["vehicle.drivetrain.electricEngine.charging.status"]?.cleanString?.uppercased() ?? ""
        let isPlugged = portRaw.contains("CONNECT") && !portRaw.contains("DISCONNECT")

        let chargingState: ChargingState
        if chgRaw.contains("ACTIVE") || chgRaw == "CHARGING" {
            chargingState = .charging
        } else if chgRaw.contains("ERROR") {
            chargingState = .error
        } else if chgRaw.contains("ENDED") || chgRaw.contains("COMPLETE") || (isPlugged && soc >= (targetSoc ?? 100.0)) {
            chargingState = .complete
        } else if isPlugged {
            chargingState = .pluggedIdle
        } else if portRaw.contains("DISCONNECT") || chgRaw.contains("NOCHARGING") {
            chargingState = .unplugged
        } else {
            chargingState = .unknown
        }

        // Unit decides conversion; e.g. 50 W is 0.05 kW, never 50 kW.
        let powerKW = ChargingPowerResolver.resolve(telematics[ChargingPowerResolver.descriptor], isCharging: chargingState == .charging)?.kilowatts

        let remMinutes: Int?
        if let mins = telematics["vehicle.drivetrain.electricEngine.charging.timeToFullyCharged"]?.doubleValue, mins > 0 {
            remMinutes = Int(mins.rounded())
        } else {
            remMinutes = nil
        }

        let acLimit = telematics["vehicle.powertrain.electric.battery.charging.acLimit.selected"]?.doubleValue
        let lat = telematics["vehicle.cabin.infotainment.navigation.currentLocation.latitude"]?.doubleValue
        let lon = telematics["vehicle.cabin.infotainment.navigation.currentLocation.longitude"]?.doubleValue
        let alt = telematics["vehicle.cabin.infotainment.navigation.currentLocation.altitude"]?.doubleValue

        // Verriegelung & Klappen
        let doorStatusRaw = telematics["vehicle.cabin.door.lock.status"]?.cleanString
            ?? telematics["vehicle.cabin.door.status"]?.cleanString
        let isLocked = VehicleClosureStates.locked(doorStatusRaw)

        var openItems: [String] = []
        if let trunk = telematics["vehicle.body.trunk.door.isOpen"]?.cleanString?.uppercased(),
           trunk == "TRUE" || trunk == "1" || trunk == "OPEN" {
            openItems.append("Kofferraum offen")
        }

        let precond = telematics["vehicle.cabin.hvac.preconditioning.status.comfortState"]?.cleanString

        let rawList: [RawDescriptorItem] = telematics.compactMap { key, entry in
            guard let clean = entry.cleanString else { return nil }
            return RawDescriptorItem(key: key, value: clean, unit: entry.unit, timestamp: entry.parsedDate)
        }.sorted(by: { $0.key < $1.key })

        let newestVehicleTS = rawList.compactMap { $0.timestamp }.max()

        let modelTitle: String
        if let bName = basic?.modelName, !bName.isEmpty {
            modelTitle = "\(basic?.brand ?? "BMW") \(bName)"
        } else {
            modelTitle = settings.variant.displayName
        }

        return VehicleSnapshot(
            vin: vin,
            modelLabel: modelTitle,
            colorLabel: basic?.colourDescription,
            constructionDate: basic?.constructionDate,
            headUnit: basic?.headUnit,
            isDemoData: false,
            socPercent: soc,
            targetSocPercent: targetSoc,
            kombiRangeKm: kombiRange,
            odometerKm: odometer,
            chargingState: chargingState,
            isPluggedIn: isPlugged,
            chargingPowerKW: powerKW,
            remainingChargingMinutes: remMinutes,
            acCurrentLimitA: acLimit,
            latitude: lat,
            longitude: lon,
            altitudeM: alt,
            isLocked: isLocked,
            lockRawText: doorStatusRaw,
            allDoorsClosed: openItems.isEmpty ? VehicleClosureStates.allClosed(values: [
                telematics["vehicle.cabin.door.row1.driver.isOpen"]?.cleanString,
                telematics["vehicle.cabin.door.row1.passenger.isOpen"]?.cleanString,
                telematics["vehicle.cabin.door.row2.driver.isOpen"]?.cleanString,
                telematics["vehicle.cabin.door.row2.passenger.isOpen"]?.cleanString,
                telematics["vehicle.body.trunk.door.isOpen"]?.cleanString,
                telematics["vehicle.body.hood.isOpen"]?.cleanString
            ]) : false,
            allWindowsClosed: VehicleClosureStates.allClosed(values: [
                telematics["vehicle.cabin.window.row1.driver.status"]?.cleanString,
                telematics["vehicle.cabin.window.row1.passenger.status"]?.cleanString,
                telematics["vehicle.cabin.window.row2.driver.status"]?.cleanString,
                telematics["vehicle.cabin.window.row2.passenger.status"]?.cleanString
            ]),
            openItems: openItems,
            tirePressuresBar: [:],
            tireSummary: tyreSummary,
            tireStatusOK: tyreOK,
            rexFuelPercent: nil,
            rexRangeKm: nil,
            preconditioningText: precond,
            lastVehicleTimestamp: newestVehicleTS,
            fetchedAt: Date(),
            rawDescriptors: rawList
        )
    }

    private func detectAndAppendTripIfMoved(previous: VehicleSnapshot, current: VehicleSnapshot) {
        guard let prevOdo = previous.odometerKm,
              let currOdo = current.odometerKm,
              previous.vin == current.vin,
              currOdo - prevOdo >= 0.1 else {
            return
        }

        let distance = currOdo - prevOdo
        let socDrop = max(0.0, previous.socPercent - current.socPercent)
        let energyUsed: Double
        if socDrop > 0.5 {
            energyUsed = settings.effectiveNetCapacityKWh * (socDrop / 100.0)
        } else {
            // Falls zwischendurch geladen wurde, mit typischem Verbrauch schätzen
            energyUsed = (distance / 100.0) * settings.effectiveConsumptionKWhPer100Km
        }
        let cons = distance > 0 ? (energyUsed / distance) * 100.0 : settings.effectiveConsumptionKWhPer100Km

        var newTrip = RecordedTrip(
            id: UUID(),
            timestamp: current.lastVehicleTimestamp ?? Date(),
            startOdometerKm: prevOdo,
            endOdometerKm: currOdo,
            distanceKm: distance,
            startSocPercent: previous.socPercent,
            endSocPercent: current.socPercent,
            estimatedEnergyUsedKWh: energyUsed,
            consumptionKWhPer100Km: cons
        )
        let priorTime = previous.rawDescriptors.first(where: { $0.key == "vehicle.vehicle.travelledDistance" })?.timestamp
        let currentTime = current.rawDescriptors.first(where: { $0.key == "vehicle.vehicle.travelledDistance" })?.timestamp
        newTrip.beganAt = priorTime ?? previous.fetchedAt
        newTrip.endedAt = max(newTrip.startTime, currentTime ?? current.fetchedAt)
        newTrip.originalBeganAt = newTrip.beganAt
        newTrip.originalEndedAt = newTrip.endedAt
        newTrip.originalStartOdometerKm = prevOdo
        newTrip.originalEndOdometerKm = currOdo
        newTrip.startPlace = Self.coordinateLabel(latitude: previous.latitude, longitude: previous.longitude)
        newTrip.destination = Self.coordinateLabel(latitude: current.latitude, longitude: current.longitude)
        newTrip.startCoordinate = GeoCoordinate.parseLegacy(newTrip.startPlace)
        newTrip.endCoordinate = GeoCoordinate.parseLegacy(newTrip.destination)
        newTrip.boundsConfirmed = false
        trips.insert(newTrip, at: 0)
        logRuntime("Fahrtenbuch", "Neuer Abschnitt \(newTrip.id): \(distance) km, Zuordnung offen")
        TripNotificationService.shared.notify(trip: newTrip, vin: current.vin)
        Task { [weak self] in await self?.resolveTripPlaces(limit: 4) }
    }

    private static func parseTyreSummary(_ dto: SmartMaintenanceTyreDiagnosisDto) -> (summary: String?, isOK: Bool) {
        guard let mounted = dto.passengerCar?.mountedTyres else { return (nil, true) }
        let quality = mounted.aggregatedQualityStatus?.qualityStatus ?? mounted.aggregatedQualityStatus?.value ?? "OK"
        let fl = mounted.frontLeft
        let maker = fl?.tread?.manufacturer
        let design = fl?.tread?.treadDesign
        let dim = fl?.dimension?.value
        let season = fl?.season?.season ?? fl?.season?.value

        let parts = [maker, design, dim, season].compactMap { $0 }.filter { !$0.isEmpty }
        let summary = parts.isEmpty ? "Reifendiagnose: \(quality)" : parts.joined(separator: " · ")
        let isOK = !quality.uppercased().contains("RED") && !quality.uppercased().contains("DEFECT")
        return (summary, isOK)
    }

    // MARK: - Persistenz

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: StorageKeys.settings)
            if let vin = cachedVIN {
                UserDefaults.standard.set(data, forKey: "i3cockpit.batteryProfile.\(vin)")
            }
        }
    }

    func persistSnapshotAndLists() {
        if let snap = snapshot, let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data, forKey: StorageKeys.snapshot)
        }
        if let cData = try? JSONEncoder().encode(chargingSessions) {
            UserDefaults.standard.set(cData, forKey: StorageKeys.charging)
            if let vin = cachedVIN, snapshot?.isDemoData != true {
                UserDefaults.standard.set(cData, forKey: "i3cockpit.chargingArchive.\(vin)")
            }
        }
        if let tData = try? JSONEncoder().encode(trips) {
            UserDefaults.standard.set(tData, forKey: StorageKeys.trips)
            if let vin = cachedVIN, snapshot?.isDemoData != true {
                UserDefaults.standard.set(tData, forKey: "i3cockpit.trips.vehicle.\(vin)")
            }
        }
    }

    private var cachedImageFileURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("bmw_i3_vehicle.png")
    }

    private func saveVehicleImageToDisk(_ data: Data) {
        guard let url = cachedImageFileURL else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func loadCachedVehicleImage() {
        guard let url = cachedImageFileURL,
              let data = try? Data(contentsOf: url),
              let img = UIImage(data: data) else {
            return
        }
        self.vehicleImage = img
    }

    private func deleteCachedVehicleImage() {
        guard let url = cachedImageFileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
