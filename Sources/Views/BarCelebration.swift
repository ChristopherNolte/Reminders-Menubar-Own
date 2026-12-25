import SwiftUI

/// Plays once over the full progress bar each time `trigger` changes: a gleam runs along the
/// bar and small sparks rise behind it.
struct BarCelebration: View {
    let trigger: Int
    let barHeight: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?

    var body: some View {
        ZStack {
            if let start {
                TimelineView(.animation) { context in
                    CelebrationFrame(
                        time: context.date.timeIntervalSince(start), barHeight: barHeight, isCalm: reduceMotion
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) { start = .now }
        .task(id: start) {
            guard start != nil else { return }
            try? await Task.sleep(for: .seconds(CelebrationFrame.duration))
            guard !Task.isCancelled else { return }
            start = nil
        }
    }
}

/// One moment of the celebration. It lies centered on the bar and reaches beyond it.
struct CelebrationFrame: View {
    /// The first part lets the bar finish filling.
    static let duration: Double = 2
    private static let fillTime = 0.3
    private static let sweepTime = 0.55
    private static let sparkCount = 22
    /// Room for the sparks around the bar.
    private static let margin = CGSize(width: 14, height: 60)

    let time: Double
    let barHeight: Double
    /// Only a soft glow, for people who turn on Reduce Motion.
    let isCalm: Bool

    @Environment(\.theme) private var theme

    var body: some View {
        Canvas { context, size in
            let bar = CGRect(
                x: Self.margin.width, y: size.height / 2 - barHeight / 2,
                width: size.width - 2 * Self.margin.width, height: barHeight
            )
            let elapsed = time - Self.fillTime
            guard elapsed > 0 else { return }
            drawGlow(in: context, bar: bar, elapsed: elapsed)
            guard !isCalm else { return }
            drawGleam(in: context, bar: bar, elapsed: elapsed)
            for index in 0..<Self.sparkCount {
                drawSpark(index, in: context, bar: bar, elapsed: elapsed)
            }
        }
        .padding(.horizontal, -Self.margin.width)
        .padding(.vertical, -Self.margin.height)
    }

    private var colors: [Color] {
        let ornaments = theme.ornament.map { [$0.metal] } ?? []
        return (theme.progressColors + ornaments).map(\.color)
    }

    private func drawGlow(in context: GraphicsContext, bar: CGRect, elapsed: Double) {
        let strength = sin(.pi * min(elapsed / 1.3, 1))
        var glow = context
        glow.opacity = 0.07 * strength
        // Layers instead of a blur filter, which needs a graphics feature some Macs lack.
        for spread in 1...7 {
            let layer = bar.insetBy(dx: -Double(spread), dy: -Double(spread))
            glow.fill(Capsule().path(in: layer), with: .color(colors[0]))
        }
    }

    private func drawGleam(in context: GraphicsContext, bar: CGRect, elapsed: Double) {
        let position = elapsed / Self.sweepTime
        guard position < 1.2 else { return }
        var gleam = context
        gleam.clip(to: Capsule().path(in: bar))
        let center = bar.minX + bar.width * position
        let band = CGRect(x: center - 35, y: bar.minY, width: 70, height: bar.height)
        gleam.fill(Path(band), with: .linearGradient(
            Gradient(colors: [.white.opacity(0), .white.opacity(0.9), .white.opacity(0)]),
            startPoint: CGPoint(x: band.minX, y: 0), endPoint: CGPoint(x: band.maxX, y: 0)
        ))
    }

    private func drawSpark(_ index: Int, in context: GraphicsContext, bar: CGRect, elapsed: Double) {
        let place = (Double(index) + 0.2 + 0.6 * Self.scatter(index, 1)) / Double(Self.sparkCount)
        // Each spark leaves as the gleam passes it.
        let age = elapsed - place * Self.sweepTime
        let life = 0.7 + 0.35 * Self.scatter(index, 2)
        guard age > 0, age < life else { return }

        let rise = (55 + 45 * Self.scatter(index, 3)) * age - 55 * age * age
        let drift = 26 * (Self.scatter(index, 4) - 0.5) * age
        let remaining = 1 - age / life
        var spark = context
        spark.opacity = min(1, 2 * remaining)
        spark.translateBy(x: bar.minX + bar.width * place + drift, y: bar.midY - rise)
        spark.rotate(by: .degrees(220 * (Self.scatter(index, 5) - 0.5) * age))
        let radius = (2 + 2.2 * Self.scatter(index, 6)) * (0.4 + 0.6 * remaining)
        spark.fill(shape(index, radius: radius), with: .color(colors[index % colors.count]))
    }

    /// Four-pointed stars and dots, or petals in Art Nouveau.
    private func shape(_ index: Int, radius: Double) -> Path {
        if theme.style == .artNouveau {
            var petal = Path()
            petal.move(to: CGPoint(x: 0, y: -1.5 * radius))
            petal.addQuadCurve(to: CGPoint(x: 0, y: 1.5 * radius), control: CGPoint(x: 1.6 * radius, y: 0))
            petal.addQuadCurve(to: CGPoint(x: 0, y: -1.5 * radius), control: CGPoint(x: -1.6 * radius, y: 0))
            return petal
        }
        guard index.isMultiple(of: 2) else {
            let dot = 0.6 * radius
            return Path(ellipseIn: CGRect(x: -dot, y: -dot, width: 2 * dot, height: 2 * dot))
        }
        let tips = [(0.0, -1.6), (1.6, 0.0), (0.0, 1.6), (-1.6, 0.0)].map {
            CGPoint(x: $0.0 * radius, y: $0.1 * radius)
        }
        var star = Path()
        star.move(to: tips[3])
        for tip in tips { star.addQuadCurve(to: tip, control: .zero) }
        return star
    }

    /// A fixed, scattered value from 0 to 1, so every frame agrees on where a spark is.
    private static func scatter(_ index: Int, _ salt: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return value - value.rounded(.down)
    }
}
