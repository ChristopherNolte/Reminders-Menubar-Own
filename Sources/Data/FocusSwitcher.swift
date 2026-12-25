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
        case failed(shortcut: String)
        case shortcutsUnavailable
    }

    /// Whether the timer may switch Focus.
    private(set) var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Key.isEnabled) }
    }
    private(set) var isChecking = false
    private(set) var problem: Problem?
    /// Whether this app turned Focus on. Saved, so that the next launch can turn it off after a crash.
    private(set) var isOn: Bool {
        didSet { defaults.set(isOn, forKey: Key.isOn) }
    }

    @ObservationIgnored private var wantsOn = false
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let runShortcuts: ShortcutsCommand.Runner

    init(defaults: UserDefaults = .standard, runShortcuts: @escaping ShortcutsCommand.Runner = ShortcutsCommand.run) {
        self.defaults = defaults
        self.runShortcuts = runShortcuts
        isEnabled = defaults.bool(forKey: Key.isEnabled)
        isOn = defaults.bool(forKey: Key.isOn)
    }

    /// Turns the option on if both shortcuts exist. Otherwise `problem` says what is missing.
    func enable() async {
        isChecking = true
        defer { isChecking = false }
        do {
            let names = try await runShortcuts(["list"]).split(whereSeparator: \.isNewline).map(String.init)
            let isReady = names.contains(Self.onShortcut) && names.contains(Self.offShortcut)
            problem = isReady ? nil : .missingShortcuts
            isEnabled = isReady
        } catch {
            problem = .shortcutsUnavailable
        }
    }

    func disable() {
        isEnabled = false
        problem = nil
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
                problem = .failed(shortcut: shortcut)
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
        let exitCode: Int32
    }

    /// A shortcut that waits for input would otherwise hold back the end-of-session alert.
    private static let timeLimit: TimeInterval = 10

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
        process.standardError = FileHandle.nullDevice
        try process.run()

        let pid = process.processIdentifier
        let timeout = DispatchWorkItem { kill(pid, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeLimit, execute: timeout)
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        timeout.cancel()

        guard process.terminationStatus == 0 else { throw Failure(exitCode: process.terminationStatus) }
        return String(decoding: data, as: UTF8.self)
    }
}
