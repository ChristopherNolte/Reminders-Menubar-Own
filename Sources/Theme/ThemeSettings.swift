import AppKit
import Observation

/// The theme choices. Each one is saved as soon as it changes.
@MainActor
@Observable
final class ThemeSettings {
    var style: ThemeStyle {
        didSet { defaults.set(style.rawValue, forKey: Key.style) }
    }
    /// Kept while Clear is active, so switching back restores it.
    var color: ThemeColor {
        didSet { defaults.set(color.rawValue, forKey: Key.color) }
    }
    var appearance: ThemeAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        style = Self.saved(Key.style, in: defaults) ?? .clear
        color = Self.saved(Key.color, in: defaults) ?? .parchment
        appearance = Self.saved(Key.appearance, in: defaults) ?? .auto
    }

    func theme(isDark: Bool) -> Theme {
        Theme(style: style, color: color, isDark: isDark)
    }

    /// Nil when nothing was saved, or when it no longer names a choice.
    private static func saved<Choice: RawRepresentable<String>>(_ key: String, in defaults: UserDefaults) -> Choice? {
        guard let value = defaults.string(forKey: key) else { return nil }
        return Choice(rawValue: value)
    }

    private enum Key {
        static let style = "theme.style"
        static let color = "theme.color"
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
