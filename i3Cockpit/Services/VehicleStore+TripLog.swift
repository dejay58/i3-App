import Foundation

extension VehicleStore {
    var unclassifiedTripsCount: Int {
        guard isConnectedToBMW, snapshot?.isDemoData != true else { return 0 }
        return trips.filter { $0.category == .unclassified }.count
    }

    var tripLogGroups: [TripLogGroup] { TripGrouping.groups(for: trips) }

    func classifyTripEntries(ids: Set<UUID>, vin: String, category: TripClassification) {
        if cachedVIN == vin {
            guard snapshot?.isDemoData != true else { return }
            trips = TripClassificationSelection.applying(entries: trips, ids: ids, category: category)
            persistSnapshotAndLists()
        } else {
            let key = "i3cockpit.trips.vehicle.\(vin)"
            guard let data = UserDefaults.standard.data(forKey: key),
                  let entries = try? JSONDecoder().decode([RecordedTrip].self, from: data),
                  let updated = try? JSONEncoder().encode(TripClassificationSelection.applying(entries: entries, ids: ids, category: category)) else { return }
            UserDefaults.standard.set(updated, forKey: key)
            tripArchiveRevision += 1
        }
    }

    func renameTripEntries(ids: Set<UUID>, vin: String, name: String) {
        if cachedVIN == vin {
            guard snapshot?.isDemoData != true else { return }
            trips = TripNaming.rename(trips, ids: ids, name: name)
            persistSnapshotAndLists()
        } else {
            let key = "i3cockpit.trips.vehicle.\(vin)"
            guard let data = UserDefaults.standard.data(forKey: key),
                  let entries = try? JSONDecoder().decode([RecordedTrip].self, from: data),
                  let updated = try? JSONEncoder().encode(TripNaming.rename(entries, ids: ids, name: name)) else { return }
            UserDefaults.standard.set(updated, forKey: key)
            tripArchiveRevision += 1
        }
    }

    static func coordinateLabel(latitude: Double?, longitude: Double?) -> String? {
        guard let latitude, let longitude else { return nil }
        return String(format: "%.6f, %.6f (BMW-Position beim Abruf)", latitude, longitude)
    }

    func classifyTrip(id: UUID, vin: String, category: TripClassification) {
        if cachedVIN == vin {
            guard let index = trips.firstIndex(where: { $0.id == id }) else { return }
            logRuntime("Fahrtenbuch", "Zuordnung \(id): \(category.title)")
            if trips[index].category == category { return }
            trips[index].classification = category
            trips[index].manualGroupID = nil
            appendTripChange(index: index, text: "Zuordnung: \(category.title)")
            persistSnapshotAndLists()
        } else {
            let key = "i3cockpit.trips.vehicle.\(vin)"
            guard let data = UserDefaults.standard.data(forKey: key),
                  var stored = try? JSONDecoder().decode([RecordedTrip].self, from: data),
                  let index = stored.firstIndex(where: { $0.id == id }) else { return }
            if stored[index].category == category { return }
            stored[index].classification = category
            stored[index].manualGroupID = nil
            var changes = stored[index].changeHistory ?? []
            changes.append("\(ISO8601DateFormatter().string(from: Date())) Zuordnung: \(category.title)")
            stored[index].changeHistory = changes
            if let encoded = try? JSONEncoder().encode(stored) { UserDefaults.standard.set(encoded, forKey: key) }
        }
    }

    private func appendTripChange(index: Int, text: String) {
        var changes = trips[index].changeHistory ?? []
        changes.append("\(ISO8601DateFormatter().string(from: Date())) \(text)")
        trips[index].changeHistory = changes
    }

    func saveTrip(_ updated: RecordedTrip) {
        guard let index = trips.firstIndex(where: { $0.id == updated.id }) else {
            var manual = updated
            manual.changeHistory = ["\(ISO8601DateFormatter().string(from: Date())) Manuell ergänzt (keine BMW-Einzelfahrt)"]
            trips.insert(manual, at: 0)
            persistSnapshotAndLists()
            return
        }
        let original = trips[index]
        var saved = updated
        saved.customName = TripNaming.clean(saved.customName)
        saved.startCoordinate = updated.startCoordinate ?? original.resolvedStartCoordinate
        saved.endCoordinate = updated.endCoordinate ?? original.resolvedEndCoordinate
        saved.originalStartOdometerKm = original.originalStartOdometerKm ?? original.startOdometerKm
        saved.originalEndOdometerKm = original.originalEndOdometerKm ?? original.endOdometerKm
        saved.originalBeganAt = original.originalBeganAt ?? original.beganAt
        saved.originalEndedAt = original.originalEndedAt ?? original.endedAt
        if saved.category != original.category { saved.manualGroupID = nil }
        var changes = original.changeHistory ?? []
        changes.append("\(ISO8601DateFormatter().string(from: Date())) Manuell bearbeitet; vorher: \(original.category.title), \(original.startOdometerKm)–\(original.endOdometerKm) km, \(original.startTime)–\(original.endTime), \(original.startPlace ?? "unbekannt") → \(original.destination ?? "unbekannt"), Zweck: \(original.businessPurpose ?? "")")
        saved.changeHistory = changes
        trips[index] = saved
        persistSnapshotAndLists()
    }

    func mergeTripEntries(ids: Set<UUID>) -> String? {
        let chronological = trips.sorted { $0.startTime < $1.startTime }
        let indices = chronological.indices.filter { ids.contains(chronological[$0].id) }
        guard indices.count >= 2, let first = indices.first, let last = indices.last,
              last - first + 1 == indices.count else {
            return "Bitte mindestens zwei direkt aufeinanderfolgende Fahrten auswählen. Dazwischenliegende Einträge dürfen nicht übersprungen werden."
        }
        let category = chronological[first].category
        guard category != .unclassified, indices.allSatisfy({ chronological[$0].category == category }) else {
            return "Nur Fahrten mit gleicher Zuordnung zusammenfassen: Privat, DronePix oder Prüfen. Bitte zuerst zuordnen."
        }
        let group = UUID()
        for index in trips.indices where ids.contains(trips[index].id) {
            trips[index].manualGroupID = group
            appendTripChange(index: index, text: "Manuell gruppiert: \(group)")
        }
        persistSnapshotAndLists()
        return nil
    }

    func splitTrip(id: UUID, at odometer: Double, time: Date, place: String) -> Bool {
        guard snapshot?.isDemoData == false, cachedVIN != nil,
              let index = trips.firstIndex(where: { $0.id == id }),
              let parts = TripSplitting.split(trips[index], at: odometer, time: time, place: place) else { return false }
        trips.replaceSubrange(index...index, with: parts)
        persistSnapshotAndLists()
        logRuntime("Fahrtenbuch", "Eintrag manuell in zwei Abschnitte geteilt; Original gesichert")
        return true
    }

    func splitTripGroup(ids: Set<UUID>) {
        for index in trips.indices where ids.contains(trips[index].id) {
            trips[index].manualGroupID = nil
            trips[index].autoGroupingDisabled = true
            appendTripChange(index: index, text: "Gruppe aufgelöst, automatische Gruppierung für diesen Eintrag ausgesetzt")
        }
        persistSnapshotAndLists()
    }

    func tripCSV(grouped: Bool) -> String {
        func escape(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let date = ISO8601DateFormatter()
        var rows = [["FIN", "IDs", "Name", "Zuordnung", "Zeit von", "Zeit bis", "km Start", "km Ende", "Distanz km", "Startort", "Zielort", "Route", "Zweck", "Einzelabschnitte", "Datenqualität"]]
        let groups = grouped ? tripLogGroups : trips.sorted { $0.startTime < $1.startTime }.map { TripLogGroup(entries: [$0]) }
        for group in groups.sorted(by: { $0.first.startTime < $1.first.startTime }) {
            let first = group.first, last = group.last
            rows.append([cachedVIN ?? "", group.entries.map { $0.id.uuidString }.joined(separator: ","), TripNaming.title(for: group), group.category.title,
                date.string(from: first.startTime), date.string(from: last.endTime),
                String(format: "%.1f", first.startOdometerKm), String(format: "%.1f", last.endOdometerKm),
                String(format: "%.1f", group.distanceKm), placeName(coordinate: first.resolvedStartCoordinate, fallback: first.startPlace), placeName(coordinate: last.resolvedEndCoordinate, fallback: last.destination), routeSummary(for: group),
                group.entries.compactMap { $0.businessPurpose }.joined(separator: " / "), String(group.entries.count),
                group.entries.allSatisfy { $0.boundsConfirmed == true } ? "Manuell bestätigt; BMW-Abrufabschnitte" : "Rekonstruiert zwischen BMW-Abrufen; Zeiten/Orte können abweichen; Fahrten können fehlen"])
        }
        return "\u{FEFF}" + rows.map { $0.map(escape).joined(separator: ";") }.joined(separator: "\r\n")
    }
}
