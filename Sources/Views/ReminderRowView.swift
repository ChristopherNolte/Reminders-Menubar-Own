import SwiftUI

struct ReminderRowView: View {
    let item: ReminderItem
    let list: ReminderList?
    /// True while every list is showing, so rows say which one they belong to.
    let showsList: Bool
    let now: Date
    let onToggle: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onToggle) {
                CompletionMark(isCompleted: item.isCompleted, listColor: list?.color)
                    .frame(width: 30, height: 36)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.isCompleted ? "Mark incomplete" : "Complete"): \(item.title)")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if item.priority != .none {
                        Text(item.priority.marks)
                            .fontWeight(.bold)
                            .foregroundStyle((item.isCompleted ? theme.palette.inkFaint : theme.palette.danger).color)
                    }
                    Text(item.title)
                        .strikethrough(item.isCompleted)
                        .foregroundStyle((item.isCompleted ? theme.palette.inkFaint : theme.palette.ink).color)
                }
                .font(.system(size: 13.5))
                metadata
            }

            Spacer(minLength: 8)

            if showsList, let list {
                ListBadge(list: list)
            }
        }
        .padding(.vertical, 4)
    }

    private var metadata: some View {
        HStack(spacing: 5) {
            if let due = item.due {
                Text(due.label(now: now))
            }
            if item.alert != .none {
                Image(systemName: "bell").accessibilityLabel("Has notification")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle((item.isCompleted ? theme.palette.inkFaint : theme.palette.inkMuted).color)
    }
}

/// The checkbox, drawn the way the active style draws it.
private struct CompletionMark: View {
    let isCompleted: Bool
    let listColor: RGBColor?

    @Environment(\.theme) private var theme

    var body: some View {
        switch theme.style {
        case .clear:
            circle(color: clearColor, check: .white, lineWidth: 1.75)
        case .classic:
            circle(color: theme.palette.accent, check: theme.palette.canvas, lineWidth: 1.25)
        case .artNouveau:
            if isCompleted {
                circle(color: theme.palette.track, check: theme.palette.inkMuted, lineWidth: 1)
            } else {
                Ornament.rosette(theme.palette.accent.blended(with: theme.tint, amount: 0.55))
                    .frame(width: 22, height: 22)
            }
        }
    }

    /// The list's own color, darkened or lightened where the thin ring would be hard to see.
    private var clearColor: RGBColor {
        (listColor ?? theme.palette.accent)
            .readable(on: theme.palette.canvas, ratio: 3, toward: theme.isDark ? .white : .black)
    }

    private func circle(color: RGBColor, check: RGBColor, lineWidth: Double) -> some View {
        Circle()
            .strokeBorder(color.color, lineWidth: lineWidth)
            .background(isCompleted ? color.color : .clear, in: .circle)
            .overlay {
                if isCompleted {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(check.color)
                }
            }
            .frame(width: 20, height: 20)
    }
}

private struct ListBadge: View {
    let list: ReminderList
    @Environment(\.theme) private var theme

    var body: some View {
        let colors = BadgeColors(listColor: list.color, theme: theme)
        Text(list.name)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(colors.text.color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(colors.background.color, in: .rect(cornerRadius: 6))
    }
}
