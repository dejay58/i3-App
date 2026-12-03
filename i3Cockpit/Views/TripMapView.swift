import SwiftUI
import MapKit

private struct TripMapPoint: Identifiable {
    let id: String
    let label: String
    let point: GeoCoordinate
    let isStart: Bool
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude) }
}

struct TripPlacesMapLink: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    let group: TripLogGroup
    var body: some View {
        NavigationLink {
            TripMapView(trips: group.entries)
        } label: {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.routeSummary(for: group)).fontWeight(.semibold)
                    Text("Abfahrt: \(store.placeName(coordinate: group.first.resolvedStartCoordinate, fallback: group.first.startPlace))")
                    Text("Ankunft: \(store.placeName(coordinate: group.last.resolvedEndCoordinate, fallback: group.last.destination))")
                }.font(.caption)
                Spacer()
                Image(systemName: "map.fill")
            }
        }
    }
}

struct TripMapView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    let trips: [RecordedTrip]
    private var sorted: [RecordedTrip] { trips.sorted { $0.startTime < $1.startTime } }
    private var points: [TripMapPoint] {
        guard let first = sorted.first, let last = sorted.last else { return [] }
        var points: [TripMapPoint] = []
        if let point = first.resolvedStartCoordinate, point.isValid {
            points.append(TripMapPoint(id: "start", label: store.placeName(coordinate: point, fallback: first.startPlace), point: point, isStart: true))
        }
        if let point = last.resolvedEndCoordinate, point.isValid {
            points.append(TripMapPoint(id: "end", label: store.placeName(coordinate: point, fallback: last.destination), point: point, isStart: false))
        }
        if let route = TripRouteSummary.make(entries: sorted, places: store.namedPlaces), let point = route.viaCoordinate {
            points.append(TripMapPoint(id: "via", label: route.via ?? "Zwischenpunkt", point: point, isStart: false))
        }
        return points
    }
    var body: some View {
        VStack(spacing: 0) {
            if points.isEmpty {
                ContentUnavailableView("Keine Kartenposition verfügbar", systemImage: "map", description: Text("Für diesen Eintrag wurden keine verwertbaren BMW-Koordinaten gespeichert. Ein Ortsname allein belegt keinen genauen Kartenpunkt."))
            } else {
                Map(initialPosition: .automatic) {
                    ForEach(points) { point in
                        Marker("\(point.id == "via" ? "Zwischenpunkt" : (point.isStart ? "Abfahrt" : "Ankunft")): \(point.label)", coordinate: point.coordinate)
                            .tint(point.isStart ? Color.green : Color.red)
                    }
                }
                .mapControls { MapCompass(); MapScaleView() }
                List(points) { point in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(point.id == "via" ? "Zwischenpunkt" : (point.isStart ? "Abfahrt" : "Ankunft")).font(.caption.weight(.semibold))
                        Text(point.label)
                        NavigationLink("Eigenen Namen vergeben, z. B. Zu Hause") {
                            NamedPlaceEditor(point: point.point, existing: PlaceNaming.match(point.point, places: store.namedPlaces))
                        }
                        Button("In Apple Karten öffnen") {
                            let item = MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
                            item.name = point.label
                            item.openInMaps()
                        }
                    }
                }.frame(maxHeight: 230)
            }
            Text("BMW-Positionen an den Abrufgrenzen – keine aufgezeichnete Fahrstrecke. Manuelle Ortsnamen verschieben die BMW-Markierungen nicht. Ortsauflösung und Kartendarstellung verwenden Apple-Dienste.")
                .font(.caption2).foregroundStyle(.secondary).padding(10)
        }
        .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Abfahrt & Ankunft").navigationBarTitleDisplayMode(.inline)
    }
}
