import Foundation

/// A reminder in the list, and how it belongs to the rows around it.
struct ReminderRow: Identifiable, Hashable, Sendable {
    let item: ReminderItem
    /// The row above that this sub-reminder is indented under, or nil at the left edge.
    var parentID: ReminderItem.ID?
    /// Whether there are sub-reminders to show or hide under this row.
    var hasSubs = false
    var isCollapsed = false

    var id: ReminderItem.ID { item.id }

    /// Puts sub-reminders directly under their parents. Otherwise the order stays.
    ///
    /// A sub-reminder whose parent isn't among `items` is a row like any other. `kept` shows even
    /// while its parent is collapsed.
    static func outline(
        _ items: [ReminderItem], collapsed: Set<ReminderItem.ID> = [], keeping kept: ReminderItem.ID? = nil
    ) -> [ReminderRow] {
        let known = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func possibleParent(of item: ReminderItem) -> ReminderItem? {
            guard let parent = item.parentID.flatMap({ known[$0] }), parent.id != item.id,
                  parent.listID == item.listID,
                  // Something still to do must not end up among what is done.
                  item.isCompleted || !parent.isCompleted else { return nil }
            return parent
        }
        // Apple Reminders has one level. Anything deeper stays at the left edge, so no row can get lost.
        func parentID(of item: ReminderItem) -> ReminderItem.ID? {
            possibleParent(of: item).flatMap { possibleParent(of: $0) == nil ? $0.id : nil }
        }

        let subs = Dictionary(grouping: items.filter { parentID(of: $0) != nil }) { parentID(of: $0) ?? "" }
        return items.filter { parentID(of: $0) == nil }.flatMap { item in
            let subs = subs[item.id] ?? []
            let isCollapsed = !subs.isEmpty && collapsed.contains(item.id)
            return [ReminderRow(item: item, hasSubs: !subs.isEmpty, isCollapsed: isCollapsed)]
                + subs.filter { !isCollapsed || $0.id == kept }.map { ReminderRow(item: $0, parentID: item.id) }
        }
    }
}
