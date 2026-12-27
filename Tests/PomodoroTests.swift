import SwiftUI
import XCTest
@testable import RemindersMenuBar

@MainActor
final class PomodoroTests: XCTestCase {
    /// Stands in for the `shortcuts` command.
    private actor FakeShortcuts {
        var names = ["Focus On", "Focus Off", "Something else"]
        var failing: Set<String> = []
        private(set) var runs: [String] = []

        func set(names: [String]) { self.names = names }
        func add(_ name: String) { names.append(name) }
        func fail(_ name: String?) { failing = name.map { [$0] } ?? [] }

        func run(_ arguments: [String]) async throws -> String {
            guard arguments[0] == "run" else { return names.joined(separator: "\n") }
            runs.append(arguments[1])
            // Long enough for a second click to arrive meanwhile.
            try await Task.sleep(for: .milliseconds(20))
            if !names.contains(arguments[1]) || failing.contains(arguments[1]) { throw ShortcutsCommand.Failure(message: "Broken.") }
            return ""
        }
    }

    private let clock = TestClock()
    private let shortcuts = FakeShortcuts()
    private var opened: [String] = []

    private func makeDefaults() throws -> UserDefaults {
        let name = "PomodoroTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    private func makePomodoro(defaults: UserDefaults? = nil) throws -> PomodoroController {
        let defaults = try defaults ?? makeDefaults()
        let clock = clock
        let shortcuts = shortcuts
        let focus = FocusSwitcher(
            defaults: defaults, pollInterval: .milliseconds(10),
            openShortcut: { [weak self] name in
                self?.opened.append(name)
                // Stands in for the user, who takes a moment to click Add Shortcut.
                Task {
                    try await Task.sleep(for: .milliseconds(30))
                    await shortcuts.add(name)
                }
            },
            runShortcuts: { try await shortcuts.run($0) }
        )
        return PomodoroController(focus: focus, defaults: defaults, now: { clock.now })
    }

    /// Lets time pass, then ticks.
    private func pass(minutes: Double, _ pomodoro: PomodoroController) {
        clock.now += minutes * 60
        pomodoro.advance()
    }

    // MARK: Timer

    func testPauseKeepsTheTimeLeft() throws {
        let pomodoro = try makePomodoro()
        XCTAssertEqual(pomodoro.clock, "25:00")
        XCTAssertFalse(pomodoro.isActive)

        pomodoro.startOrPause()
        pass(minutes: 10, pomodoro)
        XCTAssertEqual(pomodoro.clock, "15:00")
        XCTAssertEqual(pomodoro.elapsedFraction, 0.4, accuracy: 0.001)

        pomodoro.startOrPause()
        XCTAssertTrue(pomodoro.isPaused)
        pass(minutes: 60, pomodoro)
        XCTAssertEqual(pomodoro.clock, "15:00")

        pomodoro.startOrPause()
        pass(minutes: 1, pomodoro)
        XCTAssertEqual(pomodoro.clock, "14:00")
    }

    func testSessionsAndBreaksFollowEachOther() async throws {
        let pomodoro = try makePomodoro()
        let focusOver = expectation(description: "focus over")
        let breakOver = expectation(description: "break over")
        pomodoro.onPhaseEnd = { ($0 == .focus ? focusOver : breakOver).fulfill() }

        pomodoro.startOrPause()
        pass(minutes: 25, pomodoro)
        XCTAssertEqual(pomodoro.phase, .rest)
        XCTAssertTrue(pomodoro.isRunning)
        XCTAssertEqual(pomodoro.clock, "5:00")

        // A new length applies when the next session starts by itself, too.
        pomodoro.length = .long
        pass(minutes: 5, pomodoro)
        XCTAssertEqual(pomodoro.phase, .focus)
        XCTAssertTrue(pomodoro.isRunning)
        XCTAssertEqual(pomodoro.clock, "50:00")
        XCTAssertEqual(PomodoroMessage(endOf: .rest, of: pomodoro), .breakOver(nextFocusMinutes: 50))
        await fulfillment(of: [focusOver, breakOver], timeout: 2, enforceOrder: true)
    }

    func testSleepingThroughTheBreakAnnouncesOnlyItsEnd() async throws {
        let pomodoro = try makePomodoro()
        let announced = expectation(description: "announced once")
        pomodoro.onPhaseEnd = {
            XCTAssertEqual($0, .rest)
            announced.fulfill()
        }
        pomodoro.startOrPause()
        pass(minutes: 120, pomodoro)
        XCTAssertFalse(pomodoro.isActive)
        await fulfillment(of: [announced], timeout: 2)
    }

    func testTheNextSessionWaitsIfTheMacSleptPastTheBreak() throws {
        let pomodoro = try makePomodoro()
        pomodoro.startOrPause()
        pass(minutes: 25, pomodoro)
        pass(minutes: 60, pomodoro)
        XCTAssertFalse(pomodoro.isActive)
        XCTAssertEqual(PomodoroMessage(endOf: .rest, of: pomodoro), .breakOver(nextFocusMinutes: nil))
        XCTAssertEqual(pomodoro.finishedToday, 1)
    }

    func testEndResetsASessionAndABreak() throws {
        let pomodoro = try makePomodoro()
        for minutes in [10.0, 27] {
            pomodoro.startOrPause()
            pass(minutes: minutes, pomodoro)
            pomodoro.end()
            XCTAssertFalse(pomodoro.isActive)
            XCTAssertEqual(pomodoro.phase, .focus)
            XCTAssertEqual(pomodoro.clock, "25:00")
        }
    }

    func testANewLengthIsSavedAndLeavesTheCurrentSessionAlone() throws {
        let defaults = try makeDefaults()
        let pomodoro = try makePomodoro(defaults: defaults)
        pomodoro.startOrPause()
        pomodoro.length = .long
        XCTAssertEqual(pomodoro.clock, "25:00")
        pass(minutes: 25, pomodoro)
        XCTAssertEqual(pomodoro.clock, "5:00")
        pomodoro.end()
        XCTAssertEqual(pomodoro.clock, "50:00")
        XCTAssertEqual(try makePomodoro(defaults: defaults).length, .long)
    }

    func testExactTimesRunAndAreSaved() throws {
        let defaults = try makeDefaults()
        let pomodoro = try makePomodoro(defaults: defaults)
        pomodoro.length.focusMinutes = 90
        pomodoro.length.breakMinutes = 7
        XCTAssertEqual(pomodoro.clock, "90:00")
        XCTAssertEqual(try makePomodoro(defaults: defaults).length, PomodoroLength(focusMinutes: 90, breakMinutes: 7))

        pomodoro.startOrPause()
        pass(minutes: 90, pomodoro)
        XCTAssertEqual(pomodoro.phase, .rest)
        XCTAssertEqual(pomodoro.clock, "7:00")
    }

    func testTheMinutesLabelStaysOnOneLine() {
        let field = MinutesField(title: "Break", range: PomodoroLength.breakRange, minutes: .constant(5))
        let host = NSHostingController(rootView: field)
        let roomy = host.sizeThatFits(in: CGSize(width: 300, height: 200))
        let narrow = host.sizeThatFits(in: CGSize(width: 70, height: 200))
        XCTAssertEqual(narrow.height, roomy.height)
    }

    func testSavedLengthsAreCheckedWhenRead() {
        // Saved by earlier versions, which had only the presets.
        XCTAssertEqual(PomodoroLength(name: "50/10"), .long)
        for name in ["", "25", "25/", "0/5", "25/0", "181/5", "25/61", "a/b", "25/5/5"] {
            XCTAssertNil(PomodoroLength(name: name), name)
        }
    }

    // MARK: Today's count

    func testOnlyFinishedSessionsCountAndTheCountIsSaved() throws {
        let defaults = try makeDefaults()
        clock.now = noon
        let pomodoro = try makePomodoro(defaults: defaults)
        XCTAssertEqual(pomodoro.finishedToday, 0)

        pomodoro.startOrPause()
        pass(minutes: 10, pomodoro)
        pomodoro.end()
        XCTAssertEqual(pomodoro.finishedToday, 0)

        pomodoro.startOrPause()
        for count in 1...2 {
            pass(minutes: 25, pomodoro)
            XCTAssertEqual(pomodoro.finishedToday, count)
            pass(minutes: 5, pomodoro)
            XCTAssertEqual(pomodoro.finishedToday, count, "a break doesn't count")
        }
        XCTAssertEqual(try makePomodoro(defaults: defaults).finishedToday, 2)
    }

    func testTheCountStartsAfreshEachDay() throws {
        let defaults = try makeDefaults()
        clock.now = noon
        let pomodoro = try makePomodoro(defaults: defaults)
        pomodoro.startOrPause()
        pass(minutes: 25, pomodoro)
        pomodoro.end()

        clock.now += 24 * 60 * 60
        pomodoro.dayChanged()
        XCTAssertEqual(pomodoro.finishedToday, 0)
        XCTAssertEqual(try makePomodoro(defaults: defaults).finishedToday, 0)
        pomodoro.startOrPause()
        pass(minutes: 25, pomodoro)
        XCTAssertEqual(pomodoro.finishedToday, 1)
    }

    private var noon: Date { Calendar.current.startOfDay(for: clock.now).addingTimeInterval(12 * 60 * 60) }

    // MARK: Alerts

    func testTheCardStaysUntilItIsClosed() async throws {
        let alerts = PomodoroAlerts(themeSettings: ThemeSettings(defaults: try makeDefaults()))
        alerts.announce(.focusOver(breakMinutes: 5, finishedToday: 1))
        let first = try XCTUnwrap(alerts.panel)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(first.isVisible)

        alerts.announce(.breakOver(nextFocusMinutes: 25))
        XCTAssertFalse(first.isVisible, "only the latest card shows")
        XCTAssertEqual(alerts.panel?.isVisible, true)
        alerts.close()
        XCTAssertNil(alerts.panel)
    }

    func testTheCardKeepsClearOfThePopover() {
        let area = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let size = CGSize(width: 340, height: 84)
        XCTAssertEqual(PomodoroAlerts.origin(for: size, in: area, avoiding: nil), CGPoint(x: 1088, y: 779))
        let popover = CGRect(x: 900, y: 315, width: 440, height: 560)
        let origin = PomodoroAlerts.origin(for: size, in: area, avoiding: popover)
        XCTAssertFalse(popover.intersects(CGRect(origin: origin, size: size)))
    }

    func testItTicksByItself() async throws {
        let pomodoro = PomodoroController(
            focus: FocusSwitcher(defaults: try makeDefaults(), runShortcuts: { _ in "" }), defaults: try makeDefaults()
        )
        pomodoro.startOrPause()
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertLessThan(pomodoro.secondsLeft, 25 * 60 - 1)
        pomodoro.end()
    }

    // MARK: Menu bar

    /// Also writes pictures when SNAPSHOT_DIR is set, as the CI workflow does.
    func testMenuBarShowsTheTimeLeftOfASteadyIcon() throws {
        let pomodoro = try makePomodoro()
        let button = NSButton(title: "", target: nil, action: nil)
        button.isBordered = false

        try show(pomodoro, on: button, name: "ready")
        XCTAssertEqual(button.title, "")
        XCTAssertEqual(button.imagePosition, .imageOnly)
        let iconSize = try XCTUnwrap(button.image).size
        XCTAssertGreaterThan(try darkest(XCTUnwrap(button.image)), 0.95, "the icon would look faded")

        pomodoro.startOrPause()
        pass(minutes: 10, pomodoro)
        try show(pomodoro, on: button, name: "focus")
        XCTAssertEqual(button.title, "15:00 ")
        XCTAssertEqual(button.imagePosition, .imageTrailing)
        XCTAssertEqual(button.image?.size, iconSize)
        let width = button.fittingSize.width

        pass(minutes: 3.8, pomodoro)
        try show(pomodoro, on: button, name: "focus-later")
        XCTAssertEqual(button.title, "11:12 ")
        XCTAssertEqual(button.fittingSize.width, width)

        pomodoro.startOrPause()
        try show(pomodoro, on: button, name: "paused")
        XCTAssertEqual(button.image?.size, iconSize)

        pomodoro.startOrPause()
        pass(minutes: 12, pomodoro)
        try show(pomodoro, on: button, name: "break")
        XCTAssertEqual(button.title, "4:12 ")
        XCTAssertEqual(button.image?.size, iconSize)
    }

    func testTheOpenPopoverStaysInPlace() async throws {
        let pomodoro = try makePomodoro()
        let model = RemindersViewModel(dataSource: MockRemindersStore())
        let controller = StatusBarController(
            model: model, themeSettings: ThemeSettings(defaults: try makeDefaults()), pomodoro: pomodoro,
            reminderTimer: ReminderTimer(model: model, pomodoro: pomodoro, defaults: try makeDefaults()),
            updater: Updater()
        )
        // macOS needs a moment to give the new icon its place.
        try await Task.sleep(for: .milliseconds(600))
        controller.showPopover()
        defer { controller.popover.close() }
        try await Task.sleep(for: .seconds(1))
        let window = try XCTUnwrap(controller.popover.contentViewController?.view.window)
        let start = window.frame
        XCTAssertGreaterThan(start.width, 0)

        // The card must neither close nor cover the popover.
        let alerts = PomodoroAlerts(themeSettings: ThemeSettings(defaults: try makeDefaults()))
        alerts.popoverFrame = { [weak controller] in controller?.popoverFrame }
        pomodoro.onPhaseEnd = {
            alerts.announce(PomodoroMessage(endOf: $0, of: pomodoro))
            XCTAssertEqual(alerts.panel?.frame.intersects(window.frame), false)
        }
        defer { alerts.close() }

        let steps: [(String, () -> Void)] = [
            ("start", { pomodoro.startOrPause() }),
            ("pause", { pomodoro.startOrPause() }),
            ("resume", { pomodoro.startOrPause() }),
            ("break", { self.pass(minutes: 25, pomodoro) }),
            ("end", { pomodoro.end() }),
        ]
        for (name, step) in steps {
            step()
            try await Task.sleep(for: .milliseconds(600))
            XCTAssertTrue(controller.popover.isShown, name)
            XCTAssertEqual(window.frame.minX, start.minX, accuracy: 0.5, name)
        }
    }

    /// The highest opacity in the picture, from 0 to 1.
    private func darkest(_ image: NSImage) throws -> Double {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 80, pixelsHigh: 72, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: 80, height: 72))
        var highest = 0.0
        for y in 0..<72 {
            for x in 0..<80 { highest = max(highest, Double(bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0)) }
        }
        return highest
    }

    private func show(_ pomodoro: PomodoroController, on button: NSButton, name: String) throws {
        StatusBarController.show(pomodoro, on: button)
        button.setFrameSize(button.fittingSize)
        guard let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { return }
        let url = URL(filePath: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        button.appearance = NSAppearance(named: .aqua)
        let bitmap = try XCTUnwrap(button.bitmapImageRepForCachingDisplay(in: button.bounds))
        button.cacheDisplay(in: button.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            .write(to: url.appending(path: "menubar-\(name).png"))
    }

    // MARK: Do Not Disturb

    func testFocusFollowsTheTimer() async throws {
        let pomodoro = try makePomodoro()
        await pomodoro.setFocusEnabled(true)
        XCTAssertTrue(pomodoro.focus.isEnabled)

        pomodoro.startOrPause()
        await pomodoro.focus.turn(on: true).value
        XCTAssertTrue(pomodoro.focus.isOn)

        pass(minutes: 25, pomodoro)
        await pomodoro.focus.turn(on: false).value
        XCTAssertFalse(pomodoro.focus.isOn)
        let runs = await shortcuts.runs
        XCTAssertEqual(runs, ["Focus On", "Focus Off"])
    }

    func testQuickClicksEndInTheRightState() async throws {
        let pomodoro = try makePomodoro()
        await pomodoro.setFocusEnabled(true)
        pomodoro.startOrPause()
        // The first shortcut is running by now.
        try await Task.sleep(for: .milliseconds(5))
        pomodoro.startOrPause()
        await pomodoro.focus.turn(on: false).value
        XCTAssertFalse(pomodoro.focus.isOn)
        let last = await shortcuts.runs.last
        XCTAssertNotEqual(last, "Focus On")
    }

    func testNothingRunsWhileTheOptionIsOff() async throws {
        let pomodoro = try makePomodoro()
        pomodoro.startOrPause()
        await pomodoro.focus.turn(on: true).value
        pomodoro.end()
        let runs = await shortcuts.runs
        XCTAssertEqual(runs, [])
    }

    func testMissingShortcutsAreReportedAndCanBeAdded() async throws {
        await shortcuts.set(names: ["Something else"])
        let pomodoro = try makePomodoro()
        await pomodoro.setFocusEnabled(true)
        XCTAssertEqual(pomodoro.focus.problem, .missingShortcuts)

        // Added in the middle of a session, they take effect at once.
        pomodoro.startOrPause()
        var isReady = false
        pomodoro.onFocusReady = { isReady = true }
        await pomodoro.setUpFocus()
        XCTAssertEqual(opened, ["Focus On", "Focus Off"])
        XCTAssertTrue(isReady)
        XCTAssertNil(pomodoro.focus.problem)
        XCTAssertFalse(pomodoro.focus.isSettingUp)
        await pomodoro.focus.turn(on: true).value
        XCTAssertTrue(pomodoro.focus.isOn)
    }

    func testShortcutsDeletedLaterAreReportedWhenTheTimerStarts() async throws {
        let pomodoro = try makePomodoro()
        await pomodoro.setFocusEnabled(true)
        XCTAssertNil(pomodoro.focus.problem)
        await shortcuts.set(names: [])

        pomodoro.startOrPause()
        await pomodoro.focus.turn(on: true).value
        XCTAssertEqual(pomodoro.focus.problem, .missingShortcuts)
        XCTAssertFalse(pomodoro.focus.isOn)
    }

    func testTheReadyMadeShortcutsSwitchDoNotDisturb() throws {
        for turnsOn in [true, false] {
            let data = try FocusShortcutFile.contents(turnsOn: turnsOn)
            let shortcut = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            let action = try XCTUnwrap((shortcut?["WFWorkflowActions"] as? [[String: Any]])?.first)
            let parameters = try XCTUnwrap(action["WFWorkflowActionParameters"] as? [String: Any])
            XCTAssertEqual(parameters["Enabled"] as? Int, turnsOn ? 1 : nil)
        }
    }

    func testAFailedShortcutIsReportedAndTheAlertStillComes() async throws {
        await shortcuts.fail("Focus Off")
        let pomodoro = try makePomodoro()
        await pomodoro.setFocusEnabled(true)
        pomodoro.startOrPause()
        await pomodoro.focus.turn(on: true).value
        let announced = expectation(description: "announced")
        pomodoro.onPhaseEnd = { _ in announced.fulfill() }
        pass(minutes: 25, pomodoro)
        await fulfillment(of: [announced], timeout: 2)
        await pomodoro.focus.turn(on: false).value
        XCTAssertEqual(pomodoro.focus.problem, .failed(shortcut: "Focus Off", reason: "Broken."))
    }

    func testTheNextLaunchTurnsOffAFocusLeftOnByACrash() async throws {
        let defaults = try makeDefaults()
        let crashed = try makePomodoro(defaults: defaults)
        await crashed.setFocusEnabled(true)
        crashed.startOrPause()
        await crashed.focus.turn(on: true).value

        let relaunched = try makePomodoro(defaults: defaults)
        XCTAssertTrue(relaunched.focus.isOn)
        await relaunched.focus.turn(on: false).value
        XCTAssertFalse(relaunched.focus.isOn)
    }

    func testTheRealShortcutsCommandRuns() async throws {
        let help = try await ShortcutsCommand.run(["help"])
        XCTAssertTrue(help.contains("run"), help)
    }
}
