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

struct UserSettings: Codable, Equatable {
    var variant: I3Variant = .i3_120
    var customBattKapaMaxKWh: Double? = nil
    var typicalConsumptionKWhPer100Km: Double = 15.0
    var winterAdjustmentActive: Bool = false
    var acPricePerKWh: Double = 0.28
    var dcPricePerKWh: Double = 0.59
    var forceDarkAppearance: Bool = true

    var effectiveNetCapacityKWh: Double {
        if let custom = customBattKapaMaxKWh, custom > 8.0, custom <= variant.grossCapacityKWh {
            return custom
        }
        return variant.factoryNetCapacityKWh
    }

    var estimatedSoHPercent: Double {
        let ratio = (effectiveNetCapacityKWh / variant.factoryNetCapacityKWh) * 100.0
        return min(max(ratio, 40.0), 105.0)
    }

    var effectiveConsumptionKWhPer100Km: Double {
        let base = typicalConsumptionKWhPer100Km > 5.0 ? typicalConsumptionKWhPer100Km : variant.defaultConsumptionKWhPer100Km
        return winterAdjustmentActive ? (base * 1.18) : base
    }
}
