import AppKit
import SwiftUI
import XCTest
@testable import RemindersMenuBar

/// Clicks on the real popover content.
@MainActor
final class EmptySpaceClickTests: XCTestCase {
    private var window: NSWindow!
    private var model: RemindersViewModel!

    override func setUp() async throws {
        let store = MockRemindersStore(items: [ReminderItem(
            id: "a", title: "A", listID: "home", due: ReminderDue(date: Date(), hasTime: true)
        )])
        model = RemindersViewModel(dataSource: store)
        await model.refresh()
        let size = PopoverRootView.size
        // Takes the keyboard while the app is inactive, as it is in tests. Otherwise macOS ignores the clicks.
        window = NSPanel(
            contentRect: CGRect(x: 200, y: 200, width: size.width, height: size.height),
            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        let pomodoro = PomodoroController(focus: FocusSwitcher())
        window.contentView = NSHostingView(rootView: PopoverRootView(
            model: model, themeSettings: ThemeSettings(), pomodoro: pomodoro,
            reminderTimer: ReminderTimer(model: model, pomodoro: pomodoro), updater: Updater()
        ).frame(width: size.width, height: size.height))
        window.hidesOnDeactivate = false
        window.makeKeyAndOrderFront(nil)
        try await wait(0.4)
    }

    override func tearDown() async throws {
        window.close()
    }

    /// Below the last reminder and above the footer.
    private let belowTheList = CGPoint(x: 220, y: 90)
    private let margin = CGPoint(x: 8, y: 300)

    func testEmptySpaceLeavesTheAddFieldAndKeepsItsText() async throws {
        let field = try XCTUnwrap(views(NSTextField.self).first { $0.isEditable })
        try await click(center(of: field))
        XCTAssertNotNil(field.currentEditor())
        model.newTitle = "Buy ink"
        try await wait(0.3)
        XCTAssertTrue(model.isShowingNewDetails)

        for point in [belowTheList, margin] {
            try await click(point)
            XCTAssertNil(field.currentEditor(), "\(point)")
            XCTAssertFalse(model.isShowingNewDetails, "\(point)")
            XCTAssertEqual(model.newTitle, "Buy ink")

            try await click(center(of: field))
            XCTAssertNotNil(field.currentEditor())
            XCTAssertTrue(model.isShowingNewDetails)
        }
    }

    func testEmptySpaceCancelsAnEditButControlsAndTheDropdownDoNot() async throws {
        for point in [belowTheList, margin] {
            try await openChangedEdit()
            let date = try datePicker()
            // The word "Date" in the same box.
            try await click(CGPoint(x: date.minX - 40, y: date.midY))
            XCTAssertEqual(model.edit?.draft.title, "Changed")
            let title = try XCTUnwrap(views(NSTextField.self).first { $0.stringValue == "Changed" })
            try await click(center(of: title))
            XCTAssertEqual(model.edit?.draft.title, "Changed")

            try await click(point)
            XCTAssertNil(model.edit, "\(point)")
        }

        try await openChangedEdit()
        // The Settings button.
        try await click(CGPoint(x: PopoverRootView.size.width - 36, y: 36))
        XCTAssertTrue(model.isShowingSettings)
        XCTAssertNotNil(model.edit)
    }

    func testClickingAReminderPutsTheCursorInItsTitle() async throws {
        model.toggleEdit(of: model.items[0])
        try await wait(0.4)
        let row = try XCTUnwrap(views(NSTextField.self).first { $0.stringValue == "A" })
        let place = center(of: row)
        model.cancelEdit()
        try await wait(0.4)

        try await click(place)
        try await wait(0.4)
        XCTAssertEqual(model.edit?.id, "a")
        let fields = views(NSTextField.self).filter { $0.stringValue == "A" }
        XCTAssertEqual(fields.count, 1, "The title shows only in the row")
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        XCTAssertEqual(editor.string, "A")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 0))

        editor.insertText(" and B", replacementRange: editor.selectedRange())
        try await wait(0.2)
        XCTAssertEqual(model.edit?.draft.title, "A and B")
        try await click(place)
        XCTAssertEqual(model.edit?.draft.title, "A and B", "A click in the title only moves the cursor")

        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await wait(0.4)
        XCTAssertNil(model.edit)
        XCTAssertEqual(model.items.map(\.title), ["A and B"], "Return saves")
    }

    func testEmptySpaceClosesOnlyTheCalendarWhileItIsOpen() async throws {
        try await openChangedEdit()
        let date = try datePicker()
        try await click(CGPoint(x: date.minX + 8, y: date.midY))
        try await wait(0.5)
        XCTAssertEqual(window.childWindows?.count, 1, "The calendar is open")

        try await click(belowTheList)
        try await wait(0.5)
        XCTAssertEqual(model.edit?.draft.title, "Changed")
        XCTAssertEqual(window.childWindows?.count ?? 0, 0, "The calendar is closed")

        try await click(belowTheList)
        XCTAssertNil(model.edit)
    }

    // MARK: Helpers

    private func openChangedEdit() async throws {
        model.toggleEdit(of: model.items[0])
        model.edit?.draft.title = "Changed"
        try await wait(0.4)
    }

    /// The date field, which comes before the time field.
    private func datePicker() throws -> CGRect {
        let picker = try XCTUnwrap(views(NSDatePicker.self).first { $0.datePickerElements.contains(.yearMonthDay) })
        return picker.convert(picker.bounds, to: nil)
    }

    private func center(of view: NSView) -> CGPoint {
        let frame = view.convert(view.bounds, to: nil)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func views<View: NSView>(_ type: View.Type) -> [View] {
        func all(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all(in:)) }
        return window.contentView.map(all(in:))?.compactMap { $0 as? View } ?? []
    }

    /// Goes through the app's event queue like a real click, so event monitors see it.
    private func click(_ point: CGPoint) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSApp.postEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
            )), atStart: false)
        }
        try await wait(0.3)
    }

    /// Suspends rather than running the run loop, which would keep the view's own tasks waiting.
    private func wait(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }
}
