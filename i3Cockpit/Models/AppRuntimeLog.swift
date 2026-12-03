import Foundation

struct AppRuntimeEvent: Codable, Identifiable {
    let id: UUID
    let date: Date
    let area: String
    let message: String
}

enum AppRuntimeLog {
    static let key = "i3cockpit.runtimeLog.v1"
    static func load() -> [AppRuntimeEvent] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([AppRuntimeEvent].self, from: data)) ?? []
    }
    static func save(_ events: [AppRuntimeEvent]) {
        if let data = try? JSONEncoder().encode(events) { UserDefaults.standard.set(data, forKey: key) }
    }
    static func redact(_ text: String) -> String {
        let safe = text.replacingOccurrences(of: "(?i)Bearer\\s+[^\\s]+", with: "Bearer [redacted]", options: .regularExpression)
        return String(safe.prefix(2000))
    }
}

enum VehicleRefreshPolicy {
    static func interval(remainingQuota: Int) -> TimeInterval {
        if remainingQuota >= 20 { return 5 * 60 }
        if remainingQuota >= 10 { return 15 * 60 }
        return 30 * 60
    }
    static func isDue(lastAttempt: Date?, lastSuccess: Date?, now: Date, remainingQuota: Int, onActivation: Bool) -> Bool {
        guard remainingQuota > 3 else { return false }
        let last = max(lastAttempt ?? .distantPast, lastSuccess ?? .distantPast)
        let delay = onActivation ? min(60, interval(remainingQuota: remainingQuota)) : interval(remainingQuota: remainingQuota)
        return now.timeIntervalSince(last) >= delay
    }
}

struct RuntimeLogBundle: Codable {
    let appVersion: String
    let build: String
    let exportedAt: Date
    let vin: String?
    let remainingQuota: Int
    let snapshot: VehicleSnapshot?
    let events: [AppRuntimeEvent]
    let diagnostics: VehicleDiagnostics
    let trips: [RecordedTrip]
}
