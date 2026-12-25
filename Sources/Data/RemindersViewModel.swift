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

    /// Called when checking a reminder off was saved, with whether that filled the progress bar.
    @ObservationIgnored var onCheckOff: (Bool) -> Void = { _ in }

    private let dataSource: any RemindersDataSource
    private let now: () -> Date
    private let listOrder: ListOrder
    private var rounds: ProgressRounds
    private let defaults: UserDefaults?
    private static let roundsKey = "progress.rounds"
    private var defaultListID: ReminderList.ID?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var latestLoad = 0

    /// `defaults` remembers the progress bar's rounds between launches.
    init(
        dataSource: any RemindersDataSource, listOrder: ListOrder = ListOrder(),
        defaults: UserDefaults? = nil, now: @escaping () -> Date = { Date() }
    ) {
        self.dataSource = dataSource
        self.listOrder = listOrder
        self.defaults = defaults
        rounds = defaults?.data(forKey: Self.roundsKey)
            .flatMap { try? JSONDecoder().decode(ProgressRounds.self, from: $0) } ?? ProgressRounds()
        self.now = now
        currentDate = now()
        dataSource.onChange = { [weak self] in self?.refreshSoon() }
    }

    /// Whether the user has to allow access in System Settings.
    var isAccessDenied: Bool {
        if case RemindersDataSourceError.accessDenied? = loadError { true } else { false }
    }

    var visibleItems: [ReminderItem] { filter(for: category).visibleItems(in: items) }

    var progress: (completed: Int, total: Int) { filter(for: category).progress(in: items, rounds: rounds) }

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

    /// Moves a list's tab to `index` among the lists, and remembers the new order.
    func moveList(_ id: ReminderList.ID, to index: Int) {
        guard let current = lists.firstIndex(where: { $0.id == id }), lists.indices.contains(index),
              current != index else { return }
        lists.insert(lists.remove(at: current), at: index)
        listOrder.save(lists)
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
        // All adds to the default list from the Reminders app.
        guard !title.isEmpty, let listID = selectedListID ?? defaultListID ?? lists.first?.id else { return false }
        let draft = ReminderDraft(title: title, listID: listID, category: category, now: now())
        return await perform { try await self.dataSource.add(draft) }
    }

    func toggleCompletion(of item: ReminderItem) async {
        let wasFull = isBarFull
        let isSaved = await perform {
            try await self.dataSource.setCompleted(!item.isCompleted, for: item.id)
        }
        guard isSaved, !item.isCompleted else { return }
        // The Completed category's bar is always full.
        let fillsBar = category != .completed && !wasFull && isBarFull
        if fillsBar { barFillCount += 1 }
        onCheckOff(fillsBar)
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
            self.lists = listOrder.sorted(lists)
            self.defaultListID = defaultListID
            self.items = items
            rounds.update(items: items, now: now())
            defaults?.set(try? JSONEncoder().encode(rounds), forKey: Self.roundsKey)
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
