import XCTest
@testable import RemindersMenuBar

@MainActor
final class ReminderTimerTests: XCTestCase {
    private let clock = TestClock()
    private var model: RemindersViewModel!
    private var pomodoro: PomodoroController!
    private var timer: ReminderTimer!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        let name = "ReminderTimerTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let clock = clock
        let items = ["a", "b", "c"].map { ReminderItem(id: $0, title: $0, listID: $0 == "c" ? "studio" : "home") }
        model = RemindersViewModel(
            dataSource: MockRemindersStore(items: items, now: { clock.now }),
            reminderOrder: SavedOrder(.reminders, defaults: defaults), now: { clock.now }
        )
        await model.refresh()
        pomodoro = PomodoroController(
            focus: FocusSwitcher(defaults: defaults, runShortcuts: { _ in "" }), defaults: defaults, now: { clock.now }
        )
        timer = ReminderTimer(model: model, pomodoro: pomodoro, defaults: defaults)
        timer.mode = .reminder
    }

    private func pass(minutes: Double) {
        clock.now += minutes * 60
        pomodoro.advance()
    }

    private func item(_ id: String) throws -> ReminderItem {
        try XCTUnwrap(model.items.first { $0.id == id })
    }

    func testTheWholeListIsTheDefaultAndTheChoiceIsSaved() throws {
        XCTAssertEqual(ReminderTimer(model: model, pomodoro: pomodoro, defaults: defaults).mode, .reminder)
        defaults.removeObject(forKey: "pomodoro.mode")
        let timer = ReminderTimer(model: model, pomodoro: pomodoro, defaults: defaults)
        XCTAssertEqual(timer.mode, .list)
        pomodoro.startOrPause()
        XCTAssertNil(timer.current)
    }

    func testTheTimerTakesTheFirstReminderUnlessOneWasChosen() throws {
        pomodoro.startOrPause()
        XCTAssertEqual(timer.current?.id, "a")
        pomodoro.end()

        timer.choose(try item("b"))
        XCTAssertTrue(pomodoro.isRunning)
        XCTAssertTrue(timer.isRunning(for: try item("b")))
        timer.choose(try item("b"))
        XCTAssertTrue(pomodoro.isPaused, "a second click pauses")
    }

    func testSwitchingKeepsTheTimeLeft() throws {
        timer.choose(try item("a"))
        pass(minutes: 10)
        timer.choose(try item("c"))
        XCTAssertEqual(timer.current?.id, "c")
        XCTAssertEqual(pomodoro.clock, "15:00")
        XCTAssertTrue(pomodoro.isRunning)
    }

    func testCheckingOffMovesOnWhileTheTimerRuns() async throws {
        timer.choose(try item("b"))
        pass(minutes: 10)
        await timer.complete("b")
        XCTAssertEqual(timer.current?.id, "c")
        XCTAssertEqual(pomodoro.clock, "15:00")

        // From the last one back to the first, and then nothing is left.
        await timer.complete("c")
        XCTAssertEqual(timer.current?.id, "a")
        await timer.complete("a")
        XCTAssertNil(timer.current)
        XCTAssertTrue(pomodoro.isRunning)
    }

    func testSubRemindersFollowTheirParentInTheQueue() async throws {
        // In the shared order, the sub-reminders come last.
        var items = ["a", "b", "a1", "a2"].map { ReminderItem(id: $0, title: $0, listID: "home") }
        for index in 2...3 { items[index].parentID = "a" }
        let clock = clock
        model = RemindersViewModel(
            dataSource: MockRemindersStore(items: items, now: { clock.now }),
            reminderOrder: SavedOrder(.reminders, defaults: defaults), now: { clock.now }
        )
        await model.refresh()
        timer = ReminderTimer(model: model, pomodoro: pomodoro, defaults: defaults)
        timer.choose(try item("a1"))
        await timer.complete("a1")
        XCTAssertEqual(timer.current?.id, "a2")
        await timer.complete("a2")
        XCTAssertEqual(timer.current?.id, "b")
        await timer.complete("b")
        XCTAssertEqual(timer.current?.id, "a")
    }

    func testOnlyTheVisibleListIsTheQueue() async throws {
        model.selectedListID = "home"
        timer.choose(try item("b"))
        await timer.complete("b")
        XCTAssertEqual(timer.current?.id, "a")
    }

    func testAnUnfinishedReminderGoesOnAfterTheBreak() throws {
        timer.choose(try item("a"))
        pass(minutes: 25)
        XCTAssertEqual(pomodoro.phase, .rest)
        XCTAssertEqual(timer.summary, "Pomodoro 1")
        pass(minutes: 5)
        XCTAssertEqual(timer.current?.id, "a")
        XCTAssertEqual(timer.summary, "Pomodoro 2")
    }

    func testDeletingTheReminderMovesOn() throws {
        timer.choose(try item("a"))
        model.toggleEdit(of: try item("a"))
        model.deleteEditedReminder()
        XCTAssertEqual(timer.current?.id, "b")
        model.undoDelete()
    }

    func testSegmentsFollowTheEstimate() throws {
        timer.choose(try item("a"))
        XCTAssertEqual(timer.segments, [.init(fill: 0, isExtra: false)])
        timer.estimate = 2
        pass(minutes: 25)
        pass(minutes: 5)
        pass(minutes: 5)
        XCTAssertEqual(timer.segments.count, 2)
        XCTAssertEqual(timer.segments[0].fill, 1)
        XCTAssertEqual(timer.segments[1].fill, 0.2, accuracy: 0.001)
        XCTAssertEqual(timer.summary, "Pomodoro 2 of about 2")

        timer.estimate = 1
        XCTAssertEqual(timer.segments.map(\.isExtra), [false, true])
        XCTAssertEqual(timer.summary, "Pomodoro 2, planned 1")

        // Another reminder has its own count.
        timer.choose(try item("b"))
        XCTAssertEqual(timer.segments.count, 1)
        let relaunched = ReminderTimer(model: model, pomodoro: pomodoro, defaults: defaults)
        relaunched.choose(try item("a"))
        XCTAssertEqual(relaunched.estimate, 1)
        XCTAssertEqual(relaunched.segments.count, 2)
    }

    func testTheCardAsksOnlyAboutAReminder() {
        pomodoro.startOrPause()
        XCTAssertTrue(PomodoroMessage(endOf: .focus, of: pomodoro, reminder: "A").asksAboutReminder)
        XCTAssertFalse(PomodoroMessage(endOf: .focus, of: pomodoro).asksAboutReminder)
        XCTAssertFalse(PomodoroMessage(endOf: .rest, of: pomodoro, reminder: "A").asksAboutReminder)
    }
}
