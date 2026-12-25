import Foundation
import Observation

/// Turns Do Not Disturb on and off through two of the user's shortcuts, because macOS has no
/// public API for it.
@MainActor
@Observable
final class FocusSwitcher {
    static let onShortcut = "Focus On"
    static let offShortcut = "Focus Off"

    enum Problem: Equatable {
        case missingShortcuts
        case failed(shortcut: String, reason: String)
        case shortcutsUnavailable
        /// The ready-made shortcuts couldn't be opened.
        case setUpFailed(reason: String)
    }

    /// Whether the timer may switch Focus.
    private(set) var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Key.isEnabled) }
    }
    private(set) var isChecking = false
    /// Whether a ready-made shortcut is open in Shortcuts, waiting for the user to add it.
    private(set) var isSettingUp = false
    private(set) var problem: Problem?
    /// Whether this app turned Focus on. Saved, so that the next launch can turn it off after a crash.
    private(set) var isOn: Bool {
        didSet { defaults.set(isOn, forKey: Key.isOn) }
    }

    @ObservationIgnored private var wantsOn = false
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var latestSetUp = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let runShortcuts: ShortcutsCommand.Runner
    @ObservationIgnored private let openShortcut: FocusShortcutFile.Opener
    @ObservationIgnored private let pollInterval: Duration

    init(
        defaults: UserDefaults = .standard,
        pollInterval: Duration = .seconds(2),
        openShortcut: @escaping FocusShortcutFile.Opener = FocusShortcutFile.signAndOpen,
        runShortcuts: @escaping ShortcutsCommand.Runner = ShortcutsCommand.run
    ) {
        self.defaults = defaults
        self.pollInterval = pollInterval
        self.openShortcut = openShortcut
        self.runShortcuts = runShortcuts
        isEnabled = defaults.bool(forKey: Key.isEnabled)
        isOn = defaults.bool(forKey: Key.isOn)
    }

    /// Turns the option on. If the shortcuts are missing, `problem` says so until they are added.
    func enable() async {
        isEnabled = true
        await check()
    }

    /// Finds out whether both shortcuts still exist, because the user can delete them at any time.
    func check() async {
        guard isEnabled else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let missing = try await missingShortcuts()
            guard isEnabled else { return }
            problem = missing.isEmpty ? nil : .missingShortcuts
        } catch {
            problem = .shortcutsUnavailable
        }
    }

    /// Opens each missing shortcut in Shortcuts, one after the other, and waits for the user to add it.
    /// Starting again replaces a setup that is still waiting. Returns whether everything is in place.
    func setUp() async -> Bool {
        latestSetUp += 1
        let thisSetUp = latestSetUp
        isSettingUp = true
        defer { if thisSetUp == latestSetUp { isSettingUp = false } }
        do {
            for shortcut in try await missingShortcuts() {
                guard thisSetUp == latestSetUp else { return false }
                try await openShortcut(shortcut)
                guard try await isAdded(shortcut, during: thisSetUp) else { return false }
            }
        } catch {
            if thisSetUp == latestSetUp { problem = .setUpFailed(reason: Self.reason(for: error)) }
            return false
        }
        problem = nil
        return true
    }

    /// Waits until the shortcut exists. Gives up after about three minutes, or when another setup starts.
    private func isAdded(_ shortcut: String, during thisSetUp: Int) async throws -> Bool {
        for _ in 0..<90 {
            try await Task.sleep(for: pollInterval)
            guard thisSetUp == latestSetUp else { return false }
            if try await !missingShortcuts().contains(shortcut) { return true }
        }
        return false
    }

    private func missingShortcuts() async throws -> [String] {
        let names = try await runShortcuts(["list"]).split(whereSeparator: \.isNewline).map(String.init)
        return [Self.onShortcut, Self.offShortcut].filter { !names.contains($0) }
    }

    private static func reason(for error: any Error) -> String {
        (error as? ShortcutsCommand.Failure)?.message ?? error.localizedDescription
    }

    func disable() {
        isEnabled = false
        problem = nil
        // Stops a setup that is still waiting.
        latestSetUp += 1
        isSettingUp = false
    }

    /// The returned task ends once Focus is switched, or once that failed.
    @discardableResult
    func turn(on: Bool) -> Task<Void, Never> {
        wantsOn = on && isEnabled
        // One shortcut at a time, so that quick clicks can't finish in the wrong order.
        if let worker { return worker }
        let task = Task {
            await catchUp()
            worker = nil
        }
        worker = task
        return task
    }

    private func catchUp() async {
        while isOn != wantsOn {
            let target = wantsOn
            let shortcut = target ? Self.onShortcut : Self.offShortcut
            // Marked before the shortcut runs. If it fails halfway, Focus is still turned off later.
            if target { isOn = true }
            do {
                _ = try await runShortcuts(["run", shortcut])
                isOn = target
                problem = nil
            } catch {
                if let missing = try? await missingShortcuts(), missing.contains(shortcut) {
                    problem = .missingShortcuts
                    // It never ran, so there is nothing to turn off later.
                    if target { isOn = false }
                    return
                }
                problem = .failed(shortcut: shortcut, reason: Self.reason(for: error))
                if !target { return }
            }
        }
    }

    private enum Key {
        static let isEnabled = "focus.isEnabled"
        static let isOn = "focus.isOn"
    }
}

/// Runs macOS's `shortcuts` command, which works without opening the Shortcuts app.
enum ShortcutsCommand {
    typealias Runner = @Sendable (_ arguments: [String]) async throws -> String

    struct Failure: Error {
        let message: String
    }

    /// A shortcut that waits for input would otherwise hold back the end-of-session alert.
    private static let timeLimit: TimeInterval = 10
    private static let signingTimeLimit: TimeInterval = 40

    @Sendable
    static func run(_ arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            // Off the main thread, because reading the output blocks.
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try runAndWait(arguments) })
            }
        }
    }

    private static func runAndWait(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/shortcuts")
        process.arguments = arguments
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        let errors = Pipe()
        process.standardError = errors
        try process.run()

        let pid = process.processIdentifier
        let timeout = DispatchWorkItem { kill(pid, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + (arguments.first == "sign" ? signingTimeLimit : timeLimit), execute: timeout)
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        timeout.cancel()

        guard process.terminationReason == .exit else { throw Failure(message: "Shortcuts didn't answer in time.") }
        guard process.terminationStatus == 0 else {
            let text = String(decoding: (try? errors.fileHandleForReading.readToEnd()) ?? Data(), as: UTF8.self)
            // The command mixes macOS's own debugging notes into its messages.
            let line = text.split(whereSeparator: \.isNewline).last { !$0.contains("Unrecognized attribute string") }
            throw Failure(message: line.map(String.init) ?? "Shortcuts reported error \(process.terminationStatus).")
        }
        return String(decoding: data, as: UTF8.self)
    }
}
