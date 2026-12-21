import SwiftUI

/// Decorative subject identity. Unknown or missing keys use the default book and slate palette.
struct SubjectVisualBadge: View {
    var iconKey: String?
    var colorKey: String?

    private var symbol: String {
        [
            "book-open": "book", "calculator": "calc", "flask": "flask",
            "globe": "globe", "music": "music.note", "palette": "paintpalette",
            "code": "chevron.left.forwardslash.chevron.right", "dumbbell": "dumbbell",
            "leaf": "leaf", "monitor": "display"
        ][iconKey ?? ""] ?? "book"
    }

    private var palette: (UInt32, UInt32) {
        switch colorKey {
        case "blue": return (0x1e40af, 0xdbeafe)
        case "teal": return (0x115e59, 0xccfbf1)
        case "violet": return (0x5b21b6, 0xede9fe)
        case "amber": return (0x92400e, 0xfef3c7)
        case "rose": return (0x9f1239, 0xffe4e6)
        case "green": return (0x166534, 0xdcfce7)
        case "yellow": return (0x854d0e, 0xfef9c3)
        case "indigo": return (0x3730a3, 0xe0e7ff)
        default: return (0x334155, 0xf1f5f9)
        }
    }

    private func color(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 255) / 255,
              green: Double((value >> 8) & 255) / 255,
              blue: Double(value & 255) / 255)
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(color(palette.0))
            .frame(width: 40, height: 40)
            .background(color(palette.1), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}
