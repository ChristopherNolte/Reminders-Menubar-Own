import EventKit
import XCTest
@testable import RemindersMenuBar

/// Runs against the Mac's real Reminders database, in a list of its own that it removes again.
/// Only the Live Reminders check in GitHub Actions turns it on, on a throwaway Mac.
@MainActor
final class LiveRemindersStoreTests: XCTestCase {
    private let eventStore = EKEventStore()
    private var list: EKCalendar!

    override func setUp() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_REMINDERS"] == "1" else {
            throw XCTSkip("LIVE_REMINDERS is not set")
        }
        XCTAssertEqual(EKEventStore.authorizationStatus(for: .reminder), .fullAccess)
        list = EKCalendar(for: .reminder, eventStore: eventStore)
        list.title = "RemindersMenuBar test"
        list.source = try XCTUnwrap(
            eventStore.defaultCalendarForNewReminders()?.source
                ?? eventStore.sources.first { $0.sourceType == .local }
        )
        try eventStore.saveCalendar(list, commit: true)
    }

    override func tearDown() async throws {
        if let list { try eventStore.removeCalendar(list, commit: true) }
    }

    func testAddCompleteAndReopen() async throws {
        let live = LiveRemindersStore()
        let lists = try await live.lists()
        XCTAssertTrue(lists.contains { $0.id == list.calendarIdentifier && $0.name == list.title })

        let draft = ReminderDraft(title: "Buy ink", listID: list.calendarIdentifier, category: .today, now: Date())
        try await live.add(draft)
        var item = try await onlyItem(in: live)
        XCTAssertEqual(item.title, "Buy ink")
        XCTAssertEqual(item.due, draft.due)
        XCTAssertFalse(item.isCompleted)

        try await live.setCompleted(true, for: item.id)
        item = try await onlyItem(in: live)
        XCTAssertTrue(item.isCompleted)
        XCTAssertTrue(item.isInGracePeriod(at: Date()))

        try await live.setCompleted(false, for: item.id)
        item = try await onlyItem(in: live)
        XCTAssertFalse(item.isCompleted)
        XCTAssertNil(item.completionDate)
    }

    func testCompletingARepeatingReminderKeepsTheNextOne() async throws {
        let live = LiveRemindersStore()
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = "Water the ferns"
        reminder.calendar = list
        reminder.dueDateComponents = ReminderDue(date: Date(), hasTime: false).components()
        reminder.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil))
        try eventStore.save(reminder, commit: true)

        let first = try await onlyItem(in: live)
        try await live.setCompleted(true, for: first.id)
        try await Task.sleep(for: .seconds(2))
        let items = try await items(in: live)
        XCTAssertTrue(items.contains { !$0.isCompleted && $0.due != first.due })
    }

    func testEveryDetailIsSavedAndReadBack() async throws {
        let live = LiveRemindersStore()
        var draft = ReminderDraft(title: "Buy ink", listID: list.calendarIdentifier, category: .all, now: Date())
        draft.setHasTime(true, now: Date())
        draft.notes = "Black\nand blue"
        draft.priority = .medium
        for (alert, repeats) in zip(
            [AlertOption.none, .atTime, .fiveMinutes, .fifteenMinutes, .thirtyMinutes, .oneHour, .oneDay, .atTime, .atTime, .atTime],
            RepeatOption.allCases.filter { $0 != .custom }
        ) {
            draft.alert = alert
            draft.repeats = repeats
            try await live.add(draft)
            let item = try await onlyItem(in: live)
            XCTAssertEqual(ReminderDraft(item), draft)
            try await live.delete(item.id)
        }
        let left = try await items(in: live)
        XCTAssertEqual(left, [])
    }

    func testEditingKeepsWhatTheAppDoesNotShow() async throws {
        let live = LiveRemindersStore()
        let due = ReminderDue(date: Date(timeIntervalSince1970: 1_900_000_800), hasTime: true)
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = "Water the ferns"
        reminder.calendar = list
        reminder.dueDateComponents = due.components()
        reminder.addAlarm(EKAlarm(absoluteDate: due.date))
        reminder.addAlarm(EKAlarm(absoluteDate: due.date.addingTimeInterval(-7200)))
        reminder.addRecurrenceRule(EKRecurrenceRule(
            recurrenceWith: .daily, interval: 4, end: EKRecurrenceEnd(occurrenceCount: 9)
        ))
        try eventStore.save(reminder, commit: true)

        let item = try await onlyItem(in: live)
        XCTAssertEqual(item.repeats, .custom)
        let original = ReminderDraft(item)
        var draft = original
        draft.title = "Water the ferns and the monstera"
        draft.setDue(ReminderDue(date: due.date.addingTimeInterval(86_400), hasTime: true))
        try await live.update(item.id, from: original, to: draft)

        // A reminder can't be read once its store is gone, so keep the store.
        let reader = EKEventStore()
        defer { withExtendedLifetime(reader) {} }
        let saved = try XCTUnwrap(reader.calendarItem(withIdentifier: item.id) as? EKReminder)
        XCTAssertEqual(saved.title, draft.title)
        XCTAssertEqual(
            Set((saved.alarms ?? []).compactMap(\.absoluteDate)),
            [due.date.addingTimeInterval(86_400), due.date.addingTimeInterval(86_400 - 7200)]
        )
        XCTAssertEqual(saved.recurrenceRules?.first?.interval, 4)
        XCTAssertEqual(saved.recurrenceRules?.first?.recurrenceEnd?.occurrenceCount, 9)
    }

    func testRemovingTheDateOfARepeatingReminder() async throws {
        let live = LiveRemindersStore()
        var draft = ReminderDraft(title: "Buy ink", listID: list.calendarIdentifier, category: .all, now: Date())
        draft.setHasTime(true, now: Date())
        draft.repeats = .weekly
        try await live.add(draft)
        let item = try await onlyItem(in: live)
        draft.setDue(nil)
        try await live.update(item.id, from: ReminderDraft(item), to: draft)
        let saved = try await onlyItem(in: live)
        XCTAssertEqual(ReminderDraft(saved), draft)
    }

    func testReportsChangesMadeElsewhere() async throws {
        let live = LiveRemindersStore()
        _ = try await live.lists()
        let changed = expectation(description: "change reported")
        changed.assertForOverFulfill = false
        live.onChange = { changed.fulfill() }
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = "From elsewhere"
        reminder.calendar = list
        try eventStore.save(reminder, commit: true)
        await fulfillment(of: [changed], timeout: 20)
    }

    func testLoadsFiveHundredRemindersQuickly() async throws {
        for number in 1...500 {
            let reminder = EKReminder(eventStore: eventStore)
            reminder.title = "Reminder \(number)"
            reminder.calendar = list
            reminder.dueDateComponents = ReminderDue(date: Date(), hasTime: true).components()
            reminder.addAlarm(EKAlarm(relativeOffset: 0))
            try eventStore.save(reminder, commit: false)
        }
        try eventStore.commit()
        let live = LiveRemindersStore()
        let start = ContinuousClock.now
        let count = try await items(in: live).count
        let elapsed = ContinuousClock.now - start
        print("Loaded \(count) reminders in \(elapsed)")
        XCTAssertEqual(count, 500)
        XCTAssertLessThan(elapsed, .seconds(3))
    }

    private func items(in live: LiveRemindersStore) async throws -> [ReminderItem] {
        try await live.reminders().filter { $0.listID == list.calendarIdentifier }
    }

    private func onlyItem(in live: LiveRemindersStore) async throws -> ReminderItem {
        let items = try await items(in: live)
        XCTAssertEqual(items.count, 1)
        return try XCTUnwrap(items.first)
    }
}
