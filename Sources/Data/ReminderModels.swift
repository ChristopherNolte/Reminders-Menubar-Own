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

    /// Seconds relative to the due date, as EKAlarm(relativeOffset:) expects.
    var relativeOffset: TimeInterval? {
        switch self {
        case .none: nil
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
