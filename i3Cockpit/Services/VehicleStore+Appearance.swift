import Foundation

extension VehicleStore {
    var design: AppDesign { settings.appDesign ?? activeAppearance?.defaultDesign ?? .classic }
    var installedVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0" }
    func appearanceNeedsBuild(_ release: AppearanceRelease) -> Bool {
        installedVersion.compare(release.minimumBuildVersion, options: .numeric) == .orderedAscending
    }
    var cockpitDisplay: CockpitDisplayOptions { activeAppearance?.cockpit ?? CockpitDisplayOptions() }
    var automaticAppearanceUpdates: Bool {
        get { UserDefaults.standard.object(forKey: "i3cockpit.appearance.auto") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "i3cockpit.appearance.auto"); objectWillChange.send() }
    }
    func loadAppearance() {
        guard let data = UserDefaults.standard.data(forKey: "i3cockpit.appearance.signed.v2"),
              let release = try? SignedAppearanceConfig.verifiedRelease(from: data),
              !appearanceNeedsBuild(release) else { return }
        activeAppearance = release
    }
    func checkAppearanceUpdate(onActivation: Bool = false) async {
        guard !isCheckingAppearance else { return }
        guard onActivation || Date().timeIntervalSince(lastAppearanceCheck ?? .distantPast) >= 300 else { return }
        lastAppearanceCheck = Date(); isCheckingAppearance = true
        defer { isCheckingAppearance = false }
        guard let url = URL(string: "https://ki.dronepix.at/BMWCockpit/config/app-config.signed.json") else { return }
        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count <= 32_768 else {
                appearanceUpdateStatus = "Konfiguration derzeit nicht erreichbar; gespeicherter Stand bleibt aktiv."
                return
            }
            let release = try SignedAppearanceConfig.verifiedRelease(from: data)
            let currentRevision = max(1, activeAppearance?.revision ?? 1)
            if release.revision > currentRevision || appearanceNeedsBuild(release) {
                if appearanceNeedsBuild(release) {
                    appearanceUpdate = release
                    appearanceUpdateStatus = "Neue native Version erfordert TestFlight."
                } else if automaticAppearanceUpdates {
                    acceptAppearance(release, signedData: data)
                } else {
                    UserDefaults.standard.set(data, forKey: "i3cockpit.appearance.pending.signed")
                    appearanceUpdate = release
                    appearanceUpdateStatus = "Neue geprüfte Konfiguration verfügbar."
                }
            } else { appearanceUpdateStatus = "Konfiguration aktuell (Revision \(currentRevision))." }
        } catch { appearanceUpdateStatus = "Update-Prüfung nicht möglich; gespeicherte Konfiguration bleibt aktiv." }
    }
    private func acceptAppearance(_ release: AppearanceRelease, signedData: Data) {
        UserDefaults.standard.set(signedData, forKey: "i3cockpit.appearance.signed.v2")
        activeAppearance = release; appearanceUpdate = nil
        appearanceUpdateStatus = "Konfiguration Revision \(release.revision) automatisch übernommen."
    }
    func applyAppearanceUpdate() {
        guard let data = UserDefaults.standard.data(forKey: "i3cockpit.appearance.pending.signed"),
              let release = try? SignedAppearanceConfig.verifiedRelease(from: data),
              !appearanceNeedsBuild(release), release.revision > (activeAppearance?.revision ?? 1) else { return }
        acceptAppearance(release, signedData: data)
        UserDefaults.standard.removeObject(forKey: "i3cockpit.appearance.pending.signed")
    }
}
