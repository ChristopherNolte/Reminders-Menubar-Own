import CoreGraphics
@preconcurrency import EventKit

/// The user's own Apple Reminders. It writes only in `add`, `update`, `delete` and `setCompleted`.
final class LiveRemindersStore: RemindersDataSource {
    var onChange: (@MainActor () -> Void)?

    private var store = EKEventStore()
    private var changeObserver: (any NSObjectProtocol)?
    /// Shared by every caller while macOS waits for the user's answer.
    private var accessRequest: Task<Bool, any Error>?

    init() {
        observeChanges()
    }

    func lists() async throws -> [ReminderList] {
        try await ensureAccess()
        // EventKit doesn't offer the order used in the Reminders app.
        return store.calendars(for: .reminder)
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .map { ReminderList(id: $0.calendarIdentifier, name: $0.title, color: RGBColor($0.cgColor)) }
    }

    func defaultListID() async throws -> ReminderList.ID? {
        try await ensureAccess()
        return store.defaultCalendarForNewReminders()?.calendarIdentifier
    }

    func reminders() async throws -> [ReminderItem] {
        try await ensureAccess()
        return try await withCheckedThrowingContinuation { continuation in
            Self.fetch(from: store, into: continuation)
        }
    }

    func add(_ draft: ReminderDraft) async throws {
        try await ensureAccess()
        guard let list = store.calendar(withIdentifier: draft.listID) else {
            throw RemindersDataSourceError.listNotFound
        }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        let blank = ReminderDraft(ReminderItem(id: "", title: "", listID: draft.listID))
        reminder.apply(draft, replacing: blank)
        try save(reminder)
    }

    func update(_ id: ReminderItem.ID, from original: ReminderDraft, to draft: ReminderDraft) async throws {
        try await ensureAccess()
        let reminder = try reminder(id)
        if draft.listID != original.listID {
            guard let list = store.calendar(withIdentifier: draft.listID) else {
                throw RemindersDataSourceError.listNotFound
            }
            reminder.calendar = list
        }
        reminder.apply(draft, replacing: original)
        try save(reminder)
    }

    func delete(_ id: ReminderItem.ID) async throws {
        try await ensureAccess()
        let reminder = try reminder(id)
        do {
            try store.remove(reminder, commit: true)
        } catch {
            store.reset()
            throw error
        }
    }

    func setCompleted(_ isCompleted: Bool, for id: ReminderItem.ID) async throws {
        try await ensureAccess()
        let reminder = try reminder(id)
        guard reminder.isCompleted != isCompleted else { return }
        // Also sets or clears the completion date.
        reminder.isCompleted = isCompleted
        try save(reminder)
    }

    private func reminder(_ id: ReminderItem.ID) throws -> EKReminder {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw RemindersDataSourceError.reminderNotFound
        }
        return reminder
    }

    private func save(_ reminder: EKReminder) throws {
        do {
            try store.save(reminder, commit: true)
        } catch {
            // Otherwise the store keeps the unsaved change and shows it as if it were saved.
            store.reset()
            throw error
        }
    }

    // MARK: Access

    private func ensureAccess() async throws {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            return
        case .notDetermined:
            guard try await requestAccess() else { throw RemindersDataSourceError.accessDenied }
        case .restricted:
            throw RemindersDataSourceError.accessRestricted
        default:
            throw RemindersDataSourceError.accessDenied
        }
    }

    private func requestAccess() async throws -> Bool {
        if let accessRequest { return try await accessRequest.value }
        let request = Task {
            try await withCheckedThrowingContinuation { continuation in
                Self.requestAccess(to: store, continuation: continuation)
            }
        }
        accessRequest = request
        defer { accessRequest = nil }
        let isGranted = try await request.value
        if isGranted {
            // A store made before the user agreed can stay empty.
            store = EKEventStore()
            observeChanges()
        }
        return isGranted
    }

    private func observeChanges() {
        if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
    }

    // MARK: Callbacks

    // EventKit answers on a background thread, so these closures must not belong to the main actor.

    private nonisolated static func requestAccess(
        to store: EKEventStore, continuation: CheckedContinuation<Bool, any Error>
    ) {
        store.requestFullAccessToReminders { isGranted, error in
            if let error {
                continuation.resume(throwing: error)
            } else {
                continuation.resume(returning: isGranted)
            }
        }
    }

    private nonisolated static func fetch(
        from store: EKEventStore, into continuation: CheckedContinuation<[ReminderItem], any Error>
    ) {
        store.fetchReminders(matching: store.predicateForReminders(in: nil)) { reminders in
            guard let reminders else {
                continuation.resume(throwing: RemindersDataSourceError.loadFailed)
                return
            }
            // EventKit promises no order, so show the oldest first.
            let items = reminders
                .map { (created: $0.creationDate ?? .distantPast, item: ReminderItem($0)) }
                .sorted { ($0.created, $0.item.id) < ($1.created, $1.item.id) }
                .map(\.item)
            continuation.resume(returning: items)
        }
    }
}

// MARK: Reading EventKit's values

extension ReminderItem {
    init(_ reminder: EKReminder) {
        let due = reminder.dueDateComponents.flatMap { ReminderDue($0) }
        self.init(
            id: reminder.calendarItemIdentifier,
            title: reminder.title ?? "",
            notes: reminder.notes ?? "",
            listID: reminder.calendar?.calendarIdentifier ?? "",
            due: due,
            alert: AlertOption(reminder.alarms ?? [], due: due),
            repeats: RepeatOption(reminder.recurrenceRules ?? []),
            priority: ReminderPriority(eventKitValue: reminder.priority),
            isCompleted: reminder.isCompleted,
            completionDate: reminder.completionDate
        )
    }
}

extension AlertOption {
    init(_ alarms: [EKAlarm], due: ReminderDue?) {
        guard let alarm = alarms.first else {
            self = .none
            return
        }
        let offset: TimeInterval? = if alarm.structuredLocation != nil {
            nil
        } else if let date = alarm.absoluteDate {
            due.map { date.timeIntervalSince($0.date) }
        } else {
            alarm.relativeOffset
        }
        self = Self.allCases.first { offset != nil && $0.relativeOffset == offset } ?? .custom
    }
}

extension RepeatOption {
    private static let weekdayRule: Set<EKWeekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    private static let weekendRule: Set<EKWeekday> = [.saturday, .sunday]

    init(_ rules: [EKRecurrenceRule]) {
        guard let rule = rules.first else {
            self = .never
            return
        }
        let details = [
            rule.daysOfTheMonth, rule.daysOfTheYear, rule.weeksOfTheYear, rule.monthsOfTheYear, rule.setPositions,
        ]
        guard rules.count == 1, rule.recurrenceEnd == nil, details.allSatisfy({ $0?.isEmpty ?? true }) else {
            self = .custom
            return
        }
        let days = rule.daysOfTheWeek ?? []
        self = switch (rule.frequency, rule.interval, days.isEmpty) {
        case (.daily, 1, true): .daily
        case (.weekly, 1, true): .weekly
        case (.weekly, 2, true): .everyTwoWeeks
        case (.monthly, 1, true): .monthly
        case (.monthly, 3, true): .everyThreeMonths
        case (.monthly, 6, true): .everySixMonths
        case (.yearly, 1, true): .yearly
        case (.weekly, 1, false) where Set(days.map(\.dayOfTheWeek)) == Self.weekdayRule: .weekdays
        case (.weekly, 1, false) where Set(days.map(\.dayOfTheWeek)) == Self.weekendRule: .weekends
        default: .custom
        }
    }

    /// Nil for Never, and for Custom, which this app only keeps.
    var rule: EKRecurrenceRule? {
        switch self {
        case .never, .custom: nil
        case .daily: EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
        case .weekdays: Self.weekly(on: Self.weekdayRule)
        case .weekends: Self.weekly(on: Self.weekendRule)
        case .weekly: EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)
        case .everyTwoWeeks: EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: nil)
        case .monthly: EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: nil)
        case .everyThreeMonths: EKRecurrenceRule(recurrenceWith: .monthly, interval: 3, end: nil)
        case .everySixMonths: EKRecurrenceRule(recurrenceWith: .monthly, interval: 6, end: nil)
        case .yearly: EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: nil)
        }
    }

    private static func weekly(on days: Set<EKWeekday>) -> EKRecurrenceRule {
        EKRecurrenceRule(
            recurrenceWith: .weekly, interval: 1,
            daysOfTheWeek: days.sorted { $0.rawValue < $1.rawValue }.map { EKRecurrenceDayOfWeek($0) },
            daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil,
            setPositions: nil, end: nil
        )
    }
}

// MARK: Writing EventKit's values

extension EKReminder {
    /// Writes the details that differ from `original`, apart from the list. Everything else stays
    /// as it is, including what this app doesn't show, such as further alerts.
    func apply(_ draft: ReminderDraft, replacing original: ReminderDraft) {
        if draft.title != original.title { title = draft.title }
        if draft.notes != original.notes { notes = draft.notes.isEmpty ? nil : draft.notes }
        if draft.priority != original.priority { priority = draft.priority.rawValue }
        // Before the due date, because a reminder without one can't repeat.
        if draft.repeats != original.repeats {
            for rule in recurrenceRules ?? [] { removeRecurrenceRule(rule) }
        }
        if draft.due != original.due { dueDateComponents = draft.due?.components() }
        if draft.repeats != original.repeats, let rule = draft.repeats.rule { addRecurrenceRule(rule) }
        applyAlert(draft, replacing: original)
    }

    private func applyAlert(_ draft: ReminderDraft, replacing original: ReminderDraft) {
        if draft.alert != original.alert, let shown = alarms?.first { removeAlarm(shown) }

        // Alerts at a fixed moment don't follow the due date by themselves.
        if let old = original.due?.date, let new = draft.due?.date, old != new {
            for alarm in alarms ?? [] where alarm.structuredLocation == nil {
                guard let date = alarm.absoluteDate else { continue }
                removeAlarm(alarm)
                addAlarm(EKAlarm(absoluteDate: date.addingTimeInterval(new.timeIntervalSince(old))))
            }
        }

        if draft.alert != original.alert, let offset = draft.alert.relativeOffset, let due = draft.due {
            // A fixed moment, which is how Apple Reminders stores its own.
            addAlarm(EKAlarm(absoluteDate: due.date.addingTimeInterval(offset)))
        }
    }
}

extension RGBColor {
    /// Grey when there is no color, or it can't be converted.
    init(_ color: CGColor?) {
        let converted = CGColorSpace(name: CGColorSpace.sRGB).flatMap {
            color?.converted(to: $0, intent: .defaultIntent, options: nil)
        }
        guard let parts = converted?.components, parts.count >= 3 else {
            self.init(hex: 0x8E8E93)
            return
        }
        self.init(red: parts[0], green: parts[1], blue: parts[2])
    }
}
