import CoreLocation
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
    private func probe(_ fresh: Bool, _ configure: (EKReminder, Date) -> Void) async throws {
        let due = Date().addingTimeInterval(3600)
        let r = EKReminder(eventStore: eventStore)
        r.title = "Probe"; r.calendar = list
        r.dueDateComponents = ReminderDue(date: due, hasTime: true).components()
        configure(r, due)
        try eventStore.save(r, commit: true)
        let live = LiveRemindersStore()
        let id = try await items(in: live)[0].id
        print("PROBE alert", try await items(in: live)[0].alert)
        for done in [true, false] {
            if fresh {
                let store = EKEventStore()
                let again = store.calendarItem(withIdentifier: id) as! EKReminder
                again.isCompleted = done
                try store.save(again, commit: true)
            } else { try await live.setCompleted(done, for: id) }
            _ = try await items(in: live)
            try await Task.sleep(for: .seconds(1))
        }
        print("PROBE ok", fresh)
    }
    func testProbePlainShared() async throws { try await probe(false) { r, due in  } }
    func testProbePlainFresh() async throws { try await probe(true) { r, due in  } }
    func testProbeRelativeAlarmShared() async throws { try await probe(false) { r, due in r.addAlarm(EKAlarm(relativeOffset: -900)) } }
    func testProbeRelativeAlarmFresh() async throws { try await probe(true) { r, due in r.addAlarm(EKAlarm(relativeOffset: -900)) } }
    func testProbeAbsoluteAlarmShared() async throws { try await probe(false) { r, due in r.addAlarm(EKAlarm(absoluteDate: due)) } }
    func testProbeAbsoluteAlarmFresh() async throws { try await probe(true) { r, due in r.addAlarm(EKAlarm(absoluteDate: due)) } }
    func testProbeLocationAlarmShared() async throws { try await probe(false) { r, due in let a = EKAlarm(); let l = EKStructuredLocation(title: "Office"); l.geoLocation = CLLocation(latitude: 52, longitude: 13); l.radius = 100; a.structuredLocation = l; a.proximity = .enter; r.addAlarm(a) } }
    func testProbeLocationAlarmFresh() async throws { try await probe(true) { r, due in let a = EKAlarm(); let l = EKStructuredLocation(title: "Office"); l.geoLocation = CLLocation(latitude: 52, longitude: 13); l.radius = 100; a.structuredLocation = l; a.proximity = .enter; r.addAlarm(a) } }
    func testProbeRecurringAlarmShared() async throws { try await probe(false) { r, due in r.addAlarm(EKAlarm(absoluteDate: due)); r.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)) } }
    func testProbeRecurringAlarmFresh() async throws { try await probe(true) { r, due in r.addAlarm(EKAlarm(absoluteDate: due)); r.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)) } }
    func testProbeNotesURLShared() async throws { try await probe(false) { r, due in r.notes = "n"; r.url = URL(string: "https://example.com"); r.priority = 1 } }
    func testProbeNotesURLFresh() async throws { try await probe(true) { r, due in r.notes = "n"; r.url = URL(string: "https://example.com"); r.priority = 1 } }

    private func items(in live: LiveRemindersStore) async throws -> [ReminderItem] {
        try await live.reminders().filter { $0.listID == list.calendarIdentifier }
    }

    private func onlyItem(in live: LiveRemindersStore) async throws -> ReminderItem {
        let items = try await items(in: live)
        XCTAssertEqual(items.count, 1)
        return try XCTUnwrap(items.first)
    }
}
