import Foundation

enum AppDesign: String, Codable, CaseIterable, Identifiable {
    case classic, paper, instrument, dashboard, vehicle, gauges, timeline, minimal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: return "Electric · Original"
        case .paper: return "Atelier · Hell & warm"
        case .instrument: return "Night Drive · Instrumente"
        case .dashboard: return "Mosaic · Dashboard"
        case .vehicle: return "Orbit · Fahrzeugzentriert"
        case .gauges: return "Focus · Instrumententafel"
        case .timeline: return "Journey · Timeline"
        case .minimal: return "Pure · Minimal"
        }
    }
    var usesStructuralLayout: Bool {
        switch self {
        case .dashboard, .vehicle, .gauges, .timeline, .minimal: return true
        default: return false
        }
    }
    var layoutDescription: String {
        switch self {
        case .classic: return "Das ursprüngliche Karten-Cockpit mit Tab-Leiste."
        case .paper: return "Bestehender Aufbau mit warmer Papieroptik."
        case .instrument: return "Bestehender Aufbau mit digitaler Instrumentenoptik."
        case .dashboard: return "Modulares Kachelraster und schwebende Bereichsnavigation."
        case .vehicle: return "Fahrzeug im Mittelpunkt, Zustände darum, Details im ausziehbaren Panel."
        case .gauges: return "Große durchwischbare Instrumente mit seitlicher Bereichsleiste."
        case .timeline: return "Chronologischer Verlauf aus Fahrten und Ladungen mit Navigation im Kopf."
        case .minimal: return "Reichweite im Mittelpunkt, reduzierte Startseite und ein aufklappbares Bereichsmenü."
        }
    }
}

struct NamedPlace: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var coordinate: GeoCoordinate
    var radiusMeters: Double = 100
}

enum PlaceNaming {
    static func match(_ coordinate: GeoCoordinate?, places: [NamedPlace]) -> NamedPlace? {
        guard let coordinate, coordinate.isValid else { return nil }
        return places.filter { $0.coordinate.isValid && $0.coordinate.distance(to: coordinate) <= $0.radiusMeters }
            .min { $0.coordinate.distance(to: coordinate) < $1.coordinate.distance(to: coordinate) }
    }
    static func shortTown(_ label: String?) -> String {
        guard let label, !label.isEmpty else { return "Ort fehlt" }
        if GeoCoordinate.parseLegacy(label) != nil { return "BMW-Position" }
        let city = String(label.split(separator: ",").first ?? Substring(label))
        return city.replacingOccurrences(of: "^\\s*[0-9]{4,5}\\s+", with: "", options: .regularExpression)
    }
    static func label(coordinate: GeoCoordinate?, fallback: String?, places: [NamedPlace], short: Bool = false) -> String {
        if let named = match(coordinate, places: places) { return named.name }
        return short ? shortTown(fallback) : (fallback ?? "Ort fehlt")
    }
}

struct TripRouteSummary {
    let start: String
    let via: String?
    let end: String
    let viaCoordinate: GeoCoordinate?
    var text: String { [start, via, end].compactMap { $0 }.joined(separator: " – ") }
    static func make(entries: [RecordedTrip], places: [NamedPlace]) -> TripRouteSummary? {
        let sorted = entries.sorted { $0.startTime < $1.startTime }
        guard let first = sorted.first, let last = sorted.last else { return nil }
        let startPoint = first.resolvedStartCoordinate, endPoint = last.resolvedEndCoordinate
        let start = PlaceNaming.label(coordinate: startPoint, fallback: first.startPlace, places: places, short: true)
        let end = PlaceNaming.label(coordinate: endPoint, fallback: last.destination, places: places, short: true)
        var via: String?, viaPoint: GeoCoordinate?
        // Nur bekannte BMW-Endpunkte verwenden, niemals eine nicht erfasste Route erfinden.
        if sorted.count > 1, let startPoint, let endPoint, (startPoint.distance(to: endPoint) <= 100 ||
                (PlaceNaming.match(startPoint, places: places) != nil && PlaceNaming.match(startPoint, places: places)?.id == PlaceNaming.match(endPoint, places: places)?.id)) {
            let candidates: [(GeoCoordinate, String?)] = sorted.flatMap { trip in
                var points: [(GeoCoordinate, String?)] = []
                if let p = trip.resolvedStartCoordinate { points.append((p, trip.startPlace)) }
                if let p = trip.resolvedEndCoordinate { points.append((p, trip.destination)) }
                return points
            }
            if let furthest = candidates.filter({ $0.0.isValid }).max(by: { startPoint.distance(to: $0.0) < startPoint.distance(to: $1.0) }),
               startPoint.distance(to: furthest.0) > 100 {
                via = PlaceNaming.label(coordinate: furthest.0, fallback: furthest.1, places: places, short: true)
                viaPoint = furthest.0
            }
        }
        return TripRouteSummary(start: start, via: via, end: end, viaCoordinate: viaPoint)
    }
}

enum ChargePeriod: String, CaseIterable, Identifiable {
    case day, week, month30, currentMonth, previousYear
    var id: String { rawValue }
    var title: String {
        switch self { case .day: return "24 Stunden"; case .week: return "7 Tage"; case .month30: return "30 Tage"; case .currentMonth: return "Laufender Monat"; case .previousYear: return "Letzte 12 Monate" }
    }
    func start(now: Date = Date(), calendar: Calendar = .current) -> Date {
        switch self {
        case .day: return now.addingTimeInterval(-86400)
        case .week: return now.addingTimeInterval(-7 * 86400)
        case .month30: return now.addingTimeInterval(-30 * 86400)
        case .currentMonth: return calendar.dateInterval(of: .month, for: now)?.start ?? now
        case .previousYear: return calendar.date(byAdding: .year, value: -1, to: now) ?? now
        }
    }
}

struct AppearanceRelease: Codable, Equatable, Identifiable {
    var schemaVersion: Int
    var revision: Int
    var minimumBuildVersion: String
    var notes: [String]
    var accentHex: String?
    var defaultDesign: AppDesign?
    var id: Int { revision }
    var isValid: Bool {
        schemaVersion == 1 && revision > 0 && revision <= 1_000_000
            && minimumBuildVersion.range(of: "^[0-9]{1,3}(\\.[0-9]{1,3}){0,2}$", options: .regularExpression) != nil && notes.count <= 10 && notes.allSatisfy { $0.count <= 240 }
            && (accentHex == nil || accentHex!.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil)
    }
}


enum VehicleClosureStates {
    static func locked(_ raw: String?) -> Bool? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() else { return nil }
        if ["LOCKED", "SECURED", "SELECTIVELOCKED", "SELECTIVE_LOCKED"].contains(value) { return true }
        if ["UNLOCKED", "UNSECURED"].contains(value) { return false }
        return nil
    }
    static func allClosed(values: [String?]) -> Bool? {
        let parsed: [Bool?] = values.map { raw in
            guard let text = raw?.uppercased() else { return nil }
            if ["FALSE", "0", "CLOSED"].contains(text) { return true }
            if ["TRUE", "1", "OPEN", "PARTIALLY_OPEN", "PARTIAL_OPEN"].contains(text) { return false }
            return nil
        }
        if parsed.contains(where: { $0 == false }) { return false }
        return !parsed.isEmpty && parsed.allSatisfy { $0 == true } ? true : nil
    }
}


enum LowVoltageRefreshPolicy {
    static func isDue(lastAttempt: Date?, now: Date, enabled: Bool) -> Bool {
        guard enabled, VehicleRefreshPolicy.allowsAutomatic(at: now) else { return false }
        guard let lastAttempt else { return true }
        return !VehicleRefreshPolicy.viennaCalendar.isDate(lastAttempt, inSameDayAs: now)
    }
}
