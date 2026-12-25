import SwiftUI
import XCTest
@testable import RemindersMenuBar

@MainActor
final class ListTabBarTests: XCTestCase {
    private let barWidth = 396.0
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { $0.close() }
        windows = []
    }

    private func makeOrder() throws -> SavedOrder {
        let suite = "ListTabBarTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return SavedOrder(.lists, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    private func lists(_ names: [String]) -> [ReminderList] {
        names.map { ReminderList(id: $0, name: $0, color: RGBColor(hex: 0x34C759)) }
    }

    private func makeModel(_ names: [String], order: SavedOrder) async -> RemindersViewModel {
        let model = RemindersViewModel(
            dataSource: MockRemindersStore(lists: lists(names), items: []), listOrder: order
        )
        await model.refresh()
        return model
    }

    // MARK: Order

    func testOrderSurvivesARestart() async throws {
        let order = try makeOrder()
        let model = await makeModel(["A", "B", "C"], order: order)
        model.moveList("C", to: 0)
        XCTAssertEqual(model.lists.map(\.id), ["C", "A", "B"])
        await model.refresh()
        XCTAssertEqual(model.lists.map(\.id), ["C", "A", "B"])

        let restarted = await makeModel(["A", "B", "C"], order: order)
        XCTAssertEqual(restarted.lists.map(\.id), ["C", "A", "B"])
    }

    func testMovesOutOfRangeDoNothing() async throws {
        let model = await makeModel(["A", "B"], order: try makeOrder())
        model.moveList("A", to: -1)
        model.moveList("B", to: 2)
        model.moveList("gone", to: 0)
        XCTAssertEqual(model.lists.map(\.id), ["A", "B"])
    }

    func testNewListsJoinAtTheEndAndMissingListsKeepTheirPlace() throws {
        let order = try makeOrder()
        XCTAssertEqual(order.sorted(lists(["A", "B"])).map(\.id), ["A", "B"])
        order.save(lists(["C", "B", "A"]))
        XCTAssertEqual(order.sorted(lists(["A", "AA", "B", "C"])).map(\.id), ["C", "B", "A", "AA"])

        // B's account is away while the others are swapped.
        XCTAssertEqual(order.sorted(lists(["A", "C"])).map(\.id), ["C", "A"])
        order.save(lists(["A", "C"]))
        XCTAssertEqual(order.sorted(lists(["A", "B", "C"])).map(\.id), ["A", "B", "C"])
    }

    // MARK: Widths

    func testTabsFillTheWidthEquallyWhenTheirNamesFit() {
        for names in [["All"], ["All", "Home"], ["All", "Home", "Studio", "Personal"]] {
            let strip = TabStrip(names: names, width: barWidth)
            XCTAssertEqual(strip.contentWidth, barWidth, accuracy: 0.01)
            XCTAssertEqual(strip.widths.min() ?? 0, strip.widths.max() ?? 1, accuracy: 0.01)
        }
    }

    func testFiveListsFitWithoutScrolling() {
        let strip = TabStrip(names: ["All", "Home", "Studio", "Personal", "Design", "Errands"], width: barWidth)
        XCTAssertEqual(strip.contentWidth, barWidth, accuracy: 0.01)
    }

    func testALongNameTakesTheRoomItNeedsAndTheOthersShareTheRest() {
        XCTAssertEqual(TabStrip.fill(300, with: [40, 150, 50]), [75, 150, 75])
        XCTAssertEqual(TabStrip.fill(300, with: [40, 130, 90]), [80, 130, 90])
    }

    func testTabsKeepTheirWidthAndScrollWhenTheyDoNotFit() {
        XCTAssertEqual(TabStrip.fill(100, with: [40, 50, 60]), [40, 50, 60])
        let long = TabStrip(names: ["All", String(repeating: "Long name ", count: 20)], width: 200)
        XCTAssertEqual(long.widths[1], TabStrip.widestTab)
        XCTAssertGreaterThan(long.contentWidth, 200)
    }

    func testADraggedTabPassesANeighborAtItsMiddle() {
        let strip = TabStrip(names: ["All", "A", "B", "C"], width: barWidth)
        let (start, width) = (strip.minX(of: 2), strip.widths[2])
        XCTAssertEqual(strip.destination(of: 2, draggedTo: start + width * 0.4), 2)
        XCTAssertEqual(strip.destination(of: 2, draggedTo: start + width * 0.6), 3)
        XCTAssertEqual(strip.destination(of: 2, draggedTo: start - width * 0.6), 1)
        XCTAssertEqual(strip.destination(of: 3, draggedTo: strip.minX(of: 1)), 1)
        XCTAssertEqual(strip.destination(of: 1, draggedTo: -500), 1, "All stays first")
    }

    // MARK: Clicks and drags on the real view

    private func show(_ model: RemindersViewModel) async throws -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 200, y: 200, width: barWidth, height: TabStrip.height),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ListTabBar(model: model))
        window.orderFrontRegardless()
        windows.append(window)
        try await wait(0.2)
        return window
    }

    /// Suspends rather than running the run loop, which would keep the view's own tasks waiting.
    private func wait(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    private func send(_ type: NSEvent.EventType, x: Double, to window: NSWindow) async throws {
        window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: x, y: TabStrip.height / 2), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        )))
        try await wait(0.03)
    }

    private func drag(from start: Double, to end: Double, holding seconds: Double = 0, in window: NSWindow) async throws {
        try await send(.leftMouseDown, x: start, to: window)
        for step in 1...10 {
            try await send(.leftMouseDragged, x: start + (end - start) * Double(step) / 10, to: window)
        }
        try await wait(seconds)
        try keepPicture(of: window, name: "tabs-dragging-\(Int(start))-\(Int(end))")
        try await send(.leftMouseUp, x: end, to: window)
        try await wait(0.4)
    }

    func testClickingSelectsAndDraggingReorders() async throws {
        let model = await makeModel(["A", "B", "C"], order: try makeOrder())
        let window = try await show(model)
        let strip = TabStrip(names: ["All", "A", "B", "C"], width: barWidth)
        func middle(_ index: Int) -> Double { strip.minX(of: index) + strip.widths[index] / 2 }

        try await send(.leftMouseDown, x: middle(2), to: window)
        try await send(.leftMouseUp, x: middle(2), to: window)
        try await wait(0.1)
        XCTAssertEqual(model.selectedListID, "B")
        XCTAssertEqual(model.lists.map(\.id), ["A", "B", "C"])

        try await drag(from: middle(1), to: middle(3), in: window)
        XCTAssertEqual(model.lists.map(\.id), ["B", "C", "A"])
        XCTAssertEqual(model.selectedListID, "B", "Dragging must not select")

        try await drag(from: middle(3), to: middle(0), in: window)
        XCTAssertEqual(model.lists.map(\.id), ["A", "B", "C"], "All stays first")
    }

    func testDraggingToTheEdgeScrollsToTabsOutOfView() async throws {
        let names = (1...10).map { "Number \($0)" }
        let model = await makeModel(names, order: try makeOrder())
        let window = try await show(model)
        let strip = TabStrip(names: ["All"] + names, width: barWidth)
        XCTAssertGreaterThan(strip.contentWidth, barWidth)

        try await drag(from: strip.minX(of: 1) + 20, to: barWidth - 4, holding: 3, in: window)
        XCTAssertEqual(model.lists.map(\.id), Array(names.dropFirst()) + ["Number 1"])
    }

    // MARK: Pictures

    /// Written beside the theme pictures, and only when SNAPSHOT_DIR is set.
    private func keepPicture(of window: NSWindow, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"],
              let view = window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let url = URL(filePath: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try bitmap.representation(using: .png, properties: [:])?.write(to: url.appending(path: "\(name).png"))
    }

    func testPictures() async throws {
        let long = ["Home", "Groceries for the whole week and the weekend", "Work"]
        for (name, names) in [
            ("tabs-1", ["Home"]), ("tabs-3", ["Home", "Personal", "Work"]),
            ("tabs-5", ["Home", "Studio", "Personal", "Design", "Errands"]), ("tabs-long", long),
            ("tabs-9", ["Home", "Studio", "Personal", "Design", "Errands", "Travel", "Garden", "Books", "Work"]),
        ] {
            let model = await makeModel(names, order: try makeOrder())
            model.selectedListID = "Home"
            let window = try await show(model)
            try keepPicture(of: window, name: name)
        }
    }
}
