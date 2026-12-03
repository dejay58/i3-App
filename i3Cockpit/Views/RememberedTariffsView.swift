import SwiftUI

struct RememberedTariffsView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    var body: some View {
        List {
            Section {
                ForEach(store.locationTariffs.sorted { $0.updatedAt > $1.updatedAt }) { tariff in
                    NavigationLink {
                        RememberedTariffEditor(tariff: tariff)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tariff.label).font(.subheadline.weight(.semibold))
                            Text(String(format: "%@ · %.4f €/kWh", tariff.isDC ? "DC" : "AC", tariff.ratePerKWh)).font(.caption)
                            if tariff.derivedFromTotal { Text("Aus Gesamtbetrag und Ladeenergie abgeleitet").font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                }
                if store.locationTariffs.isEmpty { Text("Noch keine Standorttarife gespeichert.") }
            } footer: {
                Text("Standortabgleich über BMW-Koordinaten (bis 60 m) oder eine vollständige Straßenadresse, getrennt nach AC/DC und bekannten Anbietern. Ein Ortsname allein reicht nicht. Änderungen gelten für künftig neu berechnete Ladungen; vorhandene Einträge bleiben erhalten.")
            }
        }.scrollContentBackground(.hidden).background(theme.background).navigationTitle("Gemerkte Ladetarife")
    }
}

private struct RememberedTariffEditor: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.dismiss) private var dismiss
    let tariff: RememberedChargingTariff
    @State private var rateText: String
    init(tariff: RememberedChargingTariff) {
        self.tariff = tariff
        _rateText = State(initialValue: String(format: "%.4f", tariff.ratePerKWh))
    }
    private var value: Double? {
        guard let rate = Double(rateText.replacingOccurrences(of: ",", with: ".")), rate.isFinite, rate >= 0 else { return nil }
        return rate
    }
    var body: some View {
        Form {
            Text(tariff.label)
            TextField("Preis in €/kWh", text: $rateText).keyboardType(.decimalPad)
            Button("Tarif speichern") {
                guard let value else { return }
                store.changeLocationTariff(id: tariff.id, rate: value); dismiss()
            }.disabled(value == nil)
            Button("Standorttarif vergessen", role: .destructive) {
                store.deleteLocationTariff(id: tariff.id); dismiss()
            }
        }.scrollContentBackground(.hidden).background(theme.background).navigationTitle("Standorttarif")
    }
}
