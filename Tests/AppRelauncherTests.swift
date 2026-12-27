import AppKit
import XCTest
@testable import RemindersMenuBar

@MainActor
final class AppRelauncherTests: XCTestCase {
    /// Needs a task to finish before the app may quit, like the app does while Do Not Disturb is on.
    /// It then refuses, so that the tests go on.
    private final class SlowToQuit: NSObject, NSApplicationDelegate {
        private(set) var hasReplied = false

        func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
            Task {
                try? await Task.sleep(for: .milliseconds(50))
                hasReplied = true
                sender.reply(toApplicationShouldTerminate: false)
            }
            return .terminateLater
        }
    }

    /// If this breaks, the test hangs instead of failing, because the app does.
    func testQuittingFromATaskLetsTheAppFinishFirst() async throws {
        let delegate = SlowToQuit()
        let original = NSApp.delegate
        NSApp.delegate = delegate
        defer { NSApp.delegate = original }

        await Task { AppRelauncher.quit() }.value
        for _ in 0..<100 where !delegate.hasReplied {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(delegate.hasReplied)
    }
}
