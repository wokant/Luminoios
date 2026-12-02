import SwiftUI

enum LuminoColors {
    // Separate identity and academic-interaction blues per MOB.0.2.B.
    static let corporate = Color(hex: 0x0866C2)
    static let corporateStrong = Color(hex: 0x0755A2)
    static let academicInteraction = Color(hex: 0x1464F4)
    static let dangerText = Color(hex: 0xB42318)
    static let dangerSurface = Color(hex: 0xFEF3F2)

    static func canvas(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x101722) : Color(hex: 0xF7F9FC)
    }

    static func surface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x182230) : Color.white
    }

    static func selectedSurface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x1B2E49) : Color(hex: 0xEAF2FF)
    }

    static func primaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF8FAFC) : Color(hex: 0x182230)
    }

    static func secondaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xCBD5E1) : Color(hex: 0x475569)
    }

    static func mutedText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xA3B1C2) : Color(hex: 0x64748B)
    }

    static func placeholderText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xCBD5E1) : Color(hex: 0x475569)
    }

    static func interactiveText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x8DB4FF) : academicInteraction
    }

    /// Foreground for secondary actions. Corporate blue keeps normal-size text
    /// above AA on light selected surfaces; the dark value is the approved
    /// accessible interaction token.
    static func secondaryActionText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x8DB4FF) : corporate
    }

    /// Destructive actions need a theme-aware value; the light brand red is
    /// too dark for readable text against dark system surfaces.
    static func destructiveActionText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFF8F86) : dangerText
    }

    static func loadingIndicator(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x8DB4FF) : academicInteraction
    }

    static func controlBorder(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x70839B) : Color(hex: 0x7A899B)
    }
}

extension Color {
    fileprivate init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
