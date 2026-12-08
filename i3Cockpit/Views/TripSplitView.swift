import SwiftUI

struct TripSplitView: View {
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.dismiss) private var dismiss
    let trip: RecordedTrip
    @State private var odometer: Double
    @State private var time: Date
    @State private var place = ""
    @State private var failed = false
    init(trip: RecordedTrip) {
        self.trip = trip
        _odometer = State(initialValue: (trip.startOdometerKm + trip.endOdometerKm) / 2)
        _time = State(initialValue: trip.startTime.addingTimeInterval(trip.endTime.timeIntervalSince(trip.startTime) / 2))
    }
    private var valid: Bool {
        odometer.isFinite && odometer > trip.startOdometerKm && odometer < trip.endOdometerKm
            && time > trip.startTime && time < trip.endTime
            && !place.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && place.count <= 160
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Teilungspunkt manuell festlegen") {
                    LabeledContent("Ursprünglicher Abschnitt", value: String(format: "%.1f – %.1f km", trip.startOdometerKm, trip.endOdometerKm))
                    TextField("Kilometerstand am Teilungspunkt", value: $odometer, format: .number).keyboardType(.decimalPad)
                    DatePicker("Zeit am Teilungspunkt", selection: $time)
                    TextField("Zwischenort / Halt", text: $place)
                    Text("Die vorbelegten Mittelwerte sind nur Eingabehilfen. Bitte anhand deiner tatsächlichen Fahrt korrigieren.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Zwei bearbeitbare Abschnitte") {
                    Text("Beide Teile behalten zunächst Name und Zuordnung. Anschließend kannst du jeden Teil einzeln als privat oder geschäftlich zuordnen und bearbeiten. Die Teile werden nicht automatisch wieder gruppiert.")
                    Text("Der ursprüngliche Eintrag bleibt im JSON-Export enthalten. Der Zwischenort ist manuell; es werden keine BMW-Koordinaten erfunden. Energie und Zwischen-SoC werden nur anteilig geschätzt.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Falls ein ganzer zusätzlicher Abschnitt fehlt: Nach dem Teilen die Grenzen passend bearbeiten und die fehlende Fahrt über das Export-/Aktionsmenü manuell ergänzen.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !valid { Text("Kilometerstand und Zeit müssen innerhalb des ursprünglichen Abschnitts liegen; Zwischenort erforderlich.").font(.caption).foregroundStyle(.orange) }
                if failed { Text("Teilen fehlgeschlagen. Der Originaleintrag wurde nicht verändert.").foregroundStyle(.red) }
            }
            .navigationTitle("Fahrt teilen")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Teilen") {
                        if store.splitTrip(id: trip.id, at: odometer, time: time, place: place) { dismiss() }
                        else { failed = true }
                    }.disabled(!valid || store.snapshot?.isDemoData != false)
                }
            }
        }
    }
}
