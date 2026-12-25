import Foundation

/// The pure rules for which reminders show where, and in what order.
struct ReminderFilter {
    var category: ReminderCategory
    /// Nil shows every list.
    var listID: ReminderList.ID?
    var now: Date
    var calendar: Calendar = .current

    /// The rows to show, in display order. The reminder being edited stays, whatever the filter says.
    func visibleItems(in items: [ReminderItem], editing editedID: ReminderItem.ID? = nil) -> [ReminderItem] {
        items
            .filter { $0.id == editedID || (isInList($0) && isVisible($0)) }
            .enumerated()
            .sorted { a, b in
                // Fall back to the store's order. `sorted` doesn't promise to be stable.
                precedes(a.element, b.element) ?? (a.offset < b.offset)
            }
            .map(\.element)
    }

    /// The rows around `index` that the user can put in any order, because the rules rank them equal.
    func reorderRange(of index: Int, in visible: [ReminderItem]) -> ClosedRange<Int> {
        var (lower, upper) = (index, index)
        while lower > 0, precedes(visible[lower - 1], visible[index]) == nil { lower -= 1 }
        while upper + 1 < visible.count, precedes(visible[index], visible[upper + 1]) == nil { upper += 1 }
        return lower...upper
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
        let (firstDay, secondDay) = (calendar.startOfDay(for: first.date), calendar.startOfDay(for: second.date))
        if firstDay != secondDay { return firstDay < secondDay }
        // Within a day, reminders without a time come last.
        if first.hasTime != second.hasTime { return first.hasTime }
        if !first.hasTime || first.date == second.date { return nil }
        return first.date < second.date
    }
}
