import SwiftUI

/// The dropdown under the add field, open while something is typed there.
struct NewReminderDetails: View {
    let model: RemindersViewModel

    var body: some View {
        if let open = model.newReminder {
            // Still works while the dropdown closes, when the model no longer holds a draft.
            let draft = Binding(
                get: { model.newReminder ?? open },
                set: { if model.newReminder != nil { model.newReminder = $0 } }
            )
            DetailsPanel {
                if let phrase = model.newTimePhrase {
                    TimePhraseChip(phrase: phrase, onKeepText: model.keepNewTimePhraseAsText)
                }
                ReminderDetailsFields(draft: draft, lists: model.lists, now: model.currentDate)
                HStack(spacing: 8) {
                    Spacer()
                    DetailsButton(title: "Cancel", role: .plain, action: model.cancelNewReminder)
                        .keyboardShortcut(.cancelAction)
                    DetailsButton(title: "Add", role: .primary, action: add)
                        .disabled(!open.hasTitle)
                }
            }
            .onSubmit(add)
        }
    }

    private func add() {
        Task { await model.addNewReminder() }
    }
}

/// The dropdown under a reminder. Nothing changes in Apple Reminders until Save.
struct ReminderEditor: View {
    let model: RemindersViewModel
    @Environment(\.theme) private var theme
    @State private var isConfirmingDelete = false

    var body: some View {
        if let open = model.edit {
            // Still works while the dropdown closes, when the model no longer holds the edit.
            let draft = Binding(
                get: { model.edit?.id == open.id ? model.edit?.draft ?? open.draft : open.draft },
                set: { if model.edit?.id == open.id { model.edit?.draft = $0 } }
            )
            DetailsPanel {
                DetailField(label: "Title", alignment: .firstTextBaseline) {
                    TextField("Title", text: draft.title, axis: .vertical)
                        .lineLimit(1...3)
                }
                ReminderDetailsFields(draft: draft, lists: model.lists, now: model.currentDate)
                if model.asksToFinishEdit, open.hasChanges {
                    Text("Save or cancel these changes first.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.palette.danger.color)
                }
                HStack(spacing: 8) {
                    if isConfirmingDelete {
                        DetailsButton(title: "Delete this reminder?", role: .destructive) {
                            Task { await model.deleteEditedReminder() }
                        }
                        DetailsButton(title: "Keep", role: .plain) { isConfirmingDelete = false }
                            .keyboardShortcut(.cancelAction)
                    } else {
                        DetailsButton(title: "Delete", role: .destructive) { isConfirmingDelete = true }
                    }
                    Spacer()
                    if !isConfirmingDelete {
                        DetailsButton(title: "Cancel", role: .plain, action: model.cancelEdit)
                            .keyboardShortcut(.cancelAction)
                        DetailsButton(title: "Save", role: .primary, action: save)
                            .disabled(!open.draft.hasTitle)
                    }
                }
            }
            .onSubmit(save)
        }
    }

    private func save() {
        Task { await model.saveEdit() }
    }
}

/// Date, time, notification, repeat, priority, list and notes. New and existing reminders share them.
private struct ReminderDetailsFields: View {
    @Binding var draft: ReminderDraft
    let lists: [ReminderList]
    let now: Date

    @Environment(\.theme) private var theme

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                dateField
                timeField
            }
            GridRow {
                ChoiceField(
                    label: "Notify", choices: alertChoices, name: \.name, selection: $draft.alert
                )
                .disabled(alertChoices.count == 1)
                .help(draft.due?.hasTime == true ? "" : "Set a time to get a notification")
                ChoiceField(
                    label: "Repeat", choices: repeatChoices, name: \.name, selection: $draft.repeats
                )
                .disabled(draft.due == nil)
                .help(draft.due == nil ? "Set a date to repeat this reminder" : "")
            }
            GridRow {
                ChoiceField(
                    label: "Priority", choices: ReminderPriority.allCases, name: \.name, selection: $draft.priority
                )
                ChoiceField(
                    label: "List", choices: lists.map(\.id), name: listName, selection: $draft.listID
                )
            }
        }
        DetailField(label: "Notes", alignment: .firstTextBaseline) {
            TextField("Notes", text: $draft.notes, prompt: Text(""), axis: .vertical)
                .lineLimit(1...4)
        }
    }

    // MARK: Date and time

    private var dateField: some View {
        DetailField(label: "Date") {
            if draft.due != nil {
                Spacer(minLength: 0)
                PlainDatePicker(label: "Date", date: dueDate, elements: .yearMonthDay, color: theme.palette.ink)
                    .frame(height: 15).offset(y: 1)
                ClearButton(label: "Remove date") { draft.setHasDate(false, now: now) }
            } else {
                AddButton(label: "Add date") { draft.setHasDate(true, now: now) }
            }
        }
    }

    private var timeField: some View {
        DetailField(label: "Time") {
            if draft.due?.hasTime == true {
                Spacer(minLength: 0)
                PlainDatePicker(label: "Time", date: dueDate, elements: .hourMinute, color: theme.palette.ink)
                    .frame(height: 15).offset(y: 1)
                ClearButton(label: "Remove time") { draft.setHasTime(false, now: now) }
            } else {
                AddButton(label: "Add time") { draft.setHasTime(true, now: now) }
            }
        }
    }

    private var dueDate: Binding<Date> {
        Binding(
            get: { draft.due?.date ?? now },
            set: { date in
                let hasTime = draft.due?.hasTime ?? false
                draft.setDue(ReminderDue(date: hasTime ? date : Calendar.current.startOfDay(for: date), hasTime: hasTime))
            }
        )
    }

    // MARK: Choices

    /// Custom shows only while it is set, because this app can keep such an alert but not make one.
    private var alertChoices: [AlertOption] {
        let choices = draft.due?.hasTime == true ? AlertOption.allCases.filter { $0 != .custom } : [.none]
        return choices.contains(draft.alert) ? choices : choices + [draft.alert]
    }

    private var repeatChoices: [RepeatOption] {
        RepeatOption.allCases.filter { $0 != .custom || draft.repeats == .custom }
    }

    private func listName(_ id: ReminderList.ID) -> String {
        lists.first { $0.id == id }?.name ?? ""
    }
}

// MARK: Parts

private struct DetailsPanel<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .padding(9)
            .background(theme.palette.raised.color.opacity(theme.style == .clear ? 0.55 : 1), in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(theme.border.color) }
            .transition(.opacity.combined(with: .offset(y: -4)))
    }
}

/// A box with its label on the left and its value or control on the right.
private struct DetailField<Content: View>: View {
    let label: String
    /// Text that can wrap keeps the label beside its first line.
    var alignment: VerticalAlignment = .center
    @ViewBuilder let content: Content

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(alignment: alignment, spacing: 8) {
            Text(label)
                .foregroundStyle(theme.palette.inkMuted.color)
                .fixedSize()
                .accessibilityHidden(true)
            content
                .foregroundStyle((isEnabled ? theme.palette.ink : theme.palette.inkFaint).color)
        }
        .textFieldStyle(.plain)
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
        .background(theme.palette.input.color, in: .rect(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(theme.palette.line.color) }
    }
}

/// A menu of choices. The whole box opens it.
private struct ChoiceField<Choice: Hashable>: View {
    let label: String
    let choices: [Choice]
    let name: (Choice) -> String
    @Binding var selection: Choice

    @Environment(\.theme) private var theme

    var body: some View {
        Menu {
            Picker(label, selection: $selection) {
                ForEach(choices, id: \.self) { Text(name($0)).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            DetailField(label: label) {
                Text(name(selection))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(theme.palette.inkMuted.color)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(name(selection))
    }
}

/// AppKit's date field without its box, which SwiftUI's picker always draws. Clicking the date
/// also opens a calendar.
private struct PlainDatePicker: NSViewRepresentable {
    let label: String
    @Binding var date: Date
    let elements: NSDatePicker.ElementFlags
    let color: RGBColor

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textField
        picker.datePickerElements = elements
        picker.presentsCalendarOverlay = true
        picker.isBordered = false
        picker.isBezeled = false
        picker.drawsBackground = false
        picker.font = .systemFont(ofSize: 12)
        picker.setAccessibilityLabel(label)
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.dateChanged)
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.date = $date
        picker.textColor = NSColor(color.color)
        // Setting the same date again would interrupt typing.
        if picker.dateValue != date { picker.dateValue = date }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView picker: NSDatePicker, context: Context) -> CGSize? {
        picker.fittingSize
    }

    func makeCoordinator() -> Coordinator { Coordinator(date: $date) }

    @MainActor
    final class Coordinator: NSObject {
        var date: Binding<Date>

        init(date: Binding<Date>) { self.date = date }

        @objc func dateChanged(_ picker: NSDatePicker) { date.wrappedValue = picker.dateValue }
    }
}

private struct AddButton: View {
    let label: String
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Text(label)
                .foregroundStyle(theme.palette.accent.color)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct ClearButton: View {
    let label: String
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(theme.palette.inkFaint.color)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct DetailsButton: View {
    enum Role { case primary, plain, destructive }

    let title: String
    let role: Role
    let action: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: role == .primary ? .semibold : .regular))
                .foregroundStyle(textColor.color)
                .padding(.horizontal, role == .destructive ? 6 : 12)
                .frame(height: 25)
                .background(role == .primary ? primaryFill.color : .clear, in: .rect(cornerRadius: 7))
                .overlay {
                    if role == .plain {
                        RoundedRectangle(cornerRadius: 7).strokeBorder(theme.palette.line.color)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
    }

    private var textColor: RGBColor {
        switch role {
        case .primary: theme.palette.canvas
        case .plain: theme.palette.ink
        case .destructive: theme.palette.danger
        }
    }

    /// The same fill as the selected choice in Settings.
    private var primaryFill: RGBColor { theme.style == .clear ? theme.palette.accent : theme.palette.ink }
}
