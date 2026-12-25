import AppKit

enum AppSound: String, CaseIterable {
    // docs/make-sounds.py makes the first two. Glass comes with macOS.
    case checkOff = "CheckOff"
    /// Begins with the check-off sound, so it plays instead of that one and not on top of it.
    case barFull = "BarFull"
    case timerEnd = "Glass"
}

/// Plays the app's sounds at the volume chosen in Settings.
@MainActor
struct SoundPlayer {
    /// From 0, which is silent, to 1.
    static let volumeKey = "sounds.volume"
    /// The switch that the volume replaced.
    private static let oldSwitchKey = "sounds.checkOff"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.object(forKey: Self.volumeKey) == nil, defaults.object(forKey: Self.oldSwitchKey) as? Bool == false {
            defaults.set(0.0, forKey: Self.volumeKey)
        }
        defaults.removeObject(forKey: Self.oldSwitchKey)
    }

    var volume: Double { min(max(defaults.object(forKey: Self.volumeKey) as? Double ?? 1, 0), 1) }

    /// Loudness is heard roughly by ratio, so squaring makes the slider's middle sound like the middle.
    var gain: Float { Float(volume * volume) }

    func play(_ sound: AppSound) {
        guard gain > 0, let player = NSSound(named: sound.rawValue) else { return }
        // Start over when reminders are checked off quickly one after another.
        player.stop()
        player.volume = gain
        player.play()
    }
}
