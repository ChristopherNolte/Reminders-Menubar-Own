import Foundation

/// The pure rules for which reminders show where, and in what order.
struct ReminderFilter {
    var category: ReminderCategory
    /// Nil shows every list.
    var listID: ReminderList.ID?
    var now: Date
    var calendar: Calendar = .current

    /// The rows to show, in display order. The reminder being edited stays, whatever the filter says.
    ///
    /// Scheduled and Completed go by date, so there sub-reminders are rows of their own.
    func rows(
        in items: [ReminderItem], editing editedID: ReminderItem.ID? = nil, collapsed: Set<ReminderItem.ID> = []
    ) -> [ReminderRow] {
        let visible = visibleItems(in: items, editing: editedID)
        return switch category {
        case .all, .today: ReminderRow.outline(visible, collapsed: collapsed, keeping: editedID)
        case .scheduled, .completed: visible.map { ReminderRow(item: $0) }
        }
    }

    private func visibleItems(in items: [ReminderItem], editing editedID: ReminderItem.ID?) -> [ReminderItem] {
        items
            .filter { $0.id == editedID || (isInList($0) && isVisible($0)) }
            .enumerated()
            .sorted { a, b in
                // Fall back to the store's order. `sorted` doesn't promise to be stable.
                precedes(a.element, b.element) ?? (a.offset < b.offset)
            }
            .map(\.element)
    }

    /// What the row can trade places with, itself included, because the rules rank them equal.
    /// Each block is a row with its sub-reminders. A sub-reminder stays under its parent.
    func reorderBlocks(of id: ReminderItem.ID, in rows: [ReminderRow]) -> [[ReminderRow]] {
        guard let row = rows.first(where: { $0.id == id }) else { return [] }
        let blocks = rows.filter { $0.parentID == row.parentID }.map { sibling in
            [sibling] + rows.filter { $0.parentID == sibling.id }
        }
        guard let index = blocks.firstIndex(where: { $0[0].id == id }) else { return [] }
        func isEqual(_ other: Int) -> Bool { precedes(blocks[other][0].item, row.item) == nil }
        var (lower, upper) = (index, index)
        while lower > 0, isEqual(lower - 1) { lower -= 1 }
        while upper + 1 < blocks.count, isEqual(upper + 1) { upper += 1 }
        return Array(blocks[lower...upper])
    }

    /// The number beside a category in the header menu. Only Completed counts finished reminders.
    func count(in items: [ReminderItem]) -> Int {
        items.count { item in
            isInList(item) && matchesCategory(item) && item.isCompleted == (category == .completed)
        }
    }

    /// Finished and total reminders in the active list and category, for the progress bar.
    ///
    /// Completed shows the whole history, so there the bar covers all of it.
    func progress(in items: [ReminderItem], rounds: ProgressRounds) -> (completed: Int, total: Int) {
        let scoped = items.filter { isInList($0) && matchesCategory($0) }
        if category == .completed { return (scoped.count, scoped.count) }
        return rounds.progress(in: scoped, now: now, calendar: calendar)
    }

    private func isInList(_ item: ReminderItem) -> Bool {
        listID == nil || item.listID == listID
    }

    private func isVisible(_ item: ReminderItem) -> Bool {
        guard matchesCategory(item) else { return false }
        return category == .completed || !item.isCompleted || item.isInGracePeriod(at: now)
    }

    private func matchesCategory(_ item: ReminderItem) -> Bool {
        switch category {
        case .all: true
        case .scheduled: item.due != nil
        case .completed: item.isCompleted
        case .today:
            // Overdue reminders count as today's.
            item.due.map { calendar.startOfDay(for: $0.date) <= calendar.startOfDay(for: now) } ?? false
        }
    }

    /// Nil when neither has to come first.
    private func precedes(_ a: ReminderItem, _ b: ReminderItem) -> Bool? {
        if a.isCompleted != b.isCompleted { return b.isCompleted }

        if a.isCompleted {
            let (first, second) = (a.completionDate ?? .distantPast, b.completionDate ?? .distantPast)
            if first == second { return nil }
            // The history reads newest first. Elsewhere, new completions join at the bottom.
            return category == .completed ? first > second : first < second
        }

        guard category == .scheduled, let first = a.due, let second = b.due else { return nil }
        return first.isBefore(second, calendar: calendar)
    }
}
