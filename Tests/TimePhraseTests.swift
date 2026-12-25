import XCTest
@testable import RemindersMenuBar

@MainActor
final class TimePhraseTests: XCTestCase {
    private func check(
        _ title: String, minutes: Double?, leaves remaining: String? = nil, line: UInt = #line
    ) {
        let phrase = TimePhrase(in: title)
        XCTAssertEqual(phrase.map { $0.seconds / 60 }, minutes, title, line: line)
        if let remaining { XCTAssertEqual(phrase?.remainingTitle, remaining, title, line: line) }
    }

    func testRecognizesHoursAndMinutes() {
        check("Call Mom in 2h", minutes: 120, leaves: "Call Mom")
        check("Call Mom in 30m", minutes: 30, leaves: "Call Mom")
        check("Call Mom in 1h 30m", minutes: 90, leaves: "Call Mom")
        check("Call Mom in 1h30m", minutes: 90, leaves: "Call Mom")
        check("Call Mom In 1 hour and 5 minutes", minutes: 65, leaves: "Call Mom")
        check("Call Mom in 45 mins", minutes: 45, leaves: "Call Mom")
        check("Call Mom in 1.5h", minutes: 90, leaves: "Call Mom")
        check("Call Mom in 1,5 hrs", minutes: 90, leaves: "Call Mom")
    }

    func testLeavesATidyTitle() {
        check("in 2h call Mom", minutes: 120, leaves: "call Mom")
        check("in 2h: call Mom", minutes: 120, leaves: "call Mom")
        check("Call Mom in 2h about dinner", minutes: 120, leaves: "Call Mom about dinner")
        check("Call Mom in 2h!", minutes: 120, leaves: "Call Mom!")
        check("Swim in 5m pool in 2h", minutes: 120, leaves: "Swim in 5m pool")
    }

    func testIgnoresOtherText() {
        for title in [
            "in 2h", "Call Mom in 2", "Call Mom in 0m", "Check-in 5m", "Begin 5m", "Meet in 2 months", "Run 5m",
            "Call Mom in 2h-3h", "Buy milk", "",
        ] { check(title, minutes: nil) }
    }

    func testDueTimeHasNoSeconds() throws {
        let phrase = try XCTUnwrap(TimePhrase(in: "Call Mom in 30m"))
        let start = Date(timeIntervalSinceReferenceDate: 600_000 * 60)
        XCTAssertEqual(phrase.due(from: start + 20), ReminderDue(date: start + 30 * 60, hasTime: true))
        XCTAssertEqual(phrase.due(from: start + 40), ReminderDue(date: start + 31 * 60, hasTime: true))
    }

    // MARK: Adding

    private func makeModel(_ clock: TestClock) async -> RemindersViewModel {
        let model = RemindersViewModel(
            dataSource: MockRemindersStore(items: [], now: { clock.now }), now: { clock.now }
        )
        await model.refresh()
        return model
    }

    func testQuickAddCountsFromTheMomentOfAdding() async throws {
        let clock = TestClock()
        let model = await makeModel(clock)
        let entry = QuickAddEntry(model: model)
        entry.title = "Call Mom in 2h"
        clock.now += 600
        _ = await entry.submit()

        let item = try XCTUnwrap(model.items.first)
        XCTAssertEqual(item.title, "Call Mom")
        XCTAssertEqual(item.alert, .atTime)
        XCTAssertEqual(item.due?.hasTime, true)
        XCTAssertEqual(try XCTUnwrap(item.due).date.timeIntervalSince(clock.now), 7200, accuracy: 30)
    }

    func testQuickAddCanKeepTheWords() async throws {
        let model = await makeModel(TestClock())
        let entry = QuickAddEntry(model: model)
        entry.title = "Swim in 5m pool"
        entry.keepTimePhraseAsText()
        XCTAssertNil(entry.timePhrase)
        _ = await entry.submit()
        XCTAssertEqual(model.items.first?.title, "Swim in 5m pool")
        XCTAssertEqual(model.items.first?.due?.hasTime, false)

        entry.title = "Rest in 5m"
        XCTAssertNotNil(entry.timePhrase, "The choice was only for that reminder")
    }

    func testAddFieldRecognizesTimesToo() async throws {
        let clock = TestClock()
        let model = await makeModel(clock)
        model.newTitle = "Call Mom in 30m"
        XCTAssertNotNil(model.newTimePhrase)
        await model.addNewReminder()
        XCTAssertNil(model.newReminder)
        let item = try XCTUnwrap(model.items.first)
        XCTAssertEqual(item.title, "Call Mom")
        XCTAssertEqual(item.alert, .atTime)
        XCTAssertEqual(try XCTUnwrap(item.due).date.timeIntervalSince(clock.now), 1800, accuracy: 30)
    }

    func testATimeSetByHandWins() async throws {
        let clock = TestClock()
        let model = await makeModel(clock)
        model.newTitle = "Call Mom in 30m"
        model.newReminder?.setHasTime(true, now: clock.now)
        let due = model.newReminder?.due
        XCTAssertNil(model.newTimePhrase)
        await model.addNewReminder()
        XCTAssertEqual(model.items.first?.title, "Call Mom in 30m")
        XCTAssertEqual(model.items.first?.due, due)
    }
}
