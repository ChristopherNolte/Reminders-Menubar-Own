import Foundation

/// The pure rules for which reminders show where, and in what order.
struct ReminderFilter {
    var category: ReminderCategory
    /// Nil shows every list.
    var listID: ReminderList.ID?
    var now: Date
    var calendar: Calendar = .current

    /// The rows to show, in display order.
    func visibleItems(in items: [ReminderItem]) -> [ReminderItem] {
        items
            .filter { isInList($0) && isVisible($0) }
            .enumerated()
            .sorted { a, b in
                // Fall back to the store's order. `sorted` doesn't promise to be stable.
                precedes(a.element, b.element) ?? (a.offset < b.offset)
            }
            .map(\.element)
    }

    /// The number beside a category in the header menu. Only Completed counts finished reminders.
    func count(in items: [ReminderItem]) -> Int {
        items.count { item in
            isInList(item) && matchesCategory(item) && item.isCompleted == (category == .completed)
        }
    }

    /// Finished and total reminders, including finished ones that are already hidden.
    ///
    /// Guess: the plan scopes this to the active list. docs/preview.html also scopes it
    /// to the active category, so this does too.
    func progress(in items: [ReminderItem]) -> (completed: Int, total: Int) {
        let scoped = items.filter { isInList($0) && (category == .completed || matchesCategory($0)) }
        return (scoped.count(where: \.isCompleted), scoped.count)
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
        case .flagged: item.isFlagged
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
        let (firstDay, secondDay) = (calendar.startOfDay(for: first.date), calendar.startOfDay(for: second.date))
        if firstDay != secondDay { return firstDay < secondDay }
        // Within a day, reminders without a time come last.
        if first.hasTime != second.hasTime { return first.hasTime }
        if !first.hasTime || first.date == second.date { return nil }
        return first.date < second.date
    }
}
