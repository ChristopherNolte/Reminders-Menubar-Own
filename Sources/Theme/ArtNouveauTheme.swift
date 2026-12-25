import SwiftUI

/// An sRGB color as plain numbers, so blending and contrast can be tested.
struct RGBColor: Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    /// `amount` is the share of `other`: 0 keeps this color, 1 returns `other`.
    func blended(with other: RGBColor, amount: Double) -> RGBColor {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * amount }
        return RGBColor(
            red: mix(red, other.red),
            green: mix(green, other.green),
            blue: mix(blue, other.blue)
        )
    }

    /// WCAG contrast ratio, from 1 to 21.
    func contrast(with other: RGBColor) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

/// Color tokens from PLAN.md section 1.
enum ArtNouveauTheme {
    static let surfaceCanvas = RGBColor(hex: 0xF7F3EA)
    static let surfaceElevated = RGBColor(hex: 0xFCF9F3)
    static let surfaceTrack = RGBColor(hex: 0xE9E3D7)
    static let accentGold = RGBColor(hex: 0xB99D6B)
    static let accentGoldSoft = RGBColor(hex: 0xD7C49C)
    static let botanicalSage = RGBColor(hex: 0x8F9C77)
    static let textPrimary = RGBColor(hex: 0x434139)
    static let textSecondary = RGBColor(hex: 0x7D7667)
    static let textCompleted = RGBColor(hex: 0x9A9386)
}

/// The softened pill colors for a list, from its Apple Reminders color.
struct BadgeColors: Hashable, Sendable {
    var background: RGBColor
    var text: RGBColor

    init(background: RGBColor, text: RGBColor) {
        self.background = background
        self.text = text
    }

    init(listColor: RGBColor) {
        if let tuned = Self.tuned[listColor] {
            self = tuned
            return
        }
        background = listColor.blended(with: ArtNouveauTheme.surfaceCanvas, amount: 0.72)

        // Guess: the plan asks only for "darkened ink". Keep a trace of the list's hue,
        // then darken until small text passes WCAG AA (4.5:1).
        var ink = listColor.blended(with: ArtNouveauTheme.textPrimary, amount: 0.6)
        while ink.contrast(with: background) < 4.5 {
            ink = ink.blended(with: RGBColor(hex: 0x000000), amount: 0.1)
        }
        text = ink
    }

    /// Guess: the plan names these by hue, so they are keyed by the matching macOS system color.
    private static let tuned: [RGBColor: BadgeColors] = [
        RGBColor(hex: 0x34C759): BadgeColors(background: RGBColor(hex: 0xDCE6D2), text: RGBColor(hex: 0x4F6041)),
        RGBColor(hex: 0xFFCC00): BadgeColors(background: RGBColor(hex: 0xF0E0B2), text: RGBColor(hex: 0x6E5825)),
        RGBColor(hex: 0xFF2D55): BadgeColors(background: RGBColor(hex: 0xEBD1D1), text: RGBColor(hex: 0x6E4646)),
        RGBColor(hex: 0xFF9500): BadgeColors(background: RGBColor(hex: 0xF0CEBE), text: RGBColor(hex: 0x734935)),
    ]
}
