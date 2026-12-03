import Foundation

extension VehicleStore {
    func loadDiagnostics() {
        guard let vin = cachedVIN,
              let data = UserDefaults.standard.data(forKey: "i3cockpit.diagnostics.\(vin)"),
              let saved = try? JSONDecoder().decode(VehicleDiagnostics.self, from: data) else {
            diagnostics = VehicleDiagnostics()
            return
        }
        diagnostics = saved
    }

    func captureDiagnosticResponses() {
        diagnostics.rawResponses.merge(client.diagnosticResponses) { _, new in new }
        diagnostics.fetchedAt = Date()
        persistDiagnostics()
    }

    func persistDiagnostics() {
        guard let vin = cachedVIN, let data = try? JSONEncoder().encode(diagnostics) else { return }
        UserDefaults.standard.set(data, forKey: "i3cockpit.diagnostics.\(vin)")
    }

    func updateAutomaticBatteryHealth() {
        let key = "vehicle.drivetrain.electricEngine.hvsMaxEnergyAbsolute"
        let entry = diagnostics.telematics[key]
        var capacity: Double?
        if let value = entry?.doubleValue, value.isFinite,
           entry?.unit?.lowercased() == "kwh" {
            capacity = value
        } else if let raw = cachedBasicData?.hvsMaxEnergyAbsolute?.stringValue,
                  let value = Double(raw.replacingOccurrences(of: ",", with: ".")), value.isFinite {
            capacity = value
        }
        // Keine Bruttokapazität, 12-V-Zustandszahl oder Ladestand als SoH interpretieren.
        if let capacity, capacity > 8, capacity <= settings.effectiveBattery.netKWh * 1.1 {
            settings.automaticCapacityKWh = capacity
            settings.automaticCapacityTimestamp = entry?.parsedDate
            settings.automaticCapacitySource = "BMW maximal verfügbarer Energieinhalt / gewählte Netto-Referenz (Schätzung)"
        } else {
            settings.automaticCapacityKWh = nil
            settings.automaticCapacityTimestamp = nil
            settings.automaticCapacitySource = nil
        }
    }

    var lowVoltageHealthText: String {
        let entry = diagnostics.telematics["vehicle.electricalSystem.battery.serviceDemand.replace"]
        switch entry?.doubleValue {
        case 200: return "BMW: Zustand ausreichend"
        case 140: return "BMW: eingeschränkt – Austausch empfohlen"
        case 110: return "BMW: unzureichend – Austausch erforderlich"
        case 80: return "BMW: schlecht – Austausch dringend erforderlich"
        default: return "Kein auswertbarer 12-V-Gesundheitsstatus geliefert"
        }
    }

    /// Expliziter Testabruf: maximal acht API-Aufrufe je Klick, mit Kontingentreserve.
    /// Unzulässige Gruppen werden schrittweise geteilt, ohne gültige Daten zu verwerfen.
    func scanDiagnosticData() async {
        guard isConnectedToBMW, let vin = cachedVIN, !isRefreshing,
              !isLoadingChargingHistory, !isLoadingVehicles, !isScanningDiagnostics else { return }
        guard remainingDailyQuota >= 7 else {
            diagnosticProgress = "Zu wenig API-Kontingent. Mindestens 7 freie Abrufe erforderlich (5 bleiben reserviert)."
            return
        }
        isScanningDiagnostics = true
        defer { isScanningDiagnostics = false; persistDiagnostics() }
        let startCount = quotaTracker.activeCount()
        do {
            let token = try await validAccessToken()
            if diagnostics.queue == nil {
                let keys = BMWDiagnosticCatalogue.descriptors
                diagnostics.queue = stride(from: 0, to: keys.count, by: 20).map {
                    Array(keys[$0..<min($0 + 20, keys.count)])
                }
            }
            // Zusätzliche JSON-Endpunkte neben den Telematikdaten; Bilder werden separat angezeigt.
            for endpoint in ["basicData", "smartMaintenanceTyreDiagnosis", "locationBasedChargingSettings"] {
                let marker = "endpoint:\(endpoint)"
                if diagnostics.states[marker] == nil,
                   quotaTracker.activeCount() - startCount < 2, remainingDailyQuota > 5 {
                    do {
                        let data = try await client.fetchDiagnosticEndpoint(vin: vin, endpoint: endpoint,
                            accessToken: token, onQuotaCall: { [weak self] in self?.recordQuotaCall() })
                        if endpoint == "basicData", let basic = try? JSONDecoder().decode(VehicleBasicDataDto.self, from: data) {
                            cachedBasicData = basic
                            diagnostics.basicFetchedAt = Date()
                        }
                        diagnostics.states[marker] = "Abgerufen"
                    } catch {
                        diagnostics.states[marker] = error.localizedDescription
                    }
                    captureDiagnosticResponses()
                }
            }
            while var queue = diagnostics.queue, !queue.isEmpty,
                  quotaTracker.activeCount() - startCount <= 6, remainingDailyQuota >= 7 {
                let group = queue.removeFirst()
                diagnosticProgress = "Prüfe Datenpunkte … \(queue.count + 1) Gruppen offen"
                do {
                    let values = try await client.fetchDiagnosticBatch(vin: vin, descriptors: group,
                        accessToken: token, onQuotaCall: { [weak self] in self?.recordQuotaCall() })
                    diagnostics.telematics.merge(values) { _, new in new }
                    for key in group {
                        if let entry = values[key] {
                            diagnostics.states[key] = entry.cleanString == nil ? "Geliefert, aber ungültig/leer" : "Geliefert"
                        } else {
                            diagnostics.states[key] = "Nicht geliefert"
                        }
                    }
                } catch {
                    let canSplit: Bool
                    switch error {
                    case BMWAPIError.invalidContainerKey: canSplit = true
                    case BMWAPIError.serverError(let code, _): canSplit = code == 400
                    default: canSplit = false
                    }
                    if canSplit && group.count > 1 {
                        let middle = group.count / 2
                        queue.insert(contentsOf: [Array(group[..<middle]), Array(group[middle...])], at: 0)
                    } else if canSplit {
                        diagnostics.states[group[0]] = "Abgelehnt: \(error.localizedDescription)"
                    } else {
                        queue.insert(group, at: 0)
                        diagnostics.queue = queue
                        throw error
                    }
                }
                diagnostics.queue = queue
                captureDiagnosticResponses()
            }
            updateAutomaticBatteryHealth()
            let pending = diagnostics.queue?.count ?? 0
            diagnosticProgress = pending == 0 ? "Katalogprüfung abgeschlossen. Nicht jedes Fahrzeug liefert jeden Wert."
                : "Zwischenstand gespeichert: \(pending) Gruppen offen. Mit Fortsetzen weitere Daten prüfen."
        } catch {
            diagnosticProgress = "Unterbrochen: \(error.localizedDescription). Zwischenstand bleibt gespeichert."
        }
    }

    func restartDiagnosticScan() {
        guard !isScanningDiagnostics else { return }
        diagnostics.queue = nil
        diagnostics.states = [:]
        persistDiagnostics()
    }
}
