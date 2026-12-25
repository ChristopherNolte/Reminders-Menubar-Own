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
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = RemindersViewModel(dataSource: Self.makeDataSource(), defaults: .standard)
        statusBarController = StatusBarController(model: model, themeSettings: ThemeSettings())
        Task { await model.refresh() }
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
