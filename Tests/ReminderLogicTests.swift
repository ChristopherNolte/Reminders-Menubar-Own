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
        _ id: String, list: String = "home", due: ReminderDue? = nil, flagged: Bool = false,
        completedSecondsAgo: TimeInterval? = nil
    ) -> ReminderItem {
        ReminderItem(
            id: id, title: id, listID: list, due: due, isFlagged: flagged,
            isCompleted: completedSecondsAgo != nil,
            completionDate: completedSecondsAgo.map { now.addingTimeInterval(-$0) }
        )
    }

    private func filter(_ category: ReminderCategory, list: String? = nil) -> ReminderFilter {
        ReminderFilter(category: category, listID: list, now: now, calendar: calendar)
    }

    private func visibleIDs(_ category: ReminderCategory, list: String? = nil, in items: [ReminderItem]) -> [String] {
        filter(category, list: list).visibleItems(in: items).map(\.id)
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

    func testFlagged() {
        XCTAssertEqual(visibleIDs(.flagged, in: [item("plain"), item("flagged", flagged: true)]), ["flagged"])
    }

    func testListFiltersWithinCategory() {
        let items = [
            item("home-flagged", flagged: true),
            item("studio-flagged", list: "studio", flagged: true),
            item("studio-plain", list: "studio"),
        ]
        XCTAssertEqual(visibleIDs(.flagged, list: "studio", in: items), ["studio-flagged"])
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

    func testProgressIncludesHiddenCompletedItemsOfTheActiveList() {
        let items = [
            item("open"),
            item("hidden", completedSecondsAgo: 60),
            item("other-list", list: "studio", completedSecondsAgo: 60),
        ]
        let progress = filter(.all, list: "home").progress(in: items)
        XCTAssertEqual(progress.completed, 1)
        XCTAssertEqual(progress.total, 2)
    }

    // MARK: Quick-add defaults and due labels

    func testQuickAddDefaultsFollowTheCategory() {
        func draft(_ category: ReminderCategory) -> ReminderDraft {
            ReminderDraft(title: "New", listID: "home", category: category, now: now, calendar: calendar)
        }
        XCTAssertEqual(draft(.today).due, due(day: 10))
        XCTAssertEqual(draft(.scheduled).due, due(day: 11))
        XCTAssertTrue(draft(.flagged).isFlagged)
        XCTAssertFalse(draft(.today).isFlagged)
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

    // MARK: Badge softening

    func testPlannedHuesUseTheirTunedColors() {
        let badge = BadgeColors(listColor: RGBColor(hex: 0x34C759))
        XCTAssertEqual(badge.background, RGBColor(hex: 0xDCE6D2))
        XCTAssertEqual(badge.text, RGBColor(hex: 0x4F6041))
    }

    func testFallbackIsMostlyParchmentWithReadableText() {
        // Blue, black, white and saturated yellow cover the extremes.
        for hex: UInt32 in [0x007AFF, 0x000000, 0xFFFFFF, 0xFFFF00] {
            let listColor = RGBColor(hex: hex)
            let badge = BadgeColors(listColor: listColor)
            let expectedRed = listColor.red * 0.28 + ArtNouveauTheme.surfaceCanvas.red * 0.72
            XCTAssertEqual(badge.background.red, expectedRed, accuracy: 0.0001)
            XCTAssertGreaterThanOrEqual(badge.text.contrast(with: badge.background), 4.5)
        }
    }

    // MARK: App configuration

    func testAppHasNoDockIcon() {
        // These tests run inside the app, so the main bundle is the app's.
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool, true)
    }
}
