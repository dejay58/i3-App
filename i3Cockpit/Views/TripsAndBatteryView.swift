import SwiftUI

struct TripsAndBatteryView: View {
    @EnvironmentObject private var store: VehicleStore
    @State private var showHiddenMenuGuide: Bool = false

    private var avgTripConsumption: Double {
        guard !store.trips.isEmpty else { return store.settings.effectiveConsumptionKWhPer100Km }
        let totalDist = store.trips.reduce(0.0) { $0 + $1.distanceKm }
        let totalEnergy = store.trips.reduce(0.0) { $0 + $1.estimatedEnergyUsedKWh }
        guard totalDist > 0 else { return store.settings.effectiveConsumptionKWhPer100Km }
        return (totalEnergy / totalDist) * 100.0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    batteryHealthCard
                    LowVoltageBatterySection()
                    consumptionCalibrationCard
                    tripsHistorySection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Fahrten & Akku")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - i3 Hochvoltspeicher & SoH („Batt. Kapa. max“)

    private var batteryHealthCard: some View {
        let currentCap = store.settings.effectiveNetCapacityKWh
        let soh = store.settings.estimatedSoHPercent

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("i3 Hochvoltspeicher & SoH", systemImage: "battery.100percent.bolt")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(soh.map { String(format: "SoH ≈ %.1f %%", $0) } ?? "SoH nicht verfügbar")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.green.opacity(0.16), in: Capsule())
                    .foregroundStyle(.green)
            }

            HStack(spacing: 16) {
                metricBox(title: "Akku Brutto (Profil)", value: String(format: "%.1f kWh", store.settings.effectiveBattery.grossKWh))
                metricBox(title: "Akku Netto (Profil)", value: String(format: "%.1f kWh", store.settings.effectiveBattery.netKWh))
                metricBox(title: soh == nil ? "Referenz (kein Messwert)" : "Nutzbar (geschätzt)", value: String(format: "%.1f kWh", currentCap))
            }

            if store.settings.customBattKapaMaxKWh != nil {
                Text("Quelle: manuell korrigierte Kapazität. Hat Vorrang vor BMW-Daten.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if store.settings.automaticCapacityKWh != nil {
                Text("Automatisch: BMW-Energieinhalt ÷ Netto-Referenz des gewählten Akkus. Schätzung, kein Diagnose-SoH.")
                    .font(.caption).foregroundStyle(.secondary)
                if let date = store.settings.automaticCapacityTimestamp {
                    Text("Fahrzeugwert vom \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(Calendar.current.isDateInToday(date) ? Color.secondary : Color.orange)
                } else {
                    Text("BMW liefert hierfür keinen Messzeitpunkt. Nicht als tagesaktuellen Messwert interpretieren.")
                        .font(.caption).foregroundStyle(.orange)
                }
            } else {
                Text("Kein geeigneter BMW-Kapazitätswert verfügbar. Die Referenzkapazität ist kein gemessener Gesundheitszustand.")
                    .font(.caption).foregroundStyle(.orange)
            }
            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Eigener „Batt. Kapa. max“-Wert")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    if store.settings.customBattKapaMaxKWh != nil {
                        Button("Automatisch") {
                            store.settings.customBattKapaMaxKWh = nil
                        }
                        .font(.caption2)
                    }
                }

                Slider(
                    value: Binding(
                        get: { store.settings.effectiveNetCapacityKWh },
                        set: { store.settings.customBattKapaMaxKWh = ($0 * 10).rounded() / 10.0 }
                    ),
                    in: (store.settings.effectiveBattery.netKWh * 0.65)...store.settings.effectiveBattery.grossKWh,
                    step: 0.1
                )
                .tint(.cyan)

                DisclosureGroup("So liest du „Batt. Kapa. max“ kostenlos im i3-Tacho aus", isExpanded: $showHiddenMenuGuide) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. Notiere die Quersumme der letzten 5 Ziffern deiner Fahrgestellnummer (FIN).")
                        Text("2. Zündung im i3 einschalten und den linken Knopf am Kombiinstrument ca. 10 Sek. gedrückt halten, bis das Service-Menü erscheint.")
                        Text("3. Zu Punkt „10. Unlock“ tippen, gedrückt halten und deine Quersumme eingeben.")
                        Text("4. Unter Punkt „13.08 Batt. Kapa. max“ zeigt dir der i3 seine geschätzte Netto-Restkapazität in kWh an – stell sie oben ein, als manuelle Grundlage für die Schätzung.")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                }
                .font(.caption.weight(.medium))
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func metricBox(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Verbrauchs-Kalibrierung

    private var consumptionCalibrationCard: some View {
        let costPer100Km = store.settings.effectiveConsumptionKWhPer100Km * store.settings.acPricePerKWh

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Persönlicher Realverbrauch", systemImage: "gauge.with.needle")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(String(format: "%.1f kWh / 100 km", store.settings.effectiveConsumptionKWhPer100Km))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.cyan)
            }

            Slider(
                value: $store.settings.typicalConsumptionKWhPer100Km,
                in: 11.0...23.0,
                step: 0.2
            )
            .tint(.cyan)

            HStack {
                Text(String(format: "Heimstrom-Kosten: ~%.2f € / 100 km", costPer100Km))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !store.trips.isEmpty {
                    Button(String(format: "Aus Fahrten übernehmen (%.1f)", avgTripConsumption)) {
                        store.settings.typicalConsumptionKWhPer100Km = (avgTripConsumption * 10).rounded() / 10.0
                    }
                    .font(.caption2.weight(.semibold))
                }
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Automatisch erkannte Fahrten

    private var tripsHistorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Erkannte Fahrten")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !store.trips.isEmpty {
                    Text(String(format: "Ø %.1f kWh/100 km", avgTripConsumption))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.cyan)
                }
            }
            .padding(.horizontal, 4)

            if store.trips.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "car.rear.road.lane")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("Noch keine Fahrten aufgezeichnet")
                        .font(.subheadline.weight(.semibold))
                    Text("Sobald sich der Kilometerstand deines i3 zwischen zwei App-Abrufen erhöht, berechnet i3 Cockpit automatisch Strecke und Verbrauch.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                ForEach(store.trips) { trip in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(trip.timestamp.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(String(format: "+%.0f km", trip.distanceKm))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                        }

                        HStack(spacing: 14) {
                            Label("\(Int(trip.startSocPercent)) % → \(Int(trip.endSocPercent)) %", systemImage: "battery.50percent")
                            Label(String(format: "%.1f kWh", trip.estimatedEnergyUsedKWh), systemImage: "bolt")
                            Spacer()
                            Text(String(format: "%.1f kWh/100 km", trip.consumptionKWhPer100Km))
                                .fontWeight(.semibold)
                                .foregroundStyle(.cyan)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }
}
