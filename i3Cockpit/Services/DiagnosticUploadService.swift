import Foundation
import UIKit
import SwiftUI

@MainActor
final class DiagnosticUploadService: NSObject, ObservableObject, URLSessionTaskDelegate, URLSessionDelegate {
    static let shared = DiagnosticUploadService()
    static let sessionIdentifier = "at.dejay58.i3cockpit.diagnostics.v1"
    static let endpoint = URL(string: "https://ki.dronepix.at/BMWCockpit/diagnostics/ingest.php")!
    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "diagnostics.enabled")
            if !enabled {
                debounce?.cancel(); debounce = nil
                session.getAllTasks { tasks in tasks.forEach { $0.cancel() } }
                status = "Automatische Übertragung ausgeschaltet. Bereits empfangene Pakete bleiben auf deinem Server."
            }
        }
    }
    @Published private(set) var status: String
    @Published private(set) var lastSuccess: Date?
    private var debounce: Task<Void, Never>?
    private var inFlight = false
    private var lastAttempt: Date?
    private var backgroundCompletion: (() -> Void)?
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.isDiscretionary = false
        configuration.waitsForConnectivity = true
        configuration.sessionSendsLaunchEvents = true
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 6 * 3600
        configuration.httpMaximumConnectionsPerHost = 1
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()
    private var queueURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DiagnosticOutbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var excluded = dir
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
        return dir.appendingPathComponent("pending.json")
    }
    private var uploadKey: String? {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "DiagnosticUploadKey") as? String,
              key.count >= 32, !key.contains("$(") else { return nil }
        return key
    }
    private override init() {
        let defaults = UserDefaults.standard
        // Explicitly requested by the owner for this personal beta. Visible and switchable in settings.
        enabled = defaults.object(forKey: "diagnostics.enabled") as? Bool ?? true
        lastSuccess = defaults.object(forKey: "diagnostics.lastSuccess") as? Date
        lastAttempt = defaults.object(forKey: "diagnostics.lastAttempt") as? Date
        status = defaults.string(forKey: "diagnostics.status") ?? "Noch kein Diagnosepaket bestätigt."
        super.init()
        // Reconnect system-owned transfers after process suspension/relaunch.
        _ = session
    }
    func schedule(urgent: Bool = false, provider: @escaping @MainActor () -> DiagnosticPacket) {
        guard enabled, debounce == nil else { return }
        debounce = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: urgent ? 2_000_000_000 : 8_000_000_000) }
            catch { return }
            guard let self else { return }
            self.debounce = nil
            await self.enqueue(urgent: urgent, provider: provider)
        }
    }
    func enqueue(urgent: Bool = false, provider: @escaping @MainActor () -> DiagnosticPacket) async {
        guard DiagnosticUploadPolicy.mayAttempt(enabled: enabled, inFlight: inFlight, lastAttempt: lastAttempt, now: Date(), urgent: urgent) else { return }
        guard let key = uploadKey else { setStatus("Upload nicht konfiguriert: Diagnoseschlüssel fehlt im Build."); return }
        inFlight = true
        defer { inFlight = false }
        let existing: [URLSessionTask] = await withCheckedContinuation { continuation in
            session.getAllTasks { tasks in continuation.resume(returning: tasks) }
        }
        guard existing.isEmpty else { setStatus("Übertragung läuft oder wartet auf Netzwerk/iOS."); return }
        guard enabled else { return }
        do {
            // Keep unacknowledged payload stable so retrying is idempotent on the server.
            let file = queueURL
            let data: Data
            if FileManager.default.fileExists(atPath: file.path) { data = try Data(contentsOf: file) }
            else {
                data = try provider().encoded()
                guard data.count <= 131_072 else { setStatus("Diagnosepaket zu groß; kein Upload gestartet."); return }
                try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard let packetID = object?["packetID"] as? String, UUID(uuidString: packetID) != nil else {
                setStatus("Lokales Diagnosepaket ungültig; bitte Diagnoseexport verwenden."); return
            }
            var request = URLRequest(url: Self.endpoint)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(key, forHTTPHeaderField: "X-Diagnostic-Key")
            request.setValue(packetID, forHTTPHeaderField: "X-Packet-ID")
            request.cachePolicy = .reloadIgnoringLocalCacheData
            lastAttempt = Date(); UserDefaults.standard.set(lastAttempt, forKey: "diagnostics.lastAttempt")
            let task = session.uploadTask(with: request, fromFile: file)
            task.taskDescription = packetID
            task.resume()
            setStatus("Diagnosepaket eingereiht – Übertragung durch iOS.")
        } catch { setStatus("Diagnose lokal gepuffert; Versandvorbereitung fehlgeschlagen. Nächster Versuch automatisch.") }
    }
    private func setStatus(_ text: String) {
        status = text; UserDefaults.standard.set(text, forKey: "diagnostics.status")
    }
    func reconnect(completion: @escaping () -> Void) {
        backgroundCompletion = completion; _ = session
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let response = task.response as? HTTPURLResponse
        let status = response?.statusCode ?? 0
        let expected = task.taskDescription
        let receipt = response?.value(forHTTPHeaderField: "X-Receipt-ID")
        let failed = error != nil
        Task { @MainActor in
            guard !failed, [200, 201].contains(status), let expected, receipt == expected else {
                guard self.enabled else { return }
                self.setStatus(status > 0 ? "Upload nicht bestätigt (HTTP \(status)). Paket bleibt für einen späteren Versuch gespeichert."
                    : "Keine Upload-Bestätigung: Netzwerk oder iOS hat die Übertragung beendet. Paket bleibt gespeichert.")
                return
            }
            self.lastSuccess = Date()
            UserDefaults.standard.set(self.lastSuccess, forKey: "diagnostics.lastSuccess")
            // Never remove a different packet if an older callback arrives late.
            if let data = try? Data(contentsOf: self.queueURL),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               object["packetID"] as? String == expected {
                if let packet = try? JSONDecoder.diagnosticDecoder.decode(DiagnosticPacket.self, from: data) {
                    CrashDebugRecorder.shared.acknowledge(packet.crashDebug?.reports.map(\.id) ?? [])
                }
                try? FileManager.default.removeItem(at: self.queueURL)
            }
            self.setStatus("Vom Server bestätigt. Erfolgreiche und fehlgeschlagene Abrufe werden automatisch protokolliert.")
        }
    }
    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            let completion = self.backgroundCompletion
            self.backgroundCompletion = nil
            completion?()
        }
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void) {
        // Never forward diagnostic capability or payload to a redirected destination.
        completionHandler(nil)
    }
}

final class DiagnosticAppDelegate: NSObject, UIApplicationDelegate {
    override init() {
        super.init()
        CrashDebugRecorder.shared.start()
    }
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        CrashDebugRecorder.shared.mark("background_upload_wake")
        guard identifier == DiagnosticUploadService.sessionIdentifier else { completionHandler(); return }
        Task { @MainActor in DiagnosticUploadService.shared.reconnect(completion: completionHandler) }
    }
}

private extension JSONDecoder {
    static var diagnosticDecoder: JSONDecoder {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601; return decoder
    }
}
