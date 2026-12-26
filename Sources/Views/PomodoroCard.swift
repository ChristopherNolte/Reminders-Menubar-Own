import SwiftUI

enum PomodoroMessage: Equatable {
    case focusOver(breakMinutes: Int, finishedToday: Int)
    /// Without minutes, the next session waits for the user.
    case breakOver(nextFocusMinutes: Int?)

    @MainActor
    init(endOf phase: PomodoroPhase, of pomodoro: PomodoroController) {
        self = switch phase {
        case .focus: .focusOver(breakMinutes: pomodoro.breakMinutes, finishedToday: pomodoro.finishedToday)
        case .rest: .breakOver(nextFocusMinutes: pomodoro.isRunning ? pomodoro.focusMinutes : nil)
        }
    }

    var title: String {
        switch self {
        case .focusOver: "Pomodoro finished"
        case .breakOver: "Break's over"
        }
    }

    var detail: String {
        switch self {
        case .focusOver(let minutes, let count): "That's \(count) today. Your \(minutes)-minute break has started."
        case .breakOver(let minutes?): "Your next pomodoro has started. Focus for \(minutes) min."
        case .breakOver: "Click to open the timer when you're ready for the next one."
        }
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

    @Environment(\.colorScheme) private var colorScheme

    /// Art Nouveau needs room for the flowers in its corners.
    static func size(for style: ThemeStyle) -> CGSize {
        style == .artNouveau ? CGSize(width: 380, height: 112) : CGSize(width: 340, height: 84)
    }

    var body: some View {
        PomodoroCardContent(message: message, onOpen: onOpen, onClose: onClose)
            .environment(\.theme, themeSettings.theme(isDark: colorScheme == .dark))
    }
}

private struct PomodoroCardContent: View {
    let message: PomodoroMessage
    let onOpen: () -> Void
    let onClose: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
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
        .padding(.leading, theme.style == .artNouveau ? 36 : 20)
        .padding(.trailing, theme.style == .artNouveau ? 28 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(theme.palette.ink.color)
        .background { ThemeBackground() }
    }
}
