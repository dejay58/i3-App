import SwiftUI
import MapKit
import UIKit

struct CockpitView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.openURL) private var openURL
    let switchToSetupTab: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    LastFetchStatusView(snapshot: store.snapshot)
                    if store.unclassifiedTripsCount > 0 {
                        NavigationLink { TripLogView() } label: {
                            Label("\(store.unclassifiedTripsCount) Fahrt(en) noch zuordnen", systemImage: "car.badge.gearshape")
                                .font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        }.buttonStyle(.bordered)
                    }
                    if let banner = store.statusBannerMessage {
                        infoBanner(text: banner, isDemo: store.snapshot?.isDemoData == true)
                    }

                    if let error = store.errorMessage {
                        errorBanner(text: error)
                    }

                    if store.isConnectedToBMW && store.cockpitDisplay.showQuota != false { dailyQuotaCard }
                    if let snap = store.snapshot {
                        vehicleHeaderCard(snap)
                        ChargingProgressNote(snapshot: snap)
                        if snap.chargingPowerPresentation(at: Date()) != nil {
                            ChargingPowerCard(snapshot: snap)
                        }
                        if store.design == .classic { socAndRangeHeroCard(snap) }
                        else { alternativeHero(snap) }
                        statusGrid(snap)

                        if let lat = snap.latitude, let lon = snap.longitude {
                            locationMapCard(latitude: lat, longitude: lon, altitude: snap.altitudeM)
                        }


                    } else {
                        ContentUnavailableView(
                            "Noch keine Fahrzeugdaten",
                            systemImage: "bolt.car",
                            description: Text("Verbinde deine BMW CarData Client-ID im Tab „Setup“ oder starte den Demo-Modus.")
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(theme.background)
            .scrollContentBackground(.hidden).background(theme.background).navigationTitle("i3 Cockpit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    quotaBadge
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await store.refreshVehicleData()
                        }
                    } label: {
                        if store.isRefreshing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(store.isRefreshing)
                }
            }
            .refreshable {
                await store.refreshVehicleData()
            }
        }
    }

    // MARK: - Quota-Pill in der Navigationsleiste

    private var quotaBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: store.isConnectedToBMW ? "antenna.radiowaves.left.and.right" : "sparkles")
                .font(.caption2)
                .foregroundStyle(store.isConnectedToBMW ? theme.accent : .orange)
            if store.isConnectedToBMW {
                Text("\(store.remainingDailyQuota)/50 frei")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else {
                Text("Demo")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var dailyQuotaCard: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Label("Heute noch", systemImage: "antenna.radiowaves.left.and.right")
                    Spacer()
                    Text("\(store.remainingDailyQuota) von 50 Abrufen").fontWeight(.bold).monospacedDigit()
                }
                ProgressView(value: Double(store.remainingDailyQuota), total: 50).tint(theme.accent)
                Text("Automatisch 08–20 Uhr · mindestens 30 Min. Abstand")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Lokaler Zähler dieser App · BMW-Kontingent nach UTC-Tag")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Hintergrund: frühestens stündlich, Ausführung durch iOS nicht garantiert.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding(14)
                .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius))
        }
    }

    private func alternativeHero(_ snap: VehicleSnapshot) -> some View {
        let range = Int((snap.remainingEnergyKWh(using: store.settings) / max(5, store.rangeConsumption) * 100).rounded())
        return VStack(alignment: .leading, spacing: 18) {
            Text(store.design == .paper ? "Bereit für den nächsten Weg." : "ENERGY / RANGE")
                .font(store.design == .paper ? .system(.title2, design: .serif) : .system(.headline, design: .monospaced))
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int(snap.socPercent)) %").font(.system(size: 48, weight: .bold, design: store.design == .paper ? .serif : .monospaced))
                Spacer()
                VStack(alignment: .trailing) {
                    Text("\(range) km").font(.system(size: 30, weight: .semibold, design: .monospaced))
                    Text("realistisch · geschätzt").font(.caption)
                }
            }
            ProgressView(value: max(0, min(100, snap.socPercent)), total: 100).scaleEffect(y: store.design == .instrument ? 3 : 1)
            HStack {
                Label(snap.chargingState.titleDE, systemImage: snap.chargingState.sfSymbol)
                Spacer()
                Toggle(isOn: $store.settings.winterAdjustmentActive) { Image(systemName: "snowflake") }.toggleStyle(.button)
            }.font(.caption)
            HStack {
                Text(String(format: store.hasLastTripConsumption ? "Letzte Fahrt ≈ %.1f kWh/100 km" : "Ersatzwert: %.1f kWh/100 km", store.rangeConsumption))
                Spacer()
                if let kombi = snap.kombiRangeKm { Text("BMW: \(Int(kombi)) km") }
            }.font(.caption2).foregroundStyle(.secondary)
            if snap.chargingState == .charging {
                HStack {
                    if let minutes = snap.remainingChargingMinutes { Text("Noch " + Self.formatMinutes(minutes)) }
                }.font(.subheadline)
            }
        }.padding(22)
            .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius))
    }

    // MARK: - Banner

    private func infoBanner(text: String, isDemo: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: isDemo ? "wand.and.stars" : "checkmark.seal.fill")
                .foregroundStyle(isDemo ? .orange : theme.accent)
                .font(.title3)

            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if isDemo {
                Button("Koppeln") {
                    switchToSetupTab()
                }
                .font(.footnote.weight(.bold))
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
            }
        }
        .padding(12)
        .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
    }

    private func errorBanner(text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
    }

    // MARK: - Fahrzeug-Kopfbereich

    private func vehicleHeaderCard(_ snap: VehicleSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("BMW i3")
                        .font(.title3.weight(.bold))


                    HStack(spacing: 8) {
                        Text(snap.isDemoData ? "DEMO-FIN" : Self.maskedVIN(snap.vin))
                            .font(.caption2.monospaced())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(theme.accent.opacity(0.15), in: Capsule())
                            .foregroundStyle(theme.accent)

                        if let ts = snap.lastVehicleTimestamp {
                            Text("Neuester Feldwert: \(ts.formatted(.relative(presentation: .named)))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()

                if let uiImage = store.vehicleImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 118, height: 70)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [theme.accent.opacity(0.22), theme.secondaryAccent.opacity(0.12)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 84, height: 60)
                        Image(systemName: "bolt.car.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(theme.accent)
                    }
                }
            }
        }
        .padding(16)
        .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
    }

    // MARK: - Hero Card: Akkustand, Ladestatus & Echte Reichweite vs. BMW-Kombi

    private func socAndRangeHeroCard(_ snap: VehicleSnapshot) -> some View {
        let realRange = Int((snap.remainingEnergyKWh(using: store.settings) / max(5, store.rangeConsumption) * 100).rounded())
        let remainingKWh = snap.remainingEnergyKWh(using: store.settings)
        let progress = max(0.0, min(1.0, snap.socPercent / 100.0))

        return VStack(spacing: 18) {
            HStack(spacing: 20) {
                // Kreisförmige SoC-Anzeige im BMW-i-Stil
                ZStack {
                    Circle()
                        .stroke(theme.accent.opacity(0.16), lineWidth: 14)

                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            AngularGradient(
                                colors: [theme.secondaryAccent, theme.accent, Color.mint],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 14, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.5), value: progress)

                    VStack(spacing: 2) {
                        Text("\(Int(snap.socPercent.rounded())) %")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                        Text(String(format: "%.1f kWh", remainingKWh))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 132, height: 132)

                // Reichweiten-Vergleich (Ehrlich vs. BMW Kombi)
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("REALISTISCHE REICHWEITE")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(theme.accent)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(realRange)")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                            Text("km")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        Text(String(format: store.hasLastTripConsumption ? "Letzte Fahrt ≈ %.1f kWh/100 km" : "Ersatzwert: %.1f kWh/100 km", store.rangeConsumption))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("BMW Tacho-Anzeige")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let kombi = snap.kombiRangeKm {
                                Text("\(Int(kombi.rounded())) km")
                                    .font(.subheadline.weight(.semibold))
                            } else {
                                Text("– km")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        Toggle(isOn: $store.settings.winterAdjustmentActive) {
                            Image(systemName: "snowflake")
                                .font(.subheadline)
                                .foregroundStyle(store.settings.winterAdjustmentActive ? theme.accent : .secondary)
                        }
                        .toggleStyle(.button)
                        .buttonBorderShape(.capsule)
                        .tint(theme.accent)
                    }
                }
            }

            // Ladestatus-Leiste
            HStack(spacing: 10) {
                Image(systemName: snap.chargingState.sfSymbol)
                    .foregroundStyle(snap.chargingState == .charging ? .green : theme.accent)

                Text(snap.chargingState.titleDE)
                    .font(.subheadline.weight(.semibold))

                Spacer()

                if snap.chargingState == .charging {
                    if let mins = snap.remainingChargingMinutes {
                        Text("· \(Self.formatMinutes(mins))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                (snap.chargingState == .charging ? Color.green.opacity(0.14) : theme.accent.opacity(0.10)),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .padding(18)
        .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
    }

    // MARK: - 2x2 Status-Kacheln

    private func statusGrid(_ snap: VehicleSnapshot) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            statusTile(icon: snap.isLocked == true ? "lock.fill" : "lock.open.fill",
                iconColor: snap.isLocked == true ? .green : .orange, title: "Türen",
                primary: snap.isLocked.map { $0 ? "Verschlossen" : "Unverschlossen" } ?? "Verriegelung unbekannt",
                secondary: [snap.allDoorsClosed.map { $0 ? "Türen geschlossen" : "Tür/Klappe offen" } ?? "Türstatus unbekannt",
                    snap.allWindowsClosed.map { $0 ? "Fenster geschlossen" : "Fenster offen" } ?? "Fensterstatus unbekannt"].joined(separator: " · "))
            statusTile(icon: "speedometer", iconColor: theme.accent, title: "Kilometerstand",
                primary: snap.odometerKm.map { "\(Self.formatInt(Int($0))) km" } ?? "Nicht geliefert", secondary: "BMW i3")
        }
    }

    private func statusTile(icon: String, iconColor: Color, title: String, primary: String, secondary: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(iconColor)
                    .font(.headline)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            Text(primary)
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(secondary)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
    }

    // MARK: - Standort-Karte (MapKit)

    private func locationMapCard(latitude: Double, longitude: Double, altitude: Double?) -> some View {
        let coord = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let position = MapCameraPosition.region(
            MKCoordinateRegion(
                center: coord,
                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
            )
        )

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Fahrzeugstandort", systemImage: "location.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let alt = altitude {
                    Text("\(Int(alt.rounded())) m Seehöhe")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Map(initialPosition: position) {
                Marker("Mein BMW i3", systemImage: "bolt.car.fill", coordinate: coord)
                    .tint(theme.accent)
            }
            .frame(height: 175)
            .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))

            Button {
                if let mapsURL = URL(string: "http://maps.apple.com/?daddr=\(latitude),\(longitude)&dirflg=w") {
                    openURL(mapsURL)
                }
            } label: {
                Label("Fußweg zum i3 in Apple Karten öffnen", systemImage: "figure.walk")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(theme.accent)
        }
        .padding(16)
        .background(theme.card, in: RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
    }

    private static func maskedVIN(_ vin: String) -> String {
        guard vin.count > 7 else { return vin }
        let suffix = vin.suffix(7)
        return "…\(suffix)"
    }

    private static func formatMinutes(_ totalMinutes: Int) -> String {
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        if h > 0 {
            return "\(h) Std. \(m) Min."
        }
        return "\(m) Min."
    }

    private static func formatInt(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "de_AT")
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
