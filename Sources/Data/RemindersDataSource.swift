import Foundation

/// Where reminders come from: Apple Reminders, or sample data.
@MainActor
protocol RemindersDataSource: AnyObject {
    /// Called when something outside this app changes the reminders.
    var onChange: (@MainActor () -> Void)? { get set }

    func lists() async throws -> [ReminderList]
    /// The list for new reminders while no list is selected.
    func defaultListID() async throws -> ReminderList.ID?
    func reminders() async throws -> [ReminderItem]
    func add(_ draft: ReminderDraft) async throws
    /// Saves only the details that differ between the two drafts.
    func update(_ id: ReminderItem.ID, from original: ReminderDraft, to draft: ReminderDraft) async throws
    func delete(_ id: ReminderItem.ID) async throws
    func setCompleted(_ isCompleted: Bool, for id: ReminderItem.ID) async throws
}

enum RemindersDataSourceError: LocalizedError {
    case accessDenied
    case accessRestricted
    case loadFailed
    case reminderNotFound
    case listNotFound
    case hasSubReminders

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            "This app isn't allowed to see your reminders. In System Settings, open Privacy & Security, "
                + "then Reminders, and turn on Reminders Menu Bar."
        case .accessRestricted: "This Mac's restrictions don't let apps use your reminders."
        case .loadFailed: "Apple Reminders didn't return your reminders. Try again in a moment."
        case .reminderNotFound: "That reminder no longer exists."
        case .listNotFound: "That list no longer exists."
        case .hasSubReminders:
            "macOS only lets Apple Reminders move a reminder that has sub-reminders to another list."
        }
    }
}
