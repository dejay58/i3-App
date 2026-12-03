import Foundation
import CoreLocation

@MainActor
final class TripPlaceResolver {
    static let shared = TripPlaceResolver()
    private let geocoder = CLGeocoder()
    private var cache: [String: String] = {
        guard let data = UserDefaults.standard.data(forKey: "i3cockpit.placeNames.v1") else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }()

    func name(for point: GeoCoordinate) async -> String? {
        guard point.isValid, !Task.isCancelled else { return nil }
        let key = String(format: "%.4f,%.4f", point.latitude, point.longitude)
        if let value = cache[key] { return value }
        do {
            let places = try await geocoder.reverseGeocodeLocation(
                CLLocation(latitude: point.latitude, longitude: point.longitude), preferredLocale: Locale(identifier: "de_AT"))
            guard let place = places.first else { return nil }
            let town = place.locality ?? place.subAdministrativeArea ?? place.administrativeArea
            let city = [place.postalCode, town].compactMap { $0 }.joined(separator: " ")
            let street = [place.thoroughfare, place.subThoroughfare].compactMap { $0 }.joined(separator: " ")
            let label = [city.isEmpty ? nil : city, street.isEmpty ? nil : street].compactMap { $0 }.joined(separator: ", ")
            guard !label.isEmpty else { return place.name }
            cache[key] = label
            if cache.count > 2000 { cache = [key: label] }
            if let data = try? JSONEncoder().encode(cache) { UserDefaults.standard.set(data, forKey: "i3cockpit.placeNames.v1") }
            try? await Task.sleep(nanoseconds: 300_000_000)
            return label
        } catch { return nil }
    }
}

extension VehicleStore {
    func resolveTripPlaces(limit: Int) async {
        guard !isResolvingTripPlaces, let vin = cachedVIN else { return }
        isResolvingTripPlaces = true
        defer { isResolvingTripPlaces = false }
        let ids = trips.sorted { $0.startTime > $1.startTime }.filter {
            ($0.resolvedStartCoordinate != nil && $0.startPlaceIsManual != true && ($0.startPlace == nil || GeoCoordinate.parseLegacy($0.startPlace) != nil))
            || ($0.resolvedEndCoordinate != nil && $0.endPlaceIsManual != true && ($0.destination == nil || GeoCoordinate.parseLegacy($0.destination) != nil))
        }.prefix(limit).map { $0.id }
        for id in ids {
            guard cachedVIN == vin, !Task.isCancelled,
                  let current = trips.first(where: { $0.id == id }) else { break }
            if let point = current.resolvedStartCoordinate, current.startPlaceIsManual != true,
               current.startPlace == nil || GeoCoordinate.parseLegacy(current.startPlace) != nil {
                let label = await TripPlaceResolver.shared.name(for: point)
                guard cachedVIN == vin, let index = trips.firstIndex(where: { $0.id == id }) else { break }
                if trips[index].startPlace == current.startPlace && trips[index].startPlaceIsManual != true {
                    trips[index].startCoordinate = point
                    if let label { trips[index].startPlace = label }
                }
            }
            if let point = current.resolvedEndCoordinate, current.endPlaceIsManual != true,
               current.destination == nil || GeoCoordinate.parseLegacy(current.destination) != nil {
                let label = await TripPlaceResolver.shared.name(for: point)
                guard cachedVIN == vin, let index = trips.firstIndex(where: { $0.id == id }) else { break }
                if trips[index].destination == current.destination && trips[index].endPlaceIsManual != true {
                    trips[index].endCoordinate = point
                    if let label { trips[index].destination = label }
                }
            }
            guard cachedVIN == vin else { break }
            persistSnapshotAndLists()
        }
    }
}
