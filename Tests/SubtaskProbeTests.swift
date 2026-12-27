import EventKit
import ObjectiveC
import XCTest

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

    func testProbe() async throws {
        print("PROBE \(ProcessInfo.processInfo.operatingSystemVersionString)")
        XCTAssertEqual(EKEventStore.authorizationStatus(for: .reminder), .fullAccess)
        let store = EKEventStore()
        let list = EKCalendar(for: .reminder, eventStore: store)
        list.title = "Subtask probe"
        list.source = try XCTUnwrap(store.defaultCalendarForNewReminders()?.source ?? store.sources.first)
        try store.saveCalendar(list, commit: true)
        print("PROBE source \(list.source.title) \(list.source.sourceType.rawValue)")
        var made: [EKReminder] = []
        for title in ["Parent", "Child"] {
            let reminder = EKReminder(eventStore: store)
            reminder.title = title
            reminder.calendar = list
            try store.save(reminder, commit: true)
            made.append(reminder)
        }
        let words = ["parent", "subtask", "remobject", "_reminder", "backingobject"]
        dump("EKReminder", words)
        let backing = get(made[0], "backingObject")
        print("PROBE backing \(String(describing: backing.map { NSStringFromClass(Swift.type(of: $0)) }))")
        if let backing { dump(NSStringFromClass(Swift.type(of: backing)), words) }
        dump("REMReminder", ["parent", "subtask", "objectid"])
        dump("REMObjectID", ["uuid", "string"])
        dump("REMSaveRequest", ["init", "update", "save"])
        dump("REMReminderChangeItem", ["parent", "subtask"])
        dump("REMReminderSubtaskContextChangeItem", [])
        dump("REMStore", ["init", "fetchreminder"])

        let parent = get(get(made[0], "backingObject"), "_reminder")
        let child = get(get(made[1], "backingObject"), "_reminder")
        print("PROBE rem \(String(describing: parent)) \(String(describing: child))")
        guard let parent, let child,
              let storeType = NSClassFromString("REMStore") as? NSObject.Type,
              let requestType = NSClassFromString("REMSaveRequest") as? NSObject.Type else { return XCTFail("missing") }
        let remStore = get(parent, "store") ?? storeType.init()
        let allocated = requestType.perform(NSSelectorFromString("alloc")).takeUnretainedValue() as! NSObject
        let request = allocated.perform(NSSelectorFromString("initWithStore:"), with: remStore).takeUnretainedValue() as! NSObject
        let update = NSSelectorFromString("updateReminder:")
        let parentChange = request.perform(update, with: parent)?.takeUnretainedValue() as? NSObject
        let childChange = request.perform(update, with: child)?.takeUnretainedValue() as? NSObject
        let context = get(parentChange, "subtaskContext")
        print("PROBE context \(String(describing: context))")
        let add = NSSelectorFromString("addReminderChangeItem:")
        if let context, context.responds(to: add) { _ = context.perform(add, with: childChange) }
        let save = NSSelectorFromString("saveSynchronouslyWithError:")
        typealias Save = @convention(c) (NSObject, Selector, UnsafeMutablePointer<NSError?>) -> Bool
        var error: NSError?
        let saved = unsafeBitCast(request.method(for: save), to: Save.self)(request, save, &error)
        print("PROBE saved \(saved) \(String(describing: error))")
        try await Task.sleep(for: .seconds(2))

        let reader = EKEventStore()
        for id in made.map(\.calendarItemIdentifier) {
            guard let item = reader.calendarItem(withIdentifier: id) as? EKReminder else { print("PROBE gone"); continue }
            let rem = get(get(item, "backingObject"), "_reminder")
            let parentID = get(rem, "parentReminderID")
            print("PROBE READ \(item.title ?? "") id \(id) parentID \(String(describing: parentID)) uuid \(String(describing: get(parentID, "uuid")))")
            print("PROBE READ direct \(item.responds(to: NSSelectorFromString("parentID"))) \(String(describing: item.responds(to: NSSelectorFromString("parentID")) ? get(item, "parentID") : nil))")
        }
        try store.removeCalendar(list, commit: true)
    }
}
