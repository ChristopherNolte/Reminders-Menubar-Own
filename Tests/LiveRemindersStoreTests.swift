import EventKit
import XCTest
@testable import RemindersMenuBar

/// Runs against the Mac's real Reminders database, in a list of its own that it removes again.
/// Only the Live Reminders check in GitHub Actions turns it on, on a throwaway Mac.
@MainActor
final class LiveRemindersStoreTests: XCTestCase {
    private var eventStore: EKEventStore!
    private var list: EKCalendar!

    override func setUp() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_REMINDERS"] == "1" else {
            throw XCTSkip("LIVE_REMINDERS is not set")
        }
        XCTAssertEqual(EKEventStore.authorizationStatus(for: .reminder), .fullAccess)
        eventStore = EKEventStore()
        list = EKCalendar(for: .reminder, eventStore: eventStore)
        list.title = "RemindersMenuBar test"
        list.source = try XCTUnwrap(
            eventStore.defaultCalendarForNewReminders()?.source
                ?? eventStore.sources.first { $0.sourceType == .local }
        )
        try eventStore.saveCalendar(list, commit: true)
    }

    override func tearDown() async throws {
        // XCTest keeps every test until the end, and macOS limits how many stores can be open.
        defer { (list, eventStore) = (nil, nil) }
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

    func testDraggingToAnotherListKeepsTheReminderAndItsDetails() async throws {
        let other = EKCalendar(for: .reminder, eventStore: eventStore)
        other.title = "RemindersMenuBar other test"
        other.source = list.source
        try eventStore.saveCalendar(other, commit: true)
        defer { try? eventStore.removeCalendar(other, commit: true) }

        let live = LiveRemindersStore()
        let model = RemindersViewModel(dataSource: live)
        for (name, configure) in Self.kinds {
            let id = try makeReminder(configure)
            await model.refresh()
            let before = try XCTUnwrap(model.items.first { $0.id == id }, name)
            await model.moveReminder(id, toList: other.calendarIdentifier)
            XCTAssertNil(model.changeErrorMessage, name)

            let left = try await items(in: live)
            XCTAssertEqual(left, [], name)
            let moved = try await live.reminders().filter { $0.listID == other.calendarIdentifier }
            XCTAssertEqual(moved.count, 1, name)
            var expected = ReminderDraft(before)
            expected.listID = other.calendarIdentifier
            let item = try XCTUnwrap(moved.first, name)
            XCTAssertEqual(ReminderDraft(item), expected, name)
            try await live.delete(item.id)
        }
    }

    // MARK: Sub-reminders

    func testSubRemindersKnowTheirParentThroughEveryChange() async throws {
        let (parent, sub) = try makeParentAndSub()
        let live = LiveRemindersStore()
        func item(_ id: String) async throws -> ReminderItem {
            let item = try await live.reminders().first { $0.id == id }
            return try XCTUnwrap(item)
        }
        var parentItem = try await item(parent)
        var subItem = try await item(sub)
        XCTAssertNil(parentItem.parentID)
        XCTAssertEqual(subItem.parentID, parent)

        for id in [sub, parent] {
            for isCompleted in [true, false] {
                try await live.setCompleted(isCompleted, for: id)
                subItem = try await item(sub)
                XCTAssertEqual(subItem.parentID, parent)
                // Checking off the parent leaves its sub-reminders open.
                XCTAssertEqual(subItem.isCompleted, id == sub && isCompleted)
            }
            let original = ReminderDraft(id == sub ? subItem : parentItem)
            var draft = original
            draft.title += " again"
            draft.priority = .high
            try await live.update(id, from: original, to: draft)
            subItem = try await item(sub)
            parentItem = try await item(parent)
            XCTAssertEqual(subItem.parentID, parent)
        }
        XCTAssertEqual([parentItem.title, subItem.title], ["Parent again", "Sub again"])
    }

    func testMovingBetweenListsWithSubReminders() async throws {
        let other = EKCalendar(for: .reminder, eventStore: eventStore)
        other.title = "RemindersMenuBar other test"
        other.source = list.source
        try eventStore.saveCalendar(other, commit: true)
        defer { try? eventStore.removeCalendar(other, commit: true) }
        let (parent, sub) = try makeParentAndSub()
        let live = LiveRemindersStore()
        let model = RemindersViewModel(dataSource: live)
        await model.refresh()

        await model.moveReminder(parent, toList: other.calendarIdentifier)
        XCTAssertEqual(model.changeErrorMessage, RemindersDataSourceError.hasSubReminders.localizedDescription)
        let kept = try await items(in: live)
        XCTAssertEqual(Set(kept.map(\.id)), [parent, sub])
        XCTAssertEqual(kept.first { $0.id == sub }?.parentID, parent)

        await model.moveReminder(sub, toList: other.calendarIdentifier)
        XCTAssertNil(model.changeErrorMessage)
        let left = try await onlyItem(in: live)
        XCTAssertEqual(left.id, parent)
        let moved = try await live.reminders().first { $0.id == sub }
        XCTAssertEqual(moved?.listID, other.calendarIdentifier)
        XCTAssertNil(moved?.parentID, "In another list, it leaves its parent")
    }

    func testDeletingAParentDeletesItsSubReminders() async throws {
        let (parent, _) = try makeParentAndSub()
        let live = LiveRemindersStore()
        try await live.delete(parent)
        let left = try await items(in: live)
        XCTAssertEqual(left, [])
    }

    /// EventKit can't make a sub-reminder, so this goes through the framework behind it.
    private func makeParentAndSub() throws -> (parent: String, sub: String) {
        func call(_ object: NSObject, _ name: String, _ argument: NSObject? = nil) throws -> NSObject {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { throw XCTSkip("This macOS has no \(name)") }
            return try XCTUnwrap(object.perform(selector, with: argument)?.takeUnretainedValue() as? NSObject, name)
        }
        func make(_ type: String, _ initializer: String, _ argument: NSObject) throws -> NSObject {
            let type = try XCTUnwrap(NSClassFromString(type) as? NSObject.Type)
            let new = try XCTUnwrap(type.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject)
            return try call(new, initializer, argument)
        }
        let ids = try ["Parent", "Sub"].map { title in try makeReminder { $0.title = title } }
        let reminders = try ids.map { id in
            let reminder = try XCTUnwrap(eventStore.calendarItem(withIdentifier: id) as? EKReminder)
            return try call(call(reminder, "backingObject"), "_reminder")
        }
        let request = try make("REMSaveRequest", "initWithStore:", call(reminders[0], "store"))
        let changes = try reminders.map { try call(request, "updateReminder:", $0) }
        let subs = try make("REMReminderSubtaskContextChangeItem", "initWithReminderChangeItem:", changes[0])
        _ = subs.perform(NSSelectorFromString("addReminderChangeItem:"), with: changes[1])
        let save = NSSelectorFromString("saveSynchronouslyWithError:")
        typealias Save = @convention(c) (NSObject, Selector, UnsafeMutablePointer<NSError?>) -> Bool
        var error: NSError?
        XCTAssertTrue(unsafeBitCast(request.method(for: save), to: Save.self)(request, save, &error), "\(String(describing: error))")
        return (ids[0], ids[1])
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

    /// Every save uses a new store, and macOS limits how many one app can have open.
    func testKeepsSavingAfterManyChanges() async throws {
        let id = try makeReminder { _ in }
        let model = RemindersViewModel(dataSource: LiveRemindersStore())
        await model.refresh()
        for number in 1...150 {
            let item = try XCTUnwrap(model.items.first { $0.id == id }, "Change \(number)")
            await model.toggleCompletion(of: item)
            if let message = model.changeErrorMessage { return XCTFail("Change \(number): \(message)") }
        }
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
        let items = try await items(in: live)
        let count = items.count
        let elapsed = ContinuousClock.now - start
        print("Loaded \(count) reminders in \(elapsed)")
        XCTAssertEqual(count, 500)
        XCTAssertLessThan(elapsed, .seconds(3))

        // Loading many must not keep the app from saving.
        for item in items.prefix(5) { try await live.setCompleted(true, for: item.id) }
        let completed = try await self.items(in: live).count(where: \.isCompleted)
        XCTAssertEqual(completed, 5)
    }

    func testCompletesAndReopensEveryKindOfReminder() async throws {
        for (name, configure) in Self.kinds {
            let id = try makeReminder(configure)
            let live = LiveRemindersStore()
            for isCompleted in [true, false, true] {
                _ = try await live.reminders()
                try await live.setCompleted(isCompleted, for: id)
                let item = try await items(in: live).first { $0.id == id }
                // A repeating reminder moves on to its next date instead.
                if item?.isRepeating != true { XCTAssertEqual(item?.isCompleted, isCompleted, name) }
            }
        }
    }

    private static let kinds: [(String, (EKReminder) -> Void)] = [
        ("due an hour ago", { schedule($0, in: -3600) }),
        ("due in an hour", { schedule($0, in: 3600) }),
        ("repeating since three days ago", {
            schedule($0, in: -3 * 86400)
            $0.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil))
        }),
        ("two alarms", {
            schedule($0, in: 3600)
            $0.addAlarm(EKAlarm(relativeOffset: -900))
        }),
        ("alarm that goes off right away", { schedule($0, in: 1) }),
        ("notes, link and priority", {
            $0.notes = "300gsm cold press"
            $0.url = URL(string: "https://example.com")
            $0.priority = 1
        }),
    ]

    /// Like the Reminders app, which sets an alarm for the time a reminder is due.
    private nonisolated static func schedule(_ reminder: EKReminder, in seconds: TimeInterval) {
        let due = Date().addingTimeInterval(seconds)
        reminder.dueDateComponents = ReminderDue(date: due, hasTime: true).components()
        reminder.addAlarm(EKAlarm(absoluteDate: due))
    }

    private func makeReminder(_ configure: (EKReminder) -> Void) throws -> String {
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = "Kind"
        reminder.calendar = list
        configure(reminder)
        try eventStore.save(reminder, commit: true)
        return reminder.calendarItemIdentifier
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
