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
    var cockpit: CockpitDisplayOptions? = nil
    var id: Int { revision }
    var isValid: Bool {
        schemaVersion == 1 && revision > 0 && revision <= 1_000_000
            && minimumBuildVersion.range(of: "^[0-9]{1,3}(\\.[0-9]{1,3}){0,2}$", options: .regularExpression) != nil && notes.count <= 10 && notes.allSatisfy { $0.count <= 240 }
            && (cockpit?.isValid ?? true)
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

struct SoCReading: Codable, Equatable {
    let percent: Double
    let timestamp: Date?
    let source: String
}

enum SoCResolver {
    // These are the three SoC descriptors in BMW's catalogue. Never use the
    // end-of-trip SoC or target SoC to pretend to have a current measurement.
    static let sources = [
        "vehicle.powertrain.electric.battery.stateOfCharge.displayed",
        "vehicle.drivetrain.batteryManagement.header",
        "vehicle.drivetrain.electricEngine.charging.level"
    ]
    static func resolve(_ values: [String: TelematicDataEntryDto], previous: SoCReading? = nil) -> SoCReading? {
        let candidates = sources.compactMap { key -> SoCReading? in
            guard let value = values[key]?.doubleValue, value.isFinite, (0...100).contains(value) else { return nil }
            return SoCReading(percent: value, timestamp: values[key]?.parsedDate, source: key)
        }
        let latest = candidates.sorted {
            let lhs = $0.timestamp ?? .distantPast, rhs = $1.timestamp ?? .distantPast
            if lhs != rhs { return lhs > rhs }
            return (sources.firstIndex(of: $0.source) ?? 99) < (sources.firstIndex(of: $1.source) ?? 99)
        }.first
        guard let latest else { return previous }
        if let previous, let time = previous.timestamp, (latest.timestamp ?? .distantPast) < time { return previous }
        return latest
    }
}

enum TelematicsFreshness {
    static func hasNewData(_ incoming: [String: TelematicDataEntryDto], previous: [RawDescriptorItem]) -> Bool {
        let old = Dictionary(previous.map { ($0.key, $0) }, uniquingKeysWith: { _, new in new })
        return incoming.contains { key, entry in
            guard let value = entry.cleanString else { return false }
            guard let prior = old[key] else { return true }
            if let oldTime = prior.timestamp, (entry.parsedDate ?? .distantPast) < oldTime { return false }
            return value != prior.value || (entry.parsedDate ?? .distantPast) > (prior.timestamp ?? .distantPast)
        }
    }
    static func merging(_ incoming: [String: TelematicDataEntryDto], previous: [RawDescriptorItem]) -> [String: TelematicDataEntryDto] {
        var result = incoming
        for old in previous {
            let current = incoming[old.key]
            let missing = current?.cleanString == nil
            let older = old.timestamp != nil && (current?.parsedDate ?? .distantPast) < old.timestamp!
            if missing || older {
                result[old.key] = TelematicDataEntryDto(value: FlexibleString(old.value), unit: old.unit,
                    timestamp: old.timestamp.map { ISO8601DateParser.formatPreciseUTC($0) })
            }
        }
        return result
    }
}

struct ChargingPowerReading: Equatable {
    let kilowatts: Double
    let timestamp: Date?
}

enum ChargingPowerResolver {
    static let descriptor = "vehicle.powertrain.electric.battery.charging.power"
    static func resolve(_ entry: TelematicDataEntryDto?, isCharging: Bool) -> ChargingPowerReading? {
        guard isCharging, let number = entry?.doubleValue, number.isFinite, number >= 0 else { return nil }
        let unit = entry?.unit?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let kilowatts: Double
        switch unit {
        case "w", "watt", nil, "": kilowatts = number / 1000 // BMW catalogue specifies W for this descriptor.
        case "kw", "kilowatt": kilowatts = number
        default: return nil
        }
        guard kilowatts <= 100 else { return nil } // Above i3 capabilities; reject invalid placeholders.
        return ChargingPowerReading(kilowatts: kilowatts, timestamp: entry?.parsedDate)
    }
}

struct ChargingPowerSample: Codable, Equatable {
    let percent: Double
    let timestamp: Date
    let capacityKWh: Double
    let source: String
    let odometerKm: Double?
}

struct EstimatedChargingPower: Codable, Equatable {
    let kilowatts: Double
    let from: Date
    let to: Date
    let fromPercent: Double
    let toPercent: Double
    let capacityKWh: Double
}

struct ChargingPowerEstimatorState: Codable, Equatable {
    var anchor: ChargingPowerSample?
    var estimate: EstimatedChargingPower?

    mutating func observe(_ sample: ChargingPowerSample?, isCharging: Bool, now: Date) {
        guard isCharging else { advance(nil, now: now); return }
        guard let sample else {
            if let old = anchor, now.timeIntervalSince(old.timestamp) > 90 * 60 { anchor = nil }
            if let old = estimate, now.timeIntervalSince(old.to) > 90 * 60 { estimate = nil }
            return
        }
        advance(sample, now: now)
    }
    mutating func advance(_ sample: ChargingPowerSample?, now: Date) {
        if let old = estimate, now.timeIntervalSince(old.to) > 90 * 60 { estimate = nil }
        guard let sample, sample.percent.isFinite, (0...100).contains(sample.percent),
              sample.capacityKWh.isFinite, (8...60).contains(sample.capacityKWh),
              sample.timestamp <= now.addingTimeInterval(60) else {
            anchor = nil; estimate = nil; return
        }
        guard let previous = anchor else { anchor = sample; estimate = nil; return }
        if sample.timestamp < previous.timestamp { return }
        if sample == previous { return } // Polling the same BMW reading is not a new measurement.
        let elapsed = sample.timestamp.timeIntervalSince(previous.timestamp)
        let moved: Bool
        if let old = previous.odometerKm, let new = sample.odometerKm { moved = abs(new - old) > 0.2 }
        else { moved = false }
        guard elapsed > 0, elapsed <= 90 * 60, !moved,
              sample.source == previous.source,
              abs(sample.capacityKWh - previous.capacityKWh) <= 0.01,
              sample.percent >= previous.percent else {
            anchor = sample; estimate = nil; return
        }
        let gain = sample.percent - previous.percent
        guard elapsed >= 5 * 60, gain >= 0.5 else { return }
        let power = sample.capacityKWh * gain / 100 / (elapsed / 3600)
        guard power.isFinite, power > 0, power <= 70 else {
            anchor = sample; estimate = nil; return
        }
        estimate = EstimatedChargingPower(kilowatts: power, from: previous.timestamp, to: sample.timestamp,
            fromPercent: previous.percent, toPercent: sample.percent, capacityKWh: sample.capacityKWh)
        anchor = sample
    }
}

// Shared by every layout: no tile unless charging and there is a usable value.
enum ChargingPowerPresentation: Equatable {
    case measured(ChargingPowerReading)
    case estimated(EstimatedChargingPower)

    static func resolve(isCharging: Bool, measured: ChargingPowerReading?, estimate: EstimatedChargingPower?, now: Date) -> Self? {
        guard isCharging else { return nil }
        let usableEstimate = estimate.flatMap { value -> EstimatedChargingPower? in
            guard value.kilowatts.isFinite, value.kilowatts > 0, value.kilowatts <= 70,
                  value.to > value.from, value.to <= now.addingTimeInterval(60),
                  now.timeIntervalSince(value.to) <= 90 * 60 else { return nil }
            return value
        }
        if let estimate = usableEstimate, measured?.timestamp == nil || measured!.timestamp! < estimate.to {
            return .estimated(estimate)
        }
        if let measured, measured.kilowatts.isFinite, (0...100).contains(measured.kilowatts) { return .measured(measured) }
        return usableEstimate.map { .estimated($0) }
    }
}

struct ChargingCompletionReading: Equatable {
    let end: Date
    let timestamp: Date
    let reportedMinutes: Double
}
enum ChargingCompletionResolver {
    static let descriptor = "vehicle.drivetrain.electricEngine.charging.timeToFullyCharged"
    static func resolve(_ entry: TelematicDataEntryDto?, isCharging: Bool) -> ChargingCompletionReading? {
        guard isCharging, let value = entry?.doubleValue, value.isFinite, value > 0,
              let timestamp = entry?.parsedDate else { return nil }
        let minutes: Double
        switch entry?.unit?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "min", "minute", "minutes", nil, "": minutes = value
        case "s", "sec", "second", "seconds": minutes = value / 60
        case "h", "hour", "hours": minutes = value * 60
        default: return nil
        }
        guard minutes <= 7 * 24 * 60 else { return nil }
        return ChargingCompletionReading(end: timestamp.addingTimeInterval(minutes * 60), timestamp: timestamp, reportedMinutes: minutes)
    }
}

struct CockpitDisplayOptions: Codable, Equatable {
    var showLastFetch: Bool? = nil
    var lastFetchLabel: String? = nil
    var showQuota: Bool? = nil
    var showChargingExplanation: Bool? = nil
    var showChargingEnd: Bool? = nil
    var showChargingPower: Bool? = nil
    var powerTitle: String? = nil
    var compactTripRows: Bool? = nil
    var isValid: Bool {
        [lastFetchLabel, powerTitle].allSatisfy { text in
            guard let text else { return true }
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= 80 && !text.contains("\n")
        }
    }
}
