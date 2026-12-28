import Foundation

/// Hue, saturation and brightness, each from 0 to 1: how the color picker lays colors out.
struct HSBColor: Hashable, Sendable {
    var hue: Double
    var saturation: Double
    var brightness: Double

    var rgb: RGBColor {
        /// The usual closed form: each channel is the same curve, shifted along the hue.
        func channel(_ offset: Double) -> Double {
            let k = (offset + hue * 6).truncatingRemainder(dividingBy: 6)
            return brightness * (1 - saturation * max(0, min(k, 4 - k, 1)))
        }
        return RGBColor(red: channel(5), green: channel(3), blue: channel(1))
    }
}

/// The same color described by how far it is between black and white, with the vivid color halfway.
extension HSBColor {
    init(hue: Double, vividness: Double, lightness: Double) {
        let brightness = lightness + vividness * min(lightness, 1 - lightness)
        self.init(
            hue: hue, saturation: brightness == 0 ? 0 : 2 * (1 - lightness / brightness), brightness: brightness
        )
    }

    var lightness: Double { brightness * (1 - saturation / 2) }

    /// Nil for black and white, which are the same at any vividness.
    var vividness: Double? {
        let room = min(lightness, 1 - lightness)
        return room < 0.001 ? nil : (brightness - lightness) / room
    }
}

extension HSBColor {
    /// Greys have no hue and black has no saturation, so both come out as 0.
    init(_ color: RGBColor) {
        let high = max(color.red, color.green, color.blue)
        let range = high - min(color.red, color.green, color.blue)
        let sixth: Double = if range == 0 {
            0
        } else if high == color.red {
            (color.green - color.blue) / range
        } else if high == color.green {
            (color.blue - color.red) / range + 2
        } else {
            (color.red - color.green) / range + 4
        }
        self.init(hue: (sixth < 0 ? sixth + 6 : sixth) / 6, saturation: high == 0 ? 0 : range / high, brightness: high)
    }
}

extension RGBColor {
    /// Six digits, with or without the leading #.
    init?(hexText: String) {
        let digits = hexText.trimmingCharacters(in: .whitespaces).trimmingPrefix("#")
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let hex = UInt32(digits, radix: 16) else { return nil }
        self.init(hex: hex)
    }

    var hexText: String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}

/// A whole scheme from one color. Any color works: the background takes on only a little of it, and text
/// and icons move toward black or white until they can be read.
extension ThemePalette {
    static func own(_ color: RGBColor, isDark: Bool) -> ThemePalette {
        let extreme: RGBColor = isDark ? .white : .black
        let canvas = isDark
            ? RGBColor(hex: 0x101010).tinted(with: color, limit: 0.3, contrastWith: .black, below: 1.3)
            : RGBColor.white.tinted(with: color, limit: 0.5, contrastWith: .white, below: 1.13)
        let track = canvas.blended(with: isDark ? .black : color.blended(with: .black, amount: 0.4), amount: isDark ? 0.3 : 0.08)
        // The background with the least contrast to text.
        let hardest = isDark ? canvas : track

        let accent = color.readableAccent(on: hardest, isDark: isDark)
        let ink = RGBColor(hex: isDark ? 0xF4F4F4 : 0x1E1E1E).blended(with: color, amount: 0.12)
            .readable(on: hardest, ratio: 10, toward: extreme)
        let metal = accent.blended(with: canvas, amount: 0.3)

        return ThemePalette(
            canvas: canvas,
            raised: isDark ? canvas.blended(with: .white, amount: 0.1) : .white,
            track: track,
            line: canvas.blended(with: accent, amount: 0.3),
            divider: canvas.blended(with: accent, amount: 0.15),
            accent: accent,
            ink: ink,
            inkMuted: ink.blended(with: canvas, amount: 0.3).readable(on: hardest, ratio: 4.5, toward: extreme),
            inkFaint: ink.blended(with: canvas, amount: 0.5).readable(on: hardest, ratio: 3, toward: extreme),
            input: canvas.blended(with: .white, amount: isDark ? 0.04 : 0.6),
            danger: RGBColor(hex: isDark ? 0xFF9A8F : 0xB3261E).readable(on: hardest, ratio: 4.5, toward: extreme),
            botanical: BotanicalPalette(
                metal: metal,
                leaf: RGBColor(hex: isDark ? 0x7F9468 : 0x8F9C77).blended(with: color, amount: 0.2),
                leafEdge: RGBColor(hex: isDark ? 0x9DB287 : 0x6F7C58).blended(with: color, amount: 0.2),
                petal: isDark ? accent.blended(with: canvas, amount: 0.25) : canvas.blended(with: accent, amount: 0.25),
                petalEdge: isDark ? accent : metal.blended(with: ink, amount: 0.15)
            )
        )
    }

    /// Clear keeps its greys, with a hint of the color, because the desktop shows through it.
    static func ownClear(_ color: RGBColor, isDark: Bool) -> ThemePalette {
        var palette = clear(isDark: isDark)
        palette.canvas = palette.canvas.blended(with: color, amount: 0.08)
        // The selected tab. White in light, where it needs no tint.
        if isDark { palette.raised = palette.raised.blended(with: color, amount: 0.15) }
        palette.accent = color.readableAccent(on: palette.canvas, isDark: isDark)
        return palette
    }
}

private extension RGBColor {
    /// In dark, first brightens to the most vivid shade of the same hue, because white alone turns navy grey.
    func readableAccent(on background: RGBColor, isDark: Bool) -> RGBColor {
        guard isDark else { return readable(on: background, ratio: 4.5, toward: .black) }
        var vivid = HSBColor(self)
        vivid.brightness = 1
        return readable(on: background, ratio: 4.5, toward: vivid.rgb)
            .readable(on: background, ratio: 4.5, toward: .white)
    }

    /// As much of `color` as fits, up to `limit`, while staying close to `reference`.
    func tinted(with color: RGBColor, limit: Double, contrastWith reference: RGBColor, below ratio: Double) -> RGBColor {
        let amounts = stride(from: limit, to: 0, by: -0.01)
        let tints = amounts.lazy.map { blended(with: color, amount: $0) }
        return tints.first { $0.contrast(with: reference) <= ratio } ?? self
    }
}
