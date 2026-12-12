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
        var packet = DiagnosticPacket(installationID: id,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
            build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0", now: Date(),
            remainingQuota: remainingDailyQuota,
            backgroundRefreshStatus: UIApplication.shared.backgroundRefreshStatus.rawValue,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            snapshot: snapshot.flatMap { $0.isDemoData ? nil : DiagnosticSnapshot(snapshot: $0, trips: trips, lastAttempt: lastRefreshAttempt) },
            events: runtimeEvents)
        packet.crashDebug = CrashDebugRecorder.shared.snapshot()
        return packet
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
        let startup = !hasRequestedStartupRefresh
        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            // Do not silently lose the activation when another operation is finishing.
            while self.isRefreshing || self.isLoadingVehicles || self.isLoadingChargingHistory || self.isScanningDiagnostics {
                do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
                guard UIApplication.shared.applicationState == .active else { return }
            }
            guard self.isConnectedToBMW else {
                self.statusBannerMessage = "Startabruf nicht möglich: Bitte BMW unter Setup verbinden."
                self.logRuntime("Automatik", "Aktivierung übersprungen: keine BMW-Sitzung")
                return
            }
            guard VehicleRefreshPolicy.activationIsDue(isStartup: startup, lastAttempt: self.lastRefreshAttempt,
                lastSuccess: self.snapshot?.isDemoData == true ? nil : self.snapshot?.fetchedAt,
                now: Date(), remainingQuota: self.remainingDailyQuota) else {
                self.statusBannerMessage = self.remainingDailyQuota <= 5
                    ? "Startabruf übersprungen: 5 BMW-Abrufe bleiben für manuelles Aktualisieren reserviert."
                    : "Gerade erst abgerufen – Vordergrundabruf innerhalb von 60 Sekunden übersprungen."
                self.logRuntime("Automatik", "Aktivierung übersprungen: Kontingentreserve oder Doppelabrufschutz")
                return
            }
            self.hasRequestedStartupRefresh = true
            self.statusBannerMessage = startup ? "App-Start: Fahrzeugdaten werden abgerufen …" : "Vordergrund: Fahrzeugdaten werden abgerufen …"
            self.logRuntime("Automatik", startup ? "App-Start: Abruf gestartet, unabhängig vom Timer-Zeitfenster" : "Vordergrund: Abruf gestartet, unabhängig vom Timer-Zeitfenster")
            // User-triggered activation follows the lean manual path: no optional background extras.
            await self.refreshVehicleData()
            if let error = self.errorMessage {
                self.statusBannerMessage = "Start-/Vordergrundabruf fehlgeschlagen: " + error
            } else {
                self.statusBannerMessage = nil
            }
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
