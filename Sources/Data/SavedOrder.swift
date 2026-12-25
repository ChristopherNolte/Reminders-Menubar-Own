import Foundation

/// An order the user dragged things into. It is saved in this app only, because EventKit can
/// neither read nor change the orders used in the Reminders app.
struct SavedOrder {
    enum Kind: String {
        case lists = "lists.order"
        case reminders = "reminders.order"
    }

    private let key: String
    private let defaults: UserDefaults

    init(_ kind: Kind, defaults: UserDefaults = .standard) {
        key = kind.rawValue
        self.defaults = defaults
    }

    private var savedIDs: [String] { defaults.stringArray(forKey: key) ?? [] }

    /// Elements that were never placed, such as new ones, follow at the end in the store's order.
    func sorted<Element: Identifiable>(_ elements: [Element]) -> [Element] where Element.ID == String {
        let ranks = Dictionary(zip(savedIDs, 0...), uniquingKeysWith: { first, _ in first })
        let placed = elements.filter { ranks[$0.id] != nil }
            .sorted { ranks[$0.id, default: 0] < ranks[$1.id, default: 0] }
        return placed + elements.filter { ranks[$0.id] == nil }
    }

    /// Elements that are missing now keep their place, because an account can be away for a while.
    func save<Element: Identifiable>(_ elements: [Element]) where Element.ID == String {
        let saved = savedIDs
        let known = Set(saved)
        let present = Set(elements.map(\.id))
        var next = elements.map(\.id).makeIterator()
        let ids = saved + elements.map(\.id).filter { !known.contains($0) }
        defaults.set(ids.compactMap { present.contains($0) ? next.next() : $0 }, forKey: key)
    }
}
