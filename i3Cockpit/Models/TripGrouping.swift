import Foundation

struct TripLogGroup: Identifiable {
    var entries: [RecordedTrip]
    var id: UUID { entries[0].id }
    var first: RecordedTrip { entries[0] }
    var last: RecordedTrip { entries[entries.count - 1] }
    var distanceKm: Double { entries.reduce(0) { $0 + $1.distanceKm } }
    var category: TripClassification { first.category }
}

enum TripGrouping {
    static func groups(for trips: [RecordedTrip], now: Date = Date(), calendar: Calendar = VehicleRefreshPolicy.viennaCalendar) -> [TripLogGroup] {
        let today = calendar.startOfDay(for: now)
        // Unknown/business entries block their entire day, not just the adjacent pair.
        func dayEligible(_ trip: RecordedTrip) -> Bool {
            guard trip.classification == .personal else { return false }
            let day = calendar.startOfDay(for: trip.startTime)
            guard day < today, calendar.isDate(trip.startTime, inSameDayAs: trip.endTime) else { return false }
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            return !trips.contains { entry in
                entry.category != .personal && entry.startTime < next && entry.endTime >= day
            }
        }
        var groups: [TripLogGroup] = []
        for trip in trips.sorted(by: { $0.startTime < $1.startTime }) {
            if let lastGroup = groups.last {
                let previous = lastGroup.last
                let manual = trip.manualGroupID != nil && trip.manualGroupID == previous.manualGroupID
                    && trip.category == previous.category
                let dayGap = calendar.dateComponents([.day], from: calendar.startOfDay(for: previous.endTime), to: calendar.startOfDay(for: trip.startTime)).day ?? 99
                let personal = trip.manualGroupID == nil && previous.manualGroupID == nil
                    && trip.classification == .personal && previous.classification == .personal
                    && trip.autoGroupingDisabled != true && previous.autoGroupingDisabled != true
                    && dayEligible(trip) && dayEligible(previous) && (0...1).contains(dayGap)
                    && trip.startTime >= previous.endTime
                    && abs(trip.startOdometerKm - previous.endOdometerKm) < 0.2
                if manual || personal {
                    groups[groups.count - 1].entries.append(trip)
                    continue
                }
            }
            groups.append(TripLogGroup(entries: [trip]))
        }
        return Array(groups.reversed())
    }

    /// Preserve original sections and their categories; disable automatic regrouping durably.
    static func ungroup(_ entries: [RecordedTrip], ids: Set<UUID>, now: Date = Date()) -> [RecordedTrip] {
        guard !ids.isEmpty, ids.isSubset(of: Set(entries.map(\.id))) else { return entries }
        return entries.map { original in
            guard ids.contains(original.id) else { return original }
            var value = original
            value.manualGroupID = nil
            value.groupTitle = nil
            value.autoGroupingDisabled = true
            value.changeHistory = (value.changeHistory ?? []) + ["\(ISO8601DateFormatter().string(from: now)) Gruppierung aufgehoben; automatische Neugruppierung für diesen Abschnitt gesperrt."]
            return value
        }
    }

}

enum TripListFilter: String, CaseIterable, Identifiable {
    case all, business, personal, open
    var id: String { rawValue }
    var title: String {
        switch self { case .all: return "Alle"; case .business: return "Geschäftlich"; case .personal: return "Privat"; case .open: return "Offen" }
    }
    func includes(_ category: TripClassification) -> Bool {
        switch self { case .all: return true; case .business: return category == .dronePix || category == .pruefen; case .personal: return category == .personal; case .open: return category == .unclassified }
    }
}

enum TripSplitting {
    static func split(_ original: RecordedTrip, at odometer: Double, time: Date, place: String, now: Date = Date()) -> [RecordedTrip]? {
        let place = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard odometer.isFinite, original.startOdometerKm.isFinite, original.endOdometerKm.isFinite,
              odometer > original.startOdometerKm, odometer < original.endOdometerKm,
              time > original.startTime, time < original.endTime, !place.isEmpty, place.count <= 160 else { return nil }
        let total = original.endOdometerKm - original.startOdometerKm
        let ratio = (odometer - original.startOdometerKm) / total
        let data = original.splitOriginalData ?? (try? JSONEncoder().encode(original))
        let sourceID = original.splitSourceID ?? original.id
        func part(first: Bool) -> RecordedTrip {
            let start = first ? original.startOdometerKm : odometer
            let end = first ? odometer : original.endOdometerKm
            // Intermediate SoC is a manual proportional estimate, never a BMW measurement.
            let middleSoC = original.startSocPercent + (original.endSocPercent - original.startSocPercent) * ratio
            var value = RecordedTrip(id: first ? original.id : UUID(), timestamp: original.timestamp,
                startOdometerKm: start, endOdometerKm: end, distanceKm: end - start,
                startSocPercent: first ? original.startSocPercent : middleSoC,
                endSocPercent: first ? middleSoC : original.endSocPercent,
                estimatedEnergyUsedKWh: original.estimatedEnergyUsedKWh * (first ? ratio : 1 - ratio),
                consumptionKWhPer100Km: original.consumptionKWhPer100Km)
            value.beganAt = first ? original.startTime : time; value.endedAt = first ? time : original.endTime
            value.startPlace = first ? original.startPlace : place; value.destination = first ? place : original.destination
            value.classification = original.classification; value.businessPurpose = original.businessPurpose
            value.customName = original.customName
            value.autoGroupingDisabled = true; value.boundsConfirmed = false
            value.originalStartOdometerKm = original.originalStartOdometerKm ?? original.startOdometerKm
            value.originalEndOdometerKm = original.originalEndOdometerKm ?? original.endOdometerKm
            value.originalBeganAt = original.originalBeganAt ?? original.startTime
            value.originalEndedAt = original.originalEndedAt ?? original.endTime
            value.startCoordinate = first ? original.resolvedStartCoordinate : nil
            value.endCoordinate = first ? nil : original.resolvedEndCoordinate
            value.startPlaceIsManual = first ? original.startPlaceIsManual : true
            value.endPlaceIsManual = first ? true : original.endPlaceIsManual
            value.splitOriginalData = data; value.splitSourceID = sourceID
            value.changeHistory = (original.changeHistory ?? []) + ["\(ISO8601DateFormatter().string(from: now)) Manuell geteilt, Teil \(first ? 1 : 2), Quelle \(sourceID). Zwischen-SoC und Energie anteilig geschätzt; Ort/Zeit manuell, keine zusätzliche BMW-Fahrt."]
            return value
        }
        return [part(first: true), part(first: false)]
    }
}


struct TripGroupTitle: Codable, Equatable {
    var name: String
    var memberIDs: Set<UUID>
}

enum TripNaming {
    static func clean(_ value: String?) -> String? {
        guard let value else { return nil }
        let text = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        return text.isEmpty ? nil : text
    }
    static func customTitle(for group: TripLogGroup) -> String? {
        guard group.entries.count > 1 else { return clean(group.first.customName) }
        let ids = Set(group.entries.map { $0.id })
        return group.entries.compactMap { $0.groupTitle }.first { $0.memberIDs == ids }.flatMap { clean($0.name) }
    }
    static func title(for group: TripLogGroup) -> String {
        customTitle(for: group) ?? group.category.title
    }
    static func rename(_ entries: [RecordedTrip], ids: Set<UUID>, name: String, now: Date = Date()) -> [RecordedTrip] {
        guard !ids.isEmpty, ids.isSubset(of: Set(entries.map { $0.id })) else { return entries }
        var result = entries
        let cleaned = clean(name)
        for index in result.indices where ids.contains(result[index].id) {
            if ids.count == 1 { result[index].customName = cleaned }
            else { result[index].groupTitle = cleaned.map { TripGroupTitle(name: $0, memberIDs: ids) } }
            var changes = result[index].changeHistory ?? []
            changes.append("\(ISO8601DateFormatter().string(from: now)) \(ids.count > 1 ? "Gruppenname" : "Fahrtname"): \(cleaned ?? "Standardname wiederhergestellt")")
            result[index].changeHistory = changes
        }
        return result
    }
}


enum TripClassificationSelection {
    static func selected(entries: [RecordedTrip], ids: Set<UUID>) -> TripClassification? {
        let matches = entries.filter { ids.contains($0.id) }
        guard let first = matches.first, matches.count == ids.count,
              matches.allSatisfy({ $0.category == first.category }) else { return nil }
        return first.category
    }
    static func applying(entries: [RecordedTrip], ids: Set<UUID>, category: TripClassification, now: Date = Date()) -> [RecordedTrip] {
        guard !ids.isEmpty, ids.isSubset(of: Set(entries.map { $0.id })),
              selected(entries: entries, ids: ids) != category else { return entries }
        var updated = entries
        // An explicit action on a displayed group preserves that group, including
        // when changing from automatic private grouping to a business category.
        let groupID: UUID? = ids.count > 1 ? UUID() : nil
        for index in updated.indices where ids.contains(updated[index].id) {
            updated[index].classification = category
            updated[index].manualGroupID = groupID
            var changes = updated[index].changeHistory ?? []
            changes.append("\(ISO8601DateFormatter().string(from: now)) Zuordnung: \(category.title)")
            updated[index].changeHistory = changes
        }
        return updated
    }
}
