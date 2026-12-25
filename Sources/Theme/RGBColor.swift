import SwiftUI

/// An sRGB color as plain numbers, so blending and contrast can be tested.
struct RGBColor: Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var opacity: Double

    init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    init(hex: UInt32, opacity: Double = 1) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
        self.opacity = opacity
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity) }

    /// `amount` is the share of `other`: 0 keeps this color, 1 returns `other`.
    func blended(with other: RGBColor, amount: Double) -> RGBColor {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * amount }
        return RGBColor(
            red: mix(red, other.red),
            green: mix(green, other.green),
            blue: mix(blue, other.blue),
            opacity: mix(opacity, other.opacity)
        )
    }

    /// This color, moved toward `target` in small steps until it reaches `ratio` on `background`.
    func readable(on background: RGBColor, ratio: Double, toward target: RGBColor) -> RGBColor {
        var result = self
        while result.contrast(with: background) < ratio, result.contrast(with: target) > 1.02 {
            result = result.blended(with: target, amount: 0.1)
        }
        return result
    }

    /// WCAG contrast ratio, from 1 to 21. Ignores opacity.
    func contrast(with other: RGBColor) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}
