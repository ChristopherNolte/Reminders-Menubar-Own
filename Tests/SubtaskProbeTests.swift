import EventKit
import ObjectiveC
import XCTest
@testable import RemindersMenuBar

@MainActor
final class SubtaskProbeTests: XCTestCase {
    private func dump(_ name: String, _ words: [String]) {
        guard var type: AnyClass = NSClassFromString(name) else { return print("PROBE no class \(name)") }
        while true {
            var count: UInt32 = 0
            if let methods = class_copyMethodList(type, &count) {
                for i in 0..<Int(count) {
                    let selector = NSStringFromSelector(method_getName(methods[i]))
                    if words.isEmpty || words.contains(where: { selector.lowercased().contains($0) }) {
                        let encoding = method_getTypeEncoding(methods[i]).map { String(cString: $0) } ?? ""
                        print("PROBE \(name) <\(type)> \(selector) \(encoding)")
                    }
                }
                free(methods)
            }
            guard let next = class_getSuperclass(type), next != NSObject.self else { return }
            type = next
        }
    }

    private func get(_ object: NSObject?, _ name: String) -> NSObject? {
        guard let object, object.responds(to: NSSelectorFromString(name)) else {
            print("PROBE \(object.map { String(describing: Swift.type(of: $0)) } ?? "nil") lacks \(name)")
            return nil
        }
        return object.perform(NSSelectorFromString(name))?.takeUnretainedValue() as? NSObject
    }

    private var store: EKEventStore!
    private var list: EKCalendar!
    private var other: EKCalendar!

    override func setUp() async throws {
        store = EKEventStore()
        list = try makeList("Subtask probe")
        other = try makeList("Subtask other")
    }

    override func tearDown() async throws {
        for list in [list, other] { if let list { try? store.removeCalendar(list, commit: true) } }
    }

    private func makeList(_ title: String) throws -> EKCalendar {
        let list = EKCalendar(for: .reminder, eventStore: store)
        list.title = title
        list.source = try XCTUnwrap(store.defaultCalendarForNewReminders()?.source ?? store.sources.first)
        try store.saveCalendar(list, commit: true)
        return list
    }

    private func make() throws -> [EKReminder] {
        try ["Parent", "Child"].map { title in
            let reminder = EKReminder(eventStore: store)
            reminder.title = title
            reminder.calendar = list
            try store.save(reminder, commit: true)
            return reminder
        }
    }

    private func show(_ name: String, _ ids: [String]) async throws {
        try await Task.sleep(for: .seconds(1.5))
        let reader = EKEventStore()
        for id in ids {
            guard let item = reader.calendarItem(withIdentifier: id) as? EKReminder else { print("PROBE \(name) \(id) gone"); continue }
            let parentID = get(item, "parentID")
            print("PROBE \(name) \(item.title ?? "") \(id) list \(item.calendar.title) done \(item.isCompleted) PARENT \(item.parentReminderIdentifier ?? "-") parentID \(String(describing: parentID)) \(String(describing: parentID.map { NSStringFromClass(Swift.type(of: $0)) }))")
        }
    }

    private func setParent(_ name: String, _ value: (EKReminder) -> NSObject?) async throws {
        let made = try self.make()
        let ids = made.map { $0.calendarItemIdentifier }
        let parent = value(made[0])
        print("PROBE \(name) trying \(String(describing: parent))")
        _ = made[1].perform(NSSelectorFromString("setParentID:"), with: parent)
        do { try store.save(made[1], commit: true) } catch { print("PROBE \(name) save \(error)") }
        try await show(name, ids)
        try await cascade(name, ids)
    }

    private func cascade(_ name: String, _ ids: [String]) async throws {
        let reader = EKEventStore()
        guard let child = reader.calendarItem(withIdentifier: ids[1]) as? EKReminder, child.parentReminderIdentifier != nil else {
            return print("PROBE \(name) NOT LINKED")
        }
        let live = LiveRemindersStore()
        let items = try await live.reminders()
        let item = try XCTUnwrap(items.first { $0.id == ids[0] })
        try await live.setCompleted(true, for: ids[0]); try await show(name + " parent done", ids)
        try await live.setCompleted(false, for: ids[0]); try await show(name + " parent reopened", ids)
        let original = ReminderDraft(item)
        var draft = original
        draft.title = "Parent 2"
        try await live.update(ids[0], from: original, to: draft); try await show(name + " parent renamed", ids)
        draft = original
        draft.listID = other.calendarIdentifier
        try await live.update(ids[0], from: original, to: draft); try await show(name + " parent moved", ids)
        var back = draft
        back.listID = list.calendarIdentifier
        try await live.update(ids[1], from: draft, to: back); try await show(name + " child moved back", ids)
        try await live.delete(ids[0]); try await show(name + " parent deleted", ids)
    }

    func test1Describe() {
        print("PROBE \(ProcessInfo.processInfo.operatingSystemVersionString)")
        for (type, name) in [("EKReminder", "parentID"), ("EKFrozenReminderReminder", "parentID"), ("REMReminder", "parentReminderID"), ("REMReminderStorage", "parentReminderID")] {
            let attributes = NSClassFromString(type).flatMap { class_getProperty($0, name) }.flatMap { property_getAttributes($0) }
            print("PROBE property \(type).\(name) \(attributes.map { String(cString: $0) } ?? "none")")
        }
        dump("REMAccountCapabilities", ["subtask"])
        dump("REMSaveRequest", ["addaccount", "localaccount"])
    }

    func skip2ParentString() async throws { try await setParent("string") { $0.calendarItemIdentifier as NSString } }
    func skip3ParentObjectID() async throws { try await setParent("objectID") { self.get(self.get($0, "backingObject"), "remObjectID") } }
    func skip4ParentUUID() async throws {
        try await setParent("uuid") { NSUUID(uuidString: $0.calendarItemIdentifier) }
    }

    func test5SubtaskContext() async throws {
        let made = try self.make()
        let ids = made.map { $0.calendarItemIdentifier }
        let rems = made.map { get(get($0, "backingObject"), "_reminder") }
        func create(_ type: String, _ initializer: String, _ argument: NSObject?) throws -> NSObject {
            let type = try XCTUnwrap(NSClassFromString(type) as? NSObject.Type)
            let object = type.perform(NSSelectorFromString("alloc")).takeUnretainedValue() as! NSObject
            return object.perform(NSSelectorFromString(initializer), with: argument).takeUnretainedValue() as! NSObject
        }
        let request = try create("REMSaveRequest", "initWithStore:", get(rems[0], "store"))
        let update = NSSelectorFromString("updateReminder:")
        let changes = rems.map { request.perform(update, with: $0)?.takeUnretainedValue() as? NSObject }
        let context = try create("REMReminderSubtaskContextChangeItem", "initWithReminderChangeItem:", changes[0])
        _ = context.perform(NSSelectorFromString("addReminderChangeItem:"), with: changes[1])
        let save = NSSelectorFromString("saveSynchronouslyWithError:")
        typealias Save = @convention(c) (NSObject, Selector, UnsafeMutablePointer<NSError?>) -> Bool
        var error: NSError?
        let saved = unsafeBitCast(request.method(for: save), to: Save.self)(request, save, &error)
        for change in changes { print("PROBE change \(String(describing: get(change, "accountCapabilities"))) subtasks \(String(describing: get(change, "subtaskContext")))") }
        print("PROBE context saved \(saved) \(String(describing: error))")
        try await show("context", ids)
        try await cascade("context", ids)
    }
}
