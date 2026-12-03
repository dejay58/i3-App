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
