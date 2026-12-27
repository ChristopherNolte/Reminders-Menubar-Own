import SwiftUI
import XCTest
@testable import RemindersMenuBar

@MainActor
final class ReminderDragTests: XCTestCase {
    private let clock = TestClock()
    private var order: SavedOrder!
    private var store: MockRemindersStore!
    private var window: NSWindow?

    override func setUp() async throws {
        let suite = "ReminderDragTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        order = SavedOrder(.reminders, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    override func tearDown() async throws {
        window?.close()
        window = nil
    }

    private func item(_ id: String, list: String = "home") -> ReminderItem {
        ReminderItem(id: id, title: "Reminder \(id)", listID: list)
    }

    private func makeModel(_ items: [ReminderItem]) async -> RemindersViewModel {
        let clock = clock
        store = MockRemindersStore(items: items, now: { clock.now })
        return await restart()
    }

    /// Another launch of the app, with the same reminders.
    private func restart() async -> RemindersViewModel {
        let clock = clock
        let model = RemindersViewModel(dataSource: store, reminderOrder: order, now: { clock.now })
        await model.refresh()
        return model
    }

    private func shown(_ model: RemindersViewModel) -> [String] { model.visibleItems.map(\.id) }

    private func blocks(of id: String, in model: RemindersViewModel) -> [[String]] {
        model.reorderBlocks(of: id).map { $0.map(\.id) }
    }

    // MARK: Order

    func testOrderSurvivesReloadsAndRestartsAndNewRemindersJoinAtTheEnd() async {
        let model = await makeModel(["a", "b", "c"].map { item($0) })
        model.moveReminder("c", to: .before("a"))
        XCTAssertEqual(shown(model), ["c", "a", "b"])
        model.moveReminder("c", to: .after("a"))
        XCTAssertEqual(shown(model), ["a", "c", "b"])
        await model.refresh()
        XCTAssertEqual(shown(model), ["a", "c", "b"])

        await model.add(title: "New")
        let restarted = await restart()
        XCTAssertEqual(Array(shown(restarted).prefix(3)), ["a", "c", "b"])
        XCTAssertEqual(restarted.visibleItems.last?.title, "New")
    }

    func testOrderingInOneListKeepsTheOthersInPlace() async {
        let model = await makeModel([item("a"), item("x", list: "studio"), item("b"), item("y", list: "studio")])
        model.selectedListID = "studio"
        model.moveReminder("y", to: .before("x"))
        XCTAssertEqual(shown(model), ["y", "x"])
        model.selectedListID = "home"
        XCTAssertEqual(shown(model), ["a", "b"])
        model.showEverything()
        XCTAssertEqual(shown(model), ["a", "y", "x", "b"])
    }

    func testMovesNextToMissingRemindersDoNothing() async {
        let model = await makeModel([item("a"), item("b")])
        model.moveReminder("a", to: .after("gone"))
        model.moveReminder("gone", to: .after("a"))
        model.moveReminder("a", to: .after("a"))
        XCTAssertEqual(shown(model), ["a", "b"])
    }

    func testOnlyRemindersOfTheSameRankTradePlaces() async {
        func due(_ id: String, days: Double, hasTime: Bool) -> ReminderItem {
            var item = item(id)
            item.due = ReminderDue(date: clock.now.addingTimeInterval(days * 86_400), hasTime: hasTime)
            return item
        }
        let model = await makeModel([
            due("time", days: 1, hasTime: true), due("day 1", days: 1, hasTime: false),
            due("day 2", days: 1, hasTime: false), due("later", days: 3, hasTime: false),
        ])
        model.category = .scheduled
        XCTAssertEqual(shown(model), ["time", "day 1", "day 2", "later"])
        XCTAssertEqual(shown(model).map { blocks(of: $0, in: model) }, [
            [["time"]], [["day 1"], ["day 2"]], [["day 1"], ["day 2"]], [["later"]],
        ])
        model.moveReminder("day 1", up: true)
        XCTAssertEqual(shown(model), ["time", "day 1", "day 2", "later"])
        model.moveReminder("day 1", up: false)
        XCTAssertEqual(shown(model), ["time", "day 2", "day 1", "later"])

        // Checked-off reminders stay below the open ones.
        model.category = .all
        await model.toggleCompletion(of: model.items[0])
        XCTAssertEqual(blocks(of: shown(model)[0], in: model).count, 3)
    }

    func testSortedRemindersCanBeDraggedAnywhereAndStayThere() async {
        let model = await makeModel(["c", "a", "d", "b"].map { item($0) })
        model.sortReminders(by: .title)
        XCTAssertEqual(shown(model), ["a", "b", "c", "d"])
        XCTAssertEqual(blocks(of: "a", in: model).count, 4)

        model.moveReminder("d", to: .before("a"))
        XCTAssertNil(model.undoableSort)
        await model.refresh()
        XCTAssertEqual(shown(model), ["d", "a", "b", "c"])
        let restarted = await restart()
        XCTAssertEqual(shown(restarted), ["d", "a", "b", "c"])
    }

    func testUndoingSortsBringsBackTheDraggedOrder() async {
        let model = await makeModel(["c", "a", "b"].map { item($0) })
        model.moveReminder("b", to: .before("c"))
        model.sortReminders(by: .title)
        model.sortReminders(by: .priority)
        XCTAssertEqual(shown(model), ["a", "b", "c"])
        await model.add(title: "New")
        model.undoSort()
        XCTAssertEqual(Array(shown(model).prefix(3)), ["b", "c", "a"])
        XCTAssertEqual(model.visibleItems.last?.title, "New")
        XCTAssertNil(model.undoableSort)
        let restarted = await restart()
        XCTAssertEqual(shown(restarted), shown(model))
    }

    func testARowPassesAnotherAtItsMiddle() {
        let ids = ["a", "b", "c", "d"]
        let frames = Dictionary(uniqueKeysWithValues: ids.enumerated().map { index, id in
            (id, CGRect(x: 0, y: Double(index) * 40, width: 100, height: 40))
        })
        func place(_ index: Int, _ y: Double, range: ClosedRange<Int> = 0...3) -> ReminderPlace? {
            ReminderDrag.place(of: ids[index], among: ids[range].map { [$0] }, frames: frames, y: y)
        }
        XCTAssertEqual(place(1, 10), .before("a"))
        XCTAssertNil(place(1, 30))
        XCTAssertNil(place(1, 90))
        XCTAssertEqual(place(1, 110), .after("c"))
        XCTAssertEqual(place(1, 500), .after("d"))
        XCTAssertEqual(place(1, 500, range: 0...2), .after("c"))
        XCTAssertNil(place(1, 0, range: 1...1))
        XCTAssertNil(ReminderDrag.place(of: "b", among: ids.map { [$0] }, frames: [:], y: 0))

        // A row with sub-reminders counts as one.
        func placeInBlocks(_ y: Double) -> ReminderPlace? {
            ReminderDrag.place(of: "a", among: [["a"], ["b", "c", "d"]], frames: frames, y: y)
        }
        XCTAssertNil(placeInBlocks(95))
        XCTAssertEqual(placeInBlocks(105), .after("d"))
    }

    // MARK: Sub-reminders

    private func sub(_ id: String, of parentID: String, list: String = "home") -> ReminderItem {
        var item = item(id, list: list)
        item.parentID = parentID
        return item
    }

    func testSubRemindersMoveWithTheirParentAndStayUnderIt() async {
        // Their own places in the shared order are elsewhere, as for new ones.
        let model = await makeModel([item("a"), item("b"), item("c"), sub("a1", of: "a"), sub("b1", of: "b"), sub("b2", of: "b")])
        XCTAssertEqual(shown(model), ["a", "a1", "b", "b1", "b2", "c"])
        XCTAssertEqual(blocks(of: "a", in: model), [["a", "a1"], ["b", "b1", "b2"], ["c"]])
        XCTAssertEqual(blocks(of: "b1", in: model), [["b1"], ["b2"]])

        // Dropped under the last sub-reminder of b.
        model.moveReminder("a", to: .after("b2"))
        XCTAssertEqual(shown(model), ["b", "b1", "b2", "a", "a1", "c"])
        model.moveReminder("b2", to: .before("b1"))
        XCTAssertEqual(shown(model), ["b", "b2", "b1", "a", "a1", "c"])
        let restarted = await restart()
        XCTAssertEqual(shown(restarted), ["b", "b2", "b1", "a", "a1", "c"])

        model.moveReminder("a", up: true)
        XCTAssertEqual(shown(model), ["a", "a1", "b", "b2", "b1", "c"])
        model.moveReminder("a", up: false)
        XCTAssertEqual(shown(model), ["b", "b2", "b1", "a", "a1", "c"])
        model.moveReminder("b2", up: true)
        model.moveReminder("a1", up: false)
        XCTAssertEqual(shown(model), ["b", "b2", "b1", "a", "a1", "c"])
    }

    func testSortingKeepsSubRemindersUnderTheirParent() async {
        let model = await makeModel([item("z"), sub("d", of: "z"), sub("a", of: "z"), item("m")])
        model.sortReminders(by: .title)
        XCTAssertEqual(shown(model), ["m", "z", "a", "d"])
        model.undoSort()
        XCTAssertEqual(shown(model), ["z", "d", "a", "m"])
    }

    func testDraggingAReminderPastOneWithSubReminders() async throws {
        let model = await makeModel([
            item("a"), sub("a1", of: "a"), item("b"), sub("b1", of: "b"), sub("b2", of: "b"), item("c"),
        ])
        let drag = try await show(model)
        let start = try center(drag.gripFrames["a"])
        var end = try center(drag.rowFrames["b2"])
        end.y += 6
        try await press(start, dragTo: end)
        XCTAssertEqual(drag.target, .place(.after("b2")))
        try keepPicture("drag-sub-reminders")
        try await release(end)
        XCTAssertEqual(shown(model), ["b", "b1", "b2", "a", "a1", "c"])
    }

    func testSubRemindersFollowTheirParentToAnotherList() async throws {
        let model = await makeModel([item("a"), sub("a1", of: "a"), item("b")])
        let drag = try await show(model)
        let studio = try center(drag.tabFrames["studio"])
        let start = try center(drag.gripFrames["a1"])
        try await press(start, dragTo: studio)
        XCTAssertNil(drag.target, "A sub-reminder can't leave its parent")
        try await release(studio)

        await model.moveReminder("a", toList: "studio")
        XCTAssertEqual(model.items.map(\.listID), ["studio", "studio", "home"])
        await model.moveReminder("a1", toList: "home")
        XCTAssertNotNil(model.changeErrorMessage)
        XCTAssertEqual(model.items.map(\.listID), ["studio", "studio", "home"])
    }

    func testDeletingAReminderHidesItsSubRemindersUntilUndo() async {
        let model = await makeModel([item("a"), sub("a1", of: "a"), item("b")])
        model.toggleEdit(of: model.items[0])
        model.deleteEditedReminder()
        XCTAssertEqual(shown(model), ["b"])
        model.undoDelete()
        XCTAssertEqual(shown(model), ["a", "a1", "b"])
        model.toggleEdit(of: model.items[0])
        model.deleteEditedReminder()
        await model.finishDelete()
        XCTAssertEqual(model.items.map(\.id), ["b"])
    }

    func testTheArrowHidesSubReminders() async throws {
        let model = await makeModel([item("a"), sub("a1", of: "a"), sub("a2", of: "a"), item("b")])
        let drag = try await show(model)
        try keepPicture("sub-reminders")
        let row = try XCTUnwrap(drag.rowFrames["a"])
        let arrow = CGPoint(x: row.maxX - 12, y: row.midY)
        try await send(.leftMouseDown, arrow)
        try await release(arrow)
        XCTAssertEqual(shown(model), ["a", "b"])
        XCTAssertNil(model.edit, "The arrow must not open the details")
        try keepPicture("sub-reminders-hidden")
        try await send(.leftMouseDown, arrow)
        try await release(arrow)
        XCTAssertEqual(shown(model), ["a", "a1", "a2", "b"])
    }

    // MARK: Other lists

    func testMovingToAnotherListChangesNothingElse() async throws {
        var original = item("a")
        original.notes = "Notes"
        original.due = ReminderDue(date: clock.now, hasTime: true)
        original.alert = .custom
        original.repeats = .custom
        original.priority = .high
        let model = await makeModel([original, item("b")])
        await model.moveReminder("a", toList: "studio")

        original.listID = "studio"
        let stored = try await store.reminders()
        XCTAssertEqual(stored.map { ReminderDraft($0) }, [original, item("b")].map { ReminderDraft($0) })
        XCTAssertEqual(stored.map(\.id), ["a", "b"])
    }

    func testAFailedMoveKeepsTheReminderInItsList() async {
        let model = await makeModel([item("a")])
        await model.moveReminder("a", toList: "gone")
        XCTAssertEqual(model.items.map(\.listID), ["home"])

        store.updateError = RemindersDataSourceError.listNotFound
        await model.moveReminder("a", toList: "studio")
        XCTAssertEqual(model.items.map(\.listID), ["home"])
        XCTAssertNotNil(model.changeErrorMessage)
    }

    func testMovingAReminderWithUnsavedChangesAsksToFinishFirst() async {
        let model = await makeModel([item("a")])
        model.toggleEdit(of: model.items[0])
        model.edit?.draft.title = "Changed"
        await model.moveReminder("a", toList: "studio")
        XCTAssertTrue(model.asksToFinishEdit)
        XCTAssertEqual(model.items.map(\.listID), ["home"])

        model.cancelEdit()
        model.toggleEdit(of: model.items[0])
        await model.moveReminder("a", toList: "studio")
        XCTAssertNil(model.edit)
        XCTAssertEqual(model.items.map(\.listID), ["studio"])
    }

    // MARK: Drags on the real popover

    private func show(_ model: RemindersViewModel) async throws -> ReminderDrag {
        let drag = ReminderDrag()
        let size = PopoverRootView.size
        // Takes the keyboard while the app is inactive, as it is in tests.
        let window = NSPanel(
            contentRect: CGRect(x: 200, y: 200, width: size.width, height: size.height),
            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        let pomodoro = PomodoroController(focus: FocusSwitcher())
        window.contentView = NSHostingView(rootView: PopoverRootView(
            model: model, themeSettings: ThemeSettings(), pomodoro: pomodoro,
            reminderTimer: ReminderTimer(model: model, pomodoro: pomodoro), updater: Updater(), drag: drag
        ).frame(width: size.width, height: size.height))
        window.makeKeyAndOrderFront(nil)
        self.window = window
        try await wait(0.5)
        return drag
    }

    private func wait(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    /// `point` is measured from the popover's top left corner.
    private func send(_ type: NSEvent.EventType, _ point: CGPoint) async throws {
        let window = try XCTUnwrap(window)
        window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: point.x, y: PopoverRootView.size.height - point.y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        )))
        try await wait(0.03)
    }

    private func press(_ start: CGPoint, dragTo end: CGPoint) async throws {
        try await send(.leftMouseDown, start)
        for step in 1...10 {
            let part = Double(step) / 10
            try await send(.leftMouseDragged, CGPoint(
                x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part
            ))
        }
        try await wait(0.1)
    }

    private func release(_ point: CGPoint) async throws {
        try await send(.leftMouseUp, point)
        try await wait(0.5)
    }

    private func center(_ frame: CGRect?) throws -> CGPoint {
        let frame = try XCTUnwrap(frame)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func testDraggingARowReordersAndAClickStillOpensIt() async throws {
        let model = await makeModel(["a", "b", "c"].map { item($0) })
        let drag = try await show(model)
        let start = try center(drag.gripFrames["a"])
        var end = try center(drag.rowFrames["c"])
        end.y += 8

        try await press(start, dragTo: end)
        XCTAssertEqual(drag.item?.id, "a")
        XCTAssertEqual(drag.target, .place(.after("c")))
        XCTAssertEqual(shown(model), ["a", "b", "c"], "Nothing moves before the drop")
        try keepPicture("drag-reorder")
        try await release(end)
        XCTAssertEqual(shown(model), ["b", "c", "a"])
        XCTAssertNil(drag.item)
        XCTAssertNil(model.edit, "Dragging must not open the details")

        // Outside the list and the tabs, dropping changes nothing.
        let outside = CGPoint(x: 220, y: PopoverRootView.size.height - 20)
        try await press(start, dragTo: outside)
        XCTAssertNil(drag.target)
        try await release(outside)
        XCTAssertEqual(shown(model), ["b", "c", "a"])

        try await send(.leftMouseDown, start)
        try await release(start)
        XCTAssertEqual(model.edit?.id, "b")
    }

    func testDroppingOnATabMovesTheReminder() async throws {
        let model = await makeModel([item("a"), item("b")])
        let drag = try await show(model)
        let start = try center(drag.gripFrames["b"])
        let own = try center(drag.tabFrames["home"])
        try await press(start, dragTo: own)
        XCTAssertNil(drag.target, "It is in that list already")
        try await release(own)

        let studio = try center(drag.tabFrames["studio"])
        try await press(start, dragTo: studio)
        XCTAssertEqual(drag.target, .list("studio"))
        try keepPicture("drag-to-list")
        try await release(studio)
        XCTAssertEqual(model.items.map(\.listID), ["home", "studio"])
        XCTAssertEqual(shown(model), ["a", "b"])
        XCTAssertNil(model.selectedListID, "Dropping must not select the tab")
    }

    func testHoldingAReminderAtTheBottomScrolls() async throws {
        let ids = (1...30).map { "\($0)" }
        let model = await makeModel(ids.map { item($0) })
        let drag = try await show(model)
        XCTAssertNil(drag.rowFrames["30"])
        let start = try center(drag.gripFrames["1"])
        let end = CGPoint(x: start.x, y: drag.listFrame.maxY - 2)
        try await press(start, dragTo: end)
        try await wait(5)
        XCTAssertEqual(drag.item?.id, "1", "The drag outlives its row scrolling out of view")
        try await release(end)
        XCTAssertEqual(shown(model), Array(ids.dropFirst()) + ["1"])
    }

    /// Written beside the theme pictures, and only when SNAPSHOT_DIR is set.
    private func keepPicture(_ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"],
              let view = window?.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let url = URL(filePath: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try bitmap.representation(using: .png, properties: [:])?.write(to: url.appending(path: "\(name).png"))
    }
}
