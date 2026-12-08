import SwiftUI
import Charts

struct ChargingHistoryView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore

    @State private var period: ChargePeriod = .month30
    @State private var lineChart = false
    @State private var showCosts = false
    private var filteredSessions: [ChargingSessionItem] {
        let now = Date(), start = period.start(now: Date())
        return store.chargingSessions.filter { $0.startDate >= start && $0.startDate <= now }
    }
    private struct ChartBucket: Identifiable {
        let date: Date
        var kWh: Double
        var euros: Double
        var id: Date { date }
    }
    private var chartBuckets: [ChartBucket] {
        var values: [Date: ChartBucket] = [:]
        for session in filteredSessions {
            let date = Calendar.current.dateInterval(of: period == .day ? .hour : .day, for: session.startDate)?.start ?? session.startDate
            var value = values[date] ?? ChartBucket(date: date, kWh: 0, euros: 0)
            value.kWh += session.gridEnergyKWh
            value.euros += session.calculatedCostEUR(using: store.settings)
            values[date] = value
        }
        return values.values.sorted { $0.date < $1.date }
    }

    private var totalKWh: Double {
        filteredSessions.reduce(0.0) { $0 + $1.gridEnergyKWh }
    }

    private var totalCostEUR: Double {
        filteredSessions.reduce(0.0) { $0 + $1.calculatedCostEUR(using: store.settings) }
    }

    private var averagePricePerKWh: Double {
        guard totalKWh > 0 else { return store.settings.acPricePerKWh }
        return totalCostEUR / totalKWh
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let snapshot = store.snapshot, snapshot.chargingState == .charging {
                        ChargingProgressNote(snapshot: snapshot)
                        if snapshot.chargingPowerPresentation(at: Date()) != nil { ChargingPowerCard(snapshot: snapshot) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Zeitraum", selection: $period) {
                            ForEach(ChargePeriod.allCases) { Text($0.title).tag($0) }
                        }
                        Text("Nur tatsächlich gespeicherte Ladungen; der Zeitraum kann unvollständig sein. Die Jahresansicht nutzt lokal angesammelte Daten, nicht eine nachgewiesene vollständige BMW-Jahreshistorie.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    summaryKPIHeader

                    if !filteredSessions.isEmpty {
                        chargingBarChartCard
                        sessionsListSection
                    } else {
                        ContentUnavailableView(
                            "Keine Ladevorgänge im Zeitraum",
                            systemImage: "bolt.slash",
                            description: Text("Ziehe nach unten oder tippe oben rechts auf Aktualisieren, um die letzten 30 Tage von BMW CarData abzurufen.")
                        )
                        .padding(.top, 28)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(theme.background)
            .scrollContentBackground(.hidden).background(theme.background).navigationTitle("Laden & Kosten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await store.loadChargingHistory()
                        }
                    } label: {
                        if store.isLoadingChargingHistory {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(store.isLoadingChargingHistory || !store.isConnectedToBMW)
                }
            }
            .refreshable {
                if store.isConnectedToBMW {
                    await store.loadChargingHistory()
                }
            }
        }
    }

    // MARK: - KPI Übersicht

    private var summaryKPIHeader: some View {
        let columns = [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12)
        ]

        return LazyVGrid(columns: columns, spacing: 12) {
            kpiCard(
                title: "Geladene Energie",
                value: String(format: "%.1f kWh", totalKWh),
                subtitle: "\(filteredSessions.count) Ladevorgänge",
                icon: "bolt.batteryblock.fill",
                tint: theme.accent
            )

            kpiCard(
                title: "Ladekosten",
                value: String(format: "%.2f €", totalCostEUR),
                subtitle: String(format: "Ø %.2f €/kWh", averagePricePerKWh),
                icon: "eurosign.circle.fill",
                tint: .mint
            )
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
    }

    // MARK: - Swift Charts Balkendiagramm

    private var chargingBarChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Kennzahl", selection: $showCosts) {
                Text("Energie (kWh)").tag(false)
                Text("Kosten (€)").tag(true)
            }.pickerStyle(.segmented)
            Picker("Diagramm", selection: $lineChart) {
                Text("Balken").tag(false)
                Text("Linie").tag(true)
            }.pickerStyle(.segmented)
            Chart(chartBuckets) { bucket in
                if lineChart {
                    LineMark(x: .value("Zeit", bucket.date), y: .value(showCosts ? "Euro" : "kWh", showCosts ? bucket.euros : bucket.kWh))
                        .foregroundStyle(theme.accent).interpolationMethod(.linear)
                    PointMark(x: .value("Zeit", bucket.date), y: .value(showCosts ? "Euro" : "kWh", showCosts ? bucket.euros : bucket.kWh))
                        .foregroundStyle(theme.accent)
                } else {
                    BarMark(x: .value("Zeit", bucket.date), y: .value(showCosts ? "Euro" : "kWh", showCosts ? bucket.euros : bucket.kWh))
                        .foregroundStyle(theme.accent).cornerRadius(4)
                }
            }.frame(height: 190)
            Text("Nur erfasste Zeitpunkte. Linien verbinden vorhandene Werte; sie belegen keine lückenlose Historie. Kosten können Schätzwerte enthalten.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius))
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Detailliste aller Ladevorgänge

    private var sessionsListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Einzelne Ladevorgänge")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 4)

            ForEach(filteredSessions) { item in
                let cost = item.calculatedCostEUR(using: store.settings)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(item.isDCFastCharge ? "DC" : "AC")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((item.isDCFastCharge ? Color.orange : theme.accent).opacity(0.18), in: Capsule())
                                    .foregroundStyle(item.isDCFastCharge ? .orange : theme.accent)

                                Text(item.locationTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }

                            Text(item.startDate.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(String(format: "%.2f €", cost))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                            Text(String(format: "%.1f kWh", item.gridEnergyKWh))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(theme.accent)
                        }
                    }

                    Button {
                        store.costSessionToEdit = item
                    } label: {
                        Label(item.costOverride?.isEstimate == false ? "Kosten ändern" : "Schätzung prüfen / Kosten ändern",
                              systemImage: "pencil.circle")
                            .font(.caption)
                    }
                    .disabled(store.isLoadingChargingHistory || store.isRefreshing)

                    Divider()

                    HStack(spacing: 14) {
                        Label("\(item.startSoc) % → \(item.endSoc) %", systemImage: "battery.75percent")
                        if let kw = item.peakOrAvgPowerKW {
                            Label(String(format: "Ø %.1f kW", kw), systemImage: "bolt.fill")
                        }
                        Spacer()
                        Text("\(item.durationMinutes) Min.")
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                }
                .padding(14)
                .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
            }
        }
    }
}
