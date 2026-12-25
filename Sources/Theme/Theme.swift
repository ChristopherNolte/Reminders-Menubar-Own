import SwiftUI

/// Layout, type and ornament.
enum ThemeStyle: String, CaseIterable, Identifiable, Sendable {
    case clear, classic, artNouveau

    var id: Self { self }

    var name: String {
        switch self {
        case .clear: "Clear"
        case .classic: "Classic"
        case .artNouveau: "Art Nouveau"
        }
    }

    /// Clear has a single color scheme of its own.
    var hasColors: Bool { self != .clear }
}

/// The color schemes that Classic and Art Nouveau share.
enum ThemeColor: String, CaseIterable, Identifiable, Sendable {
    case parchment, porcelain, sage, rosewood, iris, onyx

    var id: Self { self }

    var name: String { rawValue.capitalized }
}

enum ThemeAppearance: String, CaseIterable, Identifiable, Sendable {
    /// Follows macOS.
    case auto
    case light, dark

    var id: Self { self }

    var name: String { rawValue.capitalized }
}

/// The colors of one scheme, in light or dark.
struct ThemePalette: Hashable, Sendable {
    var canvas: RGBColor
    /// The selected tab.
    var raised: RGBColor
    var track: RGBColor
    var line: RGBColor
    var divider: RGBColor
    var accent: RGBColor
    var ink: RGBColor
    var inkMuted: RGBColor
    var inkFaint: RGBColor
    var input: RGBColor
    var danger: RGBColor
    /// Nil for Clear, which has no ornament.
    var botanical: BotanicalPalette?
}

/// The extra tones Art Nouveau draws its frame, flowers and leaves with.
struct BotanicalPalette: Hashable, Sendable {
    var metal: RGBColor
    var leaf: RGBColor
    var leafEdge: RGBColor
    var petal: RGBColor
    var petalEdge: RGBColor
}

/// Everything a view needs to draw itself: the chosen style with its colors resolved to light or dark.
struct Theme: Hashable, Sendable {
    let style: ThemeStyle
    let color: ThemeColor
    let isDark: Bool
    let palette: ThemePalette

    init(style: ThemeStyle, color: ThemeColor, isDark: Bool) {
        self.style = style
        self.color = color
        self.isDark = isDark
        palette = style.hasColors ? .palette(for: color, isDark: isDark) : .clear(isDark: isDark)
    }

    /// Set only in Art Nouveau, so a view that finds it draws the ornaments.
    var ornament: BotanicalPalette? { style == .artNouveau ? palette.botanical : nil }

    /// Clear lets the popover's own translucent material show through.
    var surface: RGBColor {
        var surface = palette.canvas
        if style == .clear { surface.opacity = 0.5 }
        return surface
    }

    /// Outlines of the text field and controls.
    var border: RGBColor { ornament?.metal ?? palette.line }

    var tint: RGBColor { ornament?.metal ?? palette.accent }

    var progressColors: [RGBColor] {
        guard let ornament else { return [palette.accent] }
        return [ornament.leaf, ornament.metal, ornament.petal]
    }

    /// Every heading font ships with macOS.
    var headingFont: Font {
        switch style {
        case .clear: .system(size: 22, weight: .bold)
        case .classic: .system(size: 24, design: .serif)
        case .artNouveau: .custom("Didot", size: 22)
        }
    }
}

extension EnvironmentValues {
    @Entry var theme = Theme(style: .clear, color: .parchment, isDark: false)
}
