import AppKit
import Observation

/// The theme choices. Each one is saved as soon as it changes.
@MainActor
@Observable
final class ThemeSettings {
    var style: ThemeStyle {
        didSet { defaults.set(style.rawValue, forKey: Key.style) }
    }
    /// The active style's color. Clear remembers its own, and the other two styles share one.
    var color: ThemeColor {
        get { style == .clear ? clearColor : sharedColor }
        set { if style == .clear { clearColor = newValue } else { sharedColor = newValue } }
    }
    private var clearColor: ThemeColor {
        didSet { defaults.set(clearColor.rawValue, forKey: Key.clearColor) }
    }
    private var sharedColor: ThemeColor {
        didSet { defaults.set(sharedColor.rawValue, forKey: Key.color) }
    }
    /// What `.own` stands for, in every style. Kept while another color is active.
    var ownColor: RGBColor {
        didSet { defaults.set(ownColor.hexText, forKey: Key.ownColor) }
    }
    var appearance: ThemeAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        style = Self.saved(Key.style, in: defaults) ?? .clear
        clearColor = Self.saved(Key.clearColor, in: defaults) ?? .blue
        sharedColor = Self.saved(Key.color, in: defaults) ?? .parchment
        ownColor = defaults.string(forKey: Key.ownColor).flatMap { RGBColor(hexText: $0) } ?? .defaultOwn
        appearance = Self.saved(Key.appearance, in: defaults) ?? .auto
    }

    func theme(isDark: Bool) -> Theme {
        Theme(style: style, color: color, ownColor: ownColor, isDark: isDark)
    }

    /// Nil when nothing was saved, or when it no longer names a choice.
    private static func saved<Choice: RawRepresentable<String>>(_ key: String, in defaults: UserDefaults) -> Choice? {
        guard let value = defaults.string(forKey: key) else { return nil }
        return Choice(rawValue: value)
    }

    private enum Key {
        static let style = "theme.style"
        static let color = "theme.color"
        static let clearColor = "theme.clearColor"
        static let ownColor = "theme.ownColor"
        static let appearance = "theme.appearance"
    }
}

extension ThemeAppearance {
    /// What a window has to be set to. Auto resolves to what macOS uses now.
    @MainActor
    var appKitAppearance: NSAppearance? {
        let name: NSAppearance.Name = switch self {
        case .light: .aqua
        case .dark: .darkAqua
        case .auto: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) ?? .aqua
        }
        return NSAppearance(named: name)
    }
}
