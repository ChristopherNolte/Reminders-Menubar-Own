import SwiftUI

struct ReminderRowView: View {
    let item: ReminderItem
    let list: ReminderList?
    /// True while every list is showing, so rows say which one they belong to.
    let showsList: Bool
    let now: Date
    /// The title being edited, or nil while the details are closed.
    let editedTitle: Binding<String>?
    let onToggle: () -> Void
    /// Opens the details, or closes them again.
    let onEdit: () -> Void
    let onSave: () -> Void
    /// Dragging in the title selects text instead of moving the row.
    let onHoverTitle: (Bool) -> Void
    /// Moves the row up or down by one, for VoiceOver.
    let onMove: (_ up: Bool) -> Void
    /// Whether this is a sub-reminder under its parent.
    var isSub = false
    /// Nil without sub-reminders to show or hide.
    var isCollapsed: Bool?
    var onToggleSubs: () -> Void = {}
    /// Set while a pomodoro is for one reminder, which adds a button to choose this one.
    var timer: ReminderTimer?

    /// Puts a sub-reminder's checkbox under the title of its parent.
    static let subIndent: Double = 32

    @Environment(\.theme) private var theme
    @State private var isHovering = false

    private var isEditing: Bool { editedTitle != nil }

    var body: some View {
        HStack(spacing: 2) {
            Button(action: onToggle) {
                CompletionMark(isCompleted: item.isCompleted, listColor: list?.color)
                    .frame(width: 30, height: 36)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.isCompleted ? "Mark incomplete" : "Complete"): \(item.title)")

            if isEditing {
                // Not a button, because the title is a text field now.
                text.onTapGesture(perform: onEdit)
            } else {
                Button(action: onEdit) { text }
                    .buttonStyle(.plain)
                    .onHover { isHovering = $0 }
                    .accessibilityLabel(accessibilityText)
                    .accessibilityHint("Opens the details")
                    .accessibilityAction(named: "Move Up") { onMove(true) }
                    .accessibilityAction(named: "Move Down") { onMove(false) }
            }
            if let isCollapsed {
                Button(action: onToggleSubs) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.tint.color)
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                        .frame(width: 26, height: 36)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(isCollapsed ? "Show sub-reminders" : "Hide sub-reminders")
                .accessibilityLabel("\(isCollapsed ? "Show" : "Hide") sub-reminders: \(item.title)")
            }
            if let timer { ReminderTimerButton(item: item, timer: timer) }
        }
        .padding(.vertical, 4)
        .padding(.leading, isSub ? Self.subIndent : 0)
    }

    private var accessibilityText: String {
        [
            item.title, isSub ? "Sub-reminder" : nil, item.due?.label(now: now), showsList ? list?.name : nil,
            item.priority == .none ? nil : "\(item.priority.name) priority",
            item.alert == .none ? nil : "Has notification", item.repeats == .never ? nil : "Repeats",
        ].compactMap { $0 }.joined(separator: ", ")
    }

    /// Everything right of the checkbox.
    private var text: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if item.priority != .none {
                        Text(item.priority.marks)
                            .fontWeight(.bold)
                            .foregroundStyle((item.isCompleted ? theme.palette.inkFaint : theme.palette.danger).color)
                    }
                    if let editedTitle {
                        TitleField(title: editedTitle)
                            .foregroundStyle(theme.palette.ink.color)
                            .onSubmit(onSave)
                            .onHover(perform: onHoverTitle)
                    } else {
                        Text(item.title)
                            .strikethrough(item.isCompleted)
                            .foregroundStyle((item.isCompleted ? theme.palette.inkFaint : theme.palette.ink).color)
                    }
                }
                .font(.system(size: 13.5, weight: isCollapsed == nil ? .regular : .semibold))
                metadata
            }

            Spacer(minLength: 8)

            if showsList, let list {
                ListBadge(list: list)
            }
        }
        .padding(.horizontal, 6)
        .frame(minHeight: 36)
        .background(
            theme.tint.color.opacity(isEditing ? 0.16 : isHovering ? 0.08 : 0), in: .rect(cornerRadius: 7)
        )
        .contentShape(.rect)
    }

    private var metadata: some View {
        HStack(spacing: 5) {
            if let due = item.due {
                Text(due.label(now: now))
            }
            if item.alert != .none {
                Image(systemName: "bell")
            }
            if item.repeats != .never {
                Image(systemName: "repeat")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle((item.isCompleted ? theme.palette.inkFaint : theme.palette.inkMuted).color)
    }
}

/// The title while the details are open. It takes the keyboard at once, with the cursor at the end.
private struct TitleField: View {
    @Binding var title: String
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Title", text: $title, axis: .vertical)
            .textFieldStyle(.plain)
            .focused($isFocused)
            .task {
                isFocused = true
                await moveCursorToEnd()
            }
    }

    /// macOS selects the whole text, so the first key pressed would replace the title.
    private func moveCursorToEnd() async {
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(10))
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.string == title else { continue }
            editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            return
        }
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
