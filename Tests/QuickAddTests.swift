import AppKit
import XCTest
@testable import RemindersMenuBar

@MainActor
final class QuickAddTests: XCTestCase {
    // Made in setUp, because Xcode 16.4's compiler crashes on it as a default value.
    private var store: MockRemindersStore!

    override func setUp() async throws {
        store = MockRemindersStore(items: [])
    }

    private func makeDefaults() throws -> UserDefaults {
        let name = "QuickAddTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    private func makeModel() async throws -> RemindersViewModel {
        let model = RemindersViewModel(
            dataSource: store, quickAddSettings: QuickAddSettings(defaults: try makeDefaults())
        )
        await model.refresh()
        return model
    }

    // MARK: Default list

    func testDefaultListFollowsRemindersUntilOneIsChosen() async throws {
        let model = try await makeModel()
        XCTAssertEqual(model.defaultList?.id, "home")
        model.quickAddSettings.defaultListID = "design"
        XCTAssertEqual(model.defaultList?.id, "design")
        model.quickAddSettings.defaultListID = "deleted"
        XCTAssertEqual(model.defaultList?.id, "home")
    }

    func testPopoverAddsToTheChosenDefaultListOnlyUnderAll() async throws {
        let model = try await makeModel()
        model.quickAddSettings.defaultListID = "design"
        await model.add(title: "A")
        model.selectedListID = "studio"
        await model.add(title: "B")
        XCTAssertEqual(model.items.map(\.listID), ["design", "studio"])
    }

    // MARK: Entry

    func testEntryStartsWithTheDefaultListAndCanChangeIt() async throws {
        let model = try await makeModel()
        model.quickAddSettings.defaultListID = "design"
        // The popover's filters don't count here.
        model.selectedListID = "studio"
        model.category = .scheduled
        let entry = QuickAddEntry(model: model)
        XCTAssertEqual(entry.list?.id, "design")

        // Design is the last list, so this wraps around.
        entry.moveChoice(by: 1)
        XCTAssertEqual(entry.list?.id, "home")
        entry.moveChoice(by: -1)
        entry.moveChoice(by: -1)
        XCTAssertEqual(entry.list?.id, "personal")

        entry.title = " Call Elodie "
        let isSaved = await entry.submit()
        XCTAssertTrue(isSaved)
        let item = try XCTUnwrap(model.items.first)
        XCTAssertEqual(item.title, "Call Elodie")
        XCTAssertEqual(item.listID, "personal")
        XCTAssertNil(item.due, "Apple Reminders would notify about it as due today")
        XCTAssertEqual(item.alert, .none)
        XCTAssertEqual(entry.title, "")
        XCTAssertEqual(entry.list?.id, "design", "The next reminder starts with the default list again")
    }

    func testFailedEntryKeepsTheTextAndSaysWhy() async throws {
        let model = try await makeModel()
        let entry = QuickAddEntry(model: model)
        entry.title = "Call Elodie"
        store.error = RemindersDataSourceError.listNotFound
        let isSaved = await entry.submit()
        XCTAssertFalse(isSaved)
        XCTAssertEqual(entry.title, "Call Elodie")
        XCTAssertNotNil(entry.problem)
    }

    // MARK: Shortcut

    func testShortcutIsSavedAndLabeled() throws {
        let defaults = try makeDefaults()
        let settings = QuickAddSettings(defaults: defaults)
        XCTAssertEqual(settings.shortcut.label, "⌃⌥R")
        let event = try key("n", code: 45, modifiers: [.command, .shift, .capsLock])
        settings.shortcut = KeyCombination(event)
        XCTAssertEqual(settings.shortcut.label, "⇧⌘N")
        XCTAssertEqual(QuickAddSettings(defaults: defaults).shortcut, settings.shortcut)
    }

    func testShortcutsThatWouldBreakOtherAppsAreRefused() {
        func isUsable(_ modifiers: NSEvent.ModifierFlags) -> Bool {
            KeyCombination(keyCode: 8, modifiers: modifiers, keyName: "C").isUsableEverywhere
        }
        for modifiers: NSEvent.ModifierFlags in [[], .command, .control, .shift] { XCTAssertFalse(isUsable(modifiers)) }
        for modifiers: NSEvent.ModifierFlags in [.option, [.control, .option], [.command, .shift]] {
            XCTAssertTrue(isUsable(modifiers))
        }
    }

    // MARK: Window

    func testWindowTakesKeysAndAddsOnReturn() async throws {
        let model = try await makeModel()
        let controller = QuickAddController(model: model, themeSettings: ThemeSettings(defaults: try makeDefaults()))
        controller.show()
        try await waitUntil { controller.panel?.firstResponder is NSTextView }
        let panel = try XCTUnwrap(controller.panel)

        for letter in ["o", "k"] { panel.sendEvent(try key(letter)) }
        panel.sendEvent(try key("\u{F701}", code: 125))
        try await waitUntil { controller.entry.title == "ok" && controller.entry.list?.id == "studio" }

        panel.sendEvent(try key("\r", code: 36))
        try await waitUntil { controller.panel == nil }
        XCTAssertEqual(model.items.map(\.title), ["ok"])
        XCTAssertEqual(model.items.map(\.listID), ["studio"])
    }

    func testEscapeDiscardsButLosingFocusKeepsTheText() async throws {
        let model = try await makeModel()
        let controller = QuickAddController(model: model, themeSettings: ThemeSettings(defaults: try makeDefaults()))
        controller.show()
        controller.entry.title = "Half a thought"
        controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        XCTAssertNil(controller.panel)
        XCTAssertEqual(controller.entry.title, "Half a thought")

        controller.toggle()
        try XCTUnwrap(controller.panel).sendEvent(try key("\u{1B}", code: 53))
        XCTAssertNil(controller.panel)
        XCTAssertEqual(controller.entry.title, "")
    }

    private func key(
        _ characters: String, code: UInt16 = 0, modifiers: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(condition())
    }
}
