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
        let next = try XCTUnwrap(items.first { !$0.isCompleted })
        XCTAssertNotEqual(next.due, first.due)
        XCTAssertTrue(next.isRepeating)
        XCTAssertTrue(items.contains { $0.isCompleted && $0.title == first.title }, "\(items)")

        let model = RemindersViewModel(dataSource: live)
        await model.refresh()
        model.selectedListID = list.calendarIdentifier
        XCTAssertEqual([model.progress.completed, model.progress.total], [1, 1], "\(items)")
    }

    func testFinishedListStartsANewBarForNewAndMovedReminders() async throws {
        let other = EKCalendar(for: .reminder, eventStore: eventStore)
        other.title = "RemindersMenuBar other test"
        other.source = list.source
        try eventStore.saveCalendar(other, commit: true)
        defer { try? eventStore.removeCalendar(other, commit: true) }
        let moving = EKReminder(eventStore: eventStore)
        moving.title = "Moves in"
        moving.calendar = other
        try eventStore.save(moving, commit: true)

        let model = RemindersViewModel(dataSource: LiveRemindersStore())
        await model.refresh()
        model.selectedListID = list.calendarIdentifier
        func bar() -> [Int] { [model.progress.completed, model.progress.total] }
        func finish(_ title: String) async throws {
            try await Task.sleep(for: .seconds(1.5))
            await model.toggleCompletion(of: try XCTUnwrap(model.items.first { $0.title == title }))
            try await Task.sleep(for: .seconds(1.5))
        }

        await model.add(title: "First")
        try await finish("First")
        XCTAssertEqual(bar(), [1, 1])
        await model.add(title: "Second")
        XCTAssertEqual(bar(), [0, 1])
        try await finish("Second")
        XCTAssertEqual(bar(), [1, 1])

        moving.calendar = list
        try eventStore.save(moving, commit: true)
        try await Task.sleep(for: .seconds(2))
        await model.refresh()
        XCTAssertEqual(bar(), [0, 1])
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

    // PROBES
    /// Old way of saving: read everything through one store, then save through it.
    private func oldWay(_ configure: (EKReminder) -> Void, wait: Double, external: Bool = false) async throws {
        let r = EKReminder(eventStore: eventStore)
        r.title = "Probe"; r.calendar = list
        configure(r)
        try eventStore.save(r, commit: true)
        try await Task.sleep(for: .seconds(1))
        let live = EKEventStore()
        func read() async -> [EKReminder] {
            let all: [EKReminder] = await withCheckedContinuation { c in
                nonisolated(unsafe) let c = c
                live.fetchReminders(matching: live.predicateForReminders(in: nil)) { nonisolated(unsafe) let r = $0 ?? []; c.resume(returning: r) }
            }
            _ = all.map { ReminderItem($0) }
            return all
        }
        let held = await read()
        if external { r.title = "Changed"; r.addAlarm(EKAlarm(relativeOffset: -60)); try eventStore.save(r, commit: true) }
        try await Task.sleep(for: .seconds(wait))
        let id = held.first { $0.calendar.calendarIdentifier == list.calendarIdentifier }!.calendarItemIdentifier
        for done in [true, false, true] {
            let again = live.calendarItem(withIdentifier: id) as! EKReminder
            again.isCompleted = done
            try live.save(again, commit: true)
            _ = await read()
        }
        print("PROBE ok", held.count)
    }
    private func soon(_ s: Double) -> Date { Date().addingTimeInterval(s) }
    func testProbeFiredRelative() async throws {
        let due = soon(4)
        try await oldWay({ $0.dueDateComponents = Calendar.gregorianCurrent.dateComponents([.year, .month, .day, .hour, .minute, .second, .timeZone], from: due); $0.addAlarm(EKAlarm(relativeOffset: 0)) }, wait: 12)
    }
    func testProbeFiredAbsolute() async throws {
        let due = soon(4)
        try await oldWay({ $0.dueDateComponents = ReminderDue(date: due, hasTime: true).components(); $0.addAlarm(EKAlarm(absoluteDate: due)) }, wait: 12)
    }
    func testProbePastDue() async throws {
        let due = soon(-86400 * 3)
        try await oldWay({ $0.dueDateComponents = ReminderDue(date: due, hasTime: true).components(); $0.addAlarm(EKAlarm(absoluteDate: due)) }, wait: 1)
    }
    func testProbePastRepeating() async throws {
        let due = soon(-86400 * 3)
        try await oldWay({ $0.dueDateComponents = ReminderDue(date: due, hasTime: true).components(); $0.addAlarm(EKAlarm(absoluteDate: due)); $0.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)) }, wait: 1)
    }
    func testProbeTwoAlarms() async throws {
        let due = soon(3600)
        try await oldWay({ $0.dueDateComponents = ReminderDue(date: due, hasTime: true).components(); $0.addAlarm(EKAlarm(absoluteDate: due)); $0.addAlarm(EKAlarm(relativeOffset: -900)) }, wait: 1)
    }
    func testProbeAlarmWithoutDue() async throws {
        let due = soon(3600)
        try await oldWay({ $0.addAlarm(EKAlarm(absoluteDate: due)) }, wait: 1)
    }
    func testProbeChangedOutside() async throws {
        let due = soon(3600)
        try await oldWay({ $0.dueDateComponents = ReminderDue(date: due, hasTime: true).components(); $0.addAlarm(EKAlarm(absoluteDate: due)) }, wait: 3, external: true)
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
