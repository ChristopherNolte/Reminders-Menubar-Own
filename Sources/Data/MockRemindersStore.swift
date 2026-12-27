#if DEBUG
import Foundation

/// In-memory sample data. Nothing touches Apple Reminders.
final class MockRemindersStore: RemindersDataSource {
    var onChange: (@MainActor () -> Void)?
    /// When set, every call fails with it.
    var error: (any Error)?
    /// When set, only saving changed details fails with it.
    var updateError: (any Error)?

    private let sampleLists: [ReminderList]
    private var items: [ReminderItem]
    private let now: () -> Date

    init(
        lists: [ReminderList] = MockRemindersStore.sampleLists,
        items: [ReminderItem]? = nil,
        now: @escaping () -> Date = { Date() }
    ) {
        sampleLists = lists
        self.items = items ?? Self.sampleItems(now: now())
        self.now = now
    }

    func lists() async throws -> [ReminderList] {
        try failIfNeeded()
        return sampleLists
    }

    func defaultListID() async throws -> ReminderList.ID? { sampleLists.first?.id }

    func reminders() async throws -> [ReminderItem] {
        try failIfNeeded()
        return items
    }

    func add(_ draft: ReminderDraft) async throws {
        try failIfNeeded()
        items.append(ReminderItem(
            id: UUID().uuidString,
            title: draft.title,
            notes: draft.notes,
            listID: draft.listID,
            due: draft.due,
            alert: draft.alert,
            repeats: draft.repeats,
            priority: draft.priority,
            isRepeating: draft.repeats != .never,
            creationDate: now()
        ))
    }

    func update(_ id: ReminderItem.ID, from original: ReminderDraft, to draft: ReminderDraft) async throws {
        try failIfNeeded()
        if let updateError { throw updateError }
        let index = try index(of: id)
        if draft.title != original.title { items[index].title = draft.title }
        if draft.notes != original.notes { items[index].notes = draft.notes }
        if draft.listID != original.listID {
            // On its own in another list, a sub-reminder leaves its parent.
            items[index].parentID = nil
            for index in items.indices where items[index].id == id || items[index].parentID == id {
                items[index].listID = draft.listID
            }
        }
        if draft.due != original.due { items[index].due = draft.due }
        if draft.alert != original.alert { items[index].alert = draft.alert }
        if draft.repeats != original.repeats {
            items[index].repeats = draft.repeats
            items[index].isRepeating = draft.repeats != .never
        }
        if draft.priority != original.priority { items[index].priority = draft.priority }
        items[index].modificationDate = now()
    }

    func delete(_ id: ReminderItem.ID) async throws {
        try failIfNeeded()
        items.remove(at: try index(of: id))
        items.removeAll { $0.parentID == id }
    }

    /// Stands in for a move made in the Reminders app.
    func move(_ id: ReminderItem.ID, to listID: ReminderList.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].listID = listID
        items[index].modificationDate = now()
    }

    func setCompleted(_ isCompleted: Bool, for id: ReminderItem.ID) async throws {
        try failIfNeeded()
        let index = try index(of: id)
        items[index].isCompleted = isCompleted
        items[index].completionDate = isCompleted ? now() : nil
    }

    private func index(of id: ReminderItem.ID) throws -> Int {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            throw RemindersDataSourceError.reminderNotFound
        }
        return index
    }

    private func failIfNeeded() throws {
        if let error { throw error }
    }

    static let sampleLists = [
        ReminderList(id: "home", name: "Home", color: RGBColor(hex: 0x34C759)),
        ReminderList(id: "studio", name: "Studio", color: RGBColor(hex: 0xFFCC00)),
        ReminderList(id: "personal", name: "Personal", color: RGBColor(hex: 0xFF2D55)),
        ReminderList(id: "design", name: "Design", color: RGBColor(hex: 0xFF9500)),
    ]

    static func sampleItems(now: Date, calendar: Calendar = .current) -> [ReminderItem] {
        let today = calendar.startOfDay(for: now)

        func due(inDays days: Int, at hour: Int? = nil, _ minute: Int = 0) -> ReminderDue? {
            guard let day = calendar.date(byAdding: .day, value: days, to: today) else { return nil }
            guard let hour else { return ReminderDue(date: day, hasTime: false) }
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
                .map { ReminderDue(date: $0, hasTime: true) }
        }

        return [
            ReminderItem(
                id: "ferns", title: "Water the ferns & monstera", notes: "Mist the leaves too.",
                listID: "home", due: due(inDays: 0, at: 9, 30), alert: .fifteenMinutes
            ),
            ReminderItem(
                id: "sketches", title: "Review architectural sketches",
                listID: "studio", due: due(inDays: 0, at: 11, 15), alert: .atTime,
                priority: .medium
            ),
            ReminderItem(
                id: "coffee", title: "Coffee with Elodie at Cafe Nouveau",
                notes: "Corner table near the conservatory window.",
                listID: "personal", due: due(inDays: 0, at: 14, 45), alert: .thirtyMinutes
            ),
            ReminderItem(
                id: "typography", title: "Finalize typography layout guidelines",
                listID: "design", due: due(inDays: 0, at: 16, 30), priority: .high
            ),
            ReminderItem(
                id: "walk", title: "Evening walk & journal review",
                listID: "personal", due: due(inDays: 0, at: 19, 15), repeats: .weekdays, isRepeating: true
            ),
            ReminderItem(
                id: "tickets", title: "Pick up exhibition tickets",
                listID: "personal", due: due(inDays: 0), isCompleted: true, completionDate: now
            ),
            ReminderItem(
                id: "framing", title: "Book framing appointment", notes: "Warm oak frame for poster.",
                listID: "design", due: due(inDays: 3, at: 10), alert: .oneDay
            ),
            ReminderItem(
                id: "paper", title: "Order archival sketchbook paper", notes: "300gsm cold press.",
                listID: "studio", due: due(inDays: -1),
                isCompleted: true, completionDate: now.addingTimeInterval(-3600)
            ),
        ]
    }
}
#endif
