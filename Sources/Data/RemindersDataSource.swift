import Foundation

/// Where reminders come from: sample data now, EventKit later.
@MainActor
protocol RemindersDataSource: AnyObject {
    func lists() async throws -> [ReminderList]
    func reminders() async throws -> [ReminderItem]
    func add(_ draft: ReminderDraft) async throws
    func setCompleted(_ isCompleted: Bool, for id: ReminderItem.ID) async throws
}

enum RemindersDataSourceError: LocalizedError {
    case unavailable
    case reminderNotFound

    var errorDescription: String? {
        switch self {
        case .unavailable: "Apple Reminders isn't connected yet."
        case .reminderNotFound: "That reminder no longer exists."
        }
    }
}

/// Release builds have no mock data, so until the EventKit store exists they say so.
final class UnavailableRemindersStore: RemindersDataSource {
    func lists() async throws -> [ReminderList] { throw RemindersDataSourceError.unavailable }
    func reminders() async throws -> [ReminderItem] { throw RemindersDataSourceError.unavailable }
    func add(_ draft: ReminderDraft) async throws { throw RemindersDataSourceError.unavailable }
    func setCompleted(_ isCompleted: Bool, for id: ReminderItem.ID) async throws {
        throw RemindersDataSourceError.unavailable
    }
}
