import SwiftUI

/// The timer in the footer: today's count, one pill that starts, pauses and resumes, and End while a session is under way.
struct PomodoroControls: View {
    let pomodoro: PomodoroController
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 4) {
            counter
            // On the left, so the pill stays under the pointer when End appears.
            if pomodoro.isActive {
                Button(action: pomodoro.end) {
                    Text("End")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.palette.inkMuted.color)
                        .padding(.horizontal, 6)
                        .frame(height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("End this \(phaseName) and reset the timer")
                .accessibilityLabel("End \(phaseName)")
            }
            Button(action: pomodoro.startOrPause) { pill }
                .buttonStyle(.plain)
                .help(help)
                .accessibilityLabel("\(actionName) \(phaseName)")
                .accessibilityValue("\(pomodoro.clock) left")
        }
        .fixedSize()
    }

    /// Today's finished sessions.
    private var counter: some View {
        let count = pomodoro.finishedToday
        let summary = "\(count) \(count == 1 ? "pomodoro" : "pomodoros") finished today"
        return HStack(spacing: 3) {
            Image(systemName: "timer").font(.system(size: 11))
            Text("\(count)").font(.system(size: 12)).monospacedDigit()
        }
        .foregroundStyle(theme.palette.inkMuted.color)
        .padding(.trailing, 4)
        .contentShape(.rect)
        .help(summary)
        .accessibilityElement()
        .accessibilityLabel(summary)
    }

    private var pill: some View {
        HStack(spacing: 5) {
            Image(systemName: pomodoro.isRunning ? "pause.fill" : "play.fill")
                .font(.system(size: 9))
                .frame(width: 10)
            // As wide as the longest label, so the pill keeps its size.
            ZStack(alignment: .leading) {
                Text("Paused").hidden()
                Text(pomodoro.isPaused ? "Paused" : pomodoro.phase.name)
            }
            Text(pomodoro.clock).fontWeight(.semibold).monospacedDigit()
            if pomodoro.focus.isOn, pomodoro.focus.problem == nil {
                Image(systemName: "moon.fill").font(.system(size: 9)).help("Do Not Disturb is on")
            }
        }
        .font(.system(size: 12))
        .foregroundStyle((pomodoro.isRunning ? theme.palette.ink : theme.palette.inkMuted).color)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background {
            // Fills up as time passes.
            GeometryReader { geometry in
                Rectangle()
                    .fill(theme.tint.color.opacity(0.25))
                    .frame(width: geometry.size.width * pomodoro.elapsedFraction)
            }
        }
        .background(theme.palette.input.color)
        .clipShape(shape)
        .overlay { shape.strokeBorder((pomodoro.isRunning ? theme.tint : theme.border).color) }
        .contentShape(shape)
    }

    /// Circular, because the default corner style draws stray lines at the ends of the outline.
    private var shape: Capsule { Capsule(style: .circular) }

    private var phaseName: String { pomodoro.phase == .focus ? "focus session" : "break" }

    private var actionName: String {
        if pomodoro.isRunning { "Pause" } else if pomodoro.isPaused { "Resume" } else { "Start" }
    }

    private var help: String {
        pomodoro.isActive
            ? "\(actionName) this \(phaseName)"
            : "Start \(pomodoro.length.focusMinutes) minutes of focus, then a \(pomodoro.length.breakMinutes)-minute break"
    }
}
