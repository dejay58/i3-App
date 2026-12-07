import Foundation
import UIKit

extension VehicleStore {
    func logRuntime(_ area: String, _ message: String) {
        runtimeEvents.append(AppRuntimeEvent(id: UUID(), date: Date(), area: area, message: AppRuntimeLog.redact(message)))
        if runtimeEvents.count > 500 { runtimeEvents = Array(runtimeEvents.suffix(500)) }
        AppRuntimeLog.save(runtimeEvents)
        scheduleDiagnostics(urgent: area == "Fehler")
    }

    func diagnosticPacket() -> DiagnosticPacket {
        let key = "diagnostics.installationID"
        let id = UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return DiagnosticPacket(installationID: id,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
            build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0", now: Date(),
            remainingQuota: remainingDailyQuota,
            backgroundRefreshStatus: UIApplication.shared.backgroundRefreshStatus.rawValue,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            snapshot: snapshot.flatMap { $0.isDemoData ? nil : DiagnosticSnapshot(snapshot: $0, trips: trips, lastAttempt: lastRefreshAttempt) },
            events: runtimeEvents)
    }
    func scheduleDiagnostics(urgent: Bool = false) {
        DiagnosticUploadService.shared.schedule(urgent: urgent) { [weak self] in
            self?.diagnosticPacket() ?? DiagnosticPacket(installationID: UUID(), appVersion: "0", build: "0", now: Date(), remainingQuota: 0,
                backgroundRefreshStatus: 0, lowPowerMode: false, snapshot: nil, events: [])
        }
    }
    func sendDiagnosticsNow() async {
        await DiagnosticUploadService.shared.enqueue(urgent: true) { self.diagnosticPacket() }
    }

    // Owned task: changing scene phase must not cancel an in-flight token refresh.
    // Duplicate activations share the same operation.
    func refreshOnActivation() async {
        if let current = activationRefreshTask { await current.value; return }
        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            await self.refreshAutomaticallyIfDue(onActivation: true)
        }
        activationRefreshTask = task
        await task.value
        activationRefreshTask = nil
    }

    func refreshAutomaticallyIfDue(onActivation: Bool = false) async {
        guard isConnectedToBMW, !isRefreshing, !isLoadingVehicles,
              !isLoadingChargingHistory, !isScanningDiagnostics else {
            if onActivation { logRuntime("Automatik", "Aktivierung übersprungen: keine BMW-Sitzung oder anderer Abruf läuft") }
            return
        }
        guard VehicleRefreshPolicy.isDue(lastAttempt: lastRefreshAttempt, lastSuccess: snapshot?.isDemoData == true ? nil : snapshot?.fetchedAt,
                now: Date(), remainingQuota: remainingDailyQuota, onActivation: onActivation) else {
            if onActivation { logRuntime("Automatik", "Aktivierung ohne Abruf: Zeitfenster 08–20, Kontingentreserve oder 60-Sekunden-Schutz") }
            return
        }
        logRuntime("Automatik", onActivation ? "Aktivierung: Aktualisierung fällig" : "Vordergrund-Timer: Aktualisierung fällig")
        await refreshVehicleData(automatic: true)
    }

    func runtimeLogData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(RuntimeLogBundle(
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?",
            exportedAt: Date(), vin: cachedVIN, remainingQuota: remainingDailyQuota,
            snapshot: snapshot, events: runtimeEvents, diagnostics: diagnostics, trips: trips))
    }
}
