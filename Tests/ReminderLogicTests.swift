import XCTest
@testable import RemindersMenuBar

/// Everything runs at a fixed time in a fixed time zone: Wed 10 Jun 2026, 12:00 UTC.
final class ReminderLogicTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private var now: Date { date(day: 10, hour: 12) }

    private func date(day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func due(day: Int, hour: Int? = nil) -> ReminderDue {
        ReminderDue(date: date(day: day, hour: hour ?? 0), hasTime: hour != nil)
    }

    private func item(
        _ id: String, list: String = "home", due: ReminderDue? = nil,
        completedSecondsAgo: TimeInterval? = nil
    ) -> ReminderItem {
        ReminderItem(
            id: id, title: id, listID: list, due: due,
            isCompleted: completedSecondsAgo != nil,
            completionDate: completedSecondsAgo.map { now.addingTimeInterval(-$0) }
        )
    }

    private func filter(_ category: ReminderCategory, list: String? = nil) -> ReminderFilter {
        ReminderFilter(category: category, listID: list, now: now, calendar: calendar)
    }

    private func visibleIDs(_ category: ReminderCategory, list: String? = nil, in items: [ReminderItem]) -> [String] {
        filter(category, list: list).rows(in: items).map(\.id)
    }

    // MARK: Categories and lists

    func testTodayIncludesOverdueAndLaterTodayButNotTomorrow() {
        let items = [
            item("overdue", due: due(day: 8)),
            item("tonight", due: due(day: 10, hour: 23)),
            item("tomorrow", due: due(day: 11)),
            item("undated"),
        ]
        XCTAssertEqual(visibleIDs(.today, in: items), ["overdue", "tonight"])
    }

    func testAllKeepsStoreOrder() {
        let items = [item("c", due: due(day: 12)), item("a"), item("b", due: due(day: 9))]
        XCTAssertEqual(visibleIDs(.all, in: items), ["c", "a", "b"])
    }

    func testScheduledSortsByDateWithUntimedLastInTheDay() {
        let items = [
            item("undated"),
            item("day11", due: due(day: 11, hour: 8)),
            item("day10-untimed", due: due(day: 10)),
            item("day10-15h", due: due(day: 10, hour: 15)),
            item("day10-9h", due: due(day: 10, hour: 9)),
        ]
        XCTAssertEqual(visibleIDs(.scheduled, in: items), ["day10-9h", "day10-15h", "day10-untimed", "day11"])
    }

    func testSortsPutRemindersInOrder() {
        func item(_ title: String, due: ReminderDue?, _ priority: ReminderPriority, created: Int?) -> ReminderItem {
            var item = self.item(title, due: due)
            item.priority = priority
            item.creationDate = created.map { date(day: $0) }
            return item
        }
        let items = [
            item("Task 10", due: nil, .low, created: 3),
            item("task 2", due: due(day: 11), .none, created: 5),
            item("Zebra", due: due(day: 11, hour: 9), .high, created: nil),
            item("Apple", due: due(day: 8), .medium, created: 4),
            item("Mango", due: nil, .low, created: 3),
        ]
        func sorted(_ sort: ReminderSort) -> [String] { sort.sorted(items, calendar: calendar).map(\.id) }
        XCTAssertEqual(sorted(.dueDate), ["Apple", "Zebra", "task 2", "Task 10", "Mango"])
        XCTAssertEqual(sorted(.priority), ["Zebra", "Apple", "Task 10", "Mango", "task 2"])
        XCTAssertEqual(sorted(.title), ["Apple", "Mango", "task 2", "Task 10", "Zebra"])
        XCTAssertEqual(sorted(.newest), ["task 2", "Apple", "Task 10", "Mango", "Zebra"])
    }

    func testListFiltersWithinCategory() {
        let items = [
            item("home-today", due: due(day: 10)),
            item("studio-today", list: "studio", due: due(day: 10)),
            item("studio-undated", list: "studio"),
        ]
        XCTAssertEqual(visibleIDs(.today, list: "studio", in: items), ["studio-today"])
    }

    // MARK: 15-second grace period

    func testCompletedItemsHideAtFifteenSecondsOutsideCompleted() {
        let items = [
            item("just-done", completedSecondsAgo: 14.9),
            item("expired", completedSecondsAgo: 15),
            item("open"),
        ]
        XCTAssertEqual(visibleIDs(.all, in: items), ["open", "just-done"])
    }

    func testCompletedShowsFullHistoryNewestFirst() {
        let items = [
            item("old", completedSecondsAgo: 90_000),
            item("open"),
            item("new", completedSecondsAgo: 2),
        ]
        XCTAssertEqual(visibleIDs(.completed, in: items), ["new", "old"])
    }

    func testCompletedWithoutDateShowsOnlyInCompleted() {
        var undated = item("undated", completedSecondsAgo: 0)
        undated.completionDate = nil
        XCTAssertEqual(visibleIDs(.all, in: [undated]), [])
        XCTAssertEqual(visibleIDs(.completed, in: [undated]), ["undated"])
    }

    // MARK: Counts and progress

    func testCountsSkipCompletedExceptInCompleted() {
        let items = [item("open"), item("just-done", completedSecondsAgo: 1), item("done", completedSecondsAgo: 60)]
        XCTAssertEqual(filter(.all).count(in: items), 1)
        XCTAssertEqual(filter(.completed).count(in: items), 2)
    }

    func testProgressCountsOnlyTodaysCompletions() {
        // It is noon, so 13 hours ago was yesterday.
        let items = [
            item("open"),
            item("this-morning-1", completedSecondsAgo: 3600),
            item("this-morning-2", completedSecondsAgo: 7200),
            item("yesterday", completedSecondsAgo: 13 * 3600),
            item("other-list", list: "studio", completedSecondsAgo: 60),
        ]
        let progress = filter(.all, list: "home").progress(in: items, rounds: ProgressRounds())
        XCTAssertEqual(progress.completed, 2)
        XCTAssertEqual(progress.total, 3)

        let history = filter(.completed, list: "home").progress(in: items, rounds: ProgressRounds())
        XCTAssertEqual(history.completed, 3)
        XCTAssertEqual(history.total, 3)
    }

    // MARK: Quick-add defaults and due labels

    func testQuickAddDefaultsFollowTheCategory() {
        func draft(_ category: ReminderCategory) -> ReminderDraft {
            ReminderDraft(title: "New", listID: "home", category: category, now: now, calendar: calendar)
        }
        XCTAssertEqual(draft(.today).due, due(day: 10))
        XCTAssertEqual(draft(.scheduled).due, due(day: 11))
    }

    func testDetailsThatNeedADateOrTimeFollowIt() {
        var draft = ReminderDraft(title: "New", listID: "home", category: .today, now: now, calendar: calendar)
        draft.setHasTime(true, now: now, calendar: calendar)
        XCTAssertEqual(draft.alert, .atTime)
        draft.alert = .oneHour
        draft.repeats = .daily
        draft.setDue(due(day: 12, hour: 8))
        XCTAssertEqual(draft.alert, .oneHour)

        draft.setHasTime(false, now: now, calendar: calendar)
        XCTAssertEqual(draft.due, due(day: 12))
        XCTAssertEqual(draft.alert, .none)
        XCTAssertEqual(draft.repeats, .daily)

        draft.setHasDate(false, now: now, calendar: calendar)
        XCTAssertNil(draft.due)
        XCTAssertEqual(draft.repeats, .never)
    }

    func testCustomAlertSurvivesRemovingTheDate() {
        var item = self.item("a")
        item.due = due(day: 10, hour: 9)
        item.alert = .custom
        var draft = ReminderDraft(item)
        draft.setDue(nil)
        XCTAssertEqual(draft.alert, .custom)
    }

    func testDueLabels() {
        func label(_ due: ReminderDue) -> String {
            // Recent systems put a narrow no-break space before AM/PM.
            due.label(now: now, calendar: calendar, locale: Locale(identifier: "en_US"))
                .replacingOccurrences(of: "\u{202F}", with: " ")
        }
        XCTAssertEqual(label(due(day: 10)), "Today")
        XCTAssertEqual(label(due(day: 10, hour: 9)), "9:00 AM")
        XCTAssertEqual(label(due(day: 11)), "Tomorrow")
        XCTAssertEqual(label(due(day: 11, hour: 15)), "Tomorrow, 3:00 PM")
        XCTAssertEqual(label(due(day: 13)), "Jun 13")
    }

    // MARK: App configuration

    func testAppSaysWhyItNeedsReminders() {
        // Without this text macOS refuses access and never asks.
        let text = Bundle.main.object(forInfoDictionaryKey: "NSRemindersFullAccessUsageDescription") as? String
        XCTAssertFalse(text?.isEmpty ?? true)
    }

    func testAppHasNoDockIcon() {
        // These tests run inside the app, so the main bundle is the app's.
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool, true)
    }

    // MARK: Sub-reminders

    private func sub(
        _ id: String, of parentID: String, list: String = "home", due: ReminderDue? = nil,
        completedSecondsAgo: TimeInterval? = nil
    ) -> ReminderItem {
        var item = item(id, list: list, due: due, completedSecondsAgo: completedSecondsAgo)
        item.parentID = parentID
        return item
    }

    func testSubRemindersShowUnderTheirParent() {
        let rows = filter(.all).rows(in: [
            sub("a1", of: "a"), item("b"), item("a"), sub("done", of: "a", completedSecondsAgo: 5), sub("a2", of: "a"),
        ])
        XCTAssertEqual(rows.map(\.id), ["b", "a", "a1", "a2", "done"])
        XCTAssertEqual(rows.map(\.parentID), [nil, nil, "a", "a", "a"])
        XCTAssertEqual(rows.map(\.hasSubs), [false, true, false, false, false])
    }

    func testCollapsedParentsHideTheirSubRemindersExceptTheEditedOne() {
        let items = [item("a"), sub("a1", of: "a"), sub("a2", of: "a"), item("b")]
        let rows = filter(.all).rows(in: items, collapsed: ["a", "b"])
        XCTAssertEqual(rows.map(\.id), ["a", "b"])
        XCTAssertEqual(rows.map(\.isCollapsed), [true, false])
        XCTAssertEqual(filter(.all).rows(in: items, editing: "a2", collapsed: ["a"]).map(\.id), ["a", "a2", "b"])
    }

    func testSubRemindersWithoutAVisibleParentStandAlone() {
        let today = due(day: 10)
        let items = [item("a"), sub("a1", of: "a", due: today), sub("gone", of: "missing", due: today)]
        XCTAssertEqual(filter(.today).rows(in: items, collapsed: ["a"]).map(\.parentID), [nil, nil])
        // Still to do although the parent is done.
        let done = [item("a", completedSecondsAgo: 5), sub("a1", of: "a"), item("b")]
        XCTAssertEqual(filter(.all).rows(in: done).map(\.id), ["a1", "b", "a"])
    }

    func testScheduledStaysInOrderOfDate() {
        let items = [item("a", due: due(day: 14)), sub("a1", of: "a", due: due(day: 12)), item("b", due: due(day: 13))]
        XCTAssertEqual(filter(.scheduled).rows(in: items).map(\.id), ["a1", "b", "a"])
        XCTAssertEqual(filter(.scheduled).rows(in: items).map(\.parentID), [nil, nil, nil])
    }

    func testUnexpectedLinksNeverHideAReminder() {
        let items = [
            sub("self", of: "self"), sub("x", of: "y"), sub("y", of: "x"),
            item("a"), sub("b", of: "a"), sub("c", of: "b"), sub("elsewhere", of: "a", list: "studio"),
        ]
        XCTAssertEqual(Set(filter(.all).rows(in: items, collapsed: []).map(\.id)), Set(items.map(\.id)))
        XCTAssertEqual(filter(.all).rows(in: items).filter { $0.parentID != nil }.map(\.id), ["b"])
    }
}
