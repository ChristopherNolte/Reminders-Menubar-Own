import SwiftUI

enum PomodoroMessage: Equatable {
    /// With the title of the reminder the timer was for, if it was for one.
    case focusOver(breakMinutes: Int, finishedToday: Int, reminder: String? = nil)
    /// Without minutes, the next session waits for the user.
    case breakOver(nextFocusMinutes: Int?, reminder: String? = nil)

    @MainActor
    init(endOf phase: PomodoroPhase, of pomodoro: PomodoroController, reminder: String? = nil) {
        self = switch phase {
        case .focus:
            .focusOver(
                breakMinutes: pomodoro.breakMinutes, finishedToday: pomodoro.finishedToday, reminder: reminder
            )
        case .rest:
            .breakOver(nextFocusMinutes: pomodoro.isRunning ? pomodoro.focusMinutes : nil, reminder: reminder)
        }
    }

    /// Whether to ask how to go on with the reminder.
    var asksAboutReminder: Bool {
        if case .focusOver(_, _, _?) = self { true } else { false }
    }

    var title: String {
        switch self {
        case .focusOver: "Pomodoro finished"
        case .breakOver: "Break's over"
        }
    }

    var detail: String {
        switch self {
        case .focusOver(let minutes, _, let reminder?):
            "Not done yet? \(Self.short(reminder)) goes on after your \(minutes)-minute break."
        case .focusOver(let minutes, let count, nil): "That's \(count) today. Your \(minutes)-minute break has started."
        case .breakOver(let minutes?, let reminder?): "Focus on \(Self.short(reminder)) for \(minutes) min."
        case .breakOver(let minutes?, nil): "Your next pomodoro has started. Focus for \(minutes) min."
        case .breakOver: "Click to open the timer when you're ready for the next one."
        }
    }

    /// The title in quotation marks, cut to fit on the card.
    private static func short(_ title: String) -> String {
        let text = title.count > 32 ? "\(title.prefix(31))\u{2026}" : title
        return "\u{201C}\(text)\u{201D}"
    }

    var symbol: String {
        switch self {
        case .focusOver: "cup.and.saucer"
        case .breakOver: "bell"
        }
    }
}

/// The timer's own notification.
struct PomodoroCard: View {
    let message: PomodoroMessage
    let themeSettings: ThemeSettings
    let onOpen: () -> Void
    let onClose: () -> Void
    let onDone: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    /// Art Nouveau needs room for the flowers in its corners.
    static func size(for style: ThemeStyle, message: PomodoroMessage) -> CGSize {
        var size = style == .artNouveau ? CGSize(width: 380, height: 112) : CGSize(width: 340, height: 84)
        if message.asksAboutReminder { size.height += 34 }
        return size
    }

    var body: some View {
        PomodoroCardContent(message: message, onOpen: onOpen, onClose: onClose, onDone: onDone)
            .environment(\.theme, themeSettings.theme(isDark: colorScheme == .dark))
    }
}

private struct PomodoroCardContent: View {
    let message: PomodoroMessage
    let onOpen: () -> Void
    let onClose: () -> Void
    let onDone: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            news
            if message.asksAboutReminder { choices }
        }
        .padding(.leading, theme.style == .artNouveau ? 36 : 20)
        .padding(.trailing, theme.style == .artNouveau ? 28 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(theme.palette.ink.color)
        .background { ThemeBackground() }
    }

    private var choices: some View {
        HStack(spacing: 8) {
            choice("Done", action: onDone).help("Check it off and go on with the next one")
            choice("Continue", action: onClose).help("Go on with it after the break")
            choice("Switch", action: onOpen).help("Choose another reminder")
        }
        .padding(.leading, 40)
        .padding(.bottom, theme.style == .artNouveau ? 24 : 14)
    }

    private func choice(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(theme.palette.input.color, in: .rect(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(theme.border.color) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var news: some View {
        HStack(spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    Image(systemName: message.symbol)
                        .font(.system(size: 22))
                        .foregroundStyle(theme.palette.accent.color)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(message.title).font(.system(size: 14, weight: .semibold))
                        Text(message.detail)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.palette.inkMuted.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the timer")
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.palette.inkMuted.color)
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Close")
            .accessibilityLabel("Close")
        }
    }
}
