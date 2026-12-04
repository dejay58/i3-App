import SwiftUI

struct ChargingPowerCard: View {
    @Environment(\.appTheme) private var theme
    let snapshot: VehicleSnapshot
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 9) {
                Label("Ladeleistung", systemImage: "bolt.circle.fill").font(.headline)
                if snapshot.chargingState != .charging {
                    Text("— kW").font(.system(size: 32, weight: .semibold, design: .rounded))
                    Text(snapshot.chargingState == .unknown ? "Ladezustand unbekannt – keine aktuelle Leistung bestätigt." : "Kein aktives Laden laut gespeichertem BMW-Status.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if snapshot.powerReceivedInLastResponse != false, let reading = snapshot.resolvedChargingPower {
                    Text(String(format: "%.2f kW", reading.kilowatts))
                        .font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                    if let date = reading.timestamp {
                        Text("BMW-Messwert vom " + date.formatted(date: .abbreviated, time: .standard)).font(.caption)
                        let minutes = max(0, Int(context.date.timeIntervalSince(date) / 60))
                        Text("Messwertalter: \(minutes) Min.").font(.caption2).foregroundStyle(.secondary)
                        if minutes >= 10 { Text("Älterer Messwert – aktuelle Leistung nicht bestätigt.").font(.caption).foregroundStyle(.orange) }
                    } else { Text("BMW-Messwert ohne Zeitstempel – Aktualität unbekannt.").font(.caption).foregroundStyle(.orange) }
                } else {
                    Text("— kW").font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("Nicht geliefert: BMW meldet Laden, aber bei der letzten Abfrage keinen auswertbaren Leistungswert.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let old = snapshot.resolvedChargingPower {
                        Text(String(format: "Nur historisch gespeichert: %.2f kW", old.kilowatts)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("Momentanwert, kein Ladungsdurchschnitt. Aktualisierung mit dem normalen Fahrzeugabruf; keine zusätzlichen API-Aufrufe.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius))
        }
    }
}
