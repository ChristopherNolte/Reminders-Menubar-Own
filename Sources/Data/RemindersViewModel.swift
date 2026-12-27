import Foundation
import Observation

/// The popover's state: what the store holds, plus the active category and list.
@MainActor
@Observable
final class RemindersViewModel {
    var category: ReminderCategory = .all {
        didSet { if category != oldValue { filterChanged() } }
    }
    /// Nil shows every list.
    var selectedListID: ReminderList.ID? {
        didSet { if selectedListID != oldValue { filterChanged() } }
    }
    var isShowingSettings = false

    /// The reminder being typed into the add field, or nil while the field is empty.
    var newReminder: ReminderDraft?
    /// Set when the user clicked away from the details of a new reminder, which keeps what was typed.
    private var isNewReminderFolded = false
    /// The reminder whose details are open.
    var edit: ReminderEdit?
    /// Set when the user tries to leave an edit that has unsaved changes.
    private(set) var asksToFinishEdit = false

    /// The reminder that was just deleted, while Undo shows. Apps can't bring a reminder back, so it
    /// stays in Apple Reminders until then.
    private(set) var undoableDelete: ReminderItem?
    /// The last sort, until the user drags a reminder up or down. Then undoing it would lose that move.
    private(set) var undoableSort: ReminderSort?
    @ObservationIgnored private var orderBeforeSort: [ReminderItem.ID] = []
    /// Reminders whose sub-reminders are hidden.
    private var collapsedIDs: Set<ReminderItem.ID> {
        didSet { defaults?.set(collapsedIDs.sorted(), forKey: Self.collapsedKey) }
    }
    /// Being deleted in Apple Reminders right now.
    private var deletingIDs: Set<ReminderItem.ID> = []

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
    /// Called with a reminder whose checking off was saved.
    @ObservationIgnored var onCompletion: (ReminderItem) -> Void = { _ in }
    /// Called when reminders were loaded, or one was deleted.
    @ObservationIgnored var onItemsChange: () -> Void = {}
    let quickAddSettings: QuickAddSettings
    private let dataSource: any RemindersDataSource
    private let now: () -> Date
    private let listOrder: SavedOrder
    private let reminderOrder: SavedOrder
    private var rounds: ProgressRounds
    private let defaults: UserDefaults?
    private static let roundsKey = "progress.rounds"
    private static let collapsedKey = "reminders.collapsed"
    private var defaultListID: ReminderList.ID?
    /// What `newReminder` started from, to tell whether the user set any details.
    @ObservationIgnored private var newReminderDefaults: ReminderDraft?
    /// The time phrase that the user wants to keep in the new reminder's title.
    private var keptPhrase: String?
    /// Keeps a second Return or click from saving twice.
    @ObservationIgnored private var isSaving = false
    private let undoTime: Duration
    @ObservationIgnored private var undoTask: Task<Void, Never>?
    @ObservationIgnored private var deleteTask: Task<Void, Never>?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var latestLoad = 0

    /// `defaults` remembers the progress bar's rounds and the hidden sub-reminders between launches.
    init(
        dataSource: any RemindersDataSource, listOrder: SavedOrder = SavedOrder(.lists),
        reminderOrder: SavedOrder = SavedOrder(.reminders),
        quickAddSettings: QuickAddSettings = QuickAddSettings(),
        defaults: UserDefaults? = nil, undoTime: Duration = .seconds(6), now: @escaping () -> Date = { Date() }
    ) {
        self.dataSource = dataSource
        self.listOrder = listOrder
        self.reminderOrder = reminderOrder
        self.quickAddSettings = quickAddSettings
        self.defaults = defaults
        self.undoTime = undoTime
        collapsedIDs = Set(defaults?.stringArray(forKey: Self.collapsedKey) ?? [])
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

    /// Leaves out what the user deleted, even before Apple Reminders knows. Sub-reminders go with
    /// their parent.
    private var remainingItems: [ReminderItem] {
        let deletedIDs = undoableDelete.map { deletingIDs.union([$0.id]) } ?? deletingIDs
        return items.filter { item in
            !deletedIDs.contains(item.id) && !(item.parentID.map(deletedIDs.contains) ?? false)
        }
    }

    /// The list as it shows, with sub-reminders under their parents.
    var rows: [ReminderRow] {
        filter(for: category).rows(in: remainingItems, editing: edit?.id, collapsed: collapsedIDs)
    }

    var visibleItems: [ReminderItem] { rows.map(\.item) }

    /// Every reminder in the user's order, whatever shows, with sub-reminders after their parents.
    var outlinedIDs: [ReminderItem.ID] { ReminderRow.outline(items).map(\.id) }

    /// Shows or hides the sub-reminders under a row.
    func toggleSubs(of row: ReminderRow) {
        guard collapsedIDs.contains(row.id) else {
            // Its open details would lose their place.
            if let edit, rows.contains(where: { $0.id == edit.id && $0.parentID == row.id }), !closeEdit() { return }
            collapsedIDs.insert(row.id)
            return
        }
        collapsedIDs.remove(row.id)
    }

    /// The reminders still to do in the current tab and category, in order.
    var openVisibleItems: [ReminderItem] { visibleItems.filter { !$0.isCompleted } }

    /// Nil once the reminder is checked off or deleted.
    func openItem(_ id: ReminderItem.ID) -> ReminderItem? {
        remainingItems.first { $0.id == id && !$0.isCompleted }
    }

    var progress: (completed: Int, total: Int) { filter(for: category).progress(in: remainingItems, rounds: rounds) }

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

    /// Counts cover every list, whichever tab is open.
    func count(for category: ReminderCategory) -> Int {
        ReminderFilter(category: category, listID: nil, now: currentDate).count(in: remainingItems)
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

    // MARK: Moving reminders

    /// What a reminder can trade places with, itself included: rows with their sub-reminders.
    func reorderBlocks(of id: ReminderItem.ID) -> [[ReminderRow]] {
        filter(for: category).reorderBlocks(of: id, in: rows)
    }

    /// Remembers the new place. Every tab and category shares one order. Sub-reminders follow their
    /// parent wherever they are in it, so only `id` moves.
    func moveReminder(_ id: ReminderItem.ID, to place: ReminderPlace) {
        let (shownID, offset) = switch place {
        case .before(let id): (id, 0)
        case .after(let id): (id, 1)
        }
        // Below another reminder's last sub-reminder means after that whole reminder.
        let rows = rows
        let shownParentID = rows.first { $0.id == shownID }?.parentID
        let isSibling = shownParentID == rows.first { $0.id == id }?.parentID
        let neighborID = isSibling ? shownID : shownParentID ?? shownID
        var reordered = items
        guard id != neighborID, let current = reordered.firstIndex(where: { $0.id == id }) else { return }
        let item = reordered.remove(at: current)
        guard let neighbor = reordered.firstIndex(where: { $0.id == neighborID }) else { return }
        reordered.insert(item, at: neighbor + offset)
        items = reordered
        reminderOrder.save(items)
        undoableSort = nil
    }

    /// Rearranges the reminders of every list once. Later moves and new reminders are not sorted again.
    func sortReminders(by sort: ReminderSort) {
        // After several sorts in a row, Undo leads back to the user's own order.
        if undoableSort == nil { orderBeforeSort = items.map(\.id) }
        items = sort.sorted(items)
        reminderOrder.save(items)
        undoableSort = sort
    }

    func undoSort() {
        guard undoableSort != nil else { return }
        let places = Dictionary(zip(orderBeforeSort, 0...), uniquingKeysWith: { first, _ in first })
        // Reminders added since the sort stay at the end.
        items = items.filter { places[$0.id] != nil }
            .sorted { places[$0.id, default: 0] < places[$1.id, default: 0] }
            + items.filter { places[$0.id] == nil }
        reminderOrder.save(items)
        undoableSort = nil
    }

    /// Moves a reminder up or down by one, for VoiceOver.
    func moveReminder(_ id: ReminderItem.ID, up: Bool) {
        let blocks = reorderBlocks(of: id)
        guard let index = blocks.firstIndex(where: { $0[0].id == id }) else { return }
        let target = up ? index - 1 : index + 1
        guard blocks.indices.contains(target) else { return }
        moveReminder(id, to: up ? .before(blocks[target][0].id) : .after(blocks[target][0].id))
    }

    /// Moves a reminder to another list, and changes nothing else about it.
    func moveReminder(_ id: ReminderItem.ID, toList listID: ReminderList.ID) async {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].listID != listID,
              lists.contains(where: { $0.id == listID }) else { return }
        // Its open details would show the old list. With unsaved changes, they ask to finish first.
        if edit?.id == id, !closeEdit() { return }
        let original = ReminderDraft(items[index])
        var draft = original
        draft.listID = listID
        // Show it at once. The load after saving corrects this if saving fails.
        // Apps can't move a reminder with sub-reminders, so that one only leads to the message.
        if !items.contains(where: { $0.parentID == id }) { items[index].listID = listID }
        await perform { [draft] in try await self.dataSource.update(id, from: original, to: draft) }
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

    // MARK: Adding

    /// The text in the add field. Typing opens the details, and emptying the field closes them
    /// unless some were set.
    var newTitle: String {
        get { newReminder?.title ?? "" }
        set {
            guard newValue != newTitle else { return }
            // Only one set of details is open at a time.
            if !newValue.isEmpty { closeEdit() }
            if newReminder == nil { startNewReminder() }
            newReminder?.title = newValue
            isNewReminderFolded = false
            if newValue.isEmpty { keptPhrase = nil }
            if newValue.isEmpty, !hasNewDetails { newReminder = nil }
        }
    }

    var isShowingNewDetails: Bool { newReminder != nil && edit == nil && !isNewReminderFolded }

    private var hasNewDetails: Bool {
        guard var details = newReminder, let newReminderDefaults else { return false }
        details.title = newReminderDefaults.title
        return details != newReminderDefaults
    }

    private func startNewReminder() {
        let listID = selectedListID ?? defaultList?.id ?? ""
        newReminderDefaults = ReminderDraft(title: "", listID: listID, category: category, now: now())
        newReminder = newReminderDefaults
    }

    /// The defaults depend on the tab and category, so follow them until the user sets something.
    private func updateNewReminderDefaults() {
        guard let title = newReminder?.title, !hasNewDetails else { return }
        startNewReminder()
        newReminder?.title = title
    }

    /// A click on the add field.
    func unfoldNewDetails() { isNewReminderFolded = false }

    func cancelNewReminder() {
        newReminder = nil
        keptPhrase = nil
    }

    /// The time recognized in the title, such as "in 2h". A date or time set by hand wins.
    var newTimePhrase: TimePhrase? {
        guard let newReminder, newReminder.due == newReminderDefaults?.due,
              let phrase = TimePhrase(in: newReminder.title), phrase.text != keptPhrase else { return nil }
        return phrase
    }

    func keepNewTimePhraseAsText() { keptPhrase = newTimePhrase?.text }

    /// Returns whether the reminder was saved. If not, the text and details stay.
    @discardableResult
    func addNewReminder() async -> Bool {
        guard let submitted = newReminder, submitted.hasTitle, !submitted.listID.isEmpty, !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        var draft = submitted.trimmed
        if let newTimePhrase { draft.apply(newTimePhrase, now: now()) }
        let isSaved = await perform { [draft] in try await self.dataSource.add(draft) }
        // Keep what was typed meanwhile.
        if isSaved, newReminder == submitted { cancelNewReminder() }
        return isSaved
    }

    // MARK: Editing

    /// A click on a reminder's text: opens its details, or closes them again.
    func toggleEdit(of item: ReminderItem) {
        let wasOpen = edit?.id == item.id
        guard closeEdit(), !wasOpen else { return }
        edit = ReminderEdit(item)
    }

    /// Closes the details, unless that would lose changes. Then it asks to save or cancel first.
    @discardableResult
    private func closeEdit() -> Bool {
        asksToFinishEdit = edit?.hasChanges == true
        if !asksToFinishEdit { edit = nil }
        return !asksToFinishEdit
    }

    func cancelEdit() {
        edit = nil
        asksToFinishEdit = false
    }

    /// A click in empty space: drops unsaved changes to a reminder, but keeps a new one for later.
    func closeDetails() {
        cancelEdit()
        isNewReminderFolded = true
    }

    func saveEdit() async {
        guard let submitted = edit, submitted.draft.hasTitle, !isSaving else { return }
        guard submitted.hasChanges else { return cancelEdit() }
        let original = submitted.original
        let draft = submitted.draft.title == original.title ? submitted.draft : submitted.draft.trimmed
        isSaving = true
        defer { isSaving = false }
        let isSaved = await perform {
            try await self.dataSource.update(submitted.id, from: original, to: draft)
        }
        if isSaved, edit == submitted { cancelEdit() }
    }

    // MARK: Deleting

    /// Hides the reminder at once, and deletes it when the time for Undo is up.
    func deleteEditedReminder() {
        guard let item = items.first(where: { $0.id == edit?.id }), !isSaving else { return }
        // Only the last delete can be undone.
        endUndo()
        undoableDelete = item
        cancelEdit()
        onItemsChange()
        undoTask = Task { [weak self, undoTime] in
            try? await Task.sleep(for: undoTime)
            guard !Task.isCancelled else { return }
            self?.endUndo()
        }
    }

    func undoDelete() {
        undoTask?.cancel()
        undoableDelete = nil
    }

    var hasUnfinishedDelete: Bool { undoableDelete != nil || !deletingIDs.isEmpty }

    /// Call before quitting, or a reminder deleted a moment ago would come back.
    func finishDelete() async {
        endUndo()
        await deleteTask?.value
    }

    private func endUndo() {
        undoTask?.cancel()
        guard let id = undoableDelete?.id else { return }
        undoableDelete = nil
        deletingIDs.insert(id)
        let previous = deleteTask
        deleteTask = Task {
            await previous?.value
            // It may have been deleted on another device meanwhile.
            if items.contains(where: { $0.id == id }) {
                await perform { try await self.dataSource.delete(id) }
            }
            // If that failed, the reminder shows again beside the error message.
            deletingIDs.remove(id)
        }
    }

    private func filterChanged() {
        closeEdit()
        updateNewReminderDefaults()
    }

    /// Picks up changes made elsewhere, but never replaces what the user is editing.
    private func updateEdit() {
        guard let edit else { return }
        if let item = items.first(where: { $0.id == edit.id }) {
            if !edit.hasChanges { self.edit = ReminderEdit(item) }
        } else {
            cancelEdit()
        }
    }

    /// Adds from the quick add window. The popover's list and category don't matter there, so the
    /// reminder has a date only if its title named a time. Apple Reminders would otherwise notify
    /// about it as due today. Returns whether it was saved.
    func quickAdd(title: String, to listID: ReminderList.ID, timePhrase: TimePhrase? = nil) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        var draft = ReminderDraft(title: title, listID: listID, category: .all, now: now())
        draft.setDue(timePhrase?.due(from: now()))
        if let timePhrase { draft.title = timePhrase.remainingTitle }
        return await perform { [draft] in try await self.dataSource.add(draft) }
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
        onCompletion(item)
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
            self.items = reminderOrder.sorted(items)
            rounds.update(items: items, now: now())
            defaults?.set(try? JSONEncoder().encode(rounds), forKey: Self.roundsKey)
            loadError = nil
            updateEdit()
            updateNewReminderDefaults()
            onItemsChange()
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
