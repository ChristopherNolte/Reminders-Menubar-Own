import SwiftUI

/// The colors of the active style as swatches. The last one opens a picker for any color.
struct ColorSettings: View {
    @Bindable var settings: ThemeSettings
    @State var isPicking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsRow("Color", detail: settings.color.name) {
                HStack(spacing: 5) {
                    ForEach(settings.style.colors) { color in
                        ColorSwatch(
                            color: color, ownColor: settings.ownColor, isSelected: settings.color == color,
                            isOpen: color == .own && isPickerOpen
                        ) {
                            isPicking = color == .own && !isPickerOpen
                            settings.color = color
                        }
                    }
                }
            }
            if isPickerOpen {
                ColorPickerPanel(color: $settings.ownColor)
                    .padding(.bottom, 4)
            }
        }
    }

    private var isPickerOpen: Bool { isPicking && settings.color == .own }
}

/// A scheme shows the light version's accent beside the dark version's background. The user's own color has a
/// rainbow ring instead.
private struct ColorSwatch: View {
    let color: ThemeColor
    let ownColor: RGBColor
    let isSelected: Bool
    let isOpen: Bool
    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            circle
                .frame(width: 17, height: 17)
                .padding(3.5)
                .overlay {
                    Circle().strokeBorder(isSelected ? theme.palette.ink.color : .clear, lineWidth: 1.5)
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(color == .own ? "Pick any color" : color.name)
        .accessibilityLabel(color.name)
        .accessibilityValue(color == .own && isSelected ? (isOpen ? "Picker open" : "Picker closed") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var circle: some View {
        if color == .own {
            Circle()
                .fill(AngularGradient(colors: HSBColor.rainbow, center: .center))
                .overlay {
                    Circle().fill(ownColor.color)
                        .strokeBorder(theme.palette.canvas.color, lineWidth: 1)
                        .padding(3)
                }
        } else {
            HStack(spacing: 0) {
                Rectangle().fill(light.color)
                Rectangle().fill(ThemePalette.palette(for: color, isDark: true).canvas.color)
            }
            .clipShape(.circle)
            .overlay { Circle().strokeBorder(theme.palette.ink.color.opacity(0.3), lineWidth: 0.75) }
        }
    }

    private var light: RGBColor {
        // Onyx's bronze accent would look like Parchment here.
        color == .onyx ? RGBColor(hex: 0xC9C9C5) : ThemePalette.palette(for: color, isDark: false).accent
    }
}

/// Every color: shades of one hue in the field, below it the hues and a slider from dark to light, and the hex
/// code to type.
private struct ColorPickerPanel: View {
    @Binding var color: RGBColor

    /// Kept beside the color, because greys and black would forget the hue.
    @State private var hsb: HSBColor
    /// Kept for the same reason, for the way back from black or white on the dark to light slider.
    @State private var vividness: Double
    @State private var hex: String
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme

    init(color: Binding<RGBColor>) {
        _color = color
        let hsb = HSBColor(color.wrappedValue)
        _hsb = State(initialValue: hsb)
        _vividness = State(initialValue: hsb.vividness ?? 1)
        _hex = State(initialValue: color.wrappedValue.hexText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            shades
            ColorSlider(
                title: "Hue", colors: HSBColor.rainbow,
                handle: HSBColor(hue: hsb.hue, saturation: 1, brightness: 1).rgb, value: slider($hsb.hue)
            )
            HStack(spacing: 8) {
                sliderEnd("moon.fill")
                ColorSlider(
                    title: "Dark to light",
                    colors: [0, 0.5, 1].map { HSBColor(hue: hsb.hue, vividness: vividness, lightness: $0).rgb.color },
                    handle: hsb.rgb, value: slider(lightness)
                )
                sliderEnd("sun.max.fill")
            }
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(color.color)
                    .strokeBorder(theme.palette.ink.color.opacity(0.3), lineWidth: 0.75)
                    .frame(width: 36, height: 24)
                    .accessibilityHidden(true)
                TextField("Hex code", text: $hex, prompt: Text(""))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5).monospaced())
                    .foregroundStyle(theme.palette.ink.color)
                    .focused($isTyping)
                    .padding(.horizontal, 8)
                    .frame(width: 86, height: 24)
                    .background(theme.palette.input.color, in: .rect(cornerRadius: 6))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6).strokeBorder((isTyping ? theme.tint : theme.border).color)
                    }
                    .onSubmit { isTyping = false }
                if theme.palette.accent != color {
                    SettingsNote("Text uses a \(theme.isDark ? "lighter" : "darker") shade, so you can read it.")
                }
            }
            .frame(minHeight: 32)
        }
        .onChange(of: hsb) {
            color = hsb.rgb
            if !isTyping { hex = color.hexText }
        }
        // Each complete code applies while it is typed.
        .onChange(of: hex) {
            guard isTyping, let typed = RGBColor(hexText: hex) else { return }
            hsb = HSBColor(typed)
            vividness = hsb.vividness ?? vividness
        }
        // Whatever isn't a color gives way to the last one that was.
        .onChange(of: isTyping) {
            if !isTyping { hex = color.hexText }
        }
    }

    private var shades: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                HSBColor(hue: hsb.hue, saturation: 1, brightness: 1).rgb.color
                LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay {
                PickerHandle(color: hsb.rgb)
                    .position(x: hsb.saturation * size.width, y: (1 - hsb.brightness) * size.height)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                isTyping = false
                hsb.saturation = fraction(drag.location.x, of: size.width)
                hsb.brightness = 1 - fraction(drag.location.y, of: size.height)
                vividness = hsb.vividness ?? vividness
            })
        }
        .frame(height: 120)
        .accessibilityRepresentation {
            Slider(value: $hsb.saturation, in: 0...1) { Text("Saturation") }
            Slider(value: $hsb.brightness, in: 0...1) { Text("Brightness") }
        }
    }

    private var lightness: Binding<Double> {
        Binding(
            get: { hsb.lightness },
            set: { hsb = HSBColor(hue: hsb.hue, vividness: vividness, lightness: $0) }
        )
    }

    /// Sliding ends typing, so that the code follows along.
    private func slider(_ value: Binding<Double>) -> Binding<Double> {
        Binding(get: { value.wrappedValue }, set: { isTyping = false; value.wrappedValue = $0 })
    }

    private func sliderEnd(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11))
            .foregroundStyle(theme.palette.inkMuted.color)
            .frame(width: 14, height: 12)
            .accessibilityHidden(true)
    }
}

/// A slider that shows the colors it goes through.
private struct ColorSlider: View {
    let title: String
    let colors: [Color]
    let handle: RGBColor
    @Binding var value: Double

    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                .strokeBorder(.gray.opacity(0.5), lineWidth: 0.5)
                .overlay {
                    PickerHandle(color: handle).position(x: value * geometry.size.width, y: geometry.size.height / 2)
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    value = fraction(drag.location.x, of: geometry.size.width)
                })
        }
        .frame(height: 12)
        .help(title)
        .accessibilityRepresentation {
            Slider(value: $value, in: 0...1) { Text(title) }
        }
    }
}

private func fraction(_ position: Double, of length: Double) -> Double {
    min(max(position / length, 0), 1)
}

/// Marks the chosen spot. White with a dark edge, so it shows on every color.
private struct PickerHandle: View {
    let color: RGBColor

    var body: some View {
        Circle()
            .fill(color.color)
            .strokeBorder(.white, lineWidth: 2)
            .frame(width: 16, height: 16)
            .shadow(color: .black.opacity(0.5), radius: 1.5)
    }
}

private extension HSBColor {
    /// Red to red. Between these six, sRGB blends give the exact hues.
    static let rainbow = (0...6).map { HSBColor(hue: Double($0) / 6, saturation: 1, brightness: 1).rgb.color }
}
