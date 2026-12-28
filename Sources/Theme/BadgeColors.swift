/// The softened pill colors for a list, from its Apple Reminders color.
struct BadgeColors: Hashable, Sendable {
    var background: RGBColor
    var text: RGBColor

    init(background: RGBColor, text: RGBColor) {
        self.background = background
        self.text = text
    }

    init(listColor: RGBColor, theme: Theme) {
        let palette = theme.palette
        let usesParchment = theme.color == .parchment && !theme.isDark
        if usesParchment, let tuned = Self.tunedForParchment[listColor] {
            self = tuned
            return
        }

        // Clear stays close to the real list colors. The other styles are quieter.
        let hue = theme.style == .clear ? listColor : listColor.blended(with: palette.inkMuted, amount: 0.3)
        background = palette.canvas.blended(with: hue, amount: theme.isDark ? 0.3 : 0.24)

        // Keep a trace of the hue, then move toward black or white until small text passes WCAG AA.
        text = palette.ink.blended(with: hue, amount: 0.35)
            .readable(on: background, ratio: 4.5, toward: theme.isDark ? .white : .black)
    }

    /// Guess: the plan names these by hue, so they are keyed by the matching macOS system color.
    private static let tunedForParchment: [RGBColor: BadgeColors] = [
        RGBColor(hex: 0x34C759): BadgeColors(background: RGBColor(hex: 0xDCE6D2), text: RGBColor(hex: 0x4F6041)),
        RGBColor(hex: 0xFFCC00): BadgeColors(background: RGBColor(hex: 0xF0E0B2), text: RGBColor(hex: 0x6E5825)),
        RGBColor(hex: 0xFF2D55): BadgeColors(background: RGBColor(hex: 0xEBD1D1), text: RGBColor(hex: 0x6E4646)),
        RGBColor(hex: 0xFF9500): BadgeColors(background: RGBColor(hex: 0xF0CEBE), text: RGBColor(hex: 0x734935)),
    ]
}

extension RGBColor {
    static let black = RGBColor(hex: 0x000000)
    static let white = RGBColor(hex: 0xFFFFFF)
    /// Where the color picker starts: a teal, which no scheme has.
    static let defaultOwn = RGBColor(hex: 0x2E7D86)
}
