import Foundation
import Observation

/// The popover's state: what the store holds, plus the active category and list.
@MainActor
@Observable
final class RemindersViewModel {
    var category: ReminderCategory = .all
    /// Nil shows every list.
    var selectedListID: ReminderList.ID?
    var isShowingSettings = false

    private(set) var lists: [ReminderList] = []
    private(set) var items: [ReminderItem] = []
    private(set) var errorMessage: String?
    /// The time the current rows were worked out for.
    private(set) var currentDate: Date

    private let dataSource: any RemindersDataSource
    private let now: () -> Date
    @ObservationIgnored private var expiryTask: Task<Void, Never>?

    init(dataSource: any RemindersDataSource, now: @escaping () -> Date = { Date() }) {
        self.dataSource = dataSource
        self.now = now
        currentDate = now()
    }

    var visibleItems: [ReminderItem] { filter(for: category).visibleItems(in: items) }

    var progress: (completed: Int, total: Int) { filter(for: category).progress(in: items) }

    /// Whether nothing narrows the list, which is when the All tab is selected.
    var isShowingEverything: Bool { category == .all && selectedListID == nil }

    /// The All tab: clears the list and the category.
    func showEverything() {
        category = .all
        selectedListID = nil
    }

    /// A choice in the title menu. Choosing the active category again clears it.
    func toggleCategory(_ category: ReminderCategory) {
        self.category = self.category == category ? .all : category
    }

    /// Counts cover every list, whichever tab is open, as in docs/preview.html.
    func count(for category: ReminderCategory) -> Int {
        ReminderFilter(category: category, listID: nil, now: currentDate).count(in: items)
    }

    func list(for item: ReminderItem) -> ReminderList? {
        lists.first { $0.id == item.listID }
    }

    func refresh() async {
        await perform {}
    }

    /// Returns whether the reminder was saved, so the caller knows to keep the text if not.
    @discardableResult
    func add(title: String) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        // Until Settings has a default list, All adds to the first one.
        guard !title.isEmpty, let listID = selectedListID ?? lists.first?.id else { return false }
        let draft = ReminderDraft(title: title, listID: listID, category: category, now: now())
        return await perform { try await self.dataSource.add(draft) }
    }

    func toggleCompletion(of item: ReminderItem) async {
        await perform { try await self.dataSource.setCompleted(!item.isCompleted, for: item.id) }
    }

    /// Runs a change, then reloads everything from the store.
    @discardableResult
    private func perform(_ change: () async throws -> Void) async -> Bool {
        do {
            try await change()
            lists = try await dataSource.lists()
            items = try await dataSource.reminders()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
        if let selectedListID, !lists.contains(where: { $0.id == selectedListID }) {
            self.selectedListID = nil
        }
        advanceClock()
        return true
    }

    /// Drops completed rows whose 15 seconds are up, and wakes again for the next one.
    private func advanceClock() {
        expiryTask?.cancel()
        currentDate = now()
        guard let next = items.compactMap(\.graceEnd).filter({ $0 > currentDate }).min() else { return }
        let delay = next.timeIntervalSince(currentDate)
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.advanceClock()
        }
    }

    private func filter(for category: ReminderCategory) -> ReminderFilter {
        ReminderFilter(category: category, listID: selectedListID, now: currentDate)
    }
}
