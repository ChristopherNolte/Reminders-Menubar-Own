import AppKit
import XCTest
@testable import RemindersMenuBar

@MainActor
final class RemindersViewModelTests: XCTestCase {
    private let clock = TestClock()

    private func makeModel(items: [ReminderItem]) async -> RemindersViewModel {
        let clock = clock
        let store = MockRemindersStore(items: items, now: { clock.now })
        let model = RemindersViewModel(dataSource: store, now: { clock.now })
        await model.refresh()
        return model
    }

    func testCompletingKeepsTheRowUntilTheGracePeriodEnds() async {
        let model = await makeModel(items: [ReminderItem(id: "a", title: "A", listID: "home")])

        await model.toggleCompletion(of: model.items[0])
        XCTAssertEqual(model.visibleItems.map(\.isCompleted), [true])

        clock.now += 15
        await model.refresh()
        XCTAssertEqual(model.visibleItems, [])

        model.category = .completed
        XCTAssertEqual(model.visibleItems.map(\.id), ["a"])
    }

    func testUncheckingRestoresTheReminder() async {
        let model = await makeModel(items: [ReminderItem(id: "a", title: "A", listID: "home")])
        await model.toggleCompletion(of: model.items[0])
        await model.toggleCompletion(of: model.items[0])
        XCTAssertFalse(model.items[0].isCompleted)
        XCTAssertNil(model.items[0].completionDate)
    }

    func testCheckingOffTheLastReminderCelebratesOnce() async {
        let model = await makeModel(items: [
            ReminderItem(id: "a", title: "A", listID: "home"),
            ReminderItem(id: "b", title: "B", listID: "home"),
        ])
        var checkOffs: [Bool] = []
        model.onCheckOff = { checkOffs.append($0) }
        await model.toggleCompletion(of: model.items[0])
        XCTAssertEqual(model.barFillCount, 0)
        await model.toggleCompletion(of: model.items[1])
        XCTAssertEqual(model.barFillCount, 1)

        await model.refresh()
        await model.toggleCompletion(of: model.items[1])
        XCTAssertEqual(model.barFillCount, 1, "Neither reopening the popover nor unchecking celebrates")
        XCTAssertEqual(checkOffs, [false, true])
    }

    func testSoundsAreInTheApp() {
        XCTAssertNotNil(NSSound(named: CheckOffSounds.checkOff))
        XCTAssertNotNil(NSSound(named: CheckOffSounds.barFull))
    }

    func testRowHidesByItselfWhenTheGracePeriodEnds() async throws {
        // Real time here, with only a moment of the 15 seconds left.
        let almostExpired = ReminderItem(
            id: "a", title: "A", listID: "home",
            isCompleted: true, completionDate: Date().addingTimeInterval(-14)
        )
        let model = RemindersViewModel(dataSource: MockRemindersStore(items: [almostExpired]))
        await model.refresh()
        XCTAssertEqual(model.visibleItems.count, 1)

        let deadline = Date().addingTimeInterval(10)
        while !model.visibleItems.isEmpty, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(model.visibleItems, [])
    }

    func testAddUsesTheSelectedListAndIgnoresBlankTitles() async {
        let model = await makeModel(items: [])
        model.selectedListID = "studio"

        let addedBlank = await model.add(title: "   ")
        XCTAssertFalse(addedBlank)
        let added = await model.add(title: " Buy ink ")
        XCTAssertTrue(added)

        XCTAssertEqual(model.items.map(\.title), ["Buy ink"])
        XCTAssertEqual(model.items.map(\.listID), ["studio"])
    }

    func testAllTabClearsTheListAndTheCategory() async {
        let model = await makeModel(items: [])
        model.toggleCategory(.today)
        XCTAssertFalse(model.isShowingEverything)
        model.selectedListID = "studio"

        model.showEverything()
        XCTAssertEqual(model.category, .all)
        XCTAssertNil(model.selectedListID)
        XCTAssertTrue(model.isShowingEverything)
    }

    func testChoosingTheActiveCategoryAgainClearsItAndKeepsTheList() async {
        let model = await makeModel(items: [])
        model.selectedListID = "studio"
        model.toggleCategory(.scheduled)
        XCTAssertEqual(model.category, .scheduled)
        model.toggleCategory(.scheduled)
        XCTAssertEqual(model.category, .all)
        XCTAssertEqual(model.selectedListID, "studio")
    }

    func testTitleMenuLeavesOutAll() {
        XCTAssertEqual(ReminderCategory.menuChoices, [.today, .scheduled, .completed])
    }

    // MARK: Errors and changes from outside

    func testDeniedAccessIsReportedAndClearsOnceAllowed() async {
        let store = MockRemindersStore()
        store.error = RemindersDataSourceError.accessDenied
        let model = RemindersViewModel(dataSource: store)
        XCTAssertFalse(model.hasLoaded)

        await model.refresh()
        XCTAssertTrue(model.hasLoaded)
        XCTAssertTrue(model.isAccessDenied)

        store.error = nil
        await model.refresh()
        XCTAssertFalse(model.isAccessDenied)
        XCTAssertNil(model.loadError)
        XCTAssertFalse(model.items.isEmpty)
    }

    func testFailedChangeIsReportedAndKeepsTheReminders() async {
        let model = await makeModel(items: [ReminderItem(id: "a", title: "A", listID: "home")])
        await model.toggleCompletion(of: ReminderItem(id: "gone", title: "Gone", listID: "home"))
        XCTAssertEqual(model.changeErrorMessage, "That reminder no longer exists.")
        XCTAssertNil(model.loadError)
        XCTAssertEqual(model.visibleItems.map(\.id), ["a"])

        await model.refresh()
        XCTAssertNil(model.changeErrorMessage)
    }

    func testChangesFromOutsideShowUpWithoutARefresh() async throws {
        let store = MockRemindersStore(items: [])
        let model = RemindersViewModel(dataSource: store)
        await model.refresh()
        try await store.add(
            ReminderDraft(title: "From my phone", listID: "home", category: .all, now: Date())
        )
        XCTAssertEqual(model.items, [])

        store.onChange?()
        let deadline = Date().addingTimeInterval(10)
        while model.items.isEmpty, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(model.items.map(\.title), ["From my phone"])
    }
}
