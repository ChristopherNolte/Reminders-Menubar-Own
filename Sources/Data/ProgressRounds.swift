import Foundation

/// Decides which finished reminders the progress bar still counts.
///
/// Every list has its own rounds. A round is over once everything in the list is checked off, and
/// the next reminder that appears there starts a new one, which leaves out what was finished before.
/// Only reminders checked off today count, so rounds from earlier days don't matter.
///
/// This works from the reminders' own dates, so it also notices what happened while the app was
/// closed. Moves are the exception: a reminder doesn't say when it reached its list, so the last
/// known list of each one is kept.
struct ProgressRounds: Codable, Equatable {
    /// When each list's last finished round ended.
    private var endedAt: [ReminderList.ID: Date] = [:]
    /// Never pruned, because the store can briefly return too little while it syncs.
    private var knownLists: [ReminderItem.ID: ReminderList.ID] = [:]
    private var lastUpdate: Date?
    /// When reminders reached their list, where that differs from their creation date.
    private var arrivals: [ReminderItem.ID: Date] = [:]

    /// Finished and total reminders of the current rounds.
    func progress(in items: [ReminderItem], now: Date, calendar: Calendar) -> (completed: Int, total: Int) {
        let today = Today(items: items, now: now, calendar: calendar)
        let open = items.count { !$0.isCompleted && !today.isNextOccurrence($0) }
        let completed = items.count { item in
            guard let end = today.completion(of: item) else { return false }
            return end > endedAt[item.listID] ?? .distantPast
        }
        return (completed, open + completed)
    }

    /// Call with every reminder after each load.
    mutating func update(items: [ReminderItem], now: Date, calendar: Calendar = .current) {
        let today = Today(items: items, now: now, calendar: calendar)
        noteArrivals(of: items, now: now)

        // Dates before today can't change what counts today.
        let startOfDay = calendar.startOfDay(for: now)
        arrivals = arrivals.filter { $0.value >= startOfDay }
        endedAt = endedAt.filter { $0.value >= startOfDay }

        for (listID, items) in Dictionary(grouping: items, by: \.listID) {
            if let end = lastEmptyMoment(in: items, today: today) {
                // A finished round stays finished, even if one of its reminders is reopened.
                endedAt[listID] = max(end, endedAt[listID] ?? end)
            }
        }
    }

    private mutating func noteArrivals(of items: [ReminderItem], now: Date) {
        for item in items {
            let known = knownLists[item.id]
            if known == item.listID { continue }
            knownLists[item.id] = item.listID
            guard let lastUpdate else { continue }
            // Moving to another account gives a reminder a new id but can keep its creation date.
            let isNew = known == nil && item.creationDate.map { $0 > lastUpdate } ?? false
            if !isNew {
                arrivals[item.id] = min(item.modificationDate ?? now, now)
            }
        }
        lastUpdate = now
    }

    /// The last time the list had nothing left to do before another reminder appeared.
    private func lastEmptyMoment(in items: [ReminderItem], today: Today) -> Date? {
        let spans = items.compactMap { item -> (start: Date, end: Date)? in
            if item.isCompleted {
                guard let end = today.completion(of: item) else { return nil }
                // The finished copy of a repeating reminder may count as created when it was finished.
                let start = today.isFinishedOccurrence(item) ? .distantPast : arrival(of: item)
                return (min(start, end), end)
            }
            return today.isNextOccurrence(item) ? nil : (arrival(of: item), .distantFuture)
        }

        var result: Date?
        var busyUntil: Date?
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let busyUntil, span.start > busyUntil { result = busyUntil }
            busyUntil = max(busyUntil ?? span.end, span.end)
        }
        return result
    }

    private func arrival(of item: ReminderItem) -> Date {
        arrivals[item.id] ?? item.creationDate ?? .distantPast
    }
}

/// What was finished today, and which reminders are repeats of it.
private struct Today {
    private struct Key: Hashable {
        let listID: ReminderList.ID
        let title: String

        init(_ item: ReminderItem) {
            listID = item.listID
            title = item.title
        }
    }

    private let now: Date
    private let calendar: Calendar
    private var finished: Set<Key> = []
    private var repeating: Set<Key> = []

    init(items: [ReminderItem], now: Date, calendar: Calendar) {
        self.now = now
        self.calendar = calendar
        finished = Set(items.filter { completion(of: $0) != nil }.map(Key.init))
        repeating = Set(items.filter { !$0.isCompleted && $0.isRepeating }.map(Key.init))
    }

    /// Nil unless the reminder was checked off today.
    func completion(of item: ReminderItem) -> Date? {
        guard item.isCompleted, let date = item.completionDate, calendar.isDate(date, inSameDayAs: now) else {
            return nil
        }
        return date
    }

    /// Checking off a repeating reminder brings up the next one at once. It isn't something to do
    /// today, so it neither keeps the bar from filling nor starts a new round.
    func isNextOccurrence(_ item: ReminderItem) -> Bool {
        guard !item.isCompleted, item.isRepeating, let due = item.due else { return false }
        return calendar.startOfDay(for: due.date) > calendar.startOfDay(for: now) && finished.contains(Key(item))
    }

    func isFinishedOccurrence(_ item: ReminderItem) -> Bool {
        item.isCompleted && repeating.contains(Key(item))
    }
}
