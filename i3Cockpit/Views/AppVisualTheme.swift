import SwiftUI

struct AppVisualTheme {
    var design: AppDesign = .classic
    var accentHex: String? = nil
    var background: Color {
        switch design { case .classic: return Color(uiColor: .systemGroupedBackground); case .paper: return Color(red: 0.96, green: 0.94, blue: 0.89); case .instrument: return Color(red: 0.025, green: 0.04, blue: 0.045) }
    }
    var card: Color {
        switch design { case .classic: return Color(uiColor: .secondarySystemGroupedBackground); case .paper: return Color(red: 1, green: 0.99, blue: 0.96); case .instrument: return Color(red: 0.065, green: 0.09, blue: 0.10) }
    }
    var accent: Color {
        switch design {
        case .paper: return Color(red: 0.63, green: 0.27, blue: 0.13)
        case .instrument: return Color(red: 0.76, green: 0.98, blue: 0.27)
        case .classic:
            if let hex = accentHex, hex.count == 7, let value = UInt32(hex.dropFirst(), radix: 16) {
                return Color(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
            }
            return .cyan
        }
    }
    var secondaryAccent: Color { design == .classic ? .blue : accent.opacity(0.65) }
    var cardRadius: CGFloat { design == .instrument ? 4 : (design == .paper ? 26 : 18) }
    var bodyFont: Font {
        switch design { case .classic: return .body; case .paper: return .system(.body, design: .serif); case .instrument: return .system(.body, design: .monospaced) }
    }
}
private struct AppVisualThemeKey: EnvironmentKey { static let defaultValue = AppVisualTheme() }
extension EnvironmentValues {
    var appTheme: AppVisualTheme {
        get { self[AppVisualThemeKey.self] }
        set { self[AppVisualThemeKey.self] = newValue }
    }
}
