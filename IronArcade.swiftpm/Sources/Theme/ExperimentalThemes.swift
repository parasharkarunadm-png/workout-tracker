import SwiftUI

/// Refined modern dark charcoal with slate borders and electric sky blue accent.
struct ObsidianStudioTheme: AppTheme {
    let id: ThemeID = .obsidianStudio
    let colorScheme: ColorScheme = .dark
    let background = Color(red: 0.071, green: 0.078, blue: 0.094)
    let surface = Color(red: 0.106, green: 0.122, blue: 0.153)
    let surfaceBorder = Color(red: 0.176, green: 0.208, blue: 0.259)
    let primaryText = Color(red: 0.949, green: 0.961, blue: 0.976)
    let secondaryText = Color(red: 0.580, green: 0.639, blue: 0.722)
    let accent = Color(red: 0.220, green: 0.741, blue: 0.973)
    let accentText = Color(red: 0.031, green: 0.094, blue: 0.149)
    let success = Color(red: 0.204, green: 0.827, blue: 0.600)
    let warning = Color(red: 0.984, green: 0.749, blue: 0.141)
    let cardCornerRadius: CGFloat = 14
    let headerDesign: Font.Design = .rounded
    let usesUppercaseHeaders = false
}

/// High-contrast warm chalk/stone light mode built for bright overhead gym lighting.
struct DaylightChalkTheme: AppTheme {
    let id: ThemeID = .daylightChalk
    let colorScheme: ColorScheme = .light
    let background = Color(red: 0.957, green: 0.945, blue: 0.925)
    let surface = Color.white
    let surfaceBorder = Color(red: 0.831, green: 0.808, blue: 0.765)
    let primaryText = Color(red: 0.094, green: 0.094, blue: 0.106)
    let secondaryText = Color(red: 0.341, green: 0.325, blue: 0.306)
    let accent = Color(red: 0.761, green: 0.204, blue: 0.141)
    let accentText = Color.white
    let success = Color(red: 0.082, green: 0.451, blue: 0.278)
    let warning = Color(red: 0.706, green: 0.325, blue: 0.035)
    let cardCornerRadius: CGFloat = 12
    let headerDesign: Font.Design = .default
    let usesUppercaseHeaders = false
}

/// Pure OLED black with crisp 1px phosphor hairlines and monospaced uppercase styling.
struct TerminalMonoTheme: AppTheme {
    let id: ThemeID = .terminalMono
    let colorScheme: ColorScheme = .dark
    let background = Color.black
    let surface = Color(red: 0.031, green: 0.047, blue: 0.035)
    let surfaceBorder = Color(red: 0.122, green: 0.361, blue: 0.188)
    let primaryText = Color(red: 0.875, green: 0.988, blue: 0.898)
    let secondaryText = Color(red: 0.431, green: 0.659, blue: 0.482)
    let accent = Color(red: 0.133, green: 0.898, blue: 0.408)
    let accentText = Color.black
    let success = Color(red: 0.290, green: 0.871, blue: 0.502)
    let warning = Color(red: 0.961, green: 0.620, blue: 0.043)
    let cardCornerRadius: CGFloat = 2
    let headerDesign: Font.Design = .monospaced
    let usesUppercaseHeaders = true
}
