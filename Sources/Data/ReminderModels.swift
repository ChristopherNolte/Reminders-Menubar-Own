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

/// What quick-add hands to a store. The store assigns the id.
struct ReminderDraft: Hashable, Sendable {
    var title: String
    var listID: ReminderList.ID
    var due: ReminderDue?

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

        // Guess: the plan sets a date only for Today and Scheduled. docs/preview.html
        // uses today everywhere else, so this does too.
        let daysAhead = category == .scheduled ? 1 : 0
        let today = calendar.startOfDay(for: now)
        due = calendar.date(byAdding: .day, value: daysAhead, to: today)
            .map { ReminderDue(date: $0, hasTime: false) }
    }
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
