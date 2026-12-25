import SwiftUI

/// Shows when a time typed in the title will notify. The cross keeps the words in the title instead.
struct TimePhraseChip: View {
    let phrase: TimePhrase
    let onKeepText: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "bell.fill").font(.system(size: 9.5)).accessibilityHidden(true)
            // Counted from now, so it moves on while the window stays open.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(phrase.due(from: context.date).label(now: context.date))
                    .accessibilityLabel("Notifies: \(phrase.due(from: context.date).label(now: context.date))")
            }
            Button(action: onKeepText) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .frame(width: 16, height: 20)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Keep “\(phrase.text)” in the title")
            .accessibilityLabel("Keep “\(phrase.text)” in the title")
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(theme.palette.accent.color)
        .padding(.leading, 8)
        .padding(.trailing, 3)
        .frame(height: 22)
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(theme.palette.accent.color.opacity(0.5)) }
        .fixedSize()
    }
}
