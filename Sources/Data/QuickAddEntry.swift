import Foundation
import Observation

/// What the user is typing into the quick add window.
@MainActor
@Observable
final class QuickAddEntry {
    var title = "" {
        didSet { if title.isEmpty { keptPhrase = nil } }
    }
    private(set) var isSaving = false
    /// Nil until the user picks another list than the default.
    private var chosenListID: ReminderList.ID?
    /// The time phrase that the user wants to keep in the title.
    private var keptPhrase: String?
    private let model: RemindersViewModel

    init(model: RemindersViewModel) {
        self.model = model
    }

    var lists: [ReminderList] { model.lists }

    /// Where the reminder goes.
    var list: ReminderList? { lists.first { $0.id == chosenListID } ?? model.defaultList }

    /// The time recognized in the title, such as "in 2h".
    var timePhrase: TimePhrase? {
        TimePhrase(in: title).flatMap { $0.text == keptPhrase ? nil : $0 }
    }

    func keepTimePhraseAsText() { keptPhrase = timePhrase?.text }

    /// Why nothing can be added right now, or why the last try failed.
    var problem: String? {
        if let error = model.loadError { return error.localizedDescription }
        if let message = model.changeErrorMessage { return "Not saved. \(message)" }
        return model.hasLoaded && lists.isEmpty ? "There is no list to add to." : nil
    }

    func choose(_ list: ReminderList) { chosenListID = list.id }

    /// Steps through the lists, and around at either end.
    func moveChoice(by step: Int) {
        guard let list, let index = lists.firstIndex(of: list) else { return }
        choose(lists[(index + step + lists.count) % lists.count])
    }

    func clear() {
        title = ""
        chosenListID = nil
    }

    /// Returns whether the reminder was saved. If not, the text stays.
    func submit() async -> Bool {
        guard let list, !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        let isSaved = await model.quickAdd(title: title, to: list.id, timePhrase: timePhrase)
        if isSaved { clear() }
        return isSaved
    }
}
