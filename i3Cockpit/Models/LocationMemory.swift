import Foundation

struct GeoCoordinate: Codable, Equatable {
    let latitude: Double
    let longitude: Double
    var isValid: Bool {
        latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude)
            && (-180...180).contains(longitude) && !(latitude == 0 && longitude == 0)
    }
    func distance(to other: GeoCoordinate) -> Double {
        let lat1 = latitude * .pi / 180, lat2 = other.latitude * .pi / 180
        let dLat = lat2 - lat1, dLon = (other.longitude - longitude) * .pi / 180
        let a = pow(sin(dLat / 2), 2) + cos(lat1) * cos(lat2) * pow(sin(dLon / 2), 2)
        return 6_371_000 * 2 * atan2(sqrt(max(0, a)), sqrt(max(0, 1 - a)))
    }
    static func parseLegacy(_ text: String?) -> GeoCoordinate? {
        guard let text, let regex = try? NSRegularExpression(pattern: "^\\s*(-?[0-9]+\\.[0-9]+)\\s*,\\s*(-?[0-9]+\\.[0-9]+)"),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let a = Range(match.range(at: 1), in: text), let b = Range(match.range(at: 2), in: text),
              let lat = Double(text[a]), let lon = Double(text[b]) else { return nil }
        let value = GeoCoordinate(latitude: lat, longitude: lon)
        return value.isValid ? value : nil
    }
}

struct RememberedChargingTariff: Codable, Identifiable, Equatable {
    var id: UUID
    var label: String
    var coordinate: GeoCoordinate?
    var address: String?
    var provider: String?
    var isDC: Bool
    var ratePerKWh: Double
    var updatedAt: Date
    var derivedFromTotal: Bool

    static func normalize(_ text: String?) -> String {
        (text ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_AT"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    func matches(_ session: ChargingSessionItem) -> Bool {
        guard isDC == session.isDCFastCharge else { return false }
        let a = Self.normalize(provider), b = Self.normalize(session.providerName)
        if !a.isEmpty && !b.isEmpty && a != b { return false }
        if let coordinate, coordinate.isValid, let current = session.chargingCoordinate, current.isValid {
            return coordinate.distance(to: current) <= 60
        }
        let address = Self.normalize(address)
        let currentAddress = Self.normalize(session.chargingAddress)
        return !address.isEmpty && address == currentAddress
    }
    static func effectiveRate(cost: ChargingCost, energyKWh: Double) -> Double? {
        guard cost.amount.isFinite, cost.amount >= 0 else { return nil }
        if cost.mode == .perKWh { return cost.amount }
        if cost.amount == 0 { return 0 }
        guard energyKWh.isFinite, energyKWh > 0 else { return nil }
        return cost.amount / energyKWh
    }
}
