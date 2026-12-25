import AppKit

/// Plays when a reminder is checked off. `docs/make-sounds.py` makes both sounds.
@MainActor
final class CheckOffSounds {
    /// On unless the user turned the sounds off in Settings.
    static let isEnabledKey = "sounds.checkOff"

    static let checkOff = "CheckOff"
    /// Begins with the check-off sound, so it plays instead of that one and not on top of it.
    static let barFull = "BarFull"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func play(fillsBar: Bool) {
        guard defaults.object(forKey: Self.isEnabledKey) as? Bool ?? true else { return }
        let sound = NSSound(named: fillsBar ? Self.barFull : Self.checkOff)
        // Start over when reminders are checked off quickly one after another.
        sound?.stop()
        sound?.play()
    }
}
