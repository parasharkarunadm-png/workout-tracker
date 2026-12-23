import SwiftUI

enum ThemeID: String, CaseIterable, Identifiable, Codable {
    case ironArcade
    case obsidianStudio
    case daylightChalk
    case terminalMono

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ironArcade: return "Iron Arcade"
        case .obsidianStudio: return "Obsidian Studio"
        case .daylightChalk: return "Daylight Chalk"
        case .terminalMono: return "Terminal Mono"
        }
    }

    var tagline: String {
        switch self {
        case .ironArcade: return "Dark crimson arcade energy"
        case .obsidianStudio: return "Clean modern gym dark mode"
        case .daylightChalk: return "High-contrast light mode"
        case .terminalMono: return "OLED monochrome monospace"
        }
    }
}

protocol AppTheme {
    var id: ThemeID { get }
    var colorScheme: ColorScheme { get }
    var background: Color { get }
    var surface: Color { get }
    var surfaceBorder: Color { get }
    var primaryText: Color { get }
    var secondaryText: Color { get }
    var accent: Color { get }
    var accentText: Color { get }
    var success: Color { get }
    var warning: Color { get }
    var cardCornerRadius: CGFloat { get }
    var headerDesign: Font.Design { get }
    var usesUppercaseHeaders: Bool { get }
}

struct IronArcadeTheme: AppTheme {
    let id: ThemeID = .ironArcade
    let colorScheme: ColorScheme = .dark
    let background = Color(red: 0.04, green: 0.04, blue: 0.04)
    let surface = Color(red: 0.08, green: 0.07, blue: 0.07)
    let surfaceBorder = Color(red: 0.35, green: 0.12, blue: 0.08)
    let primaryText = Color.white
    let secondaryText = Color(white: 0.65)
    let accent = Color(red: 0.80, green: 0.25, blue: 0.10)
    let accentText = Color.white
    let success = Color(red: 1.0, green: 0.84, blue: 0.0)
    let warning = Color.orange
    let cardCornerRadius: CGFloat = 6
    let headerDesign: Font.Design = .default
    let usesUppercaseHeaders = true
}

enum ThemeRegistry {
    static func theme(for id: ThemeID) -> any AppTheme {
        switch id {
        case .ironArcade:
            return IronArcadeTheme()
        case .obsidianStudio:
            return ObsidianStudioTheme()
        case .daylightChalk:
            return DaylightChalkTheme()
        case .terminalMono:
            return TerminalMonoTheme()
        }
    }
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: any AppTheme = IronArcadeTheme()
}

extension EnvironmentValues {
    var appTheme: any AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}
