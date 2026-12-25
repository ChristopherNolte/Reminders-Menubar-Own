import Foundation

/// The order the user dragged the lists into. It is saved in this app only, because EventKit can
/// neither read nor change the order used in the Reminders app.
struct ListOrder {
    private static let key = "lists.order"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var savedIDs: [ReminderList.ID] { defaults.stringArray(forKey: Self.key) ?? [] }

    /// Lists that were never placed, such as new ones, follow at the end in the store's order.
    func sorted(_ lists: [ReminderList]) -> [ReminderList] {
        let ranks = Dictionary(zip(savedIDs, 0...), uniquingKeysWith: { first, _ in first })
        let placed = lists.filter { ranks[$0.id] != nil }.sorted { ranks[$0.id, default: 0] < ranks[$1.id, default: 0] }
        return placed + lists.filter { ranks[$0.id] == nil }
    }

    /// Lists that are missing now keep their place, because an account can be away for a while.
    func save(_ lists: [ReminderList]) {
        let saved = savedIDs
        let present = Set(lists.map(\.id))
        var next = lists.map(\.id).makeIterator()
        let ids = saved + lists.map(\.id).filter { !saved.contains($0) }
        defaults.set(ids.compactMap { present.contains($0) ? next.next() : $0 }, forKey: Self.key)
    }
}
