import SwiftUI

/// Shows above the footer for a few seconds after a reminder was deleted.
struct UndoBar: View {
    let model: RemindersViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        if let item = model.undoableDelete {
            HStack(spacing: 8) {
                Text("Deleted \u{201C}\(item.title)\u{201D}")
                    .foregroundStyle(theme.palette.inkMuted.color)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button(action: model.undoDelete) {
                    Text("Undo")
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.palette.accent.color)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Undo deleting \(item.title)")
            }
            .font(.system(size: 12))
            .padding(.leading, 10)
            .background(theme.palette.raised.color, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.border.color) }
            .blocksEmptySpaceClicks()
            .transition(.opacity)
        }
    }
}
