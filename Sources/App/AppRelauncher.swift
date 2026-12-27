import AppKit

enum AppRelauncher {
    /// Quits the app, and opens whatever is at its place once it has quit.
    @MainActor
    static func relaunch() {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [
            "-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open "$2""#, "sh",
            String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath,
        ]
        // If this fails, the new version starts the next time the user opens the app.
        try? process.run()
        quit()
    }

    /// Quits from the run loop rather than right away. The updater calls this inside a task, and
    /// `terminate` would then wait there for `applicationShouldTerminate`, whose own task can't start
    /// before this one has ended. The app would hang, for example while Do Not Disturb is still on.
    @MainActor
    static func quit() {
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0, inModes: [.common])
    }
}
