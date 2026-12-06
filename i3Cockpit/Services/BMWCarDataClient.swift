import Foundation
import CryptoKit

enum BMWAPIError: LocalizedError {
    case noUsableVehicleData
    case invalidURL
    case quotaExceeded
    case unauthorized(String)
    case oauthFailure(String)
    case invalidContainerKey(String)
    case serverError(Int, String)
    case noPrimaryVehicleFound
    case authorizationExpired

    var errorDescription: String? {
        switch self {
        case .noUsableVehicleData:
            return "BMW hat keine verwertbaren Fahrzeugdaten geliefert. Der bisherige Datenstand bleibt erhalten."
        case .invalidURL:
            return "Ungültige BMW API-Adresse."
        case .quotaExceeded:
            return "BMW Tageslimit erreicht (max. 50 API-Abrufe pro 24h UTC). Ab 00:00 UTC steht das Kontingent wieder bereit."
        case .unauthorized(let msg):
            return "Anmeldung abgelehnt oder abgelaufen: \(msg)"
        case .oauthFailure(let msg):
            return "BMW-Anmeldung: \(msg)"
        case .invalidContainerKey(let msg):
            return "Ein Telematik-Datenpunkt wird von diesem Baujahr nicht unterstützt: \(msg)"
        case .serverError(let code, let msg):
            return "BMW Server-Antwort (\(code)): \(msg)"
        case .noPrimaryVehicleFound:
            return "Kein verknüpftes Hauptfahrzeug (PRIMARY) im BMW-Account gefunden."
        case .authorizationExpired:
            return "Der Anmeldecode ist abgelaufen. Bitte starte die Kopplung erneut."
        }
    }
}

@MainActor
final class BMWCarDataClient {
    static let authBaseURL = "https://customer.bmwgroup.com"
    static let apiBaseURL = "https://api-cardata.bmwgroup.com"
    static let containerName = "i3Cockpit_App_v2"
    static let containerPurpose = "Personal BMW i3 iOS Cockpit"

    // Optimiertes BMW i3 Telematik-Set (vermeidet den 294-Key CU-400 Fehler)
    static let preferredI3Descriptors: [String] = [
        "vehicle.powertrain.electric.battery.stateOfCharge.displayed",
        "vehicle.drivetrain.batteryManagement.header",
        "vehicle.drivetrain.electricEngine.charging.level",
        "vehicle.powertrain.electric.battery.stateOfCharge.target",
        "vehicle.drivetrain.electricEngine.kombiRemainingElectricRange",
        "vehicle.vehicle.travelledDistance",
        "vehicle.body.chargingPort.status",
        "vehicle.drivetrain.electricEngine.charging.status",
        "vehicle.powertrain.electric.battery.charging.power",
        "vehicle.drivetrain.electricEngine.charging.timeToFullyCharged",
        "vehicle.powertrain.electric.battery.charging.acLimit.selected",
        "vehicle.cabin.infotainment.navigation.currentLocation.latitude",
        "vehicle.cabin.infotainment.navigation.currentLocation.longitude",
        "vehicle.cabin.infotainment.navigation.currentLocation.altitude",
        "vehicle.cabin.door.status",
        "vehicle.cabin.door.lock.status",
        "vehicle.body.hood.isOpen",
        "vehicle.cabin.door.row1.driver.isOpen",
        "vehicle.cabin.door.row1.passenger.isOpen",
        "vehicle.cabin.door.row2.driver.isOpen",
        "vehicle.cabin.door.row2.passenger.isOpen",
        "vehicle.cabin.window.row1.driver.status",
        "vehicle.cabin.window.row1.passenger.status",
        "vehicle.cabin.window.row2.driver.status",
        "vehicle.cabin.window.row2.passenger.status",
        "vehicle.body.trunk.door.isOpen",
        "vehicle.cabin.hvac.preconditioning.status.comfortState"
    ]

    // Kompaktes Fallback-Set für ältere BMW i3 Headunits (falls CU-402 auftritt)
    static let minimalFallbackDescriptors: [String] = [
        "vehicle.drivetrain.batteryManagement.header",
        "vehicle.drivetrain.electricEngine.charging.level",
        "vehicle.drivetrain.electricEngine.kombiRemainingElectricRange",
        "vehicle.vehicle.travelledDistance",
        "vehicle.body.chargingPort.status",
        "vehicle.drivetrain.electricEngine.charging.status"
    ]

    var onRuntimeEvent: ((String) -> Void)?
    var canMakeQuotaCall: (() -> Bool)?
    var diagnosticResponses: [String: String] = [:]

    private let urlSession: URLSession

    init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    // MARK: - 1. OAuth 2.0 Device Code Flow (mit PKCE S256)

    func requestDeviceCode(clientId: String, codeChallenge: String, includeStreamingScope: Bool = false) async throws -> DeviceCodeResponse {
        guard let url = URL(string: "\(Self.authBaseURL)/gcdm/oauth/device/code") else {
            throw BMWAPIError.invalidURL
        }

        let scope = includeStreamingScope
            ? "authenticate_user openid cardata:api:read cardata:streaming:read"
            : "authenticate_user openid cardata:api:read"

        let bodyParams: [(String, String)] = [
            ("client_id", clientId.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("response_type", "device_code"),
            ("scope", scope),
            ("code_challenge", codeChallenge),
            ("code_challenge_method", "S256")
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.formURLEncode(bodyParams).data(using: .utf8)

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw BMWAPIError.serverError(0, "Keine HTTP-Antwort erhalten.")
        }

        if (200..<300).contains(http.statusCode) {
            return try JSONDecoder().decode(DeviceCodeResponse.self, from: data)
        } else {
            let err = try? JSONDecoder().decode(OAuthErrorResponse.self, from: data)
            let detail = err?.errorDescription ?? err?.error ?? String(data: data, encoding: .utf8) ?? "Unbekannter Fehler"
            throw BMWAPIError.unauthorized(detail)
        }
    }

    /// Gibt `nil` zurück, solange der Nutzer den Code im Browser noch nicht bestätigt hat (`authorization_pending`).
    func pollDeviceToken(clientId: String, deviceCode: String, codeVerifier: String) async throws -> StoredAuthSession? {
        guard let url = URL(string: "\(Self.authBaseURL)/gcdm/oauth/token") else {
            throw BMWAPIError.invalidURL
        }

        let bodyParams: [(String, String)] = [
            ("client_id", clientId.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("device_code", deviceCode),
            ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
            ("code_verifier", codeVerifier)
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.formURLEncode(bodyParams).data(using: .utf8)

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw BMWAPIError.serverError(0, "Keine HTTP-Antwort.")
        }

        if (200..<300).contains(http.statusCode) {
            let token = try JSONDecoder().decode(OAuthTokenResponse.self, from: data)
            let now = Date()
            let accessLifetime = TimeInterval(token.expiresIn ?? 3600)
            let refreshLifetime: TimeInterval = 14 * 24 * 3600
            return StoredAuthSession(
                clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
                accessToken: token.accessToken,
                refreshToken: token.refreshToken ?? "",
                idToken: token.idToken,
                gcid: token.gcid,
                accessTokenExpiresAt: now.addingTimeInterval(accessLifetime),
                refreshTokenExpiresAt: now.addingTimeInterval(refreshLifetime)
            )
        }

        let oauthErr = try? JSONDecoder().decode(OAuthErrorResponse.self, from: data)
        let code = oauthErr?.error ?? ""
        if code == "authorization_pending" || code == "slow_down" {
            return nil
        }
        if code == "expired_token" {
            throw BMWAPIError.authorizationExpired
        }
        let msg = oauthErr?.errorDescription ?? oauthErr?.error ?? "HTTP \(http.statusCode)"
        throw BMWAPIError.unauthorized(msg)
    }

    func refreshSession(_ session: StoredAuthSession) async throws -> StoredAuthSession {
        guard !session.refreshToken.isEmpty else {
            throw BMWAPIError.oauthFailure("Kein Refresh-Token vorhanden. Bitte neu anmelden.")
        }
        guard let url = URL(string: "\(Self.authBaseURL)/gcdm/oauth/token") else {
            throw BMWAPIError.invalidURL
        }

        let bodyParams: [(String, String)] = [
            ("grant_type", "refresh_token"),
            ("refresh_token", session.refreshToken),
            ("client_id", session.clientId)
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.formURLEncode(bodyParams).data(using: .utf8)

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw BMWAPIError.serverError(0, "Keine HTTP-Antwort beim Token-Refresh.")
        }

        if (200..<300).contains(http.statusCode) {
            let token = try JSONDecoder().decode(OAuthTokenResponse.self, from: data)
            let now = Date()
            let accessLifetime = TimeInterval(token.expiresIn ?? 3600)
            let newRefresh = (token.refreshToken?.isEmpty == false) ? (token.refreshToken ?? session.refreshToken) : session.refreshToken
            let refreshExpiry = (token.refreshToken?.isEmpty == false)
                ? now.addingTimeInterval(14 * 24 * 3600)
                : session.refreshTokenExpiresAt

            return StoredAuthSession(
                clientId: session.clientId,
                accessToken: token.accessToken,
                refreshToken: newRefresh,
                idToken: token.idToken ?? session.idToken,
                gcid: token.gcid ?? session.gcid,
                accessTokenExpiresAt: now.addingTimeInterval(accessLifetime),
                refreshTokenExpiresAt: refreshExpiry
            )
        } else {
            let oauthErr = try? JSONDecoder().decode(OAuthErrorResponse.self, from: data)
            let msg = oauthErr?.errorDescription ?? oauthErr?.error ?? "Token-Erneuerung fehlgeschlagen (\(http.statusCode))"
            throw BMWAPIError.oauthFailure("Token-Erneuerung fehlgeschlagen (HTTP \(http.statusCode), \(oauthErr?.error ?? "unbekannt")): \(msg)")
        }
    }

    // MARK: - 2. BMW CarData Endpunkte

    func fetchVehicleMappings(accessToken: String, onQuotaCall: @MainActor () -> Void) async throws -> [VehicleMappingDto] {
        let data = try await performGET(path: "/customers/vehicles/mappings", queryItems: [], accessToken: accessToken, onQuotaCall: onQuotaCall)
        let decoder = JSONDecoder()
        if let directArray = try? decoder.decode([VehicleMappingDto].self, from: data) {
            return directArray
        }
        if let envelope = try? decoder.decode(VehicleMappingsEnvelope.self, from: data) {
            return envelope.mappings ?? envelope.vehicles ?? []
        }
        if let single = try? decoder.decode(VehicleMappingDto.self, from: data) {
            return [single]
        }
        return []
    }

    func fetchBasicData(vin: String, accessToken: String, onQuotaCall: @MainActor () -> Void) async throws -> VehicleBasicDataDto {
        let encodedVIN = vin.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? vin
        let data = try await performGET(path: "/customers/vehicles/\(encodedVIN)/basicData", queryItems: [], accessToken: accessToken, onQuotaCall: onQuotaCall)
        return try JSONDecoder().decode(VehicleBasicDataDto.self, from: data)
    }

    func fetchVehicleImage(vin: String, accessToken: String, onQuotaCall: @MainActor () -> Void) async throws -> Data {
        let encodedVIN = vin.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? vin
        return try await performGET(
            path: "/customers/vehicles/\(encodedVIN)/image",
            queryItems: [],
            acceptHeader: "image/png, image/jpeg, application/json",
            accessToken: accessToken,
            onQuotaCall: onQuotaCall
        )
    }

    func findOrCreateContainer(accessToken: String, onQuotaCall: @MainActor () -> Void) async throws -> String {
        let listData = try await performGET(path: "/customers/containers", queryItems: [], accessToken: accessToken, onQuotaCall: onQuotaCall)
        if let list = try? JSONDecoder().decode(ContainerListDto.self, from: listData),
           let existing = list.containers?.first(where: {
               $0.state?.uppercased() == "ACTIVE" && ($0.name == Self.containerName || $0.name == Self.containerName + "_Core")
           }) {
            return existing.containerId
        }

        // Erstelle neuen Container – mit automatischem Fallback bei älteren Baujahren (CU-402 / CU-400)
        do {
            let created = try await createContainer(descriptors: Self.preferredI3Descriptors, nameSuffix: "", accessToken: accessToken, onQuotaCall: onQuotaCall)
            return created.containerId
        } catch BMWAPIError.invalidContainerKey {
            let fallback = try await createContainer(descriptors: Self.minimalFallbackDescriptors, nameSuffix: "_Core", accessToken: accessToken, onQuotaCall: onQuotaCall)
            return fallback.containerId
        } catch BMWAPIError.serverError(let code, _) where code == 400 {
            let fallback = try await createContainer(descriptors: Self.minimalFallbackDescriptors, nameSuffix: "_Core", accessToken: accessToken, onQuotaCall: onQuotaCall)
            return fallback.containerId
        }
    }

    private func createContainer(descriptors: [String], nameSuffix: String, accessToken: String, onQuotaCall: @MainActor () -> Void) async throws -> ContainerDetailsDto {
        guard let url = URL(string: "\(Self.apiBaseURL)/customers/containers") else {
            throw BMWAPIError.invalidURL
        }
        let payload = CreateContainerRequest(
            name: Self.containerName + nameSuffix,
            purpose: Self.containerPurpose,
            technicalDescriptors: descriptors
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("v1", forHTTPHeaderField: "x-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(payload)

        guard canMakeQuotaCall?() != false else { throw BMWAPIError.quotaExceeded }
        await onQuotaCall()
        let (data, response) = try await urlSession.data(for: request)
        onRuntimeEvent?("\(request.httpMethod ?? "GET") \(request.url?.lastPathComponent ?? "API") HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0), \(data.count) Bytes")
        try validateAPIResponse(data: data, response: response)
        return try JSONDecoder().decode(ContainerDetailsDto.self, from: data)
    }

    func fetchTelematicData(vin: String, containerId: String, accessToken: String, onQuotaCall: @MainActor () -> Void) async throws -> [String: TelematicDataEntryDto] {
        let encodedVIN = vin.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? vin
        let data = try await performGET(
            path: "/customers/vehicles/\(encodedVIN)/telematicData",
            queryItems: [URLQueryItem(name: "containerId", value: containerId)],
            accessToken: accessToken,
            onQuotaCall: onQuotaCall
        )
        let dto = try JSONDecoder().decode(ExVeTelematicDataResponseDto.self, from: data)
        return dto.telematicData ?? [:]
    }

    func fetchChargingHistory(vin: String, daysBack: Int = 30, accessToken: String, onQuotaCall: @MainActor () -> Void) async throws -> [ChargingSessionDto] {
        let encodedVIN = vin.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? vin
        let toDate = Date()
        let fromDate = toDate.addingTimeInterval(-Double(daysBack) * 86_400)
        let items = [
            URLQueryItem(name: "from", value: ISO8601DateParser.formatUTC(fromDate)),
            URLQueryItem(name: "to", value: ISO8601DateParser.formatUTC(toDate))
        ]
        let data = try await performGET(
            path: "/customers/vehicles/\(encodedVIN)/chargingHistory",
            queryItems: items,
            accessToken: accessToken,
            onQuotaCall: onQuotaCall
        )
        let dto = try JSONDecoder().decode(ChargingHistoryResponseDto.self, from: data)
        return dto.data ?? []
    }

    func fetchTyreDiagnosis(vin: String, accessToken: String, onQuotaCall: @MainActor () -> Void) async throws -> SmartMaintenanceTyreDiagnosisDto {
        let encodedVIN = vin.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? vin
        let data = try await performGET(
            path: "/customers/vehicles/\(encodedVIN)/smartMaintenanceTyreDiagnosis",
            queryItems: [],
            accessToken: accessToken,
            onQuotaCall: onQuotaCall
        )
        return try JSONDecoder().decode(SmartMaintenanceTyreDiagnosisDto.self, from: data)
    }

    func fetchDiagnosticBatch(vin: String, descriptors: [String], accessToken: String,
                              onQuotaCall: @MainActor () -> Void) async throws -> [String: TelematicDataEntryDto] {
        let fingerprint = SHA256.hash(data: Data(descriptors.joined(separator: "|").utf8))
            .map { String(format: "%02x", $0) }.joined().prefix(16)
        let key = "i3cockpit.testContainer.\(fingerprint)"
        let container: String
        if let existing = UserDefaults.standard.string(forKey: key) {
            container = existing
        } else {
            let created = try await createContainer(descriptors: descriptors, nameSuffix: "_Test_\(fingerprint)",
                accessToken: accessToken, onQuotaCall: onQuotaCall)
            container = created.containerId
            UserDefaults.standard.set(container, forKey: key)
        }
        do {
            return try await fetchTelematicData(vin: vin, containerId: container, accessToken: accessToken, onQuotaCall: onQuotaCall)
        } catch BMWAPIError.serverError(let code, let message) where code == 404 {
            UserDefaults.standard.removeObject(forKey: key)
            throw BMWAPIError.serverError(code, message)
        }
    }

    func fetchDiagnosticEndpoint(vin: String, endpoint: String, accessToken: String,
                                 onQuotaCall: @MainActor () -> Void) async throws -> Data {
        let encodedVIN = vin.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? vin
        return try await performGET(path: "/customers/vehicles/\(encodedVIN)/\(endpoint)", queryItems: [],
                                 accessToken: accessToken, onQuotaCall: onQuotaCall)
    }

    // MARK: - Interner HTTP Helfer

    private func performGET(
        path: String,
        queryItems: [URLQueryItem],
        acceptHeader: String = "application/json",
        accessToken: String,
        onQuotaCall: @MainActor () -> Void
    ) async throws -> Data {
        guard var comps = URLComponents(string: "\(Self.apiBaseURL)\(path)") else {
            throw BMWAPIError.invalidURL
        }
        if !queryItems.isEmpty {
            comps.queryItems = queryItems
        }
        guard let url = comps.url else {
            throw BMWAPIError.invalidURL
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
        request.setValue("no-cache, no-store, max-age=0", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("v1", forHTTPHeaderField: "x-version")
        request.setValue(acceptHeader, forHTTPHeaderField: "Accept")
        request.setValue("de-DE", forHTTPHeaderField: "Accept-Language")

        guard canMakeQuotaCall?() != false else { throw BMWAPIError.quotaExceeded }
        await onQuotaCall()
        let (data, response) = try await urlSession.data(for: request)
        onRuntimeEvent?("\(request.httpMethod ?? "GET") \(request.url?.lastPathComponent ?? "API") HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0), \(data.count) Bytes")
        if let http = response as? HTTPURLResponse {
            let date = String((http.value(forHTTPHeaderField: "Date") ?? "fehlt").prefix(80))
            let age = String((http.value(forHTTPHeaderField: "Age") ?? "fehlt").prefix(20))
            let cache = String((http.value(forHTTPHeaderField: "Cache-Control") ?? "fehlt").prefix(100))
            onRuntimeEvent?("HTTP-Metadaten \(url.lastPathComponent): Date=\(date), Age=\(age), Cache-Control=\(cache); lokaler/Remote-Cache umgangen angefordert")
        }
        try validateAPIResponse(data: data, response: response)
        if let object = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: pretty, encoding: .utf8) {
            let suffix = queryItems.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
            diagnosticResponses[path + (suffix.isEmpty ? "" : "?" + suffix)] = text
        }
        return data
    }

    private func validateAPIResponse(data: Data, response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw BMWAPIError.serverError(0, "Ungültige Serverantwort.")
        }
        guard !(200..<300).contains(http.statusCode) else {
            return
        }

        let customerErr = try? JSONDecoder().decode(CustomerErrorResponse.self, from: data)
        let errId = customerErr?.exveErrorId ?? ""
        let errMsg = [customerErr?.exveErrorMsg, customerErr?.exveNote]
            .compactMap { $0 }
            .joined(separator: " – ")

        if http.statusCode == 429 || errId == "CU-429" {
            throw BMWAPIError.quotaExceeded
        }
        if errId == "CU-402" {
            throw BMWAPIError.invalidContainerKey(errMsg.isEmpty ? "CU-402" : errMsg)
        }
        if http.statusCode == 401 {
            throw BMWAPIError.unauthorized(errMsg.isEmpty ? "Access-Token abgelaufen (401)." : errMsg)
        }
        let fallback = errMsg.isEmpty ? (String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)") : "\(errId) \(errMsg)"
        throw BMWAPIError.serverError(http.statusCode, fallback)
    }

    private static func formURLEncode(_ params: [(String, String)]) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        return params.map { key, val in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = val.addingPercentEncoding(withAllowedCharacters: allowed) ?? val
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }
}
