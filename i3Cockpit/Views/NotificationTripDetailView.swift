import SwiftUI

struct NotificationTripDetailView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    let target: TripNotificationTarget
    @State private var trip: RecordedTrip?

    init(target: TripNotificationTarget) {
        self.target = target
        CrashDebugRecorder.shared.mark("detail_build")
    }
    var body: some View {
        List {
            if let trip {
                Section("Diese Fahrt zuordnen") {
                    Text(trip.startTime.formatted(date: .abbreviated, time: .shortened))
                    Text(String(format: "%.1f → %.1f km · %.1f km", trip.startOdometerKm, trip.endOdometerKm, trip.distanceKm))
                        .font(.subheadline.monospaced())
                    Text("Aktuell: \(trip.category.title)").font(.subheadline.weight(.semibold))
                    Text(TripNaming.title(for: TripLogGroup(entries: [trip]))).font(.headline)
                    TripNameEditorLink(group: TripLogGroup(entries: [trip]), vin: target.vin)
                    TripClassificationButtons(ids: [trip.id], vin: target.vin)
                }
                Section("Abfahrt & Ankunft") {
                    TripPlacesMapLink(group: TripLogGroup(entries: [trip]))
                    Text("\(trip.startTime.formatted(date: .abbreviated, time: .shortened)) → \(trip.endTime.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                }
                if target.vin != store.cachedVIN {
                    Section {
                        Text("Fahrt des Fahrzeugs …\(target.vin.suffix(7)). Die Zuordnung wird für genau dieses Fahrzeug gespeichert; die aktuelle Fahrzeugauswahl bleibt unverändert.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                ContentUnavailableView("Fahrt nicht gefunden", systemImage: "car.rear", description: Text("Der Eintrag dieser Mitteilung ist auf diesem iPhone nicht mehr vorhanden. Es wird keine andere Fahrt ersatzweise geöffnet oder geändert."))
            }
        }
        .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Fahrt aus Mitteilung")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: target.id) { reload() }
        .onChange(of: store.trips) { _, _ in reload() }
        .onChange(of: store.tripArchiveRevision) { _, _ in reload() }
    }

    private func reload() {
        CrashDebugRecorder.shared.mark("detail_reload_start")
        trip = store.tripForNotification(target)
        CrashDebugRecorder.shared.mark(trip == nil ? "detail_missing" : "detail_reload_end")
    }
    private func assign(_ category: TripClassification) {
        store.classifyTrip(id: target.tripID, vin: target.vin, category: category)
        reload()
    }
}
