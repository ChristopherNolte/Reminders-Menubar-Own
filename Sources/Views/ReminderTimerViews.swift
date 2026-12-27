import SwiftUI

/// Above the footer: the reminder the timer is for, and how many pomodoros it may take.
struct ReminderTimerBar: View {
    @Bindable var timer: ReminderTimer
    @Environment(\.theme) private var theme

    var body: some View {
        if let item = timer.current {
            HStack(spacing: 8) {
                Text(item.title)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.palette.ink.color)
                    .lineLimit(1)
                    .help(item.title)
                Spacer(minLength: 0)
                Text(timer.summary)
                    .foregroundStyle(theme.palette.inkMuted.color)
                    .monospacedDigit()
                    .fixedSize()
                Stepper("Planned pomodoros", value: $timer.estimate, in: ReminderTimer.estimateRange)
                    .labelsHidden()
                    .controlSize(.small)
                    .help("How many pomodoros you expect it to take")
            }
            .font(.system(size: 12))
            .frame(minHeight: 24)
            .blocksEmptySpaceClicks()
        }
    }
}

/// The progress bar of one reminder: one segment for each pomodoro.
struct PomodoroSegments: View {
    let segments: [ReminderTimer.Segment]
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(theme.palette.track.color)
                        Rectangle()
                            .fill(LinearGradient(
                                colors: segment.isExtra ? [theme.palette.danger.color] : theme.progressColors.map(\.color),
                                startPoint: .leading, endPoint: .trailing
                            ))
                            .frame(width: geometry.size.width * min(max(segment.fill, 0), 1))
                    }
                }
                .clipShape(.capsule)
                .overlay {
                    if let ornament = theme.ornament {
                        Capsule().strokeBorder(ornament.metal.color.opacity(0.7))
                    }
                }
            }
        }
    }
}

/// Beside each open reminder while a pomodoro is for one reminder.
struct ReminderTimerButton: View {
    let item: ReminderItem
    let timer: ReminderTimer
    @Environment(\.theme) private var theme

    var body: some View {
        let isCurrent = timer.current?.id == item.id
        let isRunning = timer.isRunning(for: item)
        let label = isRunning ? "Pause the timer" : isCurrent ? "Continue with this reminder" : "Focus on this reminder"
        Button { timer.choose(item) } label: {
            Image(systemName: isRunning ? "pause.circle.fill" : isCurrent ? "play.circle.fill" : "play.circle")
                .font(.system(size: 15))
                .foregroundStyle((isCurrent ? theme.palette.accent : theme.palette.inkFaint).color)
                .frame(width: 28, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel("\(label): \(item.title)")
    }
}
