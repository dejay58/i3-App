import Foundation

extension VehicleStore {
    var design: AppDesign { settings.appDesign ?? activeAppearance?.defaultDesign ?? .classic }
    var installedVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0" }
    func appearanceNeedsBuild(_ release: AppearanceRelease) -> Bool {
        installedVersion.compare(release.minimumBuildVersion, options: .numeric) == .orderedAscending
    }
    func loadAppearance() {
        guard let data = UserDefaults.standard.data(forKey: "i3cockpit.appearance.v1"),
              let release = try? JSONDecoder().decode(AppearanceRelease.self, from: data), release.isValid,
              !appearanceNeedsBuild(release) else { return }
        activeAppearance = release
    }
    func checkAppearanceUpdate(onActivation: Bool = false) async {
        guard !isCheckingAppearance else { return }
        guard onActivation || Date().timeIntervalSince(lastAppearanceCheck ?? .distantPast) >= 1800 else { return }
        lastAppearanceCheck = Date(); isCheckingAppearance = true
        defer { isCheckingAppearance = false }
        guard let url = URL(string: "https://raw.githubusercontent.com/dejay58/i3-App/main/Config/app-config.json") else { return }
        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count <= 32_768 else {
                appearanceUpdateStatus = "Konfiguration derzeit nicht erreichbar; gespeicherter Stand bleibt aktiv."
                return
            }
            let release = try JSONDecoder().decode(AppearanceRelease.self, from: data)
            guard release.isValid else { appearanceUpdateStatus = "Unbekannte oder ungültige Konfiguration abgelehnt."; return }
            let currentRevision = max(1, activeAppearance?.revision ?? 1)
            if release.revision > currentRevision || appearanceNeedsBuild(release) {
                appearanceUpdate = release
                appearanceUpdateStatus = appearanceNeedsBuild(release) ? "Neue native Version erfordert TestFlight." : "Neue Konfiguration verfügbar."
            } else { appearanceUpdateStatus = "Konfiguration aktuell (Revision \(currentRevision))." }
        } catch { appearanceUpdateStatus = "Update-Prüfung nicht möglich; gespeicherte Konfiguration bleibt aktiv." }
    }
    func applyAppearanceUpdate() {
        guard let release = appearanceUpdate, release.isValid, !appearanceNeedsBuild(release) else { return }
        if let data = try? JSONEncoder().encode(release) { UserDefaults.standard.set(data, forKey: "i3cockpit.appearance.v1") }
        activeAppearance = release
        appearanceUpdate = nil
        appearanceUpdateStatus = "Konfiguration Revision \(release.revision) übernommen."
    }
}
