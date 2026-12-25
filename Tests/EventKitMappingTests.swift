import EventKit
import XCTest
@testable import RemindersMenuBar

/// Reading and writing EventKit's values. None of this opens the user's reminders.
final class EventKitMappingTests: XCTestCase {
    private let berlin: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    func testDayWithoutATimeStaysThatDayInEveryTimeZone() throws {
        var components = DateComponents(year: 2026, month: 6, day: 10)
        components.timeZone = TimeZone(identifier: "Pacific/Auckland")
        let due = try XCTUnwrap(ReminderDue(components, calendar: berlin))
        XCTAssertFalse(due.hasTime)
        XCTAssertEqual(due.components(calendar: berlin), DateComponents(year: 2026, month: 6, day: 10))
    }

    func testTimeIsConvertedFromItsOwnTimeZone() throws {
        var components = DateComponents(year: 2026, month: 6, day: 10, hour: 7, minute: 30)
        components.timeZone = .gmt
        let due = try XCTUnwrap(ReminderDue(components, calendar: berlin))
        XCTAssertTrue(due.hasTime)
        let written = due.components(calendar: berlin)
        XCTAssertEqual(written.hour, 9)
        XCTAssertEqual(written.minute, 30)
        XCTAssertEqual(written.timeZone, berlin.timeZone)
    }

    func testPriorities() {
        XCTAssertEqual((0...9).map { ReminderPriority(eventKitValue: $0) }, [
            .none, .high, .high, .high, .high, .medium, .low, .low, .low, .low,
        ])
    }

    func testAlerts() {
        let due = ReminderDue(date: Date(timeIntervalSince1970: 1_780_000_000), hasTime: true)
        XCTAssertEqual(AlertOption([], due: due), .none)
        XCTAssertEqual(AlertOption([EKAlarm(relativeOffset: -900)], due: due), .fifteenMinutes)
        XCTAssertEqual(AlertOption([EKAlarm(absoluteDate: due.date)], due: due), .atTime)
        XCTAssertEqual(AlertOption([EKAlarm(relativeOffset: -77)], due: due), .custom)
        XCTAssertEqual(AlertOption([EKAlarm(absoluteDate: due.date)], due: nil), .custom)
    }

    func testRepeatRulesSurviveARoundTrip() {
        for option in RepeatOption.allCases where option != .custom {
            XCTAssertEqual(RepeatOption([option.rule].compactMap { $0 }), option)
        }
        let ending = EKRecurrenceRule(
            recurrenceWith: .daily, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 3)
        )
        XCTAssertEqual(RepeatOption([ending]), .custom)
        XCTAssertEqual(RepeatOption([EKRecurrenceRule(recurrenceWith: .daily, interval: 4, end: nil)]), .custom)
    }

    func testListColors() {
        XCTAssertEqual(RGBColor(CGColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)), RGBColor(red: 1, green: 0.5, blue: 0))
        XCTAssertEqual(RGBColor(nil), RGBColor(hex: 0x8E8E93))
    }
}
