import SwiftUI

struct ChargingCostEditor: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    let session: ChargingSessionItem
    @State private var rememberLocation = true
    @State private var useEstimate = true
    @State private var mode: ChargingCostMode = .perKWh
    @State private var amountText = ""

    init(session: ChargingSessionItem) {
        self.session = session
        _rememberLocation = State(initialValue: session.costOverride?.rememberForLocation ?? true)
        _useEstimate = State(initialValue: session.costOverride?.isEstimate ?? true)
        _mode = State(initialValue: session.costOverride?.mode ?? .perKWh)
        _amountText = State(initialValue: session.costOverride.map { String(format: "%.4f", $0.amount) } ?? "")
    }

    private var estimatedRate: Double { store.estimatedCost(for: session).amount }

    private var amount: Double? {
        let text = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(text), value.isFinite, value >= 0 else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Ladevorgang") {
                    Text(session.startDate.formatted(date: .abbreviated, time: .shortened))
                    Text(session.locationTitle)
                    Text(String(format: "%.2f kWh", session.gridEnergyKWh))
                }
                Section("Was hat diese Ladung gekostet?") {
                    Picker("Kostenquelle", selection: $useEstimate) {
                        Text("Schätzung").tag(true)
                        Text("Selbst eingeben").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if useEstimate {
                        LabeledContent("BMW-Ladeenergie", value: String(format: "%.2f kWh", session.gridEnergyKWh))
                        LabeledContent(store.estimatedCost(for: session).locationTariffID != nil ? "Gemerkter Standorttarif" : "Hinterlegter Tarif", value: String(format: "%.4f €/kWh", estimatedRate))
                        LabeledContent("Errechnete Kosten", value: String(format: "%.2f €", session.gridEnergyKWh * estimatedRate))
                        Text("Ladeenergie × Tarif. Keine von BMW gelieferte Rechnung; Gebühren sind nicht enthalten. AC/DC-Zuordnung bitte prüfen.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                    Picker("Abrechnung", selection: $mode) {
                        ForEach(ChargingCostMode.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: mode) { oldMode, newMode in
                        guard oldMode != newMode, let value = amount else { return }
                        if newMode == .total {
                            amountText = String(format: "%.2f", value * session.gridEnergyKWh)
                        } else if session.gridEnergyKWh > 0 {
                            amountText = String(format: "%.4f", value / session.gridEnergyKWh)
                        } else {
                            amountText = ""
                        }
                    }
                    TextField(mode == .total ? "Gesamtbetrag in €" : "Preis in €/kWh", text: $amountText)
                        .keyboardType(.decimalPad)
                    if let amount {
                        let total = mode == .total ? amount : amount * session.gridEnergyKWh
                        LabeledContent("Gesamtkosten", value: String(format: "%.2f €", total))
                    } else {
                        Text("Bitte eine gültige Zahl ab 0 eingeben.").foregroundStyle(.orange)
                    }
                    Button("Kostenlos (0 €)") {
                        amountText = "0"
                    }
                    if store.canRememberTariff(for: session) {
                        Toggle("Tarif für diesen Standort merken", isOn: $rememberLocation)
                        if mode == .total {
                            Text("Gesamtbetrag ÷ geladene kWh wird als Standortpreis gespeichert. Enthaltene Pauschalen/Gebühren fließen dabei in den effektiven Preis ein.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Kein eindeutiger BMW-Ladeort vorhanden. Diese Kosten werden nur für den einzelnen Ladevorgang gespeichert.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    }
                }
                Section {
                    Text("Gesamtbetrag: Trage hier bei Bedarf auch Start-, Zeit- oder Blockiergebühren mit ein. Deine Eingabe bleibt bei BMW-Aktualisierungen erhalten.")
                    Text("Mit „Später“ bleibt die Schätzung bestehen. Du kannst den Betrag jederzeit im Ladeprotokoll ändern.")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Ladekosten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Später") { store.finishCostEditing(session: session, cost: nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        if useEstimate {
                            store.finishCostEditing(session: session,
                                cost: store.estimatedCost(for: session), rememberLocation: false)
                        } else if let amount {
                            store.finishCostEditing(session: session,
                                cost: ChargingCost(mode: mode, amount: amount, isEstimate: false), rememberLocation: rememberLocation)
                        }
                    }
                    .disabled(!useEstimate && (amount == nil || (mode == .perKWh && session.gridEnergyKWh <= 0)))
                }
            }
            .onAppear {
                if amountText.isEmpty {
                    let fallback = session.isDCFastCharge ? store.settings.dcPricePerKWh : store.settings.acPricePerKWh
                    amountText = String(format: "%.4f", fallback)
                }
            }
        }
    }
}
