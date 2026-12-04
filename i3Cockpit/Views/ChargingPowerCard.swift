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
                } else if let estimate = snapshot.estimatedChargingPower,
                          context.date.timeIntervalSince(estimate.to) <= 90 * 60,
                          shouldShowEstimate(estimate) {
                    Text(String(format: "≈ %.1f kW", estimate.kilowatts))
                        .font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("Berechneter Durchschnitt · Leistung in den Akku").font(.caption.weight(.semibold))
                    Text(estimate.from.formatted(date: .abbreviated, time: .shortened) + " bis " + estimate.to.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                    Text(String(format: "SoC %.1f → %.1f %% · Kapazitätsbasis %.1f kWh", estimate.fromPercent, estimate.toPercent, estimate.capacityKWh))
                        .font(.caption2).foregroundStyle(.secondary)
                    Text("Schätzung aus SoC-Zuwachs ÷ Zeit. Keine momentane Wallbox-Leistung; Ladeverluste nicht enthalten. Rundung des SoC und Kapazitätsschätzung beeinflussen die Genauigkeit.")
                        .font(.caption2).foregroundStyle(.secondary)
                    if context.date.timeIntervalSince(estimate.to) >= 15 * 60 {
                        Text("Letzter berechenbarer Zeitraum – seitdem kein neuer Schätzwert.").font(.caption).foregroundStyle(.orange)
                    }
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
                    Text("BMW liefert keine Leistung. Für die Berechnung fehlen noch zwei passende SoC-Meldungen mit Anstieg und mindestens 5 Minuten Abstand (höchstens 90 Minuten). Unveränderte alte Meldungen reichen nicht aus.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let old = snapshot.resolvedChargingPower {
                        Text(String(format: "Nur historisch gespeichert: %.2f kW", old.kilowatts)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("BMW-Leistungswert oder ausdrücklich gekennzeichnete SoC-Berechnung. Normale Fahrzeugabrufe genügen; keine zusätzlichen API-Aufrufe.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius))
        }
    }
    private func shouldShowEstimate(_ estimate: EstimatedChargingPower) -> Bool {
        guard snapshot.powerReceivedInLastResponse != false, let measured = snapshot.resolvedChargingPower,
              let measuredAt = measured.timestamp else { return true }
        return measuredAt < estimate.to
    }

}
