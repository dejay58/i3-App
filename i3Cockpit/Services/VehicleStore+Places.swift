import Foundation

extension VehicleStore {
    func loadNamedPlaces() {
        guard let data = UserDefaults.standard.data(forKey: "i3cockpit.namedPlaces.v1") else { return }
        namedPlaces = (try? JSONDecoder().decode([NamedPlace].self, from: data)) ?? []
    }
    func persistNamedPlaces() {
        if let data = try? JSONEncoder().encode(namedPlaces) { UserDefaults.standard.set(data, forKey: "i3cockpit.namedPlaces.v1") }
    }
    func saveNamedPlace(id: UUID?, name: String, coordinate: GeoCoordinate) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !name.isEmpty, coordinate.isValid else { return }
        let place = NamedPlace(id: id ?? UUID(), name: name, coordinate: coordinate, radiusMeters: 100)
        if let index = namedPlaces.firstIndex(where: { $0.id == place.id }) { namedPlaces[index] = place }
        else { namedPlaces.append(place) }
        persistNamedPlaces()
    }
    func deleteNamedPlace(id: UUID) { namedPlaces.removeAll { $0.id == id }; persistNamedPlaces() }
    func placeName(coordinate: GeoCoordinate?, fallback: String?, short: Bool = false) -> String {
        PlaceNaming.label(coordinate: coordinate, fallback: fallback, places: namedPlaces, short: short)
    }
    func routeSummary(for group: TripLogGroup) -> String {
        TripRouteSummary.make(entries: group.entries, places: namedPlaces)?.text ?? "Orte fehlen"
    }
    var rangeConsumption: Double {
        let latest = trips.sorted { $0.endTime > $1.endTime }.first {
            $0.distanceKm >= 1 && $0.consumptionKWhPer100Km.isFinite && (5...60).contains($0.consumptionKWhPer100Km)
        }
        let base = latest?.consumptionKWhPer100Km ?? (settings.typicalConsumptionKWhPer100Km > 5 ? settings.typicalConsumptionKWhPer100Km : settings.variant.defaultConsumptionKWhPer100Km)
        return settings.winterAdjustmentActive ? base * 1.18 : base
    }
    var hasLastTripConsumption: Bool {
        trips.contains { $0.distanceKm >= 1 && $0.consumptionKWhPer100Km.isFinite && (5...60).contains($0.consumptionKWhPer100Km) }
    }
}
