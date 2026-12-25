import Foundation
import Observation

/// The choices for adding reminders. Each one is saved as soon as it changes.
@MainActor
@Observable
final class QuickAddSettings {
    /// The list for new reminders while no list is selected. Nil follows the Reminders app.
    var defaultListID: ReminderList.ID? {
        didSet { defaults.set(defaultListID, forKey: Key.defaultList) }
    }
    /// Opens the quick add window from any app.
    var shortcut: KeyCombination {
        didSet { defaults.set(try? JSONEncoder().encode(shortcut), forKey: Key.shortcut) }
    }
    /// While the user presses a new shortcut, the old one has to stay quiet.
    var isRecordingShortcut = false
    /// Whether macOS refused the shortcut.
    var isShortcutRefused = false

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaultListID = defaults.string(forKey: Key.defaultList)
        shortcut = defaults.data(forKey: Key.shortcut)
            .flatMap { try? JSONDecoder().decode(KeyCombination.self, from: $0) } ?? .quickAddDefault
    }

    private enum Key {
        static let defaultList = "quickAdd.defaultList"
        static let shortcut = "quickAdd.shortcut"
    }
}
