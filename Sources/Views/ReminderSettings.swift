import SwiftUI

/// The group in Settings about reminders: the default list, the shortcut and sorting.
struct ReminderSettings: View {
    let model: RemindersViewModel

    private var settings: QuickAddSettings { model.quickAddSettings }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingsRow("Default list", detail: "for new reminders") { listMenu }
            SettingsRow("Quick add", detail: "from any app") { ShortcutRecorder(settings: settings) }
            if settings.isShortcutRefused {
                SettingsNote("macOS didn't accept this shortcut. Please choose another one.")
            }
            SettingsRow("Sort reminders", detail: "in every list") { sortMenu }
        }
    }

    private var listMenu: some View {
        let chosen = model.lists.first { $0.id == settings.defaultListID }
        return Menu {
            Toggle("Same as in Reminders", isOn: Binding(
                get: { chosen == nil }, set: { _ in settings.defaultListID = nil }
            ))
            Divider()
            ForEach(model.lists) { list in
                Toggle(list.name, isOn: Binding(
                    get: { list.id == chosen?.id }, set: { _ in settings.defaultListID = list.id }
                ))
            }
        } label: {
            SettingsMenuLabel(text: chosen?.name ?? "Same as in Reminders")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Default list: \(chosen?.name ?? "same as in Reminders")")
    }

    /// Each choice sorts once, so none of them stays selected.
    private var sortMenu: some View {
        let label = model.undoableSort.map { $0 == .newest ? "Sorted newest first" : "Sorted by \($0.name.lowercased())" } ?? "Sort by"
        return Menu {
            ForEach(ReminderSort.allCases) { sort in
                Button(sort.name) { model.sortReminders(by: sort) }
            }
            if model.undoableSort != nil {
                Divider()
                Button("Undo Sort") { model.undoSort() }
            }
        } label: {
            SettingsMenuLabel(text: label)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Sort reminders: \(label)")
    }
}

/// Shows the shortcut. A click waits for the user to press another one.
private struct ShortcutRecorder: View {
    let settings: QuickAddSettings

    @State private var monitor: Any?
    @State private var needsModifiers = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button { settings.isRecordingShortcut ? stop() : start() } label: {
            Text(label).settingsField(isActive: settings.isRecordingShortcut)
        }
        .buttonStyle(.plain)
        .help("Click, then press the new shortcut")
        .accessibilityLabel("Quick add shortcut: \(settings.shortcut.label)")
        .onDisappear(perform: stop)
        // The popover can close without the view disappearing.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private var label: String {
        guard settings.isRecordingShortcut else { return settings.shortcut.label }
        return needsModifiers ? "Use two of ⌃⌥⇧⌘, or ⌥" : "Press a shortcut…"
    }

    private func start() {
        needsModifiers = false
        settings.isRecordingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            record(event)
            return nil
        }
    }

    private func record(_ event: NSEvent) {
        let pressed = KeyCombination(event)
        if pressed.isUsableEverywhere {
            settings.shortcut = pressed
            stop()
        } else if event.charactersIgnoringModifiers == "\u{1B}" {
            stop()
        } else {
            needsModifiers = true
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if settings.isRecordingShortcut { settings.isRecordingShortcut = false }
    }
}

/// A setting's name, a few muted words about it, and its control.
struct SettingsRow<Control: View>: View {
    let title: String
    let detail: String
    let control: Control

    @Environment(\.theme) private var theme

    init(_ title: String, detail: String = "", @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 5) {
            Text(title).fontWeight(.medium).foregroundStyle(theme.palette.ink.color)
            Text(detail).foregroundStyle(theme.palette.inkMuted.color)
            Spacer(minLength: 8)
            control
        }
        .font(.system(size: 12.5))
        .frame(minHeight: 28)
    }
}

/// Help or a problem, below its row.
struct SettingsNote: View {
    let text: String
    @Environment(\.theme) private var theme

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(theme.palette.inkMuted.color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The closed state of a menu in Settings: its current choice.
struct SettingsMenuLabel: View {
    let text: String
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 6) {
            Text(text).lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(theme.palette.inkMuted.color)
        }
        .settingsField()
    }
}

private struct SettingsField: ViewModifier {
    let isActive: Bool
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .font(.system(size: 12))
            .foregroundStyle(theme.palette.ink.color)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(theme.palette.input.color, in: .rect(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder((isActive ? theme.palette.accent : theme.border).color)
            }
            .contentShape(.rect)
    }
}

private extension View {
    func settingsField(isActive: Bool = false) -> some View { modifier(SettingsField(isActive: isActive)) }
}
