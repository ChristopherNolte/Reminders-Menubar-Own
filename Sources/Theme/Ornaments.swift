import SwiftUI

/// The Art Nouveau artwork, with the same paths as docs/preview.html.
enum Ornament {
    static func topCorner(_ colors: BotanicalPalette) -> VectorArt {
        VectorArt(viewBox: CGSize(width: 64, height: 64), layers: [
            VectorLayer(path: "M8 56 C8 30 14 14 54 8", stroke: colors.metal, width: 1.2),
            VectorLayer(path: "M11 40 C17 31 24 27 32 23", stroke: colors.leafEdge, strokeOpacity: 0.8, width: 0.95),
            VectorLayer(
                path: "M18 19 C11 19 8 12 12 9 C16 6 22 10 21 16 C27 12 31 15 28 21 C24 24 19 22 18 19 Z",
                fill: colors.petal, stroke: colors.petalEdge, width: 0.9
            ),
            leaf("M11 32 C6 28 6 22 11 20 C14 23 14 28 11 32 Z", colors, opacity: 0.72),
            leaf("M31 11 C36 6 42 7 44 12 C40 15 35 15 31 11 Z", colors, opacity: 0.65),
            VectorLayer(path: "M12 44 C15 41 18 40 21 41", stroke: colors.metal, width: 0.9),
            VectorLayer(path: circle(x: 24, y: 28, radius: 1.4), fill: colors.metal),
        ])
    }

    /// Drawn for the top left. The frame flips it into the bottom corners.
    static func bottomCorner(_ colors: BotanicalPalette) -> VectorArt {
        VectorArt(viewBox: CGSize(width: 64, height: 64), layers: [
            VectorLayer(path: "M8 56 C8 30 14 14 54 8", stroke: colors.metal, width: 1.1),
            leaf("M18 18 C13 18 10 13 14 10 C17 8 22 11 20 16 Z", colors, opacity: 0.58),
            VectorLayer(path: circle(x: 25, y: 14, radius: 1.3), fill: colors.metal),
            VectorLayer(path: circle(x: 14, y: 26, radius: 1.1), fill: colors.metal),
        ])
    }

    /// The scroll to the left of the title.
    static func scroll(_ colors: BotanicalPalette) -> VectorArt {
        VectorArt(viewBox: CGSize(width: 56, height: 22), layers: [
            VectorLayer(path: "M54 11 C40 11 35 4 28 4 C22 4 19 8 22 11 C24 13 28 11 27 8", stroke: colors.metal, width: 1.15),
            VectorLayer(path: "M52 11 C38 11 30 17 20 17 C13 17 9 13 12 9", stroke: colors.metal, strokeOpacity: 0.82, width: 0.95),
            VectorLayer(path: "M17 11 C12 9 7 9 3 12", stroke: colors.metal, strokeOpacity: 0.8, width: 0.9),
        ])
    }

    /// The twig on the top edge of the quick-add field.
    static func twig(_ colors: BotanicalPalette, canvas: RGBColor) -> VectorArt {
        VectorArt(viewBox: CGSize(width: 40, height: 14), layers: [
            VectorLayer(path: "M2 12 C12 6 24 6 36 8", stroke: colors.metal, width: 0.95),
            VectorLayer(path: "M12 8 C14 3 18 2 21 5 C18 7 15 8 12 8 Z", fill: canvas, stroke: colors.metal, width: 0.8),
            leaf("M22 7 C25 3 29 3 31 6 C28 7 25 8 22 7 Z", colors, opacity: 0.5),
        ])
    }

    /// The smaller twig on the bottom edge, rotated half a turn when placed.
    static func smallTwig(_ colors: BotanicalPalette, canvas: RGBColor) -> VectorArt {
        VectorArt(viewBox: CGSize(width: 40, height: 14), layers: [
            VectorLayer(path: "M2 12 C12 6 24 6 36 8", stroke: colors.metal, width: 0.95),
            VectorLayer(path: "M14 8 C16 4 20 3 23 6 C20 8 17 8 14 8 Z", fill: canvas, stroke: colors.metal, width: 0.8),
        ])
    }

    static func tabLeaf(_ colors: BotanicalPalette) -> VectorArt {
        VectorArt(viewBox: CGSize(width: 18, height: 14), layers: [
            VectorLayer(
                path: "M1 12 C4 5 10 3 16 4 C13 8 8 11 1 12 Z",
                fill: colors.petal, fillOpacity: 0.7, stroke: colors.metal, width: 0.9
            ),
        ])
    }

    static func rosette(_ color: RGBColor) -> VectorArt {
        VectorArt(viewBox: CGSize(width: 24, height: 24), layers: [
            VectorLayer(path: circle(x: 12, y: 12, radius: 9.8), stroke: color, width: 1.35),
            VectorLayer(path: circle(x: 12, y: 12, radius: 7.4), stroke: color, strokeOpacity: 0.65, width: 1.35),
            VectorLayer(
                path: "M12 2.4 C15.2 6.8 17.2 8.8 21.6 12 C17.2 15.2 15.2 17.2 12 21.6 C8.8 17.2 6.8 15.2 2.4 12 C6.8 8.8 8.8 6.8 12 2.4 Z",
                stroke: color, strokeOpacity: 0.82, width: 1.35
            ),
        ])
    }

    private static func leaf(_ path: String, _ colors: BotanicalPalette, opacity: Double) -> VectorLayer {
        VectorLayer(path: path, fill: colors.leaf, fillOpacity: opacity, stroke: colors.leafEdge, width: 0.8)
    }

    private static func circle(x: Double, y: Double, radius r: Double) -> String {
        let k = r * 0.5523
        return """
        M\(x + r) \(y) C\(x + r) \(y + k) \(x + k) \(y + r) \(x) \(y + r) \
        C\(x - k) \(y + r) \(x - r) \(y + k) \(x - r) \(y) \
        C\(x - r) \(y - k) \(x - k) \(y - r) \(x) \(y - r) \
        C\(x + k) \(y - r) \(x + r) \(y - k) \(x + r) \(y) Z
        """
    }
}

/// The popover's background and frame for the active style.
struct ThemeBackground: View {
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            // Runs under the popover's arrow too, so the arrow matches.
            theme.surface.color.ignoresSafeArea()

            switch theme.style {
            case .clear:
                EmptyView()
            case .classic:
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(theme.palette.line.color)
                    .padding(7)
            case .artNouveau:
                if let ornament = theme.ornament {
                    artNouveau(ornament)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func artNouveau(_ colors: BotanicalPalette) -> some View {
        ZStack {
            RadialGradient(
                colors: [theme.isDark ? theme.palette.accent.color.opacity(0.08) : .white.opacity(0.42), .clear],
                center: .top, startRadius: 0, endRadius: 330
            )
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(colors.metal.color, lineWidth: 1.25)
                .padding(8)
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(colors.metal.color.opacity(0.7), lineWidth: 0.9)
                .padding(12)
        }
        .overlay(alignment: .topLeading) { corner(Ornament.topCorner(colors)) }
        .overlay(alignment: .topTrailing) { corner(Ornament.topCorner(colors)).scaleEffect(x: -1) }
        .overlay(alignment: .bottomLeading) { corner(Ornament.bottomCorner(colors)).scaleEffect(y: -1) }
        .overlay(alignment: .bottomTrailing) { corner(Ornament.bottomCorner(colors)).scaleEffect(x: -1, y: -1) }
    }

    private func corner(_ art: VectorArt) -> some View {
        art.frame(width: 52, height: 52)
    }
}
