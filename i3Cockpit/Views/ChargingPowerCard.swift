import SwiftUI

struct ChargingPowerCard: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    let snapshot: VehicleSnapshot
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if store.cockpitDisplay.showChargingPower != false, let presentation = snapshot.chargingPowerPresentation(at: context.date) {
                VStack(alignment: .leading, spacing: 9) {
                    Label(store.cockpitDisplay.powerTitle ?? "Ladeleistung", systemImage: "bolt.circle.fill").font(.headline)
                    switch presentation {
                    case .estimated(let estimate):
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
                    case .measured(let reading):
                        Text(String(format: "%.2f kW", reading.kilowatts))
                            .font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                        if let date = reading.timestamp {
                            Text("BMW-Messwert vom " + date.formatted(date: .abbreviated, time: .standard)).font(.caption)
                            let minutes = max(0, Int(context.date.timeIntervalSince(date) / 60))
                            Text("Messwertalter: \(minutes) Min.").font(.caption2).foregroundStyle(.secondary)
                            if minutes >= 10 { Text("Älterer Messwert – aktuelle Leistung nicht bestätigt.").font(.caption).foregroundStyle(.orange) }
                        } else { Text("BMW-Messwert ohne Zeitstempel – Aktualität unbekannt.").font(.caption).foregroundStyle(.orange) }
                    }
                    Text("BMW-Leistungswert oder ausdrücklich gekennzeichnete SoC-Berechnung. Normale Fahrzeugabrufe genügen; keine zusätzlichen API-Aufrufe.")
                        .font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius))
            }
        }
    }
}
