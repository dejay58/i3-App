import SwiftUI
import MapKit

struct StructuralCockpitView: View {
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.appTheme) private var theme
    @Binding var selection: Int
    @State private var showsDetails = false
    @State private var instrumentPage = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LastFetchStatusView(snapshot: store.snapshot)
                    notices
                    if store.cockpitDisplay.showQuota != false { quota }
                    if let snapshot = store.snapshot {
                        ChargingProgressNote(snapshot: snapshot)
                        if snapshot.chargingPowerPresentation(at: Date()) != nil {
                            ChargingPowerCard(snapshot: snapshot)
                        }
                        switch store.design {
                        case .vehicle: orbit(snapshot)
                        case .gauges: instruments(snapshot)
                        case .timeline: journey(snapshot)
                        case .minimal: minimal(snapshot)
                        default: mosaic(snapshot)
                        }
                    } else {
                        ContentUnavailableView("Noch keine Fahrzeugdaten", systemImage: "bolt.car",
                            description: Text("Verbinde BMW CarData unter Setup oder starte dort den Demo-Modus."))
                        Button("Setup öffnen") { selection = 3 }.buttonStyle(.borderedProminent)
                    }
                }.padding(20)
            }
            .background(theme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await store.refreshVehicleData() } } label: {
                        if store.isRefreshing { ProgressView() }
                        else { Image(systemName: "arrow.clockwise") }
                    }.buttonStyle(.borderless).accessibilityIdentifier("refreshVehicleData")
                        .disabled(store.isRefreshing || store.isScanningDiagnostics || store.isLoadingVehicles || store.isLoadingChargingHistory)
                        .accessibilityLabel("Fahrzeugdaten aktualisieren")
                }
            }
            .refreshable { await store.refreshVehicleData() }
            .sheet(isPresented: $showsDetails) {
                CockpitView(switchToSetupTab: { showsDetails = false; selection = 3 })
                    .safeAreaInset(edge: .top) {
                        HStack { Text("Alle Fahrzeugdetails").font(.headline); Spacer(); Button("Fertig") { showsDetails = false } }.padding()
                    }
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
        }
    }

    private var title: String {
        switch store.design {
        case .vehicle: return "Orbit · BMW i3"
        case .gauges: return "Focus · BMW i3"
        case .timeline: return "Journey · BMW i3"
        case .minimal: return "Pure · BMW i3"
        default: return "Mosaic · BMW i3"
        }
    }
    @ViewBuilder private var notices: some View {
        if store.unclassifiedTripsCount > 0 {
            Button { selection = 2 } label: {
                Label("\(store.unclassifiedTripsCount) Fahrt(en) noch zuordnen", systemImage: "car.badge.gearshape")
                    .font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }.buttonStyle(.bordered).accessibilityIdentifier("openUnclassifiedTrips")
        }
        if store.snapshot?.isDemoData == true {
            Label("Demo · keine Live-Fahrzeugdaten", systemImage: "sparkles").font(.caption).foregroundStyle(.orange)
        }
        if let banner = store.statusBannerMessage { Text(banner).font(.caption).foregroundStyle(.secondary) }
        if let error = store.errorMessage { Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red) }
    }
    private var quota: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Heute noch \(store.remainingDailyQuota) von 50 Abrufen").font(.subheadline.weight(.semibold)).monospacedDigit()
            ProgressView(value: Double(store.remainingDailyQuota), total: 50).tint(theme.accent)
            Text("Lokaler Zähler · UTC-Tag · Automatik 08–20 Uhr · BMW-Aufrufe je Aktualisierung können variieren")
                .font(.caption2).foregroundStyle(.secondary)
        }.padding(12).background(theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
    private func range(_ snapshot: VehicleSnapshot) -> Int {
        Int((snapshot.remainingEnergyKWh(using: store.settings) / max(5, store.rangeConsumption) * 100).rounded())
    }
    private func metric(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon).font(.title2).foregroundStyle(theme.accent)
            Text(value).font(.system(.title, design: .rounded).weight(.bold)).minimumScaleFactor(0.6).lineLimit(1)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, minHeight: 110, alignment: .leading).padding(16)
            .background(theme.card, in: RoundedRectangle(cornerRadius: 22))
    }
    private func sectionButton(_ text: String, icon: String, section: Int) -> some View {
        Button { selection = section } label: {
            HStack { Image(systemName: icon); Text(text); Spacer(); Image(systemName: "arrow.up.right") }
                .font(.headline).padding(18).frame(maxWidth: .infinity)
                .background(theme.card, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain)
    }
    private func detailsButton() -> some View {
        Button { showsDetails = true } label: { Label("Alle Fahrzeugdetails & Standort", systemImage: "slider.horizontal.3") }
            .buttonStyle(.bordered).frame(maxWidth: .infinity)
    }
    private var consumption: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(format: store.hasLastTripConsumption ? "Letzte nutzbare Fahrt ≈ %.1f kWh/100 km" : "Ersatzwert ≈ %.1f kWh/100 km", store.rangeConsumption))
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Kälte berücksichtigen", isOn: $store.settings.winterAdjustmentActive).font(.subheadline)
        }
    }
    private func freshness(_ snapshot: VehicleSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("App-Abruf: " + snapshot.fetchedAt.formatted(date: .abbreviated, time: .shortened))
            if let vehicleTime = snapshot.lastVehicleTimestamp {
                Text("Neuester BMW-Zeitstempel: " + vehicleTime.formatted(date: .abbreviated, time: .shortened))
            }
            Text("Einzelne BMW-Werte können älter sein. Reichweite ist eine Schätzung.")
        }.font(.caption2).foregroundStyle(.secondary)
    }

    // Asymmetric tile hierarchy with separate action cells.
    private func mosaic(_ snapshot: VehicleSnapshot) -> some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("DEIN NÄCHSTER WEG").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Text("\(range(snapshot))").font(.system(size: 66, weight: .bold, design: .rounded)).minimumScaleFactor(0.5).lineLimit(1)
                    Text("km · realistisch geschätzt").font(.caption)
                    consumption
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 28))
                VStack(spacing: 12) {
                    metric("Ladestand", value: "\(Int(snapshot.socPercent)) %", icon: "battery.75percent")
                    Button { showsDetails = true } label: { metric("Türen", value: snapshot.isLocked.map { $0 ? "Zu" : "Offen" } ?? "?", icon: "lock") }
                        .buttonStyle(.plain)
                }.frame(maxWidth: .infinity)
            }
            HStack(spacing: 12) {
                Button { selection = 2 } label: { metric("Fahrten im Archiv", value: "\(store.trips.count)", icon: "road.lanes") }.buttonStyle(.plain)
                Button { selection = 1 } label: { metric("Ladungen im Archiv", value: "\(store.chargingSessions.count)", icon: "bolt.fill") }.buttonStyle(.plain)
            }
            chargingStatus(snapshot)
            detailsButton()
            freshness(snapshot)
        }
    }

    // Vehicle illustration is deliberately schematic, not a false vehicle photo.
    private func orbit(_ snapshot: VehicleSnapshot) -> some View {
        VStack(spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(range(snapshot)) km").font(.system(size: 42, weight: .bold, design: .rounded)).minimumScaleFactor(0.5)
                Spacer()
                Text("\(Int(snapshot.socPercent)) %").font(.title2.monospacedDigit())
            }
            Text("Reichweite · geschätzt").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                Circle().stroke(theme.accent.opacity(0.13), lineWidth: 1).frame(width: 240, height: 240)
                Circle().trim(from: 0, to: CGFloat(max(0, min(100, snapshot.socPercent))) / 100)
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: 240, height: 240)
                carSilhouette
                VStack {
                    statePill("Verriegelung", value: snapshot.isLocked.map { $0 ? "Verschlossen" : "Unverschlossen" } ?? "Unbekannt")
                    Spacer()
                    HStack(alignment: .bottom) {
                        statePill("Türen", value: snapshot.allDoorsClosed.map { $0 ? "Geschlossen" : "Offen" } ?? "Unbekannt")
                        Spacer(minLength: 4)
                        statePill("Fenster", value: snapshot.allWindowsClosed.map { $0 ? "Geschlossen" : "Offen" } ?? "Unbekannt")
                    }
                }
            }.frame(height: 330)
            Text("Schematische Darstellung · Zustände laut BMW").font(.caption2).foregroundStyle(.secondary)
            chargingStatus(snapshot)
            consumption
            Button { showsDetails = true } label: {
                VStack(spacing: 8) { Capsule().frame(width: 36, height: 4); Text("Fahrzeugdetails öffnen").font(.headline) }.frame(maxWidth: .infinity).padding(18)
            }.background(theme.card, in: RoundedRectangle(cornerRadius: 24))
            freshness(snapshot)
        }
    }
    private var carSilhouette: some View {
        ZStack {
            HStack(spacing: 82) {
                VStack { Capsule().frame(width: 13, height: 42); Spacer(); Capsule().frame(width: 13, height: 42) }
                VStack { Capsule().frame(width: 13, height: 42); Spacer(); Capsule().frame(width: 13, height: 42) }
            }.foregroundStyle(Color.primary.opacity(0.7)).frame(width: 108, height: 164)
            RoundedRectangle(cornerRadius: 38).fill(theme.card).frame(width: 100, height: 205)
                .overlay(RoundedRectangle(cornerRadius: 38).stroke(theme.accent.opacity(0.7), lineWidth: 2))
            VStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 12).fill(theme.accent.opacity(0.3)).frame(width: 76, height: 42)
                Text("i3").font(.title2.weight(.bold))
                RoundedRectangle(cornerRadius: 10).fill(theme.accent.opacity(0.18)).frame(width: 70, height: 34)
            }
        }.accessibilityLabel("Schematischer BMW i3")
    }
    private func statePill(_ title: String, value: String) -> some View {
        VStack(spacing: 4) { Text(title).font(.caption2).foregroundStyle(.secondary); Text(value).font(.caption.weight(.semibold)) }
            .padding(10).background(theme.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func instruments(_ snapshot: VehicleSnapshot) -> some View {
        VStack(spacing: 20) {
            Text("INSTRUMENTE / \(instrumentPage + 1) VON 3").font(.caption.monospaced()).foregroundStyle(.secondary)
            TabView(selection: $instrumentPage) {
                instrument(value: "\(range(snapshot))", unit: "KM REICHWEITE · GESCHÄTZT", symbol: "speedometer").tag(0)
                instrument(value: "\(Int(snapshot.socPercent))", unit: "PROZENT LADESTAND", symbol: "battery.75percent").tag(1)
                VStack(spacing: 24) {
                    Image(systemName: "lock.shield").font(.system(size: 42)).foregroundStyle(theme.accent)
                    statePill("Verriegelung", value: snapshot.isLocked.map { $0 ? "Verschlossen" : "Unverschlossen" } ?? "Unbekannt")
                    statePill("Türen / Klappen", value: snapshot.allDoorsClosed.map { $0 ? "Geschlossen" : "Offen" } ?? "Unbekannt")
                    statePill("Fenster", value: snapshot.allWindowsClosed.map { $0 ? "Geschlossen" : "Offen" } ?? "Unbekannt")
                }.tag(2)
            }.tabViewStyle(.page(indexDisplayMode: .never)).frame(height: 340)
            HStack {
                Button { instrumentPage = max(0, instrumentPage - 1) } label: { Image(systemName: "chevron.left") }.disabled(instrumentPage == 0)
                Spacer()
                Text("Wischen: Reichweite · Akku · Türen").font(.caption2)
                Spacer()
                Button { instrumentPage = min(2, instrumentPage + 1) } label: { Image(systemName: "chevron.right") }.disabled(instrumentPage == 2)
            }
            chargingStatus(snapshot)
            consumption
            detailsButton()
            freshness(snapshot)
        }
    }
    private func instrument(value: String, unit: String, symbol: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(theme.accent)
            Text(value).font(.system(size: 88, weight: .light, design: .monospaced)).minimumScaleFactor(0.4).lineLimit(1)
            Text(unit).font(.caption.monospaced()).foregroundStyle(.secondary)
            Rectangle().fill(theme.accent).frame(height: 2)
        }.padding(12)
    }

    private func journey(_ snapshot: VehicleSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Text("\(Int(snapshot.socPercent)) %"); Spacer(); Text("≈ \(range(snapshot)) km"); Spacer(); Button("Details") { showsDetails = true } }
                .font(.headline).padding(16).background(theme.card, in: RoundedRectangle(cornerRadius: 16))
            Text("DEIN VERLAUF").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text("Nur lokal erfasste BMW-Einträge. Fahrten und Ladevorgänge können fehlen.").font(.caption).foregroundStyle(.secondary)
            if timelineEvents.isEmpty { Text("Noch keine Fahrten oder Ladungen gespeichert.").foregroundStyle(.secondary) }
            ForEach(timelineEvents) { event in timelineRow(event) }
            sectionButton("Vollständiges Fahrtenbuch", icon: "road.lanes", section: 2)
            sectionButton("Laden & Kosten", icon: "bolt.fill", section: 1)
            consumption
            freshness(snapshot)
        }
    }
    private struct JourneyEvent: Identifiable {
        let id: String
        let date: Date
        let title: String
        let detail: String
        let trip: RecordedTrip?
        var isTrip: Bool { trip != nil }
    }
    private var timelineEvents: [JourneyEvent] {
        let trips = store.trips.map { trip in
            JourneyEvent(id: "trip-" + trip.id.uuidString, date: trip.startTime,
                title: TripNaming.clean(trip.customName) ?? TripRouteSummary.make(entries: [trip], places: store.namedPlaces)?.text ?? "Fahrt",
                detail: String(format: "%.1f km · %@", trip.distanceKm, trip.category.title), trip: trip)
        }
        let charges = store.chargingSessions.map { charge in
            JourneyEvent(id: "charge-" + charge.costKey, date: charge.startDate, title: "Ladevorgang",
                detail: String(format: "%.1f kWh · Kosten im Bereich Laden", charge.gridEnergyKWh), trip: nil)
        }
        return Array((trips + charges).sorted { $0.date > $1.date }.prefix(20))
    }
    private func timelineRow(_ event: JourneyEvent) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Image(systemName: event.isTrip ? "car.side.fill" : "bolt.fill").foregroundStyle(theme.accent).frame(width: 28, height: 30)
                Rectangle().fill(theme.accent.opacity(0.2)).frame(width: 2, height: 65)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text(event.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                Text(event.title).font(.headline)
                Text(event.detail).font(.subheadline)
                if let trip = event.trip, let vin = store.cachedVIN {
                    NavigationLink("Fahrt ansehen & zuordnen") { NotificationTripDetailView(target: TripNotificationTarget(tripID: trip.id, vin: vin)) }
                } else { Button("Laden & Kosten öffnen") { selection = 1 } }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.card, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private func minimal(_ snapshot: VehicleSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Bereit, wenn du es bist.").font(.title3).foregroundStyle(.secondary).padding(.top, 24)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(range(snapshot))").font(.system(size: 108, weight: .ultraLight, design: .rounded)).minimumScaleFactor(0.4).lineLimit(1)
                Text("Kilometer · geschätzt").font(.title3).foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                ProgressView(value: max(0, min(100, snapshot.socPercent)), total: 100).tint(theme.accent)
                Text("\(Int(snapshot.socPercent)) %").font(.headline.monospacedDigit())
            }
            consumption
            Divider()
            chargingStatus(snapshot)
            sectionButton("Fahrtenbuch", icon: "road.lanes", section: 2)
            sectionButton("Laden & Kosten", icon: "bolt.fill", section: 1)
            detailsButton()
            freshness(snapshot)
        }
    }
    private func chargingStatus(_ snapshot: VehicleSnapshot) -> some View {
        HStack {
            Label(snapshot.chargingState.titleDE, systemImage: snapshot.chargingState.sfSymbol)
            Spacer()
        }.font(.subheadline).padding(14).background(theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}
