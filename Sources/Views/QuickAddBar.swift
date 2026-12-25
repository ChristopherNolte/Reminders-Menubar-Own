import SwiftUI

/// Adds a reminder on Return, with defaults from the active category and list.
struct QuickAddBar: View {
    let model: RemindersViewModel
    @Environment(\.theme) private var theme
    @State private var title = ""

    var body: some View {
        HStack(spacing: 10) {
            Text("+")
                .font(.system(size: 17))
                .foregroundStyle(theme.palette.inkMuted.color)
                .accessibilityHidden(true)
            TextField(
                "Add a reminder",
                text: $title,
                prompt: Text("Add a reminder...").foregroundStyle(theme.palette.inkMuted.color)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .foregroundStyle(theme.palette.ink.color)
            .onSubmit(submit)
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

    private func submit() {
        let submitted = title
        Task {
            // Keep the text if saving failed, or if more was typed meanwhile.
            if await model.add(title: submitted), title == submitted {
                title = ""
            }
        }
    }
}
