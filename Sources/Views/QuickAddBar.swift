import SwiftUI

/// Typing here opens the details below, filled in from the active category and list. Return adds the reminder.
struct QuickAddBar: View {
    @Bindable var model: RemindersViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            Text("+")
                .font(.system(size: 17))
                .foregroundStyle(theme.palette.inkMuted.color)
                .accessibilityHidden(true)
            TextField(
                "Add a reminder",
                text: $model.newTitle,
                prompt: Text("Add a reminder...").foregroundStyle(theme.palette.inkMuted.color)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .foregroundStyle(theme.palette.ink.color)
            .onSubmit { Task { await model.addNewReminder() } }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(theme.palette.input.color, in: .rect(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border.color)
        }
        .overlay(alignment: .topLeading) {
            if let ornament = theme.ornament {
                Ornament.twig(ornament, canvas: theme.palette.canvas)
                    .frame(width: 38, height: 14).offset(x: 8, y: -8)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let ornament = theme.ornament {
                Ornament.smallTwig(ornament, canvas: theme.palette.canvas)
                    .frame(width: 36, height: 14).rotationEffect(.degrees(180)).offset(x: -6, y: 6)
            }
        }
    }
}
