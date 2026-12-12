import Foundation

// Deliberately no free-form messages, VIN, odometer, coordinates, trip names,
// raw BMW responses, account IDs or credentials in automatic diagnostics.
struct DiagnosticEvent: Codable {
    let id: UUID
    let date: Date
    let area: String
    let code: String
    let httpStatus: Int?
    let oauthCode: String?
    let bmwCode: String?

    init(_ event: AppRuntimeEvent) {
        id = event.id; date = event.date
        let allowed = ["App", "Automatik", "Aktualisierung", "Abrufbilanz", "API", "Fehler", "SoC", "Fahrtenbuch", "Mitteilung", "12 Volt", "Ladekosten", "Hintergrund"]
        area = allowed.contains(event.area) ? event.area : "Sonstiges"
        let message = event.message.lowercased()
        if message.contains("fehl") || message.contains("nicht autorisiert") || message.contains("error") { code = "failed" }
        else if message.contains("übersprungen") || message.contains("ohne abruf") || message.contains("gestoppt") { code = "skipped" }
        else if message.contains("wiederhol") { code = "retry" }
        else if message.contains("hintergrund betreten") { code = "background" }
        else if message.contains("vordergrund betreten") { code = "active" }
        else if message.contains("inaktiv") { code = "inactive" }
        else if message.contains("angemeldet") { code = "scheduled" }
        else if message.contains("abgelaufen") { code = "expired" }
        else if message.contains("neuer abschnitt") { code = "trip_detected" }
        else if message.contains("zuordnung") { code = "classification" }
        else if event.area == "Mitteilung" && message.contains("angezeigt") { code = "succeeded" }
        else if message.contains("öffne") { code = "opened" }
        else if message.contains("quelle=") { code = "sample" }
        else if message.contains("http") || message.contains("api-abruf(e)") { code = "response" }
        else if message.contains("start") || message.contains("fällig") { code = "started" }
        else if message.contains("erfolg") || message.contains("erneuert") { code = "succeeded" }
        else { code = "event" }
        let httpPattern = #"(?i)HTTP[ :]*(\d{3})"#
        if let range = event.message.range(of: httpPattern, options: .regularExpression) {
            httpStatus = Int(event.message[range].suffix(3))
        } else { httpStatus = nil }
        let codes = ["invalid_request", "invalid_grant", "invalid_client", "unauthorized_client", "invalid_scope", "access_denied", "temporarily_unavailable", "server_error", "authorization_pending", "slow_down", "expired_token"]
        oauthCode = codes.first { message.contains($0) }
        if let range = event.message.range(of: #"CU-\d{3}"#, options: .regularExpression) {
            bmwCode = String(event.message[range])
        } else { bmwCode = nil }
    }
}

struct DiagnosticSnapshot: Codable {
    let fetchedAt: Date
    let socSource: String?
    let socTimestamp: Date?
    let chargingState: String
    let powerKW: Double?
    let powerTimestamp: Date?
    let estimatedKW: Double?
    let estimateFrom: Date?
    let estimateTo: Date?
    let tripCount: Int
    let unclassifiedCount: Int
    let lastAttempt: Date?
    let receivedPower: Bool?
    let powerAvailability: String?
    let measuredSoCSource: String?
    let measuredSoCTimestamp: Date?
    let chargingEnd: Date?

    init(snapshot: VehicleSnapshot, trips: [RecordedTrip], lastAttempt: Date?) {
        fetchedAt = snapshot.fetchedAt
        let soc = snapshot.resolvedSoCReading
        socSource = soc.flatMap { SoCResolver.sources.contains($0.source) ? $0.source : nil }
        socTimestamp = soc?.timestamp
        chargingState = snapshot.chargingState.rawValue
        powerKW = snapshot.resolvedChargingPower?.kilowatts
        powerTimestamp = snapshot.resolvedChargingPower?.timestamp
        estimatedKW = snapshot.estimatedChargingPower?.kilowatts
        estimateFrom = snapshot.estimatedChargingPower?.from
        estimateTo = snapshot.estimatedChargingPower?.to
        tripCount = trips.count
        unclassifiedCount = trips.filter { $0.category == .unclassified }.count
        self.lastAttempt = lastAttempt
        receivedPower = snapshot.powerReceivedInLastResponse
        powerAvailability = snapshot.chargingPowerAvailabilityReason
        measuredSoCSource = snapshot.measuredChargingSoC?.source
        measuredSoCTimestamp = snapshot.measuredChargingSoC?.timestamp
        chargingEnd = snapshot.chargingCompletion?.end
    }
}

struct DiagnosticPacket: Codable {
    let schema: Int
    let packetID: UUID
    let installationID: UUID
    let appVersion: String
    let build: String
    let createdAt: Date
    let remainingQuota: Int
    let backgroundRefreshStatus: Int
    let lowPowerMode: Bool
    let snapshot: DiagnosticSnapshot?
    let events: [DiagnosticEvent]
    var crashDebug: CrashDebugData? = nil

    init(installationID: UUID, appVersion: String, build: String, now: Date, remainingQuota: Int,
         backgroundRefreshStatus: Int, lowPowerMode: Bool, snapshot: DiagnosticSnapshot?, events: [AppRuntimeEvent]) {
        schema = 1
        packetID = UUID(); self.installationID = installationID
        self.appVersion = appVersion; self.build = build; createdAt = now
        self.remainingQuota = max(0, min(50, remainingQuota))
        self.backgroundRefreshStatus = backgroundRefreshStatus; self.lowPowerMode = lowPowerMode
        self.snapshot = snapshot
        self.events = events.suffix(200).map(DiagnosticEvent.init)
    }
    func encoded() throws -> Data {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}

enum DiagnosticUploadPolicy {
    static func mayAttempt(enabled: Bool, inFlight: Bool, lastAttempt: Date?, now: Date, urgent: Bool) -> Bool {
        enabled && !inFlight && now.timeIntervalSince(lastAttempt ?? .distantPast) >= (urgent ? 60 : 300)
    }
}
