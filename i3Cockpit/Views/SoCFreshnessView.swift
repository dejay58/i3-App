import SwiftUI

/// Uses the SoC's own timestamp, never the newest unrelated descriptor.
struct SoCFreshnessView: View {
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.appTheme) private var theme
    let snapshot: VehicleSnapshot

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 8) {
                if let reading = snapshot.resolvedSoCReading {
                    Label("SoC: " + String(format: "%.1f %%", reading.percent), systemImage: "battery.75percent")
                        .font(.subheadline.weight(.semibold))
                    if let date = reading.timestamp {
                        Text("SoC-Datenstand: " + date.formatted(date: .abbreviated, time: .standard))
                            .font(.caption)
                        Text("Alter: \(max(0, Int(context.date.timeIntervalSince(date) / 60))) Minuten · Quelle: \(sourceName(reading.source))")
                            .font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text("BMW liefert keinen SoC-Zeitstempel. Aktualität unbekannt.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                } else {
                    Text("SoC-Quelle und Datenzeit nicht belegt. Der gespeicherte Prozentwert ist kein bestätigter aktueller Stand.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let summary = store.lastRefreshSummary { Text(summary).font(.caption.weight(.semibold)) }
                else if snapshot.lastResponseHadNewData == false {
                    Text("Bei letzter Serverabfrage keine neueren Fahrzeugdaten erhalten.").font(.caption.weight(.semibold))
                }
                Text("Serverabfrage: " + snapshot.fetchedAt.formatted(date: .abbreviated, time: .standard))
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Serverabfrage ist keine Live-Messung. Für die berechnete Reichweite gilt derselbe SoC-Datenstand.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
                .background(theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        }
    }
    private func sourceName(_ key: String) -> String {
        switch key {
        case SoCResolver.sources[0]: return "BMW angezeigter Ladestand"
        case SoCResolver.sources[1]: return "BMW Batteriemanagement"
        case SoCResolver.sources[2]: return "BMW Ladeprognose"
        default: return key
        }
    }
}
