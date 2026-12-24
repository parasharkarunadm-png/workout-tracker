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

enum WordmarkStyle {
    case arcadeBadge
    case studioClean
    case terminalPrompt
}

extension AppTheme {
    var wordmarkStyle: WordmarkStyle {
        switch id {
        case .ironArcade, .daylightChalk: return .arcadeBadge
        case .obsidianStudio: return .studioClean
        case .terminalMono: return .terminalPrompt
        }
    }

    var heroSectionLabel: String {
        switch id {
        case .ironArcade, .daylightChalk: return "TODAY'S QUEST"
        case .obsidianStudio: return "Today's Workout"
        case .terminalMono: return "ACTIVE PROTOCOL"
        }
    }

    var challengeSectionLabel: String {
        switch id {
        case .ironArcade, .daylightChalk: return "DAILY CHALLENGE"
        case .obsidianStudio: return "Today's Target"
        case .terminalMono: return "OBJECTIVE"
        }
    }

    var startCTALabel: String {
        switch id {
        case .ironArcade, .daylightChalk: return "START WORKOUT"
        case .obsidianStudio: return "Start Workout"
        case .terminalMono: return "START SESSION"
        }
    }

    var ctaIsCapsule: Bool {
        switch id {
        case .ironArcade, .daylightChalk: return true
        case .obsidianStudio, .terminalMono: return false
        }
    }

    var badgeCornerRadius: CGFloat {
        switch id {
        case .terminalMono: return 2
        default: return 10
        }
    }

    var bannerBackground: Color {
        accent.opacity(colorScheme == .dark ? 0.12 : 0.09)
    }

    var bannerBorder: Color {
        accent.opacity(colorScheme == .dark ? 0.35 : 0.28)
    }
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
