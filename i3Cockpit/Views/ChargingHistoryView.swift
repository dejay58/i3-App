import SwiftUI
import Charts

struct ChargingHistoryView: View {
    @EnvironmentObject private var store: VehicleStore

    private var totalKWh: Double {
        store.chargingSessions.reduce(0.0) { $0 + $1.gridEnergyKWh }
    }

    private var totalCostEUR: Double {
        store.chargingSessions.reduce(0.0) { $0 + $1.calculatedCostEUR(using: store.settings) }
    }

    private var averagePricePerKWh: Double {
        guard totalKWh > 0 else { return store.settings.acPricePerKWh }
        return totalCostEUR / totalKWh
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    summaryKPIHeader

                    if !store.chargingSessions.isEmpty {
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
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Laden & Kosten")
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
                subtitle: "\(store.chargingSessions.count) Ladevorgänge",
                icon: "bolt.batteryblock.fill",
                tint: .cyan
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
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Swift Charts Balkendiagramm

    private var chargingBarChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Energie pro Ladung (kWh)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                HStack(spacing: 10) {
                    legendDot(color: .cyan, label: "AC Wallbox")
                    legendDot(color: .orange, label: "DC CCS")
                }
            }

            Chart(store.chargingSessions) { session in
                BarMark(
                    x: .value("Datum", session.startDate, unit: .day),
                    y: .value("kWh", session.gridEnergyKWh)
                )
                .foregroundStyle(session.isDCFastCharge ? Color.orange : Color.cyan)
                .cornerRadius(5)
            }
            .frame(height: 175)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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

            ForEach(store.chargingSessions) { item in
                let cost = item.calculatedCostEUR(using: store.settings)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(item.isDCFastCharge ? "DC" : "AC")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((item.isDCFastCharge ? Color.orange : Color.cyan).opacity(0.18), in: Capsule())
                                    .foregroundStyle(item.isDCFastCharge ? .orange : .cyan)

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
                                .foregroundStyle(.cyan)
                        }
                    }

                    Button {
                        store.costSessionToEdit = item
                    } label: {
                        Label(item.costOverride?.isEstimate == false ? "Kosten ändern" : "Kosten eintragen (bisher geschätzt)",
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
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }
}
