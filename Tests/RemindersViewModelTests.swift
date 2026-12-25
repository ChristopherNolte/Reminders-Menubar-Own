import XCTest
@testable import RemindersMenuBar

@MainActor
final class RemindersViewModelTests: XCTestCase {
    private final class TestClock {
        var now = Date(timeIntervalSince1970: 1_780_000_000)
    }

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

    func testStoreErrorsAreShown() async {
        let model = RemindersViewModel(dataSource: UnavailableRemindersStore())
        await model.refresh()
        XCTAssertEqual(model.errorMessage, "Apple Reminders isn't connected yet.")
    }
}
