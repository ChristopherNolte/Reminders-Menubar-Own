import SwiftUI

/// What Do Not Disturb still needs, in Settings. Empty once everything works.
struct FocusSetUp: View {
    let pomodoro: PomodoroController
    @Environment(\.theme) private var theme

    private var focus: FocusSwitcher { pomodoro.focus }

    var body: some View {
        if focus.isEnabled, let problem = focus.problem {
            VStack(alignment: .leading, spacing: 8) {
                Text(focus.isSettingUp
                    ? "Click Add Shortcut in the Shortcuts window. The second one opens after the first."
                    : text(for: problem))
                    .fixedSize(horizontal: false, vertical: true)
                switch problem {
                case .missingShortcuts, .setUpFailed:
                    Button(focus.isSettingUp ? "Open Again" : "Add Shortcuts") {
                        Task { await pomodoro.setUpFocus() }
                    }
                case .failed, .shortcutsUnavailable:
                    Button("Check Again") { Task { await pomodoro.setFocusEnabled(true) } }
                        .disabled(focus.isChecking)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(theme.palette.inkMuted.color)
            .padding(.bottom, 4)
        }
    }

    private func text(for problem: FocusSwitcher.Problem) -> String {
        let on = FocusSwitcher.onShortcut
        let off = FocusSwitcher.offShortcut
        return switch problem {
        case .missingShortcuts:
            "One step left: macOS only lets shortcuts switch Do Not Disturb. Add the two ready-made ones, "
                + "\(on) and \(off), and keep them in the Shortcuts app."
        case .failed(let shortcut, let reason):
            "The shortcut \(shortcut) didn't work. \(reason)"
        case .shortcutsUnavailable:
            "Couldn't read your shortcuts. Please try again."
        case .setUpFailed(let reason):
            "The shortcuts couldn't be opened. \(reason) You can also create \(on) and \(off) yourself in "
                + "Shortcuts, each with one Set Focus action."
        }
    }
}

/// Says beside the timer that Do Not Disturb doesn't work, because the user may never look in Settings.
struct FocusWarning: View {
    let pomodoro: PomodoroController
    let onSetUp: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        if pomodoro.focus.isEnabled, pomodoro.focus.problem != nil {
            HStack(spacing: 6) {
                Image(systemName: "moon").accessibilityHidden(true)
                Text("Do Not Disturb isn't working yet.")
                Spacer(minLength: 8)
                Button("Fix", action: onSetUp)
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.palette.accent.color)
                    .accessibilityLabel("Fix Do Not Disturb in Settings")
            }
            .font(.system(size: 12))
            .foregroundStyle(theme.palette.inkMuted.color)
        }
    }
}
