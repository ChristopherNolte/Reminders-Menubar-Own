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
    /// False until the first load, which waits while macOS asks for permission.
    private(set) var hasLoaded = false
    /// Why the reminders can't be shown.
    private(set) var loadError: (any Error)?
    /// Why the last change wasn't saved. The reminders still show.
    private(set) var changeErrorMessage: String?
    /// Goes up each time checking a reminder off fills the progress bar.
    private(set) var barFillCount = 0
    /// The time the current rows were worked out for.
    private(set) var currentDate: Date

    let quickAddSettings: QuickAddSettings
    private let dataSource: any RemindersDataSource
    private let now: () -> Date
    private var defaultListID: ReminderList.ID?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var latestLoad = 0

    init(
        dataSource: any RemindersDataSource, quickAddSettings: QuickAddSettings = QuickAddSettings(),
        now: @escaping () -> Date = { Date() }
    ) {
        self.dataSource = dataSource
        self.quickAddSettings = quickAddSettings
        self.now = now
        currentDate = now()
        dataSource.onChange = { [weak self] in self?.refreshSoon() }
    }

    /// Whether the user has to allow access in System Settings.
    var isAccessDenied: Bool {
        if case RemindersDataSourceError.accessDenied? = loadError { true } else { false }
    }

    var visibleItems: [ReminderItem] { filter(for: category).visibleItems(in: items) }

    var progress: (completed: Int, total: Int) { filter(for: category).progress(in: items) }

    private var isBarFull: Bool { progress.total > 0 && progress.completed == progress.total }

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

    /// The list for new reminders while no list is selected: the one from Settings, or the Reminders
    /// app's default if none was chosen or the chosen one is missing.
    var defaultList: ReminderList? {
        lists.first { $0.id == quickAddSettings.defaultListID }
            ?? lists.first { $0.id == defaultListID }
            ?? lists.first
    }

    func refresh() async {
        changeErrorMessage = nil
        await load()
    }

    /// iCloud reports changes in bursts, so wait for a short pause and load once.
    private func refreshSoon() {
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.load()
        }
    }

    /// Returns whether the reminder was saved, so the caller knows to keep the text if not.
    @discardableResult
    func add(title: String) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let listID = selectedListID ?? defaultList?.id else { return false }
        let draft = ReminderDraft(title: title, listID: listID, category: category, now: now())
        return await perform { try await self.dataSource.add(draft) }
    }

    /// Adds from the quick add window. The popover's list and category don't matter there, so the
    /// reminder gets the same date as one added under All. Returns whether it was saved.
    func quickAdd(title: String, to listID: ReminderList.ID) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        let draft = ReminderDraft(title: title, listID: listID, category: .all, now: now())
        return await perform { try await self.dataSource.add(draft) }
    }

    func toggleCompletion(of item: ReminderItem) async {
        let wasFull = isBarFull
        let isSaved = await perform {
            try await self.dataSource.setCompleted(!item.isCompleted, for: item.id)
        }
        // The Completed category's bar is always full.
        if isSaved, !item.isCompleted, category != .completed, !wasFull, isBarFull { barFillCount += 1 }
    }

    /// Runs a change, then reloads everything from the store. Returns whether the change was saved.
    @discardableResult
    private func perform(_ change: () async throws -> Void) async -> Bool {
        do {
            try await change()
            changeErrorMessage = nil
        } catch {
            changeErrorMessage = error.localizedDescription
        }
        let isSaved = changeErrorMessage == nil
        await load()
        return isSaved
    }

    private func load() async {
        latestLoad += 1
        let thisLoad = latestLoad
        do {
            let lists = try await dataSource.lists()
            let defaultListID = try await dataSource.defaultListID()
            let items = try await dataSource.reminders()
            // A load that started later has newer data.
            guard thisLoad == latestLoad else { return }
            self.lists = lists
            self.defaultListID = defaultListID
            self.items = items
            loadError = nil
        } catch {
            guard thisLoad == latestLoad else { return }
            loadError = error
        }
        hasLoaded = true
        if let selectedListID, !lists.contains(where: { $0.id == selectedListID }) {
            self.selectedListID = nil
        }
        advanceClock()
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
