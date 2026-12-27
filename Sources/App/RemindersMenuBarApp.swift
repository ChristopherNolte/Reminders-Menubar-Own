import AppKit
import SwiftUI

@main
struct RemindersMenuBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The whole UI lives in the status item's popover. `App` still needs one
        // scene, and an empty `Settings` scene opens no window at launch.
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: RemindersViewModel?
    private var statusBarController: StatusBarController?
    private var quickAddController: QuickAddController?
    private let pomodoro = PomodoroController(focus: FocusSwitcher())
    private let updater = Updater()
    private let sounds = SoundPlayer()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = RemindersViewModel(dataSource: Self.makeDataSource(), defaults: .standard)
        self.model = model
        let themeSettings = ThemeSettings()
        let reminderTimer = ReminderTimer(model: model, pomodoro: pomodoro)
        statusBarController = StatusBarController(
            model: model, themeSettings: themeSettings, pomodoro: pomodoro, reminderTimer: reminderTimer,
            updater: updater
        )
        model.onCheckOff = { [sounds] in sounds.play($0 ? .barFull : .checkOff) }
        quickAddController = QuickAddController(model: model, themeSettings: themeSettings)
        quickAddController?.startListening()
        updater.onInstalled = { AppRelauncher.relaunch() }
        connectAlerts(PomodoroAlerts(themeSettings: themeSettings), reminderTimer: reminderTimer)
        // Still on only if the app crashed during a session.
        pomodoro.focus.turn(on: false)
        Task { await pomodoro.focus.check() }
        Task { await model.refresh() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        pomodoro.end()
        guard pomodoro.focus.isOn || model?.hasUnfinishedDelete == true else { return .terminateNow }
        Task {
            await model?.finishDelete()
            // Wait until Do Not Disturb is off, or it would stay on after quitting.
            if pomodoro.focus.isOn { await pomodoro.focus.turn(on: false).value }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func connectAlerts(_ alerts: PomodoroAlerts, reminderTimer: ReminderTimer) {
        pomodoro.onStart = { alerts.close() }
        pomodoro.onEnd = { alerts.close() }
        pomodoro.onPhaseEnd = { [unowned pomodoro] phase in
            let item = reminderTimer.current
            alerts.announce(PomodoroMessage(endOf: phase, of: pomodoro, reminder: item?.title)) {
                guard let item else { return }
                Task { await reminderTimer.complete(item.id) }
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(dayChanged), name: .NSCalendarDayChanged, object: nil
        )
        // Shortcuts is in front by then, so come back to show that it worked.
        pomodoro.onFocusReady = { [weak self] in self?.statusBarController?.showPopover() }
        alerts.onOpen = { [weak self] in self?.statusBarController?.showPopover() }
        alerts.popoverFrame = { [weak self] in self?.statusBarController?.popoverFrame }
    }

    /// Doesn't always arrive on the main thread.
    @objc nonisolated private func dayChanged() {
        Task { @MainActor in pomodoro.dayChanged() }
    }

    private static func makeDataSource() -> any RemindersDataSource {
        // Debug builds, which also host the tests, never touch the real reminders.
        #if DEBUG
        MockRemindersStore()
        #else
        LiveRemindersStore()
        #endif
    }
}
