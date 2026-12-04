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
    static func groups(for trips: [RecordedTrip]) -> [TripLogGroup] {
        var groups: [TripLogGroup] = []
        for trip in trips.sorted(by: { $0.startTime < $1.startTime }) {
            if let lastGroup = groups.last {
                let previous = lastGroup.last
                let manual = trip.manualGroupID != nil && trip.manualGroupID == previous.manualGroupID
                    && trip.category == previous.category
                let personal = trip.manualGroupID == nil && previous.manualGroupID == nil
                    && trip.category == .personal && previous.category == .personal
                    && trip.autoGroupingDisabled != true && previous.autoGroupingDisabled != true
                    && Calendar.current.isDate(trip.startTime, inSameDayAs: previous.startTime)
                    && Calendar.current.isDate(trip.endTime, inSameDayAs: trip.startTime)
                    && Calendar.current.isDate(previous.endTime, inSameDayAs: previous.startTime)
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
