#if DEBUG
import Foundation

/// In-memory sample data, matching docs/preview.html. Nothing touches Apple Reminders.
final class MockRemindersStore: RemindersDataSource {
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

    func lists() async throws -> [ReminderList] { sampleLists }

    func reminders() async throws -> [ReminderItem] { items }

    func add(_ draft: ReminderDraft) async throws {
        items.append(ReminderItem(
            id: UUID().uuidString,
            title: draft.title,
            listID: draft.listID,
            due: draft.due,
            isFlagged: draft.isFlagged
        ))
    }

    func setCompleted(_ isCompleted: Bool, for id: ReminderItem.ID) async throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            throw RemindersDataSourceError.reminderNotFound
        }
        items[index].isCompleted = isCompleted
        items[index].completionDate = isCompleted ? now() : nil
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
                priority: .medium, isFlagged: true
            ),
            ReminderItem(
                id: "coffee", title: "Coffee with Elodie at Cafe Nouveau",
                notes: "Corner table near the conservatory window.",
                listID: "personal", due: due(inDays: 0, at: 14, 45), alert: .thirtyMinutes
            ),
            ReminderItem(
                id: "typography", title: "Finalize typography layout guidelines",
                listID: "design", due: due(inDays: 0, at: 16, 30), priority: .high, isFlagged: true
            ),
            ReminderItem(
                id: "walk", title: "Evening walk & journal review",
                listID: "personal", due: due(inDays: 0, at: 19, 15)
            ),
            ReminderItem(
                id: "tickets", title: "Pick up exhibition tickets",
                listID: "personal", due: due(inDays: 0), isCompleted: true, completionDate: now
            ),
            ReminderItem(
                id: "framing", title: "Book framing appointment", notes: "Warm oak frame for poster.",
                listID: "design", due: due(inDays: 3, at: 10), alert: .oneDay, isFlagged: true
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
