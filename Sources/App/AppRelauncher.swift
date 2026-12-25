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
        NSApp.terminate(nil)
    }
}
