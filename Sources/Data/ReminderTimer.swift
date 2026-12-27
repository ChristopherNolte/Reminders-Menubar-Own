import Foundation
import Observation

/// What a pomodoro is for.
enum PomodoroMode: String, CaseIterable, Identifiable {
    case list, reminder

    var id: Self { self }
    var name: String { self == .list ? "Whole list" : "One reminder" }
}

/// Ties the timer to one reminder at a time. The visible list is the queue: checking the reminder off
/// passes the running timer on to the next one, and a reminder that takes longer keeps it after the break.
@MainActor
@Observable
final class ReminderTimer {
    /// The pomodoros spent on a reminder, and how many the user expects.
    struct Effort: Codable, Hashable {
        var finished = 0
        var estimate: Int?
    }

    /// One pomodoro in the progress bar.
    struct Segment: Hashable {
        /// From 0 to 1.
        var fill: Double
        /// Whether it goes beyond the estimate.
        var isExtra: Bool
    }

    static let estimateRange = 0...12

    var mode: PomodoroMode {
        didSet {
            defaults.set(mode.rawValue, forKey: Key.mode)
            if pomodoro.isActive { chooseIfNeeded() }
        }
    }
    private var currentID: ReminderItem.ID? {
        didSet { defaults.set(currentID, forKey: Key.current) }
    }
    private var efforts: [ReminderItem.ID: Effort] {
        didSet { defaults.set(try? JSONEncoder().encode(efforts), forKey: Key.efforts) }
    }

    private let model: RemindersViewModel
    private let pomodoro: PomodoroController
    @ObservationIgnored private let defaults: UserDefaults

    init(model: RemindersViewModel, pomodoro: PomodoroController, defaults: UserDefaults = .standard) {
        self.model = model
        self.pomodoro = pomodoro
        self.defaults = defaults
        mode = defaults.string(forKey: Key.mode).flatMap(PomodoroMode.init(rawValue:)) ?? .list
        currentID = defaults.string(forKey: Key.current)
        efforts = defaults.data(forKey: Key.efforts)
            .flatMap { try? JSONDecoder().decode([ReminderItem.ID: Effort].self, from: $0) } ?? [:]
        pomodoro.onSessionStart = { [weak self] in self?.chooseIfNeeded() }
        pomodoro.onSessionFinish = { [weak self] in self?.countSession() }
        model.onItemsChange = { [weak self] in self?.itemsChanged() }
        model.onCompletion = { [weak self] in self?.completed($0) }
    }

    // MARK: State

    /// The reminder the timer is for. Nil in the other mode, and when nothing is left to do.
    var current: ReminderItem? {
        guard mode == .reminder, let currentID else { return nil }
        return model.openItem(currentID)
    }

    /// Whether the timer runs for this reminder right now.
    func isRunning(for item: ReminderItem) -> Bool { item.id == current?.id && pomodoro.isRunning }

    private var effort: Effort { current.flatMap { efforts[$0.id] } ?? Effort() }

    private var isFocusing: Bool { pomodoro.isActive && pomodoro.phase == .focus }

    /// How many pomodoros the user expects the current reminder to take. Zero means no estimate.
    var estimate: Int {
        get { effort.estimate ?? 0 }
        set {
            guard let id = current?.id else { return }
            efforts[id, default: Effort()].estimate = newValue > 0 ? newValue : nil
        }
    }

    /// The expected pomodoros and the ones it really takes, the running one included.
    var segments: [Segment] {
        let started = effort.finished + (isFocusing ? 1 : 0)
        return (0..<max(started, estimate, 1)).map { index in
            let fill = index < effort.finished ? 1 : index < started ? pomodoro.elapsedFraction : 0
            return Segment(fill: fill, isExtra: estimate > 0 && index >= estimate)
        }
    }

    /// Such as "Pomodoro 2 of about 3".
    var summary: String {
        let started = effort.finished + (isFocusing ? 1 : 0)
        guard estimate > 0 else { return started == 0 ? "No estimate" : "Pomodoro \(started)" }
        return switch started {
        case 0: "About \(estimate) \(estimate == 1 ? "pomodoro" : "pomodoros")"
        case ...estimate: "Pomodoro \(started) of about \(estimate)"
        default: "Pomodoro \(started), planned \(estimate)"
        }
    }

    // MARK: Actions

    /// A click on the button beside a reminder. A session that is under way goes on, for this one instead.
    func choose(_ item: ReminderItem) {
        guard item.id != current?.id else { return pomodoro.startOrPause() }
        currentID = item.id
        if !pomodoro.isRunning { pomodoro.startOrPause() }
    }

    func complete(_ id: ReminderItem.ID) async {
        // It may be done already, because a card can stay open for a while.
        guard let item = model.openItem(id) else { return }
        await model.toggleCompletion(of: item)
    }

    // MARK: Following along

    private func chooseIfNeeded() {
        guard mode == .reminder, current == nil else { return }
        currentID = model.openVisibleItems.first?.id
    }

    private func countSession() {
        guard let id = current?.id else { return }
        efforts[id, default: Effort()].finished += 1
    }

    /// Covers changes made in Apple Reminders too.
    private func itemsChanged() {
        let known = Set(model.items.map(\.id))
        if efforts.keys.contains(where: { !known.contains($0) }) {
            efforts = efforts.filter { known.contains($0.key) }
        }
        if mode == .reminder, let currentID, current == nil { moveOn(from: currentID) }
    }

    /// A repeating reminder is open again at once, for its next date.
    private func completed(_ item: ReminderItem) {
        guard item.isRepeating else { return }
        efforts[item.id] = nil
        if mode == .reminder, currentID == item.id { moveOn(from: item.id) }
    }

    /// The next reminder below this one, or else the first.
    private func moveOn(from id: ReminderItem.ID) {
        let queue = model.openVisibleItems.filter { $0.id != id }
        var next = queue.first
        // Scheduled goes by date rather than by the user's order.
        let order = model.outlinedIDs
        if model.category != .scheduled, let index = order.firstIndex(of: id) {
            let below = Set(order[index...])
            next = queue.first { below.contains($0.id) } ?? next
        }
        currentID = next?.id
    }

    private enum Key {
        static let mode = "pomodoro.mode"
        static let current = "pomodoro.reminder"
        static let efforts = "pomodoro.efforts"
    }
}
