import Foundation
import Observation

/// Minutes of focus and break.
struct PomodoroLength: Hashable, Identifiable, Sendable {
    static let focusRange = 1...180
    static let breakRange = 1...60

    static let short = PomodoroLength(focusMinutes: 15, breakMinutes: 5)
    static let standard = PomodoroLength(focusMinutes: 25, breakMinutes: 5)
    static let long = PomodoroLength(focusMinutes: 50, breakMinutes: 10)
    static let presets = [short, standard, long]

    var focusMinutes: Int
    var breakMinutes: Int

    var id: Self { self }

    /// Such as "25/5". Also the saved form.
    var name: String { "\(focusMinutes)/\(breakMinutes)" }

    init(focusMinutes: Int, breakMinutes: Int) {
        self.focusMinutes = focusMinutes
        self.breakMinutes = breakMinutes
    }

    /// Nil unless the name holds two allowed numbers.
    init?(name: String) {
        let minutes = name.split(separator: "/").map { Int($0) }
        guard minutes.count == 2, let focus = minutes[0], let rest = minutes[1],
              Self.focusRange.contains(focus), Self.breakRange.contains(rest) else { return nil }
        self.init(focusMinutes: focus, breakMinutes: rest)
    }
}

enum PomodoroPhase: Sendable {
    case focus, rest

    var name: String { self == .focus ? "Focus" : "Break" }
}

/// The timer. Focus sessions and breaks follow each other by themselves until the user ends them.
@MainActor
@Observable
final class PomodoroController {
    private enum Status: Equatable {
        case ready
        case running(until: Date)
        case paused(timeLeft: TimeInterval)
    }

    /// A change applies from the next session.
    var length: PomodoroLength {
        didSet { defaults.set(length.name, forKey: Self.lengthKey) }
    }

    private(set) var phase = PomodoroPhase.focus
    private var status = Status.ready
    /// The length the current session started with.
    private var sessionLength = PomodoroLength.standard
    private var currentDate: Date
    /// How many focus sessions ran to their end on the day of the latest one.
    private var finishedCount: Int {
        didSet { defaults.set(finishedCount, forKey: Self.finishedCountKey) }
    }
    private var lastFinish: Date? {
        didSet { defaults.set(lastFinish, forKey: Self.lastFinishKey) }
    }

    let focus: FocusSwitcher
    /// Called when the user starts a session, but not when a paused one resumes.
    @ObservationIgnored var onStart: () -> Void = {}
    /// Called when the user ends a session or a break early.
    @ObservationIgnored var onEnd: () -> Void = {}
    /// Called with the phase that is over, once the next one runs.
    @ObservationIgnored var onPhaseEnd: (PomodoroPhase) -> Void = { _ in }

    /// Called with every focus session that starts, by hand or after a break.
    @ObservationIgnored var onSessionStart: () -> Void = {}
    /// Called with every focus session that ran to its end.
    @ObservationIgnored var onSessionFinish: () -> Void = {}

    /// Called when the shortcuts for Do Not Disturb have been added.
    @ObservationIgnored var onFocusReady: () -> Void = {}

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    /// After a longer sleep the user may not be back yet, so the next session waits for them.
    private static let latestRollover: TimeInterval = 60

    private static let lengthKey = "pomodoro.length"
    private static let finishedCountKey = "pomodoro.finishedCount"
    private static let lastFinishKey = "pomodoro.lastFinish"

    init(focus: FocusSwitcher, defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() }) {
        self.focus = focus
        self.defaults = defaults
        self.now = now
        currentDate = now()
        finishedCount = defaults.integer(forKey: Self.finishedCountKey)
        lastFinish = defaults.object(forKey: Self.lastFinishKey) as? Date
        length = defaults.string(forKey: Self.lengthKey).flatMap(PomodoroLength.init(name:)) ?? .standard
    }

    // MARK: State

    /// Whether a session is under way, running or paused.
    var isActive: Bool { status != .ready }

    var isRunning: Bool {
        if case .running = status { true } else { false }
    }

    var isPaused: Bool { isActive && !isRunning }

    /// Rounded up, so the clock reaches 0:00 exactly when the phase ends.
    var secondsLeft: Int {
        switch status {
        case .ready: length.focusMinutes * 60
        case .running(let end): max(0, Int(end.timeIntervalSince(currentDate).rounded(.up)))
        case .paused(let timeLeft): Int(timeLeft.rounded(.up))
        }
    }

    var clock: String {
        let seconds = secondsLeft % 60
        return "\(secondsLeft / 60):\(seconds < 10 ? "0" : "")\(seconds)"
    }

    var focusMinutes: Int { sessionLength.focusMinutes }
    var breakMinutes: Int { sessionLength.breakMinutes }

    /// Focus sessions that ran to their end today. Ones ended early don't count.
    var finishedToday: Int {
        guard let lastFinish, Calendar.current.isDate(lastFinish, inSameDayAs: currentDate) else { return 0 }
        return finishedCount
    }

    /// How much of the phase is over, from 0 to 1.
    var elapsedFraction: Double {
        guard isActive else { return 0 }
        return 1 - Double(secondsLeft) / duration(of: phase)
    }

    // MARK: Controls

    /// The one main control: start, pause or resume.
    func startOrPause() {
        currentDate = now()
        switch status {
        case .ready:
            startSession()
            onStart()
        case .running(let end):
            let timeLeft = end.timeIntervalSince(currentDate)
            // The phase ran out just before the click, for example while the Mac slept.
            guard timeLeft > 0 else { return advance() }
            status = .paused(timeLeft: timeLeft)
        case .paused(let timeLeft):
            status = .running(until: currentDate + timeLeft)
        }
        switchFocus()
        scheduleTick()
    }

    private func startSession() {
        sessionLength = length
        phase = .focus
        status = .running(until: currentDate + duration(of: .focus))
        onSessionStart()
    }

    /// Ends the session or the break, back to a full clock.
    func end() {
        status = .ready
        phase = .focus
        switchFocus()
        scheduleTick()
        onEnd()
    }

    func setFocusEnabled(_ isEnabled: Bool) async {
        if isEnabled {
            await focus.enable()
        } else {
            focus.disable()
        }
        switchFocus()
    }

    /// Walks the user through adding the shortcuts, and switches Focus at once if a session is running.
    func setUpFocus() async {
        guard await focus.setUp() else { return }
        switchFocus()
        onFocusReady()
    }

    // MARK: Time

    /// Starts today's count afresh at midnight, when the clock may not be ticking.
    func dayChanged() { currentDate = now() }

    /// Moves the clock on, and into the next phase when this one is over.
    func advance() {
        guard case .running(let end) = status else { return }
        currentDate = now()
        if currentDate >= end {
            finishPhase(at: end)
        }
        scheduleTick()
    }

    private func finishPhase(at end: Date) {
        if phase == .focus { countSession(finishedAt: end) }
        var finished = phase
        let breakEnd = end + duration(of: .rest)
        if phase == .focus, breakEnd > currentDate {
            phase = .rest
            status = .running(until: breakEnd)
        } else if phase == .rest, currentDate.timeIntervalSince(end) <= Self.latestRollover {
            startSession()
        } else {
            // Also when the Mac slept through the whole break: only the latest news matters.
            finished = .rest
            phase = .focus
            status = .ready
        }
        switchFocus()
        onPhaseEnd(finished)
    }

    private func countSession(finishedAt end: Date) {
        let isSameDay = lastFinish.map { Calendar.current.isDate($0, inSameDayAs: end) } ?? false
        finishedCount = isSameDay ? finishedCount + 1 : 1
        lastFinish = end
        onSessionFinish()
    }

    /// The end is a date, not a count of ticks, so late ticks and sleep don't make the timer drift.
    private func scheduleTick() {
        tickTask?.cancel()
        guard case .running(let end) = status else { return }
        let timeLeft = end.timeIntervalSince(currentDate)
        let untilNextSecond = timeLeft - (timeLeft.rounded(.up) - 1)
        tickTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(untilNextSecond))
            guard !Task.isCancelled else { return }
            self?.advance()
        }
    }

    private func switchFocus() {
        focus.turn(on: isRunning && phase == .focus)
    }

    private func duration(of phase: PomodoroPhase) -> TimeInterval {
        TimeInterval((phase == .focus ? sessionLength.focusMinutes : sessionLength.breakMinutes) * 60)
    }
}
