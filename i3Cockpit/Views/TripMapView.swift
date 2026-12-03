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
    let group: TripLogGroup
    var body: some View {
        NavigationLink {
            TripMapView(trips: group.entries)
        } label: {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Abfahrt: \(group.first.startPlace ?? "Ort nicht geliefert")")
                    Text("Ankunft: \(group.last.destination ?? "Ort nicht geliefert")")
                }.font(.caption)
                Spacer()
                Image(systemName: "map.fill")
            }
        }
    }
}

struct TripMapView: View {
    let trips: [RecordedTrip]
    private var sorted: [RecordedTrip] { trips.sorted { $0.startTime < $1.startTime } }
    private var points: [TripMapPoint] {
        guard let first = sorted.first, let last = sorted.last else { return [] }
        var points: [TripMapPoint] = []
        if let point = first.resolvedStartCoordinate, point.isValid {
            points.append(TripMapPoint(id: "start", label: first.startPlace ?? "Abfahrt", point: point, isStart: true))
        }
        if let point = last.resolvedEndCoordinate, point.isValid {
            points.append(TripMapPoint(id: "end", label: last.destination ?? "Ankunft", point: point, isStart: false))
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
                        Marker(point.isStart ? "Abfahrt: \(point.label)" : "Ankunft: \(point.label)", coordinate: point.coordinate)
                            .tint(point.isStart ? Color.green : Color.red)
                    }
                }
                .mapControls { MapCompass(); MapScaleView() }
                List(points) { point in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(point.isStart ? "Abfahrt" : "Ankunft").font(.caption.weight(.semibold))
                        Text(point.label)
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
        .navigationTitle("Abfahrt & Ankunft").navigationBarTitleDisplayMode(.inline)
    }
}
