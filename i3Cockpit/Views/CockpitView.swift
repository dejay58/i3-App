import SwiftUI
import MapKit
import UIKit

struct CockpitView: View {
    @EnvironmentObject private var store: VehicleStore
    @Environment(\.openURL) private var openURL
    let switchToSetupTab: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let banner = store.statusBannerMessage {
                        infoBanner(text: banner, isDemo: store.snapshot?.isDemoData == true)
                    }

                    if let error = store.errorMessage {
                        errorBanner(text: error)
                    }

                    if let snap = store.snapshot {
                        vehicleHeaderCard(snap)
                        socAndRangeHeroCard(snap)
                        statusGrid(snap)

                        if let lat = snap.latitude, let lon = snap.longitude {
                            locationMapCard(latitude: lat, longitude: lon, altitude: snap.altitudeM)
                        }

                        remoteClimateShortcutCard(snap)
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
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("i3 Cockpit")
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
                .foregroundStyle(store.isConnectedToBMW ? .cyan : .orange)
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

    // MARK: - Banner

    private func infoBanner(text: String, isDemo: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: isDemo ? "wand.and.stars" : "checkmark.seal.fill")
                .foregroundStyle(isDemo ? .orange : .cyan)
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
                .tint(.cyan)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Fahrzeug-Kopfbereich

    private func vehicleHeaderCard(_ snap: VehicleSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(snap.modelLabel)
                        .font(.title3.weight(.bold))

                    if let color = snap.colorLabel, !color.isEmpty {
                        Text(color)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 8) {
                        Text(snap.isDemoData ? "DEMO-FIN" : Self.maskedVIN(snap.vin))
                            .font(.caption2.monospaced())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.cyan.opacity(0.15), in: Capsule())
                            .foregroundStyle(.cyan)

                        if let ts = snap.lastVehicleTimestamp {
                            Text("Auto: \(ts.formatted(.relative(presentation: .named)))")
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
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.cyan.opacity(0.22), Color.blue.opacity(0.12)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 84, height: 60)
                        Image(systemName: "bolt.car.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.cyan)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Hero Card: Akkustand, Ladestatus & Echte Reichweite vs. BMW-Kombi

    private func socAndRangeHeroCard(_ snap: VehicleSnapshot) -> some View {
        let realRange = snap.estimatedRealRangeKm(using: store.settings)
        let remainingKWh = snap.remainingEnergyKWh(using: store.settings)
        let progress = max(0.0, min(1.0, snap.socPercent / 100.0))

        return VStack(spacing: 18) {
            HStack(spacing: 20) {
                // Kreisförmige SoC-Anzeige im BMW-i-Stil
                ZStack {
                    Circle()
                        .stroke(Color.cyan.opacity(0.16), lineWidth: 14)

                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            AngularGradient(
                                colors: [Color.blue, Color.cyan, Color.mint],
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
                            .foregroundStyle(.cyan)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(realRange)")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                            Text("km")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        Text(String(format: "Basis: %.1f kWh/100 km", store.settings.effectiveConsumptionKWhPer100Km))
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
                                .foregroundStyle(store.settings.winterAdjustmentActive ? .cyan : .secondary)
                        }
                        .toggleStyle(.button)
                        .buttonBorderShape(.capsule)
                        .tint(.cyan)
                    }
                }
            }

            // Ladestatus-Leiste
            HStack(spacing: 10) {
                Image(systemName: snap.chargingState.sfSymbol)
                    .foregroundStyle(snap.chargingState == .charging ? .green : .cyan)

                Text(snap.chargingState.titleDE)
                    .font(.subheadline.weight(.semibold))

                Spacer()

                if snap.chargingState == .charging {
                    if let kw = snap.chargingPowerKW {
                        Text(String(format: "%.1f kW", kw))
                            .font(.subheadline.monospacedDigit().weight(.bold))
                            .foregroundStyle(.green)
                    }
                    if let mins = snap.remainingChargingMinutes {
                        Text("· \(Self.formatMinutes(mins))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if let target = snap.targetSocPercent {
                    Text("Ziel: \(Int(target)) %")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                (snap.chargingState == .charging ? Color.green.opacity(0.14) : Color.cyan.opacity(0.10)),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .padding(18)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - 2x2 Status-Kacheln

    private func statusGrid(_ snap: VehicleSnapshot) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12)
        ]

        return LazyVGrid(columns: columns, spacing: 12) {
            // 1. Türen & Verriegelung
            statusTile(
                icon: (snap.isLocked == false || !snap.openItems.isEmpty) ? "lock.open.fill" : "lock.shield.fill",
                iconColor: (snap.isLocked == false || !snap.openItems.isEmpty) ? .orange : .green,
                title: "Sicherheit",
                primary: snap.openItems.first ?? (snap.isLocked == true ? "Verriegelt" : (snap.isLocked == false ? "Entriegelt" : "Geschlossen")),
                secondary: snap.allDoorsClosed ? "Klappen geschlossen" : snap.openItems.joined(separator: ", ")
            )

            // 2. Kilometerstand
            statusTile(
                icon: "speedometer",
                iconColor: .cyan,
                title: "Kilometerstand",
                primary: snap.odometerKm != nil ? "\(Self.formatInt(Int(snap.odometerKm ?? 0))) km" : "– km",
                secondary: store.settings.variant.displayName
            )

            // 3. Reifendruck / Reifendiagnose
            statusTile(
                icon: snap.tireStatusOK ? "dial.medium.fill" : "exclamationmark.tirepressure",
                iconColor: snap.tireStatusOK ? .cyan : .red,
                title: "Reifen",
                primary: tirePrimaryText(snap),
                secondary: snap.tireSummary ?? "Soll i3: ~2,3 / 2,8 bar"
            )

            // 4. REx-Tank oder Lade-Einstellung
            if store.settings.variant.hasRangeExtender {
                statusTile(
                    icon: "fuelpump.fill",
                    iconColor: .orange,
                    title: "Range Extender",
                    primary: snap.rexFuelPercent != nil ? "\(Int(snap.rexFuelPercent ?? 0)) % Benzin" : "9,0 L Tank",
                    secondary: snap.rexRangeKm != nil ? "+\(Int(snap.rexRangeKm ?? 0)) km REx" : "REx-Profil aktiv"
                )
            } else {
                statusTile(
                    icon: "bolt.badge.clock.fill",
                    iconColor: .mint,
                    title: "Lade-Setup",
                    primary: snap.targetSocPercent != nil ? "Ladeziel \(Int(snap.targetSocPercent ?? 100)) %" : "Max. 11 kW AC",
                    secondary: snap.acCurrentLimitA != nil ? "AC-Limit: \(Int(snap.acCurrentLimitA ?? 16)) A" : "CCS bis \(store.settings.variant.maxDCPowerKW) kW DC"
                )
            }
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
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                    .tint(.cyan)
            }
            .frame(height: 175)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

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
            .tint(.cyan)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Vorklimatisierung Shortcut (MyBMW Deep-Link)

    private func remoteClimateShortcutCard(_ snap: VehicleSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Standklimatisierung & Fernbefehle", systemImage: "fanblades.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let pre = snap.preconditioningText, !pre.isEmpty {
                    Text(pre)
                        .font(.caption2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.cyan.opacity(0.14), in: Capsule())
                }
            }

            Text("Hinweis: Die offizielle BMW CarData Schnittstelle ist gesetzlich rein lesend. Zum Starten der Standheizung/Kühlung aus der Ferne kannst du hier direkt zur MyBMW-App springen.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                if let myBmwURL = URL(string: "mybmw://"), UIApplication.shared.canOpenURL(myBmwURL) {
                    openURL(myBmwURL)
                } else if let appStoreURL = URL(string: "https://apps.apple.com/at/app/my-bmw/id1519034860") {
                    openURL(appStoreURL)
                }
            } label: {
                Label("Zur Klimasteuerung in MyBMW wechseln", systemImage: "arrow.up.forward.app.fill")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(.secondary)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Formatierungshelfer

    private func tirePrimaryText(_ snap: VehicleSnapshot) -> String {
        if let fl = snap.tirePressuresBar["VL"], let rl = snap.tirePressuresBar["HL"] {
            return String(format: "V %.1f · H %.1f bar", fl, rl)
        }
        return snap.tireStatusOK ? "Reifenstatus OK" : "Reifen prüfen"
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
