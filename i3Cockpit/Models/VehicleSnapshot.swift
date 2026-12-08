import Foundation

enum ChargingState: String, Codable {
    case charging = "CHARGING"
    case pluggedIdle = "PLUGGED_IDLE"
    case complete = "COMPLETE"
    case unplugged = "UNPLUGGED"
    case error = "ERROR"
    case unknown = "UNKNOWN"

    var titleDE: String {
        switch self {
        case .charging: return "Lädt aktiv"
        case .pluggedIdle: return "Angesteckt (Pausiert)"
        case .complete: return "Ladung beendet"
        case .unplugged: return "Nicht angesteckt"
        case .error: return "Ladefehler"
        case .unknown: return "Status unbekannt"
        }
    }

    var sfSymbol: String {
        switch self {
        case .charging: return "bolt.fill"
        case .pluggedIdle: return "powerplug.fill"
        case .complete: return "checkmark.circle.fill"
        case .unplugged: return "powerplug"
        case .error: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }
}

struct RawDescriptorItem: Codable, Identifiable, Equatable {
    let key: String
    let value: String
    let unit: String?
    let timestamp: Date?

    var id: String { key }
}

struct VehicleSnapshot: Codable, Equatable {
    var vin: String
    var modelLabel: String
    var colorLabel: String?
    var constructionDate: String?
    var headUnit: String?
    var isDemoData: Bool

    // Batterie & Antrieb
    var socPercent: Double
    var targetSocPercent: Double?
    var kombiRangeKm: Double?
    var odometerKm: Double?

    // Laden
    var chargingState: ChargingState
    var isPluggedIn: Bool
    var chargingPowerKW: Double?
    var remainingChargingMinutes: Int?
    var acCurrentLimitA: Double?

    // Position
    var latitude: Double?
    var longitude: Double?
    var altitudeM: Double?

    // Karosserie & Sicherheit
    var isLocked: Bool?
    var lockRawText: String?
    var allDoorsClosed: Bool?
    var allWindowsClosed: Bool?
    var openItems: [String]

    // Reifen & 12V / REx
    var tirePressuresBar: [String: Double]
    var tireSummary: String?
    var tireStatusOK: Bool
    var rexFuelPercent: Double?
    var rexRangeKm: Double?
    var preconditioningText: String?

    // Zeitstempel & Diagnose
    var lastVehicleTimestamp: Date?
    var fetchedAt: Date
    var rawDescriptors: [RawDescriptorItem]

    var estimatedChargingPower: EstimatedChargingPower? = nil
    var powerReceivedInLastResponse: Bool? = nil

    var measuredChargingSoC: SoCReading? {
        // A newer charging forecast must not mask a real measured SoC source.
        let keys = Array(SoCResolver.sources.prefix(2))
        let candidates = rawDescriptors.filter { keys.contains($0.key) }.compactMap { item -> SoCReading? in
            let entry = TelematicDataEntryDto(value: FlexibleString(item.value), unit: item.unit,
                timestamp: item.timestamp.map { ISO8601DateParser.formatPreciseUTC($0) })
            guard let value = entry.doubleValue, value.isFinite, (0...100).contains(value), let time = entry.parsedDate else { return nil }
            return SoCReading(percent: value, timestamp: time, source: item.key)
        }
        return candidates.sorted {
            if $0.timestamp != $1.timestamp { return ($0.timestamp ?? .distantPast) > ($1.timestamp ?? .distantPast) }
            return (keys.firstIndex(of: $0.source) ?? 99) < (keys.firstIndex(of: $1.source) ?? 99)
        }.first
    }
    func chargingPowerSample(capacityKWh: Double) -> ChargingPowerSample? {
        guard !isDemoData, chargingState == .charging, let soc = measuredChargingSoC, let time = soc.timestamp,
              let statusTime = rawDescriptors.first(where: { $0.key == "vehicle.drivetrain.electricEngine.charging.status" })?.timestamp,
              abs(statusTime.timeIntervalSince(time)) <= 10 * 60 else { return nil }
        return ChargingPowerSample(percent: soc.percent, timestamp: time, capacityKWh: capacityKWh,
            source: soc.source, odometerKm: odometerKm)
    }
    var chargingPowerAvailabilityReason: String {
        guard chargingState == .charging else { return "not_charging" }
        if powerReceivedInLastResponse != false && resolvedChargingPower != nil { return "measured_power" }
        if estimatedChargingPower != nil { return "estimate_stored" }
        guard measuredChargingSoC != nil else { return "no_measured_soc" }
        guard chargingPowerSample(capacityKWh: 37.9) != nil else { return "unsynchronized_soc" }
        return "awaiting_soc_increase"
    }
    func chargingPowerPresentation(at date: Date) -> ChargingPowerPresentation? {
        ChargingPowerPresentation.resolve(isCharging: chargingState == .charging,
            measured: powerReceivedInLastResponse == false ? nil : resolvedChargingPower,
            estimate: estimatedChargingPower, now: date)
    }
    var chargingCompletion: ChargingCompletionReading? {
        guard let item = rawDescriptors.first(where: { $0.key == ChargingCompletionResolver.descriptor }) else { return nil }
        return ChargingCompletionResolver.resolve(TelematicDataEntryDto(value: FlexibleString(item.value), unit: item.unit,
            timestamp: item.timestamp.map { ISO8601DateParser.formatPreciseUTC($0) }), isCharging: chargingState == .charging)
    }
    var resolvedChargingPower: ChargingPowerReading? {
        if isDemoData, chargingState == .charging, let chargingPowerKW {
            return ChargingPowerReading(kilowatts: chargingPowerKW, timestamp: fetchedAt)
        }
        guard let item = rawDescriptors.first(where: { $0.key == ChargingPowerResolver.descriptor }) else { return nil }
        let entry = TelematicDataEntryDto(value: FlexibleString(item.value), unit: item.unit,
            timestamp: item.timestamp.map { ISO8601DateParser.formatPreciseUTC($0) })
        return ChargingPowerResolver.resolve(entry, isCharging: chargingState == .charging)
    }
    var socReading: SoCReading? = nil
    var lastResponseHadNewData: Bool? = nil

    var resolvedSoCReading: SoCReading? {
        if let socReading { return socReading }
        let values = Dictionary(rawDescriptors.map { item in
            (item.key, TelematicDataEntryDto(value: FlexibleString(item.value), unit: item.unit,
                timestamp: item.timestamp.map { ISO8601DateParser.formatPreciseUTC($0) }))
        }, uniquingKeysWith: { _, new in new })
        return SoCResolver.resolve(values)
    }

    func estimatedRealRangeKm(using settings: UserSettings) -> Int {
        let usableKWhRemaining = settings.effectiveNetCapacityKWh * (max(0.0, min(100.0, socPercent)) / 100.0)
        let consumption = max(8.0, settings.effectiveConsumptionKWhPer100Km)
        let km = (usableKWhRemaining / consumption) * 100.0
        return Int(km.rounded())
    }

    func remainingEnergyKWh(using settings: UserSettings) -> Double {
        return settings.effectiveNetCapacityKWh * (max(0.0, min(100.0, socPercent)) / 100.0)
    }
}

// MARK: - Aufbereitete Ladevorgänge

enum ChargingCostMode: String, Codable, CaseIterable, Identifiable {
    case perKWh, total
    var id: String { rawValue }
    var title: String { self == .perKWh ? "€/kWh" : "Gesamtbetrag (€)" }
}

struct ChargingCost: Codable, Equatable {
    var mode: ChargingCostMode
    var amount: Double
    var isEstimate: Bool = false
    var locationTariffID: UUID? = nil
    var rememberForLocation: Bool? = nil
}

struct ChargingSessionItem: Codable, Identifiable, Equatable {
    let id: String
    let startDate: Date
    let endDate: Date
    let durationMinutes: Int
    let startSoc: Int
    let endSoc: Int
    let gridEnergyKWh: Double
    let peakOrAvgPowerKW: Double?
    let isDCFastCharge: Bool
    let locationTitle: String
    let providerName: String?
    let mileageKm: Int?
    let preconditioningUsed: Bool

    var chargingCoordinate: GeoCoordinate? = nil
    var chargingAddress: String? = nil
    var costOverride: ChargingCost? = nil
    var costKey: String { String(Int64(startDate.timeIntervalSince1970)) }

    func calculatedCostEUR(using settings: UserSettings) -> Double {
        if let cost = costOverride {
            return cost.mode == .total ? cost.amount : gridEnergyKWh * cost.amount
        }
        let rate = isDCFastCharge ? settings.dcPricePerKWh : settings.acPricePerKWh
        return gridEnergyKWh * rate
    }
}

// MARK: - Automatisch erkannte Fahrten (aus Kilometerstand- & SoC-Differenzen)

enum TripClassification: String, Codable, CaseIterable, Identifiable {
    case unclassified, personal, dronePix, pruefen
    var id: String { rawValue }
    var title: String {
        switch self {
        case .unclassified: return "Noch zuordnen"
        case .personal: return "Privat"
        case .dronePix: return "Geschäftlich · DronePix"
        case .pruefen: return "Geschäftlich · Prüfen"
        }
    }
}

struct RecordedTrip: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    var startOdometerKm: Double
    var endOdometerKm: Double
    var distanceKm: Double
    let startSocPercent: Double
    let endSocPercent: Double
    let estimatedEnergyUsedKWh: Double
    let consumptionKWhPer100Km: Double
    var beganAt: Date? = nil
    var endedAt: Date? = nil
    var startPlace: String? = nil
    var destination: String? = nil
    var classification: TripClassification? = nil
    var businessPurpose: String? = nil
    var customName: String? = nil
    var groupTitle: TripGroupTitle? = nil
    var manualGroupID: UUID? = nil
    var autoGroupingDisabled: Bool? = nil
    var boundsConfirmed: Bool? = nil
    var originalStartOdometerKm: Double? = nil
    var originalEndOdometerKm: Double? = nil
    var originalBeganAt: Date? = nil
    var originalEndedAt: Date? = nil
    var changeHistory: [String]? = nil
    var splitOriginalData: Data? = nil
    var splitSourceID: UUID? = nil
    var startCoordinate: GeoCoordinate? = nil
    var endCoordinate: GeoCoordinate? = nil
    var startPlaceIsManual: Bool? = nil
    var endPlaceIsManual: Bool? = nil

    var resolvedStartCoordinate: GeoCoordinate? { startCoordinate ?? GeoCoordinate.parseLegacy(startPlace) }
    var resolvedEndCoordinate: GeoCoordinate? { endCoordinate ?? GeoCoordinate.parseLegacy(destination) }

    var category: TripClassification { classification ?? .unclassified }
    var startTime: Date { beganAt ?? timestamp }
    var endTime: Date { endedAt ?? timestamp }
}

// MARK: - Tägliches API-Quota-Tracking (BMW Limit: 50 Requests / Tag UTC)

struct DailyQuotaTracker: Codable, Equatable {
    var utcDayKey: String
    var requestCount: Int

    static func currentUTCDayKey(for date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    mutating func registerCall(at date: Date = Date()) {
        let key = Self.currentUTCDayKey(for: date)
        if utcDayKey != key {
            utcDayKey = key
            requestCount = 1
        } else {
            requestCount += 1
        }
    }

    func activeCount(at date: Date = Date()) -> Int {
        let key = Self.currentUTCDayKey(for: date)
        return utcDayKey == key ? requestCount : 0
    }
}

// MARK: - Realistische BMW i3 Demo-Daten zum sofortigen Testen auf dem iPhone

enum DemoDataFactory {
    static func makeSnapshot(settings: UserSettings) -> VehicleSnapshot {
        let now = Date()
        let descriptors: [RawDescriptorItem] = [
            RawDescriptorItem(key: "vehicle.powertrain.electric.battery.stateOfCharge.displayed", value: "78", unit: "%", timestamp: now.addingTimeInterval(-420)),
            RawDescriptorItem(key: "vehicle.drivetrain.electricEngine.kombiRemainingElectricRange", value: "219", unit: "km", timestamp: now.addingTimeInterval(-420)),
            RawDescriptorItem(key: "vehicle.vehicle.travelledDistance", value: "54820", unit: "km", timestamp: now.addingTimeInterval(-420)),
            RawDescriptorItem(key: "vehicle.body.chargingPort.status", value: "CONNECTED", unit: nil, timestamp: now.addingTimeInterval(-420)),
            RawDescriptorItem(key: "vehicle.drivetrain.electricEngine.charging.status", value: "CHARGINGACTIVE", unit: nil, timestamp: now.addingTimeInterval(-120)),
            RawDescriptorItem(key: "vehicle.powertrain.electric.battery.charging.power", value: "10800", unit: "W", timestamp: now.addingTimeInterval(-120)),
            RawDescriptorItem(key: "vehicle.powertrain.electric.battery.stateOfCharge.target", value: "100", unit: "%", timestamp: now.addingTimeInterval(-420)),
            RawDescriptorItem(key: "vehicle.cabin.door.lock.status", value: "SECURED", unit: nil, timestamp: now.addingTimeInterval(-420)),
            RawDescriptorItem(key: "vehicle.cabin.infotainment.navigation.currentLocation.latitude", value: "48.0256", unit: "degrees", timestamp: now.addingTimeInterval(-420)),
            RawDescriptorItem(key: "vehicle.cabin.infotainment.navigation.currentLocation.longitude", value: "16.7789", unit: "degrees", timestamp: now.addingTimeInterval(-420))
        ]

        return VehicleSnapshot(
            vin: "WBY8P210507DEMO99",
            modelLabel: settings.variant.displayName,
            colorLabel: "Fluid Black / Akzent BMW i Blau",
            constructionDate: "2020-09",
            headUnit: "NBT Evo ID6",
            isDemoData: true,
            socPercent: 78.0,
            targetSocPercent: 100.0,
            kombiRangeKm: 219.0,
            odometerKm: 54820.0,
            chargingState: .charging,
            isPluggedIn: true,
            chargingPowerKW: 10.8,
            remainingChargingMinutes: 48,
            acCurrentLimitA: 16.0,
            latitude: 48.0256,
            longitude: 16.7789,
            altitudeM: 158.0,
            isLocked: true,
            lockRawText: "Verriegelt (SECURED)",
            allDoorsClosed: true,
            allWindowsClosed: true,
            openItems: [],
            tirePressuresBar: [
                "VL": 2.4,
                "VR": 2.4,
                "HL": 2.8,
                "HR": 2.8
            ],
            tireSummary: "Bridgestone Blizzak LM-500 (155/70 R19) · Winter",
            tireStatusOK: true,
            rexFuelPercent: settings.variant.hasRangeExtender ? 68.0 : nil,
            rexRangeKm: settings.variant.hasRangeExtender ? 92.0 : nil,
            preconditioningText: "Aus",
            lastVehicleTimestamp: now.addingTimeInterval(-120),
            fetchedAt: now,
            rawDescriptors: descriptors
        )
    }

    static func makeChargingHistory() -> [ChargingSessionItem] {
        let now = Date()
        let day: TimeInterval = 86_400
        return [
            ChargingSessionItem(
                id: "demo-1",
                startDate: now.addingTimeInterval(-1.2 * day),
                endDate: now.addingTimeInterval(-1.2 * day + 9_400),
                durationMinutes: 156,
                startSoc: 24,
                endSoc: 100,
                gridEnergyKWh: 29.8,
                peakOrAvgPowerKW: 10.9,
                isDCFastCharge: false,
                locationTitle: "Zuhause · Wallbox 11 kW",
                providerName: "Heimtarif AC",
                mileageKm: 54765,
                preconditioningUsed: true
            ),
            ChargingSessionItem(
                id: "demo-2",
                startDate: now.addingTimeInterval(-4.5 * day),
                endDate: now.addingTimeInterval(-4.5 * day + 2_100),
                durationMinutes: 35,
                startSoc: 16,
                endSoc: 82,
                gridEnergyKWh: 25.4,
                peakOrAvgPowerKW: 46.2,
                isDCFastCharge: true,
                locationTitle: "Parndorf · CCS Schnelllader",
                providerName: "Wien Energie / Smartrics",
                mileageKm: 54540,
                preconditioningUsed: false
            ),
            ChargingSessionItem(
                id: "demo-3",
                startDate: now.addingTimeInterval(-8.0 * day),
                endDate: now.addingTimeInterval(-8.0 * day + 7_800),
                durationMinutes: 130,
                startSoc: 38,
                endSoc: 100,
                gridEnergyKWh: 24.1,
                peakOrAvgPowerKW: 10.8,
                isDCFastCharge: false,
                locationTitle: "Zuhause · Wallbox 11 kW",
                providerName: "Heimtarif AC",
                mileageKm: 54312,
                preconditioningUsed: false
            ),
            ChargingSessionItem(
                id: "demo-4",
                startDate: now.addingTimeInterval(-13.3 * day),
                endDate: now.addingTimeInterval(-13.3 * day + 8_500),
                durationMinutes: 142,
                startSoc: 31,
                endSoc: 100,
                gridEnergyKWh: 26.7,
                peakOrAvgPowerKW: 10.7,
                isDCFastCharge: false,
                locationTitle: "Zuhause · Wallbox 11 kW",
                providerName: "Heimtarif AC",
                mileageKm: 54090,
                preconditioningUsed: true
            ),
            ChargingSessionItem(
                id: "demo-5",
                startDate: now.addingTimeInterval(-19.1 * day),
                endDate: now.addingTimeInterval(-19.1 * day + 1_860),
                durationMinutes: 31,
                startSoc: 21,
                endSoc: 80,
                gridEnergyKWh: 22.8,
                peakOrAvgPowerKW: 44.5,
                isDCFastCharge: true,
                locationTitle: "Schwechat · CCS 50 kW",
                providerName: "EVN / Smatrics",
                mileageKm: 53860,
                preconditioningUsed: false
            )
        ]
    }

    static func makeTrips() -> [RecordedTrip] {
        let now = Date()
        let day: TimeInterval = 86_400
        return [
            RecordedTrip(
                id: UUID(),
                timestamp: now.addingTimeInterval(-0.35 * day),
                startOdometerKm: 54765,
                endOdometerKm: 54820,
                distanceKm: 55.0,
                startSocPercent: 100,
                endSocPercent: 78,
                estimatedEnergyUsedKWh: 8.34,
                consumptionKWhPer100Km: 15.16
            ),
            RecordedTrip(
                id: UUID(),
                timestamp: now.addingTimeInterval(-1.6 * day),
                startOdometerKm: 54692,
                endOdometerKm: 54765,
                distanceKm: 73.0,
                startSocPercent: 54,
                endSocPercent: 24,
                estimatedEnergyUsedKWh: 11.37,
                consumptionKWhPer100Km: 15.58
            ),
            RecordedTrip(
                id: UUID(),
                timestamp: now.addingTimeInterval(-3.1 * day),
                startOdometerKm: 54618,
                endOdometerKm: 54692,
                distanceKm: 74.0,
                startSocPercent: 82,
                endSocPercent: 54,
                estimatedEnergyUsedKWh: 10.61,
                consumptionKWhPer100Km: 14.34
            ),
            RecordedTrip(
                id: UUID(),
                timestamp: now.addingTimeInterval(-4.7 * day),
                startOdometerKm: 54540,
                endOdometerKm: 54618,
                distanceKm: 78.0,
                startSocPercent: 82,
                endSocPercent: 50,
                estimatedEnergyUsedKWh: 12.13,
                consumptionKWhPer100Km: 15.55
            )
        ]
    }
}
