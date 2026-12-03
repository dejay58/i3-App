import Foundation

struct TripNotificationTarget: Identifiable, Hashable {
    let tripID: UUID
    let vin: String
    var id: String { vin + ":" + tripID.uuidString }
}

enum TripNotificationDecision {
    static func shouldOpen(action: String, isDefaultTap: Bool) -> Bool {
        isDefaultTap || TripClassification(rawValue: action).map { $0 != .unclassified } == true
    }
}
