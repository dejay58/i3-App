import SwiftUI

struct NamedPlacesView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    var body: some View {
        List {
            Section {
                ForEach(store.namedPlaces) { place in
                    NavigationLink { NamedPlaceEditor(point: place.coordinate, existing: place) } label: {
                        VStack(alignment: .leading) { Text(place.name); Text("Umkreis 100 m").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                if store.namedPlaces.isEmpty { Text("Orte auf einer Fahrtkarte antippen und benennen, z. B. „Zu Hause“.").font(.caption) }
                if let lat = store.snapshot?.latitude, let lon = store.snapshot?.longitude {
                    NavigationLink("Aktuellen BMW-Standort benennen") { NamedPlaceEditor(point: GeoCoordinate(latitude: lat, longitude: lon)) }
                }
            } footer: { Text("Der Name gilt für alle gespeicherten und künftigen BMW-Punkte im Umkreis von 100 m. Die Originalkoordinaten bleiben erhalten. Beim Überlappen gilt der nächstgelegene benannte Ort.") }
        }.scrollContentBackground(.hidden).background(theme.background).navigationTitle("Eigene Orte")
    }
}

struct NamedPlaceEditor: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.dismiss) private var dismiss
    let point: GeoCoordinate
    var existing: NamedPlace? = nil
    @State private var name = ""
    var body: some View {
        Form {
            TextField("Eigener Name", text: $name)
            Button("Zu Hause") { name = "Zu Hause" }
            Text("Gilt im Umkreis von 100 m, auch wenn BMW eine benachbarte Hausnummer meldet.").font(.caption).foregroundStyle(.secondary)
            Button("Ort speichern") { store.saveNamedPlace(id: existing?.id, name: name, coordinate: point); dismiss() }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !point.isValid)
            if let existing {
                Button("Eigenen Namen entfernen", role: .destructive) { store.deleteNamedPlace(id: existing.id); dismiss() }
            }
        }.scrollContentBackground(.hidden).background(theme.background).navigationTitle("Ort benennen").onAppear { name = existing?.name ?? "" }
    }
}
