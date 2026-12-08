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
    static var viennaCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return calendar
    }
    static func allowsAutomatic(at date: Date) -> Bool {
        let hour = viennaCalendar.component(.hour, from: date)
        return hour >= 8 && hour < 20
    }
    static func nextBackgroundDate(after now: Date) -> Date {
        let earliest = now.addingTimeInterval(3600)
        if allowsAutomatic(at: earliest) { return earliest }
        return viennaCalendar.nextDate(after: earliest, matching: DateComponents(hour: 8, minute: 0), matchingPolicy: .nextTime) ?? earliest
    }
    static func interval(remainingQuota: Int) -> TimeInterval { 30 * 60 }
    static func activationIsDue(isStartup: Bool, lastAttempt: Date?, lastSuccess: Date?, now: Date, remainingQuota: Int) -> Bool {
        guard remainingQuota > 5 else { return false }
        if isStartup { return true }
        let last = max(lastAttempt ?? .distantPast, lastSuccess ?? .distantPast)
        return now.timeIntervalSince(last) >= 60
    }
    static func isDue(lastAttempt: Date?, lastSuccess: Date?, now: Date, remainingQuota: Int, onActivation: Bool) -> Bool {
        guard remainingQuota > 5, allowsAutomatic(at: now) else { return false }
        let last = max(lastAttempt ?? .distantPast, lastSuccess ?? .distantPast)
        // Foreground activation must not inherit the timer's thirty-minute lockout.
        // A failed/cancelled request also must not block automatic retries for half an hour.
        let failedSinceSuccess = (lastAttempt ?? .distantPast).timeIntervalSince(lastSuccess ?? .distantPast) > 1
        let wait: TimeInterval = onActivation ? 60 : (failedSinceSuccess ? 5 * 60 : interval(remainingQuota: remainingQuota))
        return now.timeIntervalSince(last) >= wait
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
