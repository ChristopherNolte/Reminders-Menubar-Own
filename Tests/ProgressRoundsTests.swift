import XCTest
@testable import RemindersMenuBar

/// Drives the view model through a day, starting Wed 10 Jun 2026 at noon.
@MainActor
final class ProgressRoundsTests: XCTestCase {
    private final class TestClock {
        var now = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12))!
    }

    private let clock = TestClock()

    private func makeStore(_ items: [ReminderItem]) -> MockRemindersStore {
        let clock = clock
        return MockRemindersStore(items: items, now: { clock.now })
    }

    private func makeModel(
        _ store: MockRemindersStore, defaults: UserDefaults? = nil, list: String? = "home"
    ) async -> RemindersViewModel {
        let clock = clock
        let model = RemindersViewModel(dataSource: store, defaults: defaults, now: { clock.now })
        await model.refresh()
        model.selectedListID = list
        return model
    }

    /// Created an hour ago, unless told otherwise.
    private func item(_ id: String, list: String = "home") -> ReminderItem {
        ReminderItem(id: id, title: id, listID: list, creationDate: clock.now.addingTimeInterval(-3600))
    }

    private func toggle(_ id: String, in model: RemindersViewModel) async {
        clock.now += 60
        await model.toggleCompletion(of: model.items.first { $0.id == id }!)
    }

    private func assertBar(
        _ model: RemindersViewModel, _ completed: Int, _ total: Int, line: UInt = #line
    ) {
        XCTAssertEqual([model.progress.completed, model.progress.total], [completed, total], line: line)
    }

    func testNewReminderInAFinishedListStartsANewBar() async {
        let model = await makeModel(makeStore([item("a"), item("b")]))
        await toggle("a", in: model)
        assertBar(model, 1, 2)
        await toggle("b", in: model)
        assertBar(model, 2, 2)

        clock.now += 60
        await model.add(title: "c")
        assertBar(model, 0, 1)

        await model.toggleCompletion(of: model.items.first { $0.title == "c" }!)
        assertBar(model, 1, 1)
        XCTAssertEqual(model.barFillCount, 2)
    }

    func testNewReminderInAnUnfinishedListKeepsTheBar() async {
        let model = await makeModel(makeStore([item("a"), item("b")]))
        await toggle("a", in: model)
        clock.now += 60
        await model.add(title: "c")
        assertBar(model, 1, 3)
    }

    func testReminderMovedIntoAFinishedListStartsANewBar() async {
        let store = makeStore([item("a"), item("other", list: "studio")])
        let model = await makeModel(store)
        await toggle("a", in: model)
        clock.now += 60
        store.move("other", to: "home")
        await model.refresh()
        assertBar(model, 0, 1)
    }

    func testReminderDraggedIntoAFinishedListStartsANewBar() async {
        let model = await makeModel(makeStore([item("a"), item("other", list: "studio")]))
        await toggle("a", in: model)
        assertBar(model, 1, 1)
        clock.now += 60
        await model.moveReminder("other", toList: "home")
        assertBar(model, 0, 1)
    }

    func testMoveWhileTheAppWasClosedStartsANewBar() async throws {
        let name = "ProgressRoundsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = makeStore([item("a"), item("b"), item("other", list: "studio")])
        let first = await makeModel(store, defaults: defaults)
        await toggle("a", in: first)

        clock.now += 60
        try await store.setCompleted(true, for: "b")
        clock.now += 60
        store.move("other", to: "home")
        clock.now += 60
        let second = await makeModel(store, defaults: defaults)
        assertBar(second, 0, 1)

        // The finished round stays finished after another launch.
        let third = await makeModel(store, defaults: defaults)
        assertBar(third, 0, 1)
    }

    func testMoveBeforeTheListWasFinishedKeepsTheBar() async throws {
        let name = "ProgressRoundsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = makeStore([item("a"), item("other", list: "studio")])
        _ = await makeModel(store, defaults: defaults)

        clock.now += 60
        store.move("other", to: "home")
        clock.now += 60
        try await store.setCompleted(true, for: "a")
        clock.now += 60
        let model = await makeModel(store, defaults: defaults)
        assertBar(model, 1, 2)
    }

    func testUncheckingDoesNotStartANewBar() async {
        let model = await makeModel(makeStore([item("a"), item("b")]))
        await toggle("a", in: model)
        await toggle("b", in: model)
        await toggle("b", in: model)
        assertBar(model, 1, 2)
    }

    func testReopeningAReminderFromAnEarlierRoundKeepsThatRoundFinished() async {
        let model = await makeModel(makeStore([item("a"), item("b")]))
        await toggle("a", in: model)
        await toggle("b", in: model)
        clock.now += 60
        await model.add(title: "c")
        await toggle("a", in: model)
        assertBar(model, 0, 2)
    }

    func testNextOccurrenceOfARepeatingReminderDoesNotStartANewBar() async {
        let doneAt = clock.now.addingTimeInterval(-60)
        var next = item("ferns")
        next.isRepeating = true
        next.due = ReminderDue(date: clock.now.addingTimeInterval(24 * 3600), hasTime: false)
        // What is left behind once it was checked off, created at that moment.
        let finished = ReminderItem(
            id: "copy", title: "ferns", listID: "home",
            isCompleted: true, completionDate: doneAt, creationDate: doneAt
        )
        var earlier = item("a")
        earlier.isCompleted = true
        earlier.completionDate = clock.now.addingTimeInterval(-600)

        let model = await makeModel(makeStore([next, finished, earlier]))
        assertBar(model, 2, 2)
        clock.now += 60
        await model.add(title: "new")
        assertBar(model, 0, 1)
    }

    func testAllAddsUpTheRoundsOfEveryList() async {
        let model = await makeModel(makeStore([item("a"), item("s1", list: "studio"), item("s2", list: "studio")]))
        await toggle("a", in: model)
        await toggle("s1", in: model)
        clock.now += 60
        await model.add(title: "new")
        assertBar(model, 0, 1)
        model.selectedListID = "studio"
        assertBar(model, 1, 2)
        model.selectedListID = nil
        assertBar(model, 1, 3)
    }

    func testBarStartsFreshTheNextDay() async {
        let model = await makeModel(makeStore([item("a"), item("b")]))
        await toggle("a", in: model)
        clock.now += 24 * 3600
        await model.refresh()
        assertBar(model, 0, 1)
    }
}
