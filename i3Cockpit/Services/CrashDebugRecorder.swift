import Foundation
import MetricKit

/// No custom signal/exception handler: unsafe crash-time networking is deliberately avoided.
/// MetricKit reports arrive later; breadcrumbs are written BEFORE risky UI transitions.
final class CrashDebugRecorder: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = CrashDebugRecorder()
    private let lock = NSRecursiveLock()
    private let directory: URL
    private var registered = false
    private let stages: Set<String> = ["app_launch", "app_active", "app_background", "notification_received", "notification_invalid", "notification_parsed", "route_queued", "route_delivering", "classification_start", "classification_end", "open_trip_start", "open_trip_end", "root_ready", "detail_build", "detail_appeared", "detail_reload_start", "detail_reload_end", "detail_missing", "background_upload_wake"]
    private override init() {
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CrashDiagnostics", isDirectory: true)
        super.init()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory; var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
    func start() {
        lock.lock(); defer { lock.unlock() }
        guard !registered else { return }
        registered = true
        mark("app_launch")
        MXMetricManager.shared.add(self)
    }
    func mark(_ stage: String) {
        guard stages.contains(stage) else { return }
        lock.lock(); defer { lock.unlock() }
        var entries = breadcrumbs()
        entries.append(CrashBreadcrumb(date: Date(), stage: stage))
        if let data = try? JSONEncoder().encode(Array(entries.suffix(80))) {
            try? data.write(to: directory.appendingPathComponent("breadcrumbs.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
    private func breadcrumbs() -> [CrashBreadcrumb] {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("breadcrumbs.json")),
              let values = try? JSONDecoder().decode([CrashBreadcrumb].self, from: data) else { return [] }
        return values
    }
    func snapshot() -> CrashDebugData {
        lock.lock(); defer { lock.unlock() }
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("report-") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        // One bounded OS report per packet; older pending reports are acknowledged first.
        let reports = files.prefix(1).compactMap { url -> CrashDebugReport? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(CrashDebugReport.self, from: data)
        }
        return CrashDebugData(breadcrumbs: breadcrumbs(), reports: reports)
    }
    func acknowledge(_ ids: [UUID]) {
        lock.lock(); defer { lock.unlock() }
        for id in ids { try? FileManager.default.removeItem(at: directory.appendingPathComponent("report-\(id.uuidString).json")) }
    }
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        lock.lock(); defer { lock.unlock() }
        for payload in payloads {
            guard let filtered = CrashDiagnosticSanitizer.sanitize(payload.jsonRepresentation()) else { continue }
            let report = CrashDebugReport(id: UUID(), receivedAt: Date(), diagnosticJSON: filtered)
            if let data = try? JSONEncoder().encode(report) {
                try? data.write(to: directory.appendingPathComponent("report-\(report.id.uuidString).json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
        Task { @MainActor in
            NotificationCenter.default.post(name: .crashDiagnosticAvailable, object: nil)
        }
    }
}
extension Notification.Name {
    static let crashDiagnosticAvailable = Notification.Name("BMWCockpitCrashDiagnosticAvailable")
}
