import Foundation

// MARK: - Flexible String Wrapper (BMW sendet Werte teils als String, Zahl oder Bool)

struct FlexibleString: Codable, Equatable {
    let stringValue: String?

    init(_ value: String?) {
        self.stringValue = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self.stringValue = nil
        } else if let str = try? container.decode(String.self) {
            self.stringValue = str
        } else if let dbl = try? container.decode(Double.self) {
            if dbl.rounded() == dbl {
                self.stringValue = String(Int(dbl))
            } else {
                self.stringValue = String(dbl)
            }
        } else if let intVal = try? container.decode(Int.self) {
            self.stringValue = String(intVal)
        } else if let boolVal = try? container.decode(Bool.self) {
            self.stringValue = boolVal ? "true" : "false"
        } else {
            self.stringValue = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        if let stringValue {
            try container.encode(stringValue)
        } else {
            try container.encodeNil()
        }
    }
}

// MARK: - OAuth 2.0 Device Code Flow (customer.bmwgroup.com)

struct DeviceCodeResponse: Codable {
    let userCode: String
    let deviceCode: String
    let verificationUri: String
    let verificationUriComplete: String?
    let expiresIn: Int?
    let interval: Int?

    enum CodingKeys: String, CodingKey {
        case userCode = "user_code"
        case deviceCode = "device_code"
        case verificationUri = "verification_uri"
        case verificationUriComplete = "verification_uri_complete"
        case expiresIn = "expires_in"
        case interval
    }

    var resolvedVerificationURL: URL? {
        if let complete = verificationUriComplete, !complete.isEmpty, let url = URL(string: complete) {
            return url
        }
        if var components = URLComponents(string: verificationUri) {
            var items = components.queryItems ?? []
            items.append(URLQueryItem(name: "user_code", value: userCode))
            components.queryItems = items
            if let url = components.url {
                return url
            }
        }
        return URL(string: "https://customer.bmwgroup.com/oneid/link")
    }
}

struct OAuthTokenResponse: Codable {
    let accessToken: String
    let tokenType: String?
    let expiresIn: Int?
    let refreshToken: String?
    let idToken: String?
    let gcid: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case idToken = "id_token"
        case gcid
        case scope
    }
}

struct OAuthErrorResponse: Codable {
    let error: String?
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
    }
}

struct StoredAuthSession: Codable {
    var clientId: String
    var accessToken: String
    var refreshToken: String
    var idToken: String?
    var gcid: String?
    var accessTokenExpiresAt: Date
    var refreshTokenExpiresAt: Date

    var isAccessTokenValid: Bool {
        Date().addingTimeInterval(90) < accessTokenExpiresAt
    }

    var isRefreshTokenValid: Bool {
        Date().addingTimeInterval(120) < refreshTokenExpiresAt
    }
}

// MARK: - BMW CarData REST DTOs (api-cardata.bmwgroup.com)

struct CustomerErrorResponse: Codable {
    let exveErrorId: String?
    let exveErrorMsg: String?
    let exveNote: String?
    let exveErrorRef: String?
}

struct VehicleMappingDto: Codable, Identifiable, Equatable {
    let vin: String
    let mappedSince: String?
    let mappingType: String?

    var id: String { vin }
}

struct VehicleMappingsEnvelope: Codable {
    let mappings: [VehicleMappingDto]?
    let vehicles: [VehicleMappingDto]?
}

struct VehicleBasicDataDto: Codable, Equatable {
    let brand: String?
    let seriesDevt: String?
    let series: String?
    let modelName: String?
    let modelKey: String?
    let bodyType: String?
    let numberOfDoors: Int?
    let hasNavi: Bool?
    let headUnit: String?
    let hasSunRoof: Bool?
    let countryCode: String?
    let engine: String?
    let driveTrain: String?
    let chargingModes: [String]?
    let propulsionType: String?
    let colourDescription: String?
    let constructionDate: String?
    let hvsMaxEnergyAbsolute: FlexibleString?
    let simStatus: String?
    let reessNominalCapacityGross: FlexibleString?
}

struct ContainerDto: Codable, Identifiable, Equatable {
    let containerId: String
    let name: String?
    let purpose: String?
    let state: String?
    let created: String?

    var id: String { containerId }
}

struct ContainerListDto: Codable {
    let containers: [ContainerDto]?
}

struct ContainerDetailsDto: Codable {
    let containerId: String
    let name: String?
    let purpose: String?
    let state: String?
    let created: String?
    let technicalDescriptors: [String]?
}

struct CreateContainerRequest: Codable {
    let name: String
    let purpose: String
    let technicalDescriptors: [String]
}

struct TelematicDataEntryDto: Codable, Equatable {
    let value: FlexibleString?
    let unit: String?
    let timestamp: String?

    var cleanString: String? {
        guard let str = value?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !str.isEmpty,
              str.uppercased() != "NULL",
              str.uppercased() != "INVALID",
              str.uppercased() != "UNKNOWN" else {
            return nil
        }
        return str
    }

    var doubleValue: Double? {
        guard let str = cleanString?.replacingOccurrences(of: ",", with: ".") else { return nil }
        return Double(str)
    }

    var parsedDate: Date? {
        guard let ts = timestamp, !ts.isEmpty else { return nil }
        return ISO8601DateParser.parse(ts)
    }
}

struct ExVeTelematicDataResponseDto: Codable {
    let telematicData: [String: TelematicDataEntryDto]?
}

// MARK: - Ladehistorie DTOs (/customers/vehicles/{vin}/chargingHistory)

struct ChargingHistoryResponseDto: Codable {
    let data: [ChargingSessionDto]?
    let nextToken: String?

    enum CodingKeys: String, CodingKey {
        case data
        case nextToken = "next_token"
    }
}

struct ChargingSessionDto: Codable {
    let displayedSoc: Int?
    let displayedStartSoc: Int?
    let timeZone: String?
    let startTime: Int64?
    let endTime: Int64?
    let totalChargingDurationSec: Int?
    let energyConsumedFromPowerGridKwh: Double?
    let isPreconditioningActivated: Bool?
    let mileage: Int?
    let mileageUnits: String?
    let chargingLocation: ChargingLocationDto?
    let chargingBlocks: [ChargingBlockDto]?
    let publicChargingPoint: PublicChargingPointDto?
}

struct ChargingLocationDto: Codable {
    let municipality: String?
    let formattedAddress: String?
    let streetAddress: String?
    let mapMatchedLatitude: Double?
    let mapMatchedLongitude: Double?
}

struct ChargingBlockDto: Codable {
    let startTime: Int64?
    let endTime: Int64?
    let averagePowerGridKw: Double?
}

struct PublicChargingPointDto: Codable {
    let potentialChargingPointMatches: [PublicChargingPointMatchesDto]?
}

struct PublicChargingPointMatchesDto: Codable {
    let postalCode: String?
    let streetAddress: String?
    let providerName: String?
    let city: String?
}

// MARK: - Smart Maintenance Reifendiagnose DTOs

struct SmartMaintenanceTyreDiagnosisDto: Codable {
    let passengerCar: PassengerCarDto?
}

struct PassengerCarDto: Codable {
    let mountedTyres: PassengerCarTyreSetDto?
}

struct PassengerCarTyreSetDto: Codable {
    let aggregatedQualityStatus: SimpleValueLabelDto?
    let frontLeft: TyreDataDto?
    let frontRight: TyreDataDto?
    let rearLeft: TyreDataDto?
    let rearRight: TyreDataDto?
}

struct SimpleValueLabelDto: Codable {
    let label: String?
    let qualityStatus: String?
    let season: String?
    let value: String?
}

struct TyreDataDto: Codable {
    let dimension: SimpleValueLabelDto?
    let season: SimpleValueLabelDto?
    let qualityStatus: SimpleValueLabelDto?
    let tread: TyreTreadDto?
}

struct TyreTreadDto: Codable {
    let manufacturer: String?
    let treadDesign: String?
    let value: String?
}

// MARK: - ISO8601 Helfer

enum ISO8601DateParser {
    private static let fractionalFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let standardFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ raw: String) -> Date? {
        if let d = fractionalFormatter.date(from: raw) {
            return d
        }
        return standardFormatter.date(from: raw)
    }

    static func formatPreciseUTC(_ date: Date) -> String {
        fractionalFormatter.string(from: date)
    }

    static func formatUTC(_ date: Date) -> String {
        return standardFormatter.string(from: date)
    }
}
