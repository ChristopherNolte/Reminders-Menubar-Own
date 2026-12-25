import Foundation
import Observation

/// What the user is typing into the quick add window.
@MainActor
@Observable
final class QuickAddEntry {
    var title = ""
    private(set) var isSaving = false
    /// Nil until the user picks another list than the default.
    private var chosenListID: ReminderList.ID?
    private let model: RemindersViewModel

    init(model: RemindersViewModel) {
        self.model = model
    }

    var lists: [ReminderList] { model.lists }

    /// Where the reminder goes.
    var list: ReminderList? { lists.first { $0.id == chosenListID } ?? model.defaultList }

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
        let isSaved = await model.quickAdd(title: title, to: list.id)
        if isSaved { clear() }
        return isSaved
    }
}
