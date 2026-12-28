import Foundation

struct ReminderList: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var color: RGBColor
}

enum ReminderPriority: Int, CaseIterable, Sendable {
    // Raw values are the ones EKReminder.priority uses.
    case none = 0
    case low = 9
    case medium = 5
    case high = 1

    /// EventKit allows 1 to 9: 1 to 4 are high, 5 is medium and 6 to 9 are low.
    init(eventKitValue: Int) {
        self = switch eventKitValue {
        case 1...4: .high
        case 5: .medium
        case 6...9: .low
        default: .none
        }
    }

    var name: String {
        switch self {
        case .none: "None"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    var marks: String {
        switch self {
        case .none: ""
        case .low: "!"
        case .medium: "!!"
        case .high: "!!!"
        }
    }
}

enum AlertOption: CaseIterable, Sendable {
    case none, atTime, fiveMinutes, fifteenMinutes, thirtyMinutes, oneHour, oneDay
    /// An alert set elsewhere that matches none of these, such as one for a place.
    case custom

    /// Seconds relative to the due date, as EKAlarm(relativeOffset:) expects.
    var relativeOffset: TimeInterval? {
        switch self {
        case .none, .custom: nil
        case .atTime: 0
        case .fiveMinutes: -5 * 60
        case .fifteenMinutes: -15 * 60
        case .thirtyMinutes: -30 * 60
        case .oneHour: -60 * 60
        case .oneDay: -24 * 60 * 60
        }
    }

    var name: String {
        switch self {
        case .none: "None"
        case .atTime: "At due time"
        case .fiveMinutes: "5 min before"
        case .fifteenMinutes: "15 min before"
        case .thirtyMinutes: "30 min before"
        case .oneHour: "1 hour before"
        case .oneDay: "1 day before"
        case .custom: "Custom"
        }
    }
}

enum RepeatOption: CaseIterable, Sendable {
    case never, daily, weekdays, weekends, weekly, everyTwoWeeks
    case monthly, everyThreeMonths, everySixMonths, yearly
    /// A rule set elsewhere that matches none of these, such as one with an end date.
    case custom

    var name: String {
        switch self {
        case .never: "Never"
        case .daily: "Daily"
        case .weekdays: "Weekdays"
        case .weekends: "Weekends"
        case .weekly: "Weekly"
        case .everyTwoWeeks: "Every 2 weeks"
        case .monthly: "Monthly"
        case .everyThreeMonths: "Every 3 months"
        case .everySixMonths: "Every 6 months"
        case .yearly: "Yearly"
        case .custom: "Custom"
        }
    }
}

struct ReminderDue: Hashable, Sendable {
    var date: Date
    /// False for reminders due on a day but not at a time.
    var hasTime: Bool

    init(date: Date, hasTime: Bool) {
        self.date = date
        self.hasTime = hasTime
    }

    /// Reads EKReminder.dueDateComponents.
    init?(_ components: DateComponents, calendar: Calendar = .gregorianCurrent) {
        var components = components
        components.calendar = nil
        hasTime = components.hour != nil
        // A day without a time is that day wherever the user is.
        if !hasTime { components.timeZone = nil }
        guard let date = calendar.date(from: components) else { return nil }
        self.date = date
    }

    /// For EKReminder.dueDateComponents, which must be Gregorian.
    func components(calendar: Calendar = .gregorianCurrent) -> DateComponents {
        guard hasTime else { return calendar.dateComponents([.year, .month, .day], from: date) }
        return calendar.dateComponents([.year, .month, .day, .hour, .minute, .timeZone], from: date)
    }

    /// Nil when neither has to come first.
    func isBefore(_ other: ReminderDue, calendar: Calendar = .current) -> Bool? {
        let (day, otherDay) = (calendar.startOfDay(for: date), calendar.startOfDay(for: other.date))
        if day != otherDay { return day < otherDay }
        // Within a day, reminders without a time come last.
        if hasTime != other.hasTime { return hasTime }
        if !hasTime || date == other.date { return nil }
        return date < other.date
    }

    /// "9:30 AM", "Today", "Tomorrow, 10:00 AM", "Dec 28".
    func label(now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let time = date.formatted(style.hour().minute())

        if calendar.isDate(date, inSameDayAs: now) {
            return hasTime ? time : "Today"
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)
        let isTomorrow = tomorrow.map { calendar.isDate(date, inSameDayAs: $0) } ?? false
        let day = isTomorrow ? "Tomorrow" : date.formatted(style.month(.abbreviated).day())
        return hasTime ? "\(day), \(time)" : day
    }
}

extension Calendar {
    /// Gregorian in the user's time zone, whichever calendar the user prefers.
    static var gregorianCurrent: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }
}

struct ReminderItem: Identifiable, Hashable, Sendable {
    /// How long a completed reminder stays visible outside the Completed category.
    static let completionGracePeriod: TimeInterval = 15

    let id: String
    var title: String
    var notes = ""
    var listID: ReminderList.ID
    var due: ReminderDue?
    var alert: AlertOption = .none
    var repeats: RepeatOption = .never
    var priority: ReminderPriority = .none
    var isCompleted = false
    /// Can be nil even when completed: EventKit allows it for other clients' reminders.
    var completionDate: Date?
    var isRepeating = false
    var creationDate: Date?
    var modificationDate: Date?

    /// When a completed reminder drops out of view, or nil if it is open or has no completion date.
    var graceEnd: Date? {
        guard isCompleted else { return nil }
        return completionDate?.addingTimeInterval(Self.completionGracePeriod)
    }

    func isInGracePeriod(at now: Date) -> Bool {
        graceEnd.map { now < $0 } ?? false
    }
}

/// A way to rearrange the reminders once. Afterwards the user can still drag them anywhere.
enum ReminderSort: CaseIterable, Identifiable, Sendable {
    case dueDate, priority, title, newest

    var id: Self { self }

    var name: String {
        switch self {
        case .dueDate: "Due date"
        case .priority: "Priority"
        case .title: "Title"
        case .newest: "Newest first"
        }
    }

    /// Reminders that rank equal keep their order.
    func sorted(_ items: [ReminderItem], calendar: Calendar = .current) -> [ReminderItem] {
        items.enumerated()
            .sorted { a, b in
                // `sorted` doesn't promise to be stable.
                precedes(a.element, b.element, calendar: calendar) ?? (a.offset < b.offset)
            }
            .map(\.element)
    }

    /// Nil when neither has to come first.
    private func precedes(_ a: ReminderItem, _ b: ReminderItem, calendar: Calendar) -> Bool? {
        switch self {
        case .dueDate:
            if let first = a.due, let second = b.due { return first.isBefore(second, calendar: calendar) }
            // Reminders without a date come last.
            return (a.due == nil) == (b.due == nil) ? nil : a.due != nil
        case .priority:
            // The raw values count down to 1, the highest, and 0 is none.
            let (first, second) = (a.priority.rawValue, b.priority.rawValue)
            if first == second { return nil }
            return first != 0 && (second == 0 || first < second)
        case .title:
            let order = a.title.localizedStandardCompare(b.title)
            return order == .orderedSame ? nil : order == .orderedAscending
        case .newest:
            let (first, second) = (a.creationDate ?? .distantPast, b.creationDate ?? .distantPast)
            return first == second ? nil : first > second
        }
    }
}

/// A place in the order of the reminders, next to another one.
enum ReminderPlace: Hashable, Sendable {
    case before(ReminderItem.ID)
    case after(ReminderItem.ID)
}

/// The details the user can fill in, for a new reminder or an existing one.
struct ReminderDraft: Hashable, Sendable {
    var title: String
    var notes = ""
    var listID: ReminderList.ID
    private(set) var due: ReminderDue?
    var alert: AlertOption = .none
    var repeats: RepeatOption = .never
    var priority: ReminderPriority = .none

    init(_ item: ReminderItem) {
        title = item.title
        notes = item.notes
        listID = item.listID
        due = item.due
        alert = item.alert
        repeats = item.repeats
        priority = item.priority
    }

    /// The defaults for a reminder added while `category` is showing.
    init(
        title: String,
        listID: ReminderList.ID,
        category: ReminderCategory,
        now: Date,
        calendar: Calendar = .current
    ) {
        self.title = title
        self.listID = listID

        // Today and Scheduled only show reminders with a date. Elsewhere, only the user sets one.
        let daysAhead: Int
        switch category {
        case .today: daysAhead = 0
        case .scheduled: daysAhead = 1
        case .all, .completed: return
        }
        let today = calendar.startOfDay(for: now)
        due = calendar.date(byAdding: .day, value: daysAhead, to: today)
            .map { ReminderDue(date: $0, hasTime: false) }
    }

    var hasTitle: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Without spaces and line breaks around the title.
    var trimmed: ReminderDraft {
        var draft = self
        draft.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return draft
    }

    /// Changes the due date, along with the details that only make sense with one.
    mutating func setDue(_ newDue: ReminderDue?) {
        let hadTime = due?.hasTime == true
        due = newDue
        // Apple Reminders can't repeat a reminder that has no date.
        if newDue == nil { repeats = .never }
        // A custom alert may be for a place, so it stays.
        guard alert != .custom else { return }
        if newDue?.hasTime != true {
            if hadTime { alert = .none }
        } else if !hadTime {
            // As in Apple Reminders, a time comes with a notification.
            alert = .atTime
        }
    }

    mutating func setHasDate(_ hasDate: Bool, now: Date, calendar: Calendar = .current) {
        setDue(hasDate ? ReminderDue(date: calendar.startOfDay(for: now), hasTime: false) : nil)
    }

    /// Adds the next full hour as the time, or removes the time. Without a date it also sets today.
    mutating func setHasTime(_ hasTime: Bool, now: Date, calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: due?.date ?? now)
        guard hasTime else {
            setDue(due == nil ? nil : ReminderDue(date: day, hasTime: false))
            return
        }
        // Late in the evening the next full hour is tomorrow's, so stop at 23:00.
        let hour = min(calendar.component(.hour, from: now) + 1, 23)
        let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        setDue(ReminderDue(date: date, hasTime: true))
    }
}

/// An existing reminder while the user edits its details.
struct ReminderEdit: Hashable, Sendable {
    let id: ReminderItem.ID
    /// The details before the user changed anything. Only what differs is saved.
    let original: ReminderDraft
    var draft: ReminderDraft

    init(_ item: ReminderItem) {
        id = item.id
        original = ReminderDraft(item)
        draft = original
    }

    var hasChanges: Bool { draft != original }
}

enum ReminderCategory: String, CaseIterable, Identifiable, Sendable {
    /// No category: every reminder. The All tab leads here, so the title menu leaves it out.
    case all
    case today, scheduled, completed

    static let menuChoices = allCases.filter { $0 != .all }

    var id: Self { self }

    var label: String { rawValue.capitalized }

    /// The popover header while this category is active.
    var heading: String {
        self == .all ? "Reminders" : label
    }
}
