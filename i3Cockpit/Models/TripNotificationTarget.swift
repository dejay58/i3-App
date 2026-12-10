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

struct NotificationTripRoute: Equatable {
    let target: TripNotificationTarget
    let classification: TripClassification?
    static func parse(tripID: String?, vin: String?, action: String, isDefaultTap: Bool) -> Self? {
        guard let tripID, let id = UUID(uuidString: tripID), let vin,
              vin.count == 17, vin.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) && $0.isASCII }),
              TripNotificationDecision.shouldOpen(action: action, isDefaultTap: isDefaultTap) else { return nil }
        let category = TripClassification(rawValue: action)
        return Self(target: TripNotificationTarget(tripID: id, vin: vin),
            classification: category == .unclassified ? nil : category)
    }
}
