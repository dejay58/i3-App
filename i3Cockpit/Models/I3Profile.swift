import Foundation

enum I3Variant: String, Codable, CaseIterable, Identifiable {
    case i3_120 = "i3_120"
    case i3s_120 = "i3s_120"
    case i3_94 = "i3_94"
    case i3s_94 = "i3s_94"
    case i3_94_rex = "i3_94_rex"
    case i3_60 = "i3_60"
    case i3_60_rex = "i3_60_rex"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .i3_120: return "BMW i3 (120 Ah)"
        case .i3s_120: return "BMW i3s (120 Ah)"
        case .i3_94: return "BMW i3 (94 Ah)"
        case .i3s_94: return "BMW i3s (94 Ah)"
        case .i3_94_rex: return "BMW i3 REx (94 Ah)"
        case .i3_60: return "BMW i3 (60 Ah)"
        case .i3_60_rex: return "BMW i3 REx (60 Ah)"
        }
    }

    var productionYears: String {
        switch self {
        case .i3_120, .i3s_120: return "11/2018 – 07/2022"
        case .i3_94, .i3_94_rex: return "07/2016 – 10/2018"
        case .i3s_94: return "11/2017 – 10/2018"
        case .i3_60, .i3_60_rex: return "11/2013 – 06/2016"
        }
    }

    var grossCapacityKWh: Double {
        switch self {
        case .i3_120, .i3s_120: return 42.2
        case .i3_94, .i3s_94, .i3_94_rex: return 33.2
        case .i3_60, .i3_60_rex: return 21.6
        }
    }

    var factoryNetCapacityKWh: Double {
        switch self {
        case .i3_120, .i3s_120: return 37.9
        case .i3_94, .i3s_94, .i3_94_rex: return 27.2
        case .i3_60, .i3_60_rex: return 18.8
        }
    }

    var defaultConsumptionKWhPer100Km: Double {
        switch self {
        case .i3_120: return 14.8
        case .i3s_120: return 15.6
        case .i3_94: return 14.6
        case .i3s_94: return 15.4
        case .i3_94_rex: return 15.5
        case .i3_60: return 14.2
        case .i3_60_rex: return 15.0
        }
    }

    var hasRangeExtender: Bool {
        switch self {
        case .i3_94_rex, .i3_60_rex: return true
        default: return false
        }
    }

    var maxDCPowerKW: Int {
        return 50
    }
}

enum I3BatteryPack: String, Codable, CaseIterable, Identifiable {
    case ah60, ah94, ah120
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ah60: return "60 Ah · 21,6 kWh"
        case .ah94: return "94 Ah · 33,2 kWh"
        case .ah120: return "120 Ah · 42,2 kWh"
        }
    }
    var grossKWh: Double {
        switch self { case .ah60: return 21.6; case .ah94: return 33.2; case .ah120: return 42.2 }
    }
    var netKWh: Double {
        switch self { case .ah60: return 18.8; case .ah94: return 27.2; case .ah120: return 37.9 }
    }

    static func detect(from basic: VehicleBasicDataDto) -> I3BatteryPack? {
        let model = (basic.modelName ?? "").uppercased()
        guard model.contains("I3") || (basic.series ?? "").uppercased() == "I3"
            || (basic.seriesDevt ?? "").uppercased() == "I01" else { return nil }
        // Nur nominale Bruttokapazität verwenden, keine gealterte/nutzbare Energie.
        if let raw = basic.reessNominalCapacityGross?.stringValue,
           let value = Double(raw.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)),
           value.isFinite {
            let kWh = value > 1000 ? value / 1000 : value
            if (40...44).contains(kWh) { return .ah120 }
            if (31...35).contains(kWh) { return .ah94 }
            if (20...23).contains(kWh) { return .ah60 }
        }
        for (pattern, pack) in [("120\\s*AH", I3BatteryPack.ah120), ("94\\s*AH", .ah94), ("60\\s*AH", .ah60)] {
            if model.range(of: pattern, options: .regularExpression) != nil { return pack }
        }
        return nil
    }
}

struct UserSettings: Codable, Equatable {
    var variant: I3Variant = .i3_120
    var batteryOverride: I3BatteryPack? = nil
    var detectedBattery: I3BatteryPack? = nil

    var effectiveBattery: I3BatteryPack {
        batteryOverride ?? detectedBattery ?? {
            switch variant {
            case .i3_120, .i3s_120: return .ah120
            case .i3_94, .i3s_94, .i3_94_rex: return .ah94
            case .i3_60, .i3_60_rex: return .ah60
            }
        }()
    }
    var automaticCapacityKWh: Double? = nil
    var automaticCapacityTimestamp: Date? = nil
    var automaticCapacitySource: String? = nil
    var customBattKapaMaxKWh: Double? = nil
    var typicalConsumptionKWhPer100Km: Double = 15.0
    var winterAdjustmentActive: Bool = false
    var acPricePerKWh: Double = 0.28
    var dcPricePerKWh: Double = 0.59
    var forceDarkAppearance: Bool = true
    var automaticLowVoltageEnabled: Bool? = nil
    var appDesign: AppDesign? = nil

    var effectiveNetCapacityKWh: Double {
        if let custom = customBattKapaMaxKWh, custom > 8.0, custom <= effectiveBattery.grossKWh {
            return custom
        }
        if let automatic = automaticCapacityKWh, automatic > 8, automatic <= effectiveBattery.netKWh * 1.1 {
            return automatic
        }
        return effectiveBattery.netKWh
    }

    var estimatedSoHPercent: Double? {
        let hasManual = customBattKapaMaxKWh.map { $0 > 8 && $0 <= effectiveBattery.grossKWh } ?? false
        let hasAutomatic = automaticCapacityKWh.map { $0 > 8 && $0 <= effectiveBattery.netKWh * 1.1 } ?? false
        guard hasManual || hasAutomatic else { return nil }
        return effectiveNetCapacityKWh / effectiveBattery.netKWh * 100.0
    }

    var effectiveConsumptionKWhPer100Km: Double {
        let base = typicalConsumptionKWhPer100Km > 5.0 ? typicalConsumptionKWhPer100Km : variant.defaultConsumptionKWhPer100Km
        return winterAdjustmentActive ? (base * 1.18) : base
    }
}
