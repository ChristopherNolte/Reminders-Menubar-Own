import XCTest
@testable import RemindersMenuBar

@MainActor
final class RemindersViewModelTests: XCTestCase {
    private let clock = TestClock()

    private var store: MockRemindersStore!

    private func makeModel(items: [ReminderItem]) async -> RemindersViewModel {
        let clock = clock
        store = MockRemindersStore(items: items, now: { clock.now })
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

        model.newTitle = "   "
        let addedBlank = await model.addNewReminder()
        XCTAssertFalse(addedBlank)
        model.newTitle = " Buy ink "
        let added = await model.addNewReminder()
        XCTAssertTrue(added)

        XCTAssertEqual(model.items.map(\.title), ["Buy ink"])
        XCTAssertEqual(model.items.map(\.listID), ["studio"])
        XCTAssertEqual(model.items.map(\.due), [nil], "Nobody asked for a date")
    }

    // MARK: Details of a new reminder

    func testTypingOpensTheDetailsAndEmptyingTheFieldClosesThem() async {
        let model = await makeModel(items: [])
        XCTAssertFalse(model.isShowingNewDetails)
        model.newTitle = "B"
        XCTAssertTrue(model.isShowingNewDetails)
        XCTAssertEqual(model.newReminder?.listID, "home")
        model.newTitle = ""
        XCTAssertFalse(model.isShowingNewDetails)

        model.newTitle = "B"
        model.newReminder?.priority = .high
        model.newTitle = ""
        XCTAssertTrue(model.isShowingNewDetails, "Details the user set survive retyping the title")
    }

    func testNewReminderIsSavedWithItsDetails() async throws {
        let model = await makeModel(items: [])
        model.newTitle = "Buy ink"
        model.newReminder?.setHasTime(true, now: clock.now)
        model.newReminder?.alert = .oneHour
        model.newReminder?.repeats = .monthly
        model.newReminder?.priority = .low
        model.newReminder?.notes = "Black"
        model.newReminder?.listID = "studio"
        let draft = try XCTUnwrap(model.newReminder)
        await model.addNewReminder()

        XCTAssertEqual(model.items.map { ReminderDraft($0) }, [draft])
        XCTAssertNil(model.newReminder)
    }

    func testDefaultsFollowTheTabUntilADetailIsSet() async {
        let model = await makeModel(items: [])
        model.newTitle = "Buy ink"
        model.selectedListID = "studio"
        XCTAssertEqual(model.newReminder?.listID, "studio")
        XCTAssertEqual(model.newTitle, "Buy ink")

        model.newReminder?.priority = .high
        model.selectedListID = "design"
        XCTAssertEqual(model.newReminder?.listID, "studio")
    }

    func testFailedAddKeepsTheTextAndDetails() async {
        let model = await makeModel(items: [])
        model.newTitle = "Buy ink"
        model.newReminder?.priority = .high
        let draft = model.newReminder
        store.error = RemindersDataSourceError.listNotFound
        let added = await model.addNewReminder()
        XCTAssertFalse(added)
        XCTAssertEqual(model.newReminder, draft)
    }

    // MARK: Details of an existing reminder

    private var twoItems: [ReminderItem] {
        [ReminderItem(id: "a", title: "A", listID: "home"), ReminderItem(id: "b", title: "B", listID: "home")]
    }

    func testClickingOpensClosesAndSwitchesTheDetails() async {
        let model = await makeModel(items: twoItems)
        model.toggleEdit(of: model.items[0])
        XCTAssertEqual(model.edit?.id, "a")
        model.toggleEdit(of: model.items[1])
        XCTAssertEqual(model.edit?.id, "b")
        model.toggleEdit(of: model.items[1])
        XCTAssertNil(model.edit)
    }

    func testUnsavedChangesAreNotLostByClickingElsewhere() async {
        let model = await makeModel(items: twoItems)
        model.toggleEdit(of: model.items[0])
        model.edit?.draft.title = "Changed"

        model.toggleEdit(of: model.items[1])
        model.newTitle = "New"
        model.selectedListID = "studio"
        await model.refresh()
        XCTAssertEqual(model.edit?.draft.title, "Changed")
        XCTAssertTrue(model.asksToFinishEdit)
        XCTAssertEqual(model.visibleItems.map(\.id), ["a"], "It stays in view in another list")

        model.cancelEdit()
        XCTAssertFalse(model.asksToFinishEdit)
        XCTAssertTrue(model.isShowingNewDetails)
        XCTAssertEqual(model.items.map(\.title), ["A", "B"])
    }

    func testClickingEmptySpaceDropsAnEditButKeepsANewReminder() async {
        let model = await makeModel(items: twoItems)
        model.newTitle = "New"
        model.newReminder?.priority = .high
        model.toggleEdit(of: model.items[0])
        model.edit?.draft.title = "Changed"

        model.closeDetails()
        XCTAssertNil(model.edit)
        XCTAssertEqual(model.items[0].title, "A")
        XCTAssertFalse(model.isShowingNewDetails)
        XCTAssertEqual(model.newTitle, "New")

        model.unfoldNewDetails()
        XCTAssertTrue(model.isShowingNewDetails)
        XCTAssertEqual(model.newReminder?.priority, .high)

        model.closeDetails()
        model.newTitle = "New one"
        XCTAssertTrue(model.isShowingNewDetails, "Typing shows the details again")
    }

    func testSavingWritesOnlyWhatChanged() async throws {
        let model = await makeModel(items: twoItems)
        model.toggleEdit(of: model.items[0])
        model.edit?.draft.title = " Changed "
        // Meanwhile, the notes change on another device.
        let original = ReminderDraft(model.items[0])
        var elsewhere = original
        elsewhere.notes = "From my phone"
        try await store.update("a", from: original, to: elsewhere)

        await model.saveEdit()
        XCTAssertNil(model.edit)
        XCTAssertEqual(model.items[0].title, "Changed")
        XCTAssertEqual(model.items[0].notes, "From my phone")
    }

    func testFailedSaveKeepsTheEdit() async {
        let model = await makeModel(items: twoItems)
        model.toggleEdit(of: model.items[0])
        model.edit?.draft.priority = .high
        store.error = RemindersDataSourceError.listNotFound
        await model.saveEdit()
        XCTAssertEqual(model.edit?.draft.priority, .high)
        XCTAssertNotNil(model.changeErrorMessage)
    }

    func testDeleting() async throws {
        let model = await makeModel(items: twoItems)
        model.toggleEdit(of: model.items[0])
        model.deleteEditedReminder()
        XCTAssertNil(model.edit)
        XCTAssertEqual(model.visibleItems.map(\.id), ["b"])
        XCTAssertEqual(model.count(for: .all), 1)
        XCTAssertEqual(model.progress.total, 1)
        let stored = try await store.reminders()
        XCTAssertEqual(stored.count, 2, "It can still be undone")

        await model.finishDelete()
        XCTAssertFalse(model.hasUnfinishedDelete)
        XCTAssertEqual(model.items.map(\.id), ["b"])
    }

    func testUndoingADelete() async {
        let model = await makeModel(items: twoItems)
        model.toggleEdit(of: model.items[0])
        model.deleteEditedReminder()
        await model.refresh()
        XCTAssertEqual(model.undoableDelete?.title, "A")
        XCTAssertEqual(model.visibleItems.map(\.id), ["b"])

        model.undoDelete()
        await model.finishDelete()
        await model.refresh()
        XCTAssertEqual(model.visibleItems.map(\.id), ["a", "b"])
    }

    func testDeletingAnotherReminderFinishesTheFirstDelete() async {
        let model = await makeModel(items: twoItems)
        for id in ["a", "b"] {
            model.toggleEdit(of: model.items.first { $0.id == id }!)
            model.deleteEditedReminder()
        }
        XCTAssertEqual(model.undoableDelete?.id, "b")
        XCTAssertEqual(model.visibleItems, [])
        model.undoDelete()
        await model.finishDelete()
        XCTAssertEqual(model.items.map(\.id), ["b"])
    }

    func testDeleteHappensByItselfAfterAMoment() async throws {
        store = MockRemindersStore(items: twoItems)
        let model = RemindersViewModel(dataSource: store, undoTime: .milliseconds(50))
        await model.refresh()
        model.toggleEdit(of: model.items[0])
        model.deleteEditedReminder()
        for _ in 0..<100 where model.items.count == 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(model.undoableDelete)
        XCTAssertEqual(model.items.map(\.id), ["b"])
    }

    func testFailedDeleteBringsTheReminderBack() async {
        let model = await makeModel(items: twoItems)
        model.toggleEdit(of: model.items[0])
        model.deleteEditedReminder()
        store.error = RemindersDataSourceError.listNotFound
        await model.finishDelete()
        XCTAssertEqual(model.visibleItems.map(\.id), ["a", "b"])
        XCTAssertNotNil(model.changeErrorMessage)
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

extension RemindersViewModel {
    /// Types a title into the add field and presses Return.
    func add(title: String) async {
        newTitle = title
        await addNewReminder()
    }
}
