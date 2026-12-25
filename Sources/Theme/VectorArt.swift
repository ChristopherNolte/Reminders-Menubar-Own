import SwiftUI

/// One path of a drawing, in the SVG notation docs/preview.html uses.
struct VectorLayer: Sendable {
    var path: String
    var fill: RGBColor?
    var fillOpacity = 1.0
    var stroke: RGBColor?
    var strokeOpacity = 1.0
    var width = 1.0
}

/// Draws layers scaled to fit, centered, like an SVG with a viewBox.
struct VectorArt: View {
    let viewBox: CGSize
    let layers: [VectorLayer]

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / viewBox.width, size.height / viewBox.height)
            context.translateBy(
                x: (size.width - viewBox.width * scale) / 2,
                y: (size.height - viewBox.height * scale) / 2
            )
            context.scaleBy(x: scale, y: scale)

            for layer in layers {
                let path = Path(svg: layer.path)
                if let fill = layer.fill {
                    context.fill(path, with: .color(fill.color.opacity(layer.fillOpacity)))
                }
                if let stroke = layer.stroke {
                    context.stroke(
                        path,
                        with: .color(stroke.color.opacity(layer.strokeOpacity)),
                        style: StrokeStyle(lineWidth: layer.width, lineCap: .round, lineJoin: .round)
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension Path {
    /// Reads the small part of SVG path syntax the artwork needs: absolute M, L, C and Z,
    /// each command written out, with numbers separated by spaces. Stops at anything else.
    init(svg: String) {
        self.init()
        var tokens = svg
            .replacing(/[MLCZ]/) { " \($0.output) " }
            .split(separator: " ")[...]

        func point() -> CGPoint? {
            guard let x = tokens.popFirst().flatMap({ Double($0) }),
                  let y = tokens.popFirst().flatMap({ Double($0) }) else { return nil }
            return CGPoint(x: x, y: y)
        }

        while let command = tokens.popFirst() {
            switch command {
            case "M":
                guard let end = point() else { return }
                move(to: end)
            case "L":
                guard let end = point() else { return }
                addLine(to: end)
            case "C":
                guard let control1 = point(), let control2 = point(), let end = point() else { return }
                addCurve(to: end, control1: control1, control2: control2)
            case "Z":
                closeSubpath()
            default:
                return
            }
        }
    }
}
