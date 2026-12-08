import SwiftUI

/// Compact status text, not an empty power tile. Never fabricates a power value.
struct ChargingProgressNote: View {
    @EnvironmentObject private var store: VehicleStore
    let snapshot: VehicleSnapshot
    var body: some View {
        if snapshot.chargingState == .charging {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                VStack(alignment: .leading, spacing: 5) {
                    if store.cockpitDisplay.showChargingEnd != false, let completion = snapshot.chargingCompletion {
                        if completion.end > context.date {
                            Label("Voraussichtlich fertig: " + completion.end.formatted(date: .omitted, time: .shortened), systemImage: "clock")
                                .font(.subheadline.weight(.semibold))
                            Text("BMW-Prognose bis voll bzw. zum benötigten Ziel-Ladestand · Stand " + completion.timestamp.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2).foregroundStyle(.secondary)
                            if context.date.timeIntervalSince(completion.timestamp) >= 30 * 60 {
                                Text("Ältere Prognose – Ladeende kann abweichen.").font(.caption2).foregroundStyle(.orange)
                            }
                        } else {
                            Text("BMW-Ladeende-Prognose abgelaufen; kein neuer Endzeitpunkt vorhanden.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if store.cockpitDisplay.showChargingExplanation != false, snapshot.chargingPowerPresentation(at: context.date) == nil {
                        Text(reason).font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private var reason: String {
        switch snapshot.chargingPowerAvailabilityReason {
        case "no_measured_soc":
            return "Laden aktiv · BMW liefert weder kW noch einen gemessenen SoC für die Leistungsberechnung. Eine Ladeprognose reicht dafür nicht."
        case "unsynchronized_soc":
            return "Laden aktiv · kW fehlt; gemessener SoC und Ladestatus passen zeitlich noch nicht für eine Berechnung zusammen."
        default:
            return "Laden aktiv · kW fehlt; für die Schätzung wird ein weiterer gemessener SoC mit Anstieg benötigt."
        }
    }
}
