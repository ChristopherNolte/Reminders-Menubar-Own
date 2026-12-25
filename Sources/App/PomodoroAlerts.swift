import AppKit
import UserNotifications

/// Tells the user that a session or a break is over, with a sound and a notification.
@MainActor
final class PomodoroAlerts: NSObject, UNUserNotificationCenterDelegate {
    /// Called when the user clicks a notification.
    var onOpen: () -> Void = {}

    private static let requestID = "pomodoro"

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    /// macOS asks only the first time.
    func requestPermission() {
        // Without the permission the sound still plays, so there is nothing to handle.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { @Sendable _, _ in }
    }

    func announceEnd(of phase: PomodoroPhase, breakMinutes: Int) {
        // Played by the app rather than the notification, so it doesn't depend on the permission.
        NSSound(named: "Glass")?.play()

        let content = UNMutableNotificationContent()
        switch phase {
        case .focus:
            content.title = "Time for a break"
            content.body = "Your \(breakMinutes)-minute break has started."
        case .rest:
            content.title = "Break's over"
            content.body = "Click to start the next focus session when you're ready."
        }
        // The same identifier each time, so old alerts don't pile up.
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.requestID, content: content, trigger: nil)
        )
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Shown even while the popover is open.
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in onOpen() }
        completionHandler()
    }
}
