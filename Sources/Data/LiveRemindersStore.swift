import CoreGraphics
@preconcurrency import EventKit

/// The user's own Apple Reminders. It writes only in `add` and `setCompleted`.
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
        try write { store in
            guard let list = store.calendar(withIdentifier: draft.listID) else {
                throw RemindersDataSourceError.listNotFound
            }
            let reminder = EKReminder(eventStore: store)
            reminder.title = draft.title
            reminder.calendar = list
            reminder.dueDateComponents = draft.due?.components()
            try store.save(reminder, commit: true)
        }
    }

    func setCompleted(_ isCompleted: Bool, for id: ReminderItem.ID) async throws {
        try await ensureAccess()
        try write { store in
            guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
                throw RemindersDataSourceError.reminderNotFound
            }
            guard reminder.isCompleted != isCompleted else { return }
            // Also sets or clears the completion date.
            reminder.isCompleted = isCompleted
            try store.save(reminder, commit: true)
        }
    }

    /// Runs `change`, which also saves, with a store that hasn't read anything yet.
    ///
    /// Saving through the store that showed the reminders crashed inside EventKit on macOS 15.8.5,
    /// while it converted objects attached to the reminder, such as its alarms. A new store has
    /// none of them loaded. If saving fails, it also takes the unsaved change with it.
    private func write(_ change: (EKEventStore) throws -> Void) throws {
        let writer = EKEventStore()
        try change(writer)
        // Another store may not see the change for a moment.
        use(writer)
    }

    private func use(_ newStore: EKEventStore) {
        store = newStore
        observeChanges()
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
            use(EKEventStore())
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
            // They can only be read while their store exists, and a save may replace it meanwhile.
            let items = withExtendedLifetime(store) {
                reminders
                    .map { (created: $0.creationDate ?? .distantPast, item: ReminderItem($0)) }
                    .sorted { ($0.created, $0.item.id) < ($1.created, $1.item.id) }
                    .map(\.item)
            }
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
            priority: ReminderPriority(eventKitValue: reminder.priority),
            isCompleted: reminder.isCompleted,
            completionDate: reminder.completionDate,
            isRepeating: reminder.hasRecurrenceRules,
            creationDate: reminder.creationDate,
            modificationDate: reminder.lastModifiedDate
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
