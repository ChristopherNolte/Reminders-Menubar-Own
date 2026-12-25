import XCTest
@testable import RemindersMenuBar

@MainActor
final class TimePhraseTests: XCTestCase {
    private func check(
        _ title: String, minutes: Double?, leaves remaining: String? = nil, line: UInt = #line
    ) {
        let phrase = TimePhrase(in: title)
        XCTAssertEqual(phrase?.when, minutes.map { .after(minutes: $0) }, title, line: line)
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

    private func checkClock(
        _ title: String, _ hour: Int, _ minute: Int, _ day: TimePhrase.Day?, leaves remaining: String,
        line: UInt = #line
    ) {
        let phrase = TimePhrase(in: title)
        XCTAssertEqual(phrase?.when, .clock(hour: hour, minute: minute, day: day), title, line: line)
        XCTAssertEqual(phrase?.remainingTitle, remaining, title, line: line)
    }

    func testRecognizesClockTimes() {
        checkClock("Dentist tomorrow 9am", 9, 0, .tomorrow, leaves: "Dentist")
        checkClock("Dentist Tomorrow at 9:30 PM", 21, 30, .tomorrow, leaves: "Dentist")
        checkClock("Dentist tomorrow, 14:15", 14, 15, .tomorrow, leaves: "Dentist")
        checkClock("Dentist at 9am tomorrow", 9, 0, .tomorrow, leaves: "Dentist")
        checkClock("Dentist 9 am tomorrow", 9, 0, .tomorrow, leaves: "Dentist")
        checkClock("Dentist today 18:00", 18, 0, .today, leaves: "Dentist")
        checkClock("Dinner at 18:00", 18, 0, nil, leaves: "Dinner")
        checkClock("Dinner at 6pm with Elodie", 18, 0, nil, leaves: "Dinner with Elodie")
        checkClock("Tomorrow 9am: call Mom", 9, 0, .tomorrow, leaves: "call Mom")
        checkClock("Lunch at 12pm", 12, 0, nil, leaves: "Lunch")
        checkClock("Party at 12am", 0, 0, nil, leaves: "Party")
        checkClock("Leave at 9:30 amazing people", 9, 30, nil, leaves: "Leave amazing people")
    }

    func testIgnoresWhatIsNotAClockTime() {
        for title in [
            "Prepare for tomorrow", "Meet at 9", "Meet at 9 amazing people", "Tomorrow 9 eggs", "Call at 25:00",
            "Call at 9:75", "Call at 13pm", "Meet at 9:00-10:00", "Meet at 9:00–10:00", "Format 18:00", "Dinner 18:00",
            "at 18:00",
        ] { check(title, minutes: nil) }
    }

    func testClockTimesFallOnTheRightDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func date(_ day: Int, _ hour: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour)))
        }
        let noon = try date(10, 12)
        for (title, day, hour) in [
            ("X at 18:00", 10, 18), ("X at 9am", 11, 9), ("X at 12:00", 11, 12), ("X today 9am", 10, 9),
            ("X tomorrow 9am", 11, 9), ("X tomorrow 18:00", 11, 18),
        ] {
            let phrase = try XCTUnwrap(TimePhrase(in: title))
            XCTAssertEqual(
                phrase.due(from: noon, calendar: calendar), ReminderDue(date: try date(day, hour), hasTime: true), title
            )
        }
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
