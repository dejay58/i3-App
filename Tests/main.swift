import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
    guard condition() else { fatalError("FAIL: \(label)") }
    print("PASS: \(label)")
}
let base = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000)).addingTimeInterval(8 * 3600)
func trip(_ hour: Double, _ category: TripClassification, _ startKm: Double, day: Int = 0) -> RecordedTrip {
    let date = base.addingTimeInterval(Double(day) * 86400 + hour * 3600)
    var t = RecordedTrip(id: UUID(), timestamp: date, startOdometerKm: startKm, endOdometerKm: startKm + 10,
        distanceKm: 10, startSocPercent: 80, endSocPercent: 75, estimatedEnergyUsedKWh: 2,
        consumptionKWhPer100Km: 20)
    t.beganAt = date; t.endedAt = date.addingTimeInterval(1800); t.classification = category
    return t
}
let p1 = trip(0, .personal, 100), p2 = trip(1, .personal, 110)
expect(TripGrouping.groups(for: [p1, p2]).count == 1, "Consecutive private trips group within a day")
let business = trip(2, .dronePix, 120), p3 = trip(3, .personal, 130)
expect(TripGrouping.groups(for: [p1, p2, business, p3]).count == 3, "Business trip is a private grouping barrier")
let b2 = trip(3, .dronePix, 130)
expect(TripGrouping.groups(for: [business, b2]).count == 2, "Business trips never auto-merge")
let unknown = trip(1, .unclassified, 110), p4 = trip(2, .personal, 120)
expect(TripGrouping.groups(for: [p1, unknown, p4]).count == 3, "Unclassified trip is a barrier")
expect(TripGrouping.groups(for: [p1, trip(0, .personal, 110, day: 1)]).count == 2, "No cross-day private auto-merge")
expect(TripGrouping.groups(for: [p1, trip(1, .personal, 150)]).count == 2, "Odometer gaps block auto-merge")
var m1 = business, m2 = b2
let groupID = UUID(); m1.manualGroupID = groupID; m2.manualGroupID = groupID
expect(TripGrouping.groups(for: [m1, m2]).count == 1, "Manual business grouping supported")
var settings = UserSettings()
expect(settings.estimatedSoHPercent == nil, "Missing battery data never implies 100% SoH")
settings.acPricePerKWh = 0
var charging = DemoDataFactory.makeChargingHistory()[0]
charging.costOverride = ChargingCost(mode: .total, amount: 0, isEstimate: false)
expect(charging.calculatedCostEUR(using: settings) == 0, "Zero total cost is preserved")
charging.costOverride = ChargingCost(mode: .perKWh, amount: 0.25, isEstimate: true)
expect(abs(charging.calculatedCostEUR(using: settings) - charging.gridEnergyKWh * 0.25) < 0.00001, "Estimated energy-times-rate cost")
charging.costOverride = ChargingCost(mode: .total, amount: 7, isEstimate: false)
expect(charging.calculatedCostEUR(using: settings) == 7, "Manual total overrides rate")
let encoder = JSONEncoder(), decoder = JSONDecoder()
let encoded = try encoder.encode(p1)
var legacy = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
for key in ["beganAt", "endedAt", "classification", "boundsConfirmed", "autoGroupingDisabled"] { legacy.removeValue(forKey: key) }
let decoded = try decoder.decode(RecordedTrip.self, from: JSONSerialization.data(withJSONObject: legacy))
expect(decoded.category == .unclassified, "Legacy trips migrate without lost data")

let now = Date()
expect(VehicleRefreshPolicy.isDue(lastAttempt: nil, lastSuccess: nil, now: now, remainingQuota: 40, onActivation: false), "Initial automatic fetch")
expect(!VehicleRefreshPolicy.isDue(lastAttempt: now, lastSuccess: nil, now: now, remainingQuota: 40, onActivation: false), "No foreground request storm")
expect(VehicleRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-301), lastSuccess: now.addingTimeInterval(-301), now: now, remainingQuota: 40, onActivation: false), "Foreground refresh after five minutes")
expect(VehicleRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-61), lastSuccess: now.addingTimeInterval(-61), now: now, remainingQuota: 40, onActivation: true), "Foreground activation refresh after sixty seconds")
expect(!VehicleRefreshPolicy.isDue(lastAttempt: nil, lastSuccess: nil, now: now, remainingQuota: 3, onActivation: true), "Reserve protects daily quota")
expect(AppRuntimeLog.redact("Bearer abc123").contains("[redacted]"), "Log redacts bearer credentials")



let point = GeoCoordinate(latitude: 48.0200, longitude: 16.7700)
expect(point.isValid, "Valid BMW coordinate")
expect(!GeoCoordinate(latitude: 0, longitude: 0).isValid, "Placeholder coordinate rejected")
expect(GeoCoordinate.parseLegacy("48.020000, 16.770000 (BMW-Position beim Abruf)") == point, "Legacy trip coordinate migration")
expect(GeoCoordinate.parseLegacy("Bruck an der Leitha") == nil, "Place names not misread as coordinates")
expect(RememberedChargingTariff.effectiveRate(cost: ChargingCost(mode: .total, amount: 10), energyKWh: 20) == 0.5, "Total cost converted to effective per-kWh rate")
expect(RememberedChargingTariff.effectiveRate(cost: ChargingCost(mode: .total, amount: 0), energyKWh: 0) == 0, "Free charging rate remembered")
expect(RememberedChargingTariff.effectiveRate(cost: ChargingCost(mode: .total, amount: 10), energyKWh: 0) == nil, "No divide by zero for missing charging energy")
var locationSession = DemoDataFactory.makeChargingHistory()[0]
locationSession.chargingCoordinate = point
let memory = RememberedChargingTariff(id: UUID(), label: "Testpunkt", coordinate: point, address: nil, provider: locationSession.providerName,
    isDC: locationSession.isDCFastCharge, ratePerKWh: 0.3, updatedAt: Date(), derivedFromTotal: false)
expect(memory.matches(locationSession), "Same charging location matches")
locationSession.chargingCoordinate = GeoCoordinate(latitude: 48.03, longitude: 16.77)
expect(!memory.matches(locationSession), "Different charging location rejected")
locationSession.chargingCoordinate = nil
expect(!memory.matches(locationSession), "No match based only on municipality or generic title")


expect(TripNotificationDecision.shouldOpen(action: "default", isDefaultTap: true), "Normal notification tap opens target trip")
expect(TripNotificationDecision.shouldOpen(action: "personal", isDefaultTap: false), "Private notification action opens target trip")
expect(TripNotificationDecision.shouldOpen(action: "dronePix", isDefaultTap: false), "DronePix notification action opens target trip")
expect(!TripNotificationDecision.shouldOpen(action: "dismiss", isDefaultTap: false), "Notification dismissal does not navigate")
expect(!TripNotificationDecision.shouldOpen(action: "unknown-action", isDefaultTap: false), "Unknown notification action ignored")
let targetID = UUID()
expect(TripNotificationTarget(tripID: targetID, vin: "vehicle-a").id != TripNotificationTarget(tripID: targetID, vin: "vehicle-b").id, "Trip navigation identity includes vehicle")
print("ALL MODEL CHECKS PASSED")
