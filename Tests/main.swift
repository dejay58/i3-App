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
expect(TripGrouping.groups(for: [p1, p2, business, p3]).count == 4, "Business trip blocks automatic private grouping for the whole day")
let b2 = trip(3, .dronePix, 130)
expect(TripGrouping.groups(for: [business, b2]).count == 2, "Business trips never auto-merge")
let unknown = trip(1, .unclassified, 110), p4 = trip(2, .personal, 120)
expect(TripGrouping.groups(for: [p1, unknown, p4]).count == 3, "Unclassified trip is a barrier")
expect(TripGrouping.groups(for: [p1, trip(0, .personal, 110, day: 1)]).count == 1, "Consecutive completed private-only days auto-merge")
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

let now = ISO8601DateFormatter().date(from: "2026-12-02T11:00:00Z")!
expect(VehicleRefreshPolicy.isDue(lastAttempt: nil, lastSuccess: nil, now: now, remainingQuota: 40, onActivation: false), "Initial automatic fetch")
expect(!VehicleRefreshPolicy.isDue(lastAttempt: now, lastSuccess: nil, now: now, remainingQuota: 40, onActivation: false), "No foreground request storm")
expect(!VehicleRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-301), lastSuccess: now.addingTimeInterval(-301), now: now, remainingQuota: 40, onActivation: false), "No automatic refresh after only five minutes")
expect(VehicleRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-61), lastSuccess: now.addingTimeInterval(-61), now: now, remainingQuota: 40, onActivation: true), "Reopening refreshes after sixty seconds instead of waiting thirty minutes")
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


func instant(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
expect(VehicleRefreshPolicy.allowsAutomatic(at: instant("2026-12-02T07:00:00Z")), "Automatic window opens 08:00 Vienna")
expect(!VehicleRefreshPolicy.allowsAutomatic(at: instant("2026-12-02T06:59:59Z")), "No automatic requests before 08:00 Vienna")
expect(!VehicleRefreshPolicy.allowsAutomatic(at: instant("2026-12-02T19:00:00Z")), "No automatic requests at or after 20:00 Vienna")
expect(VehicleRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-1801), lastSuccess: now.addingTimeInterval(-1801), now: now, remainingQuota: 40, onActivation: true), "Thirty-minute interval works on reopening")
expect(!VehicleRefreshPolicy.isDue(lastAttempt: nil, lastSuccess: nil, now: now, remainingQuota: 5, onActivation: false), "Five requests reserved for manual use")
let nextMorning = VehicleRefreshPolicy.nextBackgroundDate(after: instant("2026-12-02T18:30:00Z"))
expect(VehicleRefreshPolicy.viennaCalendar.component(.hour, from: nextMorning) == 8, "Background attempt moves to next morning outside window")
let home = GeoCoordinate(latitude: 47.116, longitude: 15.338)
let cityPoint = GeoCoordinate(latitude: 47.071, longitude: 15.439)
var outward = trip(0, .personal, 100), returnTrip = trip(2, .personal, 110)
outward.startCoordinate = home; outward.endCoordinate = cityPoint; outward.startPlace = "8111 Judendorf, Hausweg 1"; outward.destination = "8010 Graz, Hauptplatz 1"
returnTrip.startCoordinate = cityPoint; returnTrip.endCoordinate = GeoCoordinate(latitude: 47.1161, longitude: 15.338); returnTrip.startPlace = "8010 Graz, Hauptplatz 1"; returnTrip.destination = "8111 Judendorf, Hausweg 3"
expect(TripRouteSummary.make(entries: [outward, returnTrip], places: [])?.text == "Judendorf – Graz – Judendorf", "Round trip shows farthest known waypoint")
let named = NamedPlace(id: UUID(), name: "Zu Hause", coordinate: home)
expect(PlaceNaming.match(returnTrip.endCoordinate, places: [named])?.name == "Zu Hause", "House-number drift within 100m uses custom name")
expect(PlaceNaming.match(cityPoint, places: [named]) == nil, "Custom name not applied outside radius")
expect(TripRouteSummary.make(entries: [outward, returnTrip], places: [named])?.text == "Zu Hause – Graz – Zu Hause", "Custom names apply to grouped round trip")
expect(VehicleClosureStates.allClosed(values: [nil, nil]) == nil, "Missing door data does not mean closed")
expect(VehicleClosureStates.allClosed(values: ["CLOSED", "OPEN"]) == false, "Open window preserved")
expect(VehicleClosureStates.allClosed(values: ["FALSE", "FALSE"]) == true, "Explicit closed flags accepted")
var release = AppearanceRelease(schemaVersion: 1, revision: 2, minimumBuildVersion: "1.2.0", notes: ["Neues Design"], accentHex: "#abcdef", defaultDesign: .paper)
expect(release.isValid, "Whitelisted appearance configuration accepted")
release.accentHex = "javascript:invalid"
expect(!release.isValid, "Arbitrary configuration payload rejected")
expect(ChargePeriod.currentMonth.start(now: instant("2026-12-15T12:00:00Z"), calendar: VehicleRefreshPolicy.viennaCalendar) == instant("2026-11-30T23:00:00Z"), "Month period follows local calendar")
expect(VehicleClosureStates.locked("UNSECURED") == false, "Unsecured never mistaken for secured")
expect(VehicleClosureStates.locked("UNLOCKED") == false, "Unlocked state is honest")
expect(VehicleClosureStates.locked("UNKNOWN") == nil, "Unknown locking state remains unknown")
expect(VehicleRefreshPolicy.allowsAutomatic(at: instant("2026-06-02T06:00:00Z")), "Summer time uses Vienna daylight offset")
expect(!VehicleRefreshPolicy.allowsAutomatic(at: instant("2026-06-02T18:00:00Z")), "Summer automatic window closes at local 20:00")
var legacySettings = try JSONSerialization.jsonObject(with: encoder.encode(settings)) as! [String: Any]
legacySettings.removeValue(forKey: "appDesign")
let migratedSettings = try decoder.decode(UserSettings.self, from: JSONSerialization.data(withJSONObject: legacySettings))
expect(migratedSettings.appDesign == nil, "Old settings migrate without design field")
var legacySnapshot = try JSONSerialization.jsonObject(with: encoder.encode(DemoDataFactory.makeSnapshot(settings: settings))) as! [String: Any]
legacySnapshot.removeValue(forKey: "allDoorsClosed"); legacySnapshot.removeValue(forKey: "allWindowsClosed")
let migratedSnapshot = try decoder.decode(VehicleSnapshot.self, from: JSONSerialization.data(withJSONObject: legacySnapshot))
expect(migratedSnapshot.allDoorsClosed == nil && migratedSnapshot.allWindowsClosed == nil, "Missing closure telemetry stays unknown after decoding")
expect(LowVoltageRefreshPolicy.isDue(lastAttempt: nil, now: now, enabled: true), "12V initial daily request allowed")
expect(!LowVoltageRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-4*3600), now: now, enabled: true), "12V does not repeat after four hours on same day")
expect(LowVoltageRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-86400), now: now, enabled: true), "12V allowed on next Vienna day")
expect(!LowVoltageRefreshPolicy.isDue(lastAttempt: nil, now: now, enabled: false), "12V automatic switch disables requests")
expect(!LowVoltageRefreshPolicy.isDue(lastAttempt: nil, now: instant("2026-12-02T20:00:00Z"), enabled: true), "12V automatic respects daytime")
expect(AppDesign.allCases.count == 8, "Eight selectable designs including existing three")
expect(AppDesign.allCases.filter { $0.usesStructuralLayout }.count == 5, "Five genuinely new layout families")
for design in AppDesign.allCases {
    let restored = try decoder.decode(AppDesign.self, from: encoder.encode(design))
    expect(restored == design, "Design selection roundtrip: " + design.rawValue)
}
expect(AppDesign(rawValue: "classic") == .classic && AppDesign(rawValue: "paper") == .paper && AppDesign(rawValue: "instrument") == .instrument, "Existing design settings preserved")
// Regression: exact non-identifying SoC shape from the second runtime export.
func socEntry(_ value: String?, _ time: String?) -> TelematicDataEntryDto {
    TelematicDataEntryDto(value: value.map { FlexibleString($0) }, unit: "%", timestamp: time)
}
let oldSoCTime = "2026-12-04T06:43:04.000Z"
let oldSoC = SoCReading(percent: 5, timestamp: instant("2026-12-04T06:43:04Z"), source: SoCResolver.sources[1])
let receivedOldSoC: [String: TelematicDataEntryDto] = [
    SoCResolver.sources[0]: socEntry(nil, nil),
    SoCResolver.sources[1]: socEntry("5", oldSoCTime),
    SoCResolver.sources[2]: socEntry(nil, nil)
]
expect(SoCResolver.resolve(receivedOldSoC) == oldSoC, "Real-log regression: only header returns old five percent")
expect(SoCResolver.resolve([:]) == nil, "Empty SoC response never fabricates zero")
expect(SoCResolver.resolve([:], previous: oldSoC) == oldSoC, "Empty response preserves timestamp and source")
let newerSoCTime = "2026-12-04T07:17:48.000Z"
expect(SoCResolver.resolve([SoCResolver.sources[0]: socEntry("42", newerSoCTime)], previous: oldSoC)?.percent == 42, "Fresh displayed SoC is selected")
expect(SoCResolver.resolve([SoCResolver.sources[0]: socEntry("4", "2026-12-04T06:00:00Z")], previous: oldSoC) == oldSoC, "Older response cannot roll SoC backwards")
expect(SoCResolver.resolve([SoCResolver.sources[0]: socEntry("42", nil)], previous: oldSoC) == oldSoC, "Undated SoC cannot replace dated reading")
for invalid in ["NaN", "inf", "-1", "101", "UNKNOWN", "INVALID"] {
    expect(SoCResolver.resolve([SoCResolver.sources[0]: socEntry(invalid, newerSoCTime)]) == nil, "Reject invalid SoC: " + invalid)
}
expect(SoCResolver.resolve([SoCResolver.sources[0]: socEntry("0", newerSoCTime)])?.percent == 0, "Explicit measured zero remains valid")
expect(SoCResolver.resolve([SoCResolver.sources[0]: socEntry("100", newerSoCTime)])?.percent == 100, "Explicit measured hundred remains valid")
let equalTimeSources = [SoCResolver.sources[0]: socEntry("42", newerSoCTime), SoCResolver.sources[1]: socEntry("41", newerSoCTime)]
expect(SoCResolver.resolve(equalTimeSources)?.source == SoCResolver.sources[0], "Equal timestamps prefer displayed SoC")
expect(SoCResolver.resolve(["vehicle.trip.segment.end.drivetrain.batteryManagement.hvSoc": socEntry("80", newerSoCTime)]) == nil, "End-of-trip SoC not misrepresented as current")
let previousRaw = [RawDescriptorItem(key: SoCResolver.sources[1], value: "5", unit: "%", timestamp: oldSoC.timestamp)]
expect(!TelematicsFreshness.hasNewData(receivedOldSoC, previous: previousRaw), "Real-log regression: repeated old response is not new data")
expect(TelematicsFreshness.hasNewData([SoCResolver.sources[1]: socEntry("5", newerSoCTime)], previous: previousRaw), "New measurement timestamp counts even with same percentage")
expect(!TelematicsFreshness.hasNewData([SoCResolver.sources[1]: socEntry("2", "2026-12-04T06:00:00Z")], previous: previousRaw), "Older changed values do not count as new")
let mergedMissing = TelematicsFreshness.merging([SoCResolver.sources[1]: socEntry(nil, nil)], previous: previousRaw)
expect(mergedMissing[SoCResolver.sources[1]]?.doubleValue == 5 && mergedMissing[SoCResolver.sources[1]]?.parsedDate == oldSoC.timestamp, "Missing values retain original age, not current time")
let mergedOld = TelematicsFreshness.merging([SoCResolver.sources[1]: socEntry("2", "2026-12-04T06:00:00Z")], previous: previousRaw)
expect(mergedOld[SoCResolver.sources[1]]?.doubleValue == 5, "Older field cannot overwrite newer stored field")
let legacyVehicle = try decoder.decode(VehicleSnapshot.self, from: JSONSerialization.data(withJSONObject: legacySnapshot))
expect(legacyVehicle.socReading == nil && legacyVehicle.lastResponseHadNewData == nil, "Snapshot migration without new freshness fields")
let nameIDs = Set([p1.id, p2.id])
let namedSingle = TripNaming.rename([p1, p2], ids: [p1.id], name: "  Kunde Huber  ")
expect(namedSingle[0].customName == "Kunde Huber", "Individual trip name trimmed and stored")
expect(namedSingle[1].customName == nil, "Naming one trip does not rename another")
let namedGroup = TripNaming.rename(namedSingle, ids: nameIDs, name: "Kundentermin Salzburg")
expect(TripNaming.title(for: TripLogGroup(entries: namedGroup)) == "Kundentermin Salzburg", "Group gets its own editable name")
expect(namedGroup[0].customName == "Kunde Huber", "Group name preserves individual name")
expect(TripNaming.title(for: TripLogGroup(entries: [namedGroup[0]])) == "Kunde Huber", "Split entry shows individual name")
let resetGroupName = TripNaming.rename(namedGroup, ids: nameIDs, name: " ")
expect(TripNaming.customTitle(for: TripLogGroup(entries: resetGroupName)) == nil, "Blank group name restores standard")
expect(TripNaming.title(for: TripLogGroup(entries: [p1])) == p1.category.title, "Existing standard title remains default")
expect(TripNaming.clean(String(repeating: "a", count: 200))?.count == 160, "Trip names have bounded length")
expect(TripNaming.rename([p1], ids: [UUID()], name: "Wrong entry") == [p1], "Unknown trip identity never edits another entry")
let groupRoundtrip = try decoder.decode([RecordedTrip].self, from: encoder.encode(namedGroup))
expect(TripNaming.title(for: TripLogGroup(entries: groupRoundtrip)) == "Kundentermin Salzburg", "Group name survives archive roundtrip")
expect(TripNaming.customTitle(for: TripLogGroup(entries: namedGroup + [p3])) == nil, "Group title does not leak into changed group membership")
expect(TripClassificationSelection.selected(entries: [p1, p2], ids: nameIDs) == .personal, "Private selected state derived from saved records")
expect(TripClassificationSelection.selected(entries: [p1, business], ids: [p1.id, business.id]) == nil, "Mixed selection highlights neither category")
let assignedBusiness = TripClassificationSelection.applying(entries: namedGroup, ids: nameIDs, category: .dronePix)
expect(assignedBusiness.allSatisfy { $0.category == .dronePix }, "Business action assigns every grouped entry")
expect(TripGrouping.groups(for: assignedBusiness).count == 1, "Changing classification preserves explicitly selected group")
expect(TripNaming.title(for: TripLogGroup(entries: assignedBusiness)) == "Kundentermin Salzburg", "Classification change preserves group name")
expect(TripClassificationSelection.selected(entries: assignedBusiness, ids: nameIDs) == .dronePix, "Business selected state survives reload")
expect(TripClassificationSelection.applying(entries: assignedBusiness, ids: nameIDs, category: .dronePix) == assignedBusiness, "Repeated tap does not ungroup or duplicate changes")
expect(decoded.customName == nil && decoded.groupTitle == nil, "Legacy trips migrate without names")
func powerEntry(_ value: String?, _ unit: String?, _ timestamp: String? = "2026-12-04T06:43:04Z") -> TelematicDataEntryDto {
    TelematicDataEntryDto(value: value.map { FlexibleString($0) }, unit: unit, timestamp: timestamp)
}
expect(ChargingPowerResolver.resolve(powerEntry("11000", "W"), isCharging: true)?.kilowatts == 11, "Charging watts converted to kilowatts")
expect(ChargingPowerResolver.resolve(powerEntry("50", "W"), isCharging: true)?.kilowatts == 0.05, "Low watt value is never misread as kW")
expect(ChargingPowerResolver.resolve(powerEntry("7.4", "kW"), isCharging: true)?.kilowatts == 7.4, "Explicit kW preserved")
expect(ChargingPowerResolver.resolve(powerEntry("0", "W"), isCharging: true)?.kilowatts == 0, "Explicit measured zero power accepted")
expect(ChargingPowerResolver.resolve(powerEntry(nil, "W"), isCharging: true) == nil, "Missing power not replaced by fictitious value")
expect(ChargingPowerResolver.resolve(powerEntry("11000", "W"), isCharging: false) == nil, "Past power not presented when not charging")
expect(ChargingPowerResolver.resolve(powerEntry("NaN", "W"), isCharging: true) == nil, "Nonfinite power rejected")
expect(ChargingPowerResolver.resolve(powerEntry("-20", "W"), isCharging: true) == nil, "Negative charging power rejected")
expect(ChargingPowerResolver.resolve(powerEntry("5000000", "W"), isCharging: true) == nil, "Placeholder charging power rejected")
expect(ChargingPowerResolver.resolve(powerEntry("11", "V"), isCharging: true) == nil, "Voltage cannot be mistaken for power")
expect(ChargingPowerResolver.resolve(powerEntry("11000", nil), isCharging: true)?.kilowatts == 11, "Missing unit follows descriptor documented W, no magnitude guess")
expect(ChargingPowerResolver.resolve(powerEntry("11000", "W"), isCharging: true)?.timestamp == instant("2026-12-04T06:43:04Z"), "Power keeps its own timestamp")
expect(ChargingPowerResolver.resolve(powerEntry("11000", "W", nil), isCharging: true)?.timestamp == nil, "Unknown power age remains unknown")
let chargeStart = instant("2026-12-04T08:00:00Z")
func chargeSample(_ percent: Double, _ minutes: Double, capacity: Double = 37.9, source: String = "soc", odometer: Double = 1000) -> ChargingPowerSample {
    ChargingPowerSample(percent: percent, timestamp: chargeStart.addingTimeInterval(minutes * 60), capacityKWh: capacity, source: source, odometerKm: odometer)
}
var estimator = ChargingPowerEstimatorState()
estimator.advance(chargeSample(20, 0), now: chargeStart)
expect(estimator.estimate == nil, "One charging SoC reading cannot estimate power")
estimator.advance(chargeSample(30, 30), now: chargeStart.addingTimeInterval(1800))
expect(abs((estimator.estimate?.kilowatts ?? 0) - 7.58) < 0.0001, "37.9 kWh times ten percent in half hour gives 7.58 kW")
expect(estimator.estimate?.from == chargeStart && estimator.estimate?.to == chargeStart.addingTimeInterval(1800), "Estimated power keeps measurement interval")
let beforeRepeat = estimator
estimator.advance(chargeSample(30, 30), now: chargeStart.addingTimeInterval(2000))
expect(estimator == beforeRepeat, "Repeated BMW sample creates no invented new estimate")
let encodedEstimator = try encoder.encode(estimator)
let restoredEstimator = try decoder.decode(ChargingPowerEstimatorState.self, from: encodedEstimator)
expect(restoredEstimator == estimator, "Estimator persists across app restarts")
estimator.advance(nil, now: chargeStart.addingTimeInterval(2100))
expect(estimator.anchor == nil && estimator.estimate == nil, "No active charging sample clears estimation")
for resetSample in [chargeSample(10, 30), chargeSample(30, 91), chargeSample(30, 30, capacity: 27.2), chargeSample(30, 30, source: "other"), chargeSample(30, 30, odometer: 1001)] {
    var state = ChargingPowerEstimatorState(); state.advance(chargeSample(20, 0), now: chargeStart)
    state.advance(resetSample, now: resetSample.timestamp)
    expect(state.estimate == nil, "Reset on decrease, excessive gap, capacity/source change or movement")
}
var shortInterval = ChargingPowerEstimatorState()
shortInterval.advance(chargeSample(20, 0), now: chargeStart)
shortInterval.advance(chargeSample(21, 1), now: chargeStart.addingTimeInterval(60))
expect(shortInterval.estimate == nil, "No power estimate from sub-five-minute interval")
var noIncrease = ChargingPowerEstimatorState()
noIncrease.advance(chargeSample(20, 0), now: chargeStart)
noIncrease.advance(chargeSample(20, 30), now: chargeStart.addingTimeInterval(1800))
expect(noIncrease.estimate == nil, "Same SoC cannot fabricate zero or nonzero power")
var expired = beforeRepeat
expired.advance(chargeSample(30, 30), now: chargeStart.addingTimeInterval(3 * 3600))
expect(expired.estimate == nil, "Stale estimates expire even when BMW repeats old samples")
var impossible = ChargingPowerEstimatorState()
impossible.advance(chargeSample(0, 0), now: chargeStart)
impossible.advance(chargeSample(100, 5), now: chargeStart.addingTimeInterval(300))
expect(impossible.estimate == nil, "Impossible i3 power jump rejected")
let tileNow = chargeStart.addingTimeInterval(1800)
let tileReading = ChargingPowerReading(kilowatts: 7.2, timestamp: tileNow)
let tileEstimate = beforeRepeat.estimate!
expect(ChargingPowerPresentation.resolve(isCharging: false, measured: tileReading, estimate: tileEstimate, now: tileNow) == nil, "Hide power tile when not charging even with stored values")
expect(ChargingPowerPresentation.resolve(isCharging: true, measured: nil, estimate: nil, now: tileNow) == nil, "Hide power tile when charging but no value exists")
expect(ChargingPowerPresentation.resolve(isCharging: true, measured: tileReading, estimate: nil, now: tileNow) == .measured(tileReading), "Show power tile for charging BMW measurement")
expect(ChargingPowerPresentation.resolve(isCharging: true, measured: nil, estimate: tileEstimate, now: tileNow) == .estimated(tileEstimate), "Show power tile for charging valid calculation")
expect(ChargingPowerPresentation.resolve(isCharging: true, measured: tileReading, estimate: tileEstimate, now: tileNow) == .measured(tileReading), "Prefer equally recent measured power over calculation")
expect(ChargingPowerPresentation.resolve(isCharging: true, measured: nil, estimate: tileEstimate, now: tileNow.addingTimeInterval(5401)) == nil, "Expired estimate hides power tile")
expect(ChargingPowerPresentation.resolve(isCharging: true, measured: ChargingPowerReading(kilowatts: .nan, timestamp: tileNow), estimate: nil, now: tileNow) == nil, "Invalid measurement cannot show a tile")
var noPowerSnapshot = DemoDataFactory.makeSnapshot(settings: settings)
noPowerSnapshot.isDemoData = false
noPowerSnapshot.chargingState = .charging
noPowerSnapshot.rawDescriptors = []
noPowerSnapshot.estimatedChargingPower = nil
expect(noPowerSnapshot.chargingPowerPresentation(at: tileNow) == nil, "Snapshot hides charging tile without descriptors or estimate")
noPowerSnapshot.estimatedChargingPower = tileEstimate
expect(noPowerSnapshot.chargingPowerPresentation(at: tileNow) == .estimated(tileEstimate), "Snapshot presents stored valid estimate while charging")
noPowerSnapshot.chargingState = .unknown
expect(noPowerSnapshot.chargingPowerPresentation(at: tileNow) == nil, "Unknown charging state hides power tile")
noPowerSnapshot.chargingState = .charging
noPowerSnapshot.socReading = SoCReading(percent: 65, timestamp: tileNow, source: "vehicle.drivetrain.electricEngine.charging.level")
expect(noPowerSnapshot.chargingPowerSample(capacityKWh: 37.9) == nil, "Charging forecast is never a measured SoC sample for power estimation")
expect(!VehicleRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-59), lastSuccess: now.addingTimeInterval(-59), now: now, remainingQuota: 40, onActivation: true), "Rapid app switching cannot create request storm")
expect(VehicleRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-301), lastSuccess: now.addingTimeInterval(-3600), now: now, remainingQuota: 40, onActivation: false), "Failed request retries after five minutes rather than thirty")
expect(!VehicleRefreshPolicy.isDue(lastAttempt: now.addingTimeInterval(-299), lastSuccess: now.addingTimeInterval(-3600), now: now, remainingQuota: 40, onActivation: false), "Failed request retry remains throttled")
expect(!VehicleRefreshPolicy.isDue(lastAttempt: nil, lastSuccess: nil, now: instant("2026-12-02T22:00:00Z"), remainingQuota: 40, onActivation: true), "Activation still respects approved daytime window")
let privacyEvent = AppRuntimeEvent(id: UUID(), date: now, area: "Fehler", message: "HTTP 400 invalid_request Bearer TOPSECRET VIN WBY12345678901234 GPS 48.123,16.456 purpose PRIVATE_CUSTOMER")
let typedEvent = DiagnosticEvent(privacyEvent)
expect(typedEvent.httpStatus == 400 && typedEvent.oauthCode == "invalid_request", "Automatic diagnostics keep protocol status and OAuth code")
let privacyPacket = DiagnosticPacket(installationID: UUID(), appVersion: "1.3.7", build: "1", now: now, remainingQuota: 40, backgroundRefreshStatus: 2, lowPowerMode: false, snapshot: nil, events: [privacyEvent])
let privacyText = String(data: try privacyPacket.encoded(), encoding: .utf8)!
expect(!privacyText.contains("TOPSECRET") && !privacyText.contains("WBY12345678901234") && !privacyText.contains("48.123") && !privacyText.contains("PRIVATE_CUSTOMER"), "Automatic diagnostics structurally exclude secrets VIN coordinates and free text")
expect(!privacyText.contains("message"), "Automatic diagnostic schema has no free-form event message")
let manyEvents = Array(repeating: privacyEvent, count: 300)
let boundedPacket = DiagnosticPacket(installationID: UUID(), appVersion: "1.3.7", build: "1", now: now, remainingQuota: 99, backgroundRefreshStatus: 2, lowPowerMode: false, snapshot: nil, events: manyEvents)
expect(boundedPacket.events.count == 200 && boundedPacket.remainingQuota == 50, "Diagnostic packet bounds event count and quota")
expect(privacyPacket.packetID != boundedPacket.packetID, "Diagnostic packets have unique idempotency identifiers")
expect(!DiagnosticUploadPolicy.mayAttempt(enabled: false, inFlight: false, lastAttempt: nil, now: now, urgent: true), "Disabled diagnostics cannot upload")
expect(!DiagnosticUploadPolicy.mayAttempt(enabled: true, inFlight: true, lastAttempt: nil, now: now, urgent: true), "Diagnostic preparation cannot run concurrently")
expect(!DiagnosticUploadPolicy.mayAttempt(enabled: true, inFlight: false, lastAttempt: now.addingTimeInterval(-59), now: now, urgent: true), "Error upload cooldown protects endpoint")
expect(DiagnosticUploadPolicy.mayAttempt(enabled: true, inFlight: false, lastAttempt: now.addingTimeInterval(-60), now: now, urgent: true), "Error upload becomes due after one minute")
expect(!DiagnosticUploadPolicy.mayAttempt(enabled: true, inFlight: false, lastAttempt: now.addingTimeInterval(-299), now: now, urgent: false), "Normal diagnostics batched rather than sent continuously")
expect(DiagnosticUploadPolicy.mayAttempt(enabled: true, inFlight: false, lastAttempt: now.addingTimeInterval(-300), now: now, urgent: false), "Normal diagnostic batch due after five minutes")
let privacySnapshot = DiagnosticSnapshot(snapshot: DemoDataFactory.makeSnapshot(settings: settings), trips: [p1], lastAttempt: now)
let privacySnapshotText = String(data: try encoder.encode(privacySnapshot), encoding: .utf8)!
expect(!privacySnapshotText.contains("vin") && !privacySnapshotText.contains("odometer") && !privacySnapshotText.contains("latitude") && !privacySnapshotText.contains("customName"), "Automatic snapshot excludes vehicle identity routes and trip names")
let nightStart = instant("2026-12-02T23:00:00Z")
expect(VehicleRefreshPolicy.activationIsDue(isStartup: true, lastAttempt: nightStart, lastSuccess: nightStart, now: nightStart, remainingQuota: 40), "Cold start fetches even at night and with a recent saved timestamp")
expect(VehicleRefreshPolicy.activationIsDue(isStartup: false, lastAttempt: nightStart.addingTimeInterval(-61), lastSuccess: nightStart.addingTimeInterval(-61), now: nightStart, remainingQuota: 40), "Foreground activation can fetch outside timer window")
expect(!VehicleRefreshPolicy.activationIsDue(isStartup: false, lastAttempt: nightStart.addingTimeInterval(-59), lastSuccess: nightStart.addingTimeInterval(-59), now: nightStart, remainingQuota: 40), "Foreground activation still debounces quick switching")
expect(!VehicleRefreshPolicy.activationIsDue(isStartup: true, lastAttempt: nil, lastSuccess: nil, now: nightStart, remainingQuota: 5), "Cold start respects quota reserve")
expect(!VehicleRefreshPolicy.isDue(lastAttempt: nil, lastSuccess: nil, now: nightStart, remainingQuota: 40, onActivation: false), "Background timer remains prohibited at night")
var mixedSoC = DemoDataFactory.makeSnapshot(settings: settings)
mixedSoC.isDemoData = false; mixedSoC.chargingState = .charging
mixedSoC.socReading = SoCReading(percent: 95, timestamp: tileNow, source: SoCResolver.sources[2])
mixedSoC.rawDescriptors = [
    RawDescriptorItem(key: SoCResolver.sources[0], value: "30", unit: "%", timestamp: tileNow.addingTimeInterval(-60)),
    RawDescriptorItem(key: SoCResolver.sources[2], value: "95", unit: "%", timestamp: tileNow),
    RawDescriptorItem(key: "vehicle.drivetrain.electricEngine.charging.status", value: "CHARGING", unit: nil, timestamp: tileNow)
]
expect(mixedSoC.chargingPowerSample(capacityKWh: 37.9)?.percent == 30, "Newer forecast never masks measured SoC for power calculation")
expect(mixedSoC.chargingPowerSample(capacityKWh: 37.9)?.source == SoCResolver.sources[0], "Power sample preserves real measurement source")
mixedSoC.rawDescriptors.removeFirst()
expect(mixedSoC.chargingPowerSample(capacityKWh: 37.9) == nil, "Forecast alone still cannot generate measured charging power")
mixedSoC.estimatedChargingPower = nil; mixedSoC.powerReceivedInLastResponse = false
expect(mixedSoC.chargingPowerAvailabilityReason == "no_measured_soc", "Diagnostic reason identifies unavailable measured SoC")
var gapEstimator = ChargingPowerEstimatorState()
gapEstimator.observe(chargeSample(20, 0), isCharging: true, now: chargeStart)
gapEstimator.observe(nil, isCharging: true, now: chargeStart.addingTimeInterval(900))
expect(gapEstimator.anchor?.percent == 20, "One missing measurement during charging preserves valid anchor")
gapEstimator.observe(chargeSample(30, 30), isCharging: true, now: tileNow)
expect(abs((gapEstimator.estimate?.kilowatts ?? 0) - 7.58) < 0.0001, "Power calculation survives an intermediate missing sample")
gapEstimator.observe(nil, isCharging: false, now: tileNow)
expect(gapEstimator.anchor == nil && gapEstimator.estimate == nil, "Charging stop resets preserved estimation")
var expiringGap = ChargingPowerEstimatorState()
expiringGap.observe(chargeSample(20, 0), isCharging: true, now: chargeStart)
expiringGap.observe(nil, isCharging: true, now: chargeStart.addingTimeInterval(5401))
expect(expiringGap.anchor == nil, "Missing sample cannot preserve anchor beyond ninety minutes")
let completionEntry = TelematicDataEntryDto(value: FlexibleString("60"), unit: "min", timestamp: "2026-12-04T08:00:00Z")
expect(ChargingCompletionResolver.resolve(completionEntry, isCharging: true)?.end == chargeStart.addingTimeInterval(3600), "Charging end uses descriptor timestamp plus reported duration not query time")
expect(ChargingCompletionResolver.resolve(completionEntry, isCharging: false) == nil, "No charging end prediction when not charging")
expect(ChargingCompletionResolver.resolve(TelematicDataEntryDto(value: FlexibleString("65535"), unit: "min", timestamp: "2026-12-04T08:00:00Z"), isCharging: true) == nil, "Invalid remaining-time sentinel rejected")
expect(ChargingCompletionResolver.resolve(TelematicDataEntryDto(value: FlexibleString("60"), unit: "min", timestamp: nil), isCharging: true) == nil, "No invented charging end without BMW timestamp")
expect(ChargingCompletionResolver.resolve(TelematicDataEntryDto(value: FlexibleString("3600"), unit: "s", timestamp: "2026-12-04T08:00:00Z"), isCharging: true)?.reportedMinutes == 60, "Charging-end duration conversion respects seconds")
var otaOptions = CockpitDisplayOptions()
otaOptions.lastFetchLabel = "Letzter Abruf"
expect(otaOptions.isValid, "Prepared OTA display labels accepted")
otaOptions.powerTitle = String(repeating: "x", count: 81)
expect(!otaOptions.isValid, "Excessively long OTA label rejected")
otaOptions.powerTitle = "Leistung\n<script>"
expect(!otaOptions.isValid, "Multiline OTA labels rejected")
var otaRelease = AppearanceRelease(schemaVersion: 1, revision: 2, minimumBuildVersion: "1.3.11", notes: [], accentHex: nil, defaultDesign: nil)
otaRelease.cockpit = CockpitDisplayOptions(showLastFetch: true, lastFetchLabel: "Letzter Abruf", showQuota: false)
expect(otaRelease.isValid, "Known OTA display toggles validate")
let otaRoundTrip = try decoder.decode(AppearanceRelease.self, from: encoder.encode(otaRelease))
expect(otaRoundTrip.cockpit?.showQuota == false, "OTA display options survive persisted decoding")
let oldRelease = try decoder.decode(AppearanceRelease.self, from: Data("{\"schemaVersion\":1,\"revision\":1,\"minimumBuildVersion\":\"1.2.0\",\"notes\":[]}".utf8))
expect(oldRelease.isValid && oldRelease.cockpit == nil, "Older configuration stays decodable with default options")
expect(TripListFilter.business.includes(.dronePix) && TripListFilter.business.includes(.pruefen), "Business filter includes both DronePix and Pruefen")
expect(!TripListFilter.business.includes(.personal) && !TripListFilter.business.includes(.unclassified), "Business filter excludes private and open")
expect(TripGrouping.groups(for: [p1, p2], now: p2.endTime).count == 2, "Private entries do not auto-group before day end")
expect(TripGrouping.groups(for: [p1, p2, trip(4, .unclassified, 120)]).count == 3, "An open entry blocks the entire private day")
expect(TripGrouping.groups(for: [p1, p2, trip(4, .pruefen, 120)]).count == 3, "Pruefen is business and blocks entire private day")
expect(TripGrouping.groups(for: [p1, trip(0, .personal, 110, day: 2)]).count == 2, "Days without known intermediate travel are not invented or bridged")
var disabledPrivate = p2; disabledPrivate.autoGroupingDisabled = true
expect(TripGrouping.groups(for: [p1, disabledPrivate]).count == 2, "Explicitly ungrouped private entries stay separate")
var sourceBusiness = business
sourceBusiness.customName = "Kunde A"; sourceBusiness.businessPurpose = "Auftrag A"
sourceBusiness.startPlace = "Wien"; sourceBusiness.destination = "Graz"
sourceBusiness.startCoordinate = GeoCoordinate(latitude: 48.2, longitude: 16.3)
sourceBusiness.endCoordinate = GeoCoordinate(latitude: 47.0, longitude: 15.4)
let splitTime = sourceBusiness.startTime.addingTimeInterval(900)
let pieces = TripSplitting.split(sourceBusiness, at: sourceBusiness.startOdometerKm + 4, time: splitTime, place: "Zwischenhalt")!
expect(pieces.count == 2 && pieces[0].id == sourceBusiness.id && pieces[1].id != sourceBusiness.id, "Split keeps notification target on first piece and creates unique second piece")
expect(abs(pieces.reduce(0) { $0 + $1.distanceKm } - sourceBusiness.distanceKm) < 0.00001, "Split conserves total distance")
expect(abs(pieces.reduce(0) { $0 + $1.estimatedEnergyUsedKWh } - sourceBusiness.estimatedEnergyUsedKWh) < 0.00001, "Split conserves estimated total energy")
expect(pieces.allSatisfy { $0.category == .dronePix && $0.customName == "Kunde A" && $0.businessPurpose == "Auftrag A" }, "Split retains business category name and purpose")
expect(pieces[0].endTime == splitTime && pieces[1].startTime == splitTime && pieces[0].endOdometerKm == pieces[1].startOdometerKm, "Split boundaries meet exactly")
expect(pieces[0].endCoordinate == nil && pieces[1].startCoordinate == nil && pieces[0].startCoordinate == sourceBusiness.startCoordinate && pieces[1].endCoordinate == sourceBusiness.endCoordinate, "Split preserves known endpoints without fabricating intermediate coordinates")
expect(pieces.allSatisfy { $0.autoGroupingDisabled == true && $0.boundsConfirmed == false && $0.manualGroupID == nil }, "Split pieces remain separate and require manual verification")
let preservedSource = try decoder.decode(RecordedTrip.self, from: pieces[0].splitOriginalData!)
expect(preservedSource == sourceBusiness, "Complete original entry is preserved for traceability")
let savedPieces = try decoder.decode([RecordedTrip].self, from: encoder.encode(pieces))
expect(savedPieces == pieces, "Split source archive survives persistence and JSON export")
expect(TripGrouping.groups(for: pieces).count == 2, "Split business pieces never auto-merge")
expect(TripSplitting.split(sourceBusiness, at: sourceBusiness.startOdometerKm, time: splitTime, place: "Halt") == nil, "Split at original endpoint rejected")
expect(TripSplitting.split(sourceBusiness, at: .nan, time: splitTime, place: "Halt") == nil, "Invalid split odometer rejected")
expect(TripSplitting.split(sourceBusiness, at: sourceBusiness.startOdometerKm + 4, time: sourceBusiness.startTime, place: "Halt") == nil, "Split time must be strictly inside original interval")
expect(TripSplitting.split(sourceBusiness, at: sourceBusiness.startOdometerKm + 4, time: splitTime, place: "   ") == nil, "Split requires manual intermediate place")
let notificationID = UUID()
let exactNotificationVIN = "WBY12345678901234"
let notificationRoute = NotificationTripRoute.parse(tripID: notificationID.uuidString, vin: exactNotificationVIN, action: "default", isDefaultTap: true)
expect(notificationRoute?.target.tripID == notificationID && notificationRoute?.target.vin == exactNotificationVIN, "Notification route retains exact trip and exact VIN")
expect(notificationRoute?.classification == nil, "Normal notification tap does not alter classification")
expect(NotificationTripRoute.parse(tripID: notificationID.uuidString, vin: exactNotificationVIN, action: "dronePix", isDefaultTap: false)?.classification == .dronePix, "Business notification action keeps requested classification")
expect(NotificationTripRoute.parse(tripID: "bad", vin: exactNotificationVIN, action: "default", isDefaultTap: true) == nil, "Malformed notification trip ID rejected safely")
expect(NotificationTripRoute.parse(tripID: notificationID.uuidString, vin: "", action: "default", isDefaultTap: true) == nil, "Missing notification VIN cannot route to current vehicle")
expect(NotificationTripRoute.parse(tripID: notificationID.uuidString, vin: "WBY1234567890123/", action: "default", isDefaultTap: true) == nil, "Malformed notification VIN rejected safely")
expect(NotificationTripRoute.parse(tripID: notificationID.uuidString, vin: exactNotificationVIN, action: "dismiss", isDefaultTap: false) == nil, "Dismissing notification never opens or edits a trip")
let metricID = UUID().uuidString
let metricFrame: [String: Any] = ["binaryUUID": metricID, "address": 12345, "offsetIntoBinary": 500, "binaryName": "/private/SECRET_PATH", "subFrames": [["binaryUUID": metricID, "offsetIntoBinary": 222]]]
let metricStack: [String: Any] = ["threadAttributed": true, "callStackRootFrames": [metricFrame]]
let metricCrash: [String: Any] = ["exceptionType": 6, "signal": 6, "terminationReason": "SECRET_TOKEN_ACCOUNT", "diagnosticMetaData": ["appBuildVersion": "1.3.14", "userInfo": "PRIVATE_VIN"], "callStackTree": ["callStacks": [metricStack]]]
let metricFixture: [String: Any] = ["crashDiagnostics": [metricCrash]]
let filteredMetric = CrashDiagnosticSanitizer.sanitize(try JSONSerialization.data(withJSONObject: metricFixture))!
expect(filteredMetric.contains(metricID) && filteredMetric.contains("offsetIntoBinary") && filteredMetric.contains("222"), "Crash diagnostics retain UUID and stack offsets for symbolication")
expect(!filteredMetric.contains("SECRET") && !filteredMetric.contains("PRIVATE_VIN") && !filteredMetric.contains("terminationReason") && !filteredMetric.contains("binaryName"), "Crash diagnostics strip reason texts paths and arbitrary metadata")
expect(filteredMetric.contains("signal") && filteredMetric.contains("exceptionType"), "Crash diagnostics preserve numeric termination signals")
expect(CrashDiagnosticSanitizer.sanitize(Data("not json".utf8)) == nil, "Invalid MetricKit JSON fails closed")
expect(CrashDiagnosticSanitizer.sanitize(Data("{\"password\":\"secret\"}".utf8)) == nil, "Unrecognized diagnostic fields cannot upload")
expect(CrashDiagnosticSanitizer.sanitize(Data(repeating: 65, count: 4_000_001)) == nil, "MetricKit input size is bounded")
let crashDebug = CrashDebugData(breadcrumbs: [CrashBreadcrumb(date: now, stage: "notification_received")], reports: [CrashDebugReport(id: UUID(), receivedAt: now, diagnosticJSON: filteredMetric)])
let persistedDebug = try decoder.decode(CrashDebugData.self, from: encoder.encode(crashDebug))
expect(persistedDebug.breadcrumbs.first?.stage == "notification_received" && persistedDebug.reports.first?.diagnosticJSON == filteredMetric, "Crash reports and pre-crash breadcrumbs survive local encoding")
var crashPacket = privacyPacket; crashPacket.crashDebug = crashDebug
let crashPacketData = try crashPacket.encoded()
expect(crashPacketData.count < 131072, "Filtered crash report fits automatic diagnostic upload budget")
var unsetPrivate = p2; unsetPrivate.classification = nil
expect(TripGrouping.groups(for: [p1, unsetPrivate]).count == 2, "Only explicitly classified private entries may auto-group")
let ungroupedPrivate = TripGrouping.ungroup([p1, p2], ids: Set([p1.id, p2.id]))
expect(TripGrouping.groups(for: ungroupedPrivate).count == 2, "One-action ungroup separates automatic private groups")
expect(ungroupedPrivate.allSatisfy { $0.classification == .personal && $0.autoGroupingDisabled == true && $0.manualGroupID == nil }, "Ungroup preserves explicit private category and disables regrouping")
let persistedUngroup = try decoder.decode([RecordedTrip].self, from: encoder.encode(ungroupedPrivate))
expect(TripGrouping.groups(for: persistedUngroup).count == 2, "Ungroup survives save and reload")
let manualUngroup = TripGrouping.ungroup([m1, m2], ids: Set([m1.id, m2.id]))
expect(TripGrouping.groups(for: manualUngroup).count == 2, "One-action ungroup also separates manual business groups")
let renamedUngroup = TripGrouping.ungroup(namedGroup, ids: nameIDs)
expect(renamedUngroup.allSatisfy { $0.groupTitle == nil }, "Ungroup clears obsolete group names")
expect(TripGrouping.ungroup([p1, p2, business], ids: Set([p1.id, p2.id])).last == business, "Ungroup leaves unrelated entries untouched")
expect(ungroupedPrivate.map(\.id) == [p1.id, p2.id] && ungroupedPrivate.map(\.distanceKm) == [p1.distanceKm, p2.distanceKm], "Ungroup retains original IDs and distances")
print("ALL MODEL CHECKS PASSED")
