import SwiftUI

/// The quick add window: the text, the list it goes to, and nothing else.
struct QuickAddWindowView: View {
    let entry: QuickAddEntry
    let themeSettings: ThemeSettings
    let onSubmit: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    /// Art Nouveau needs room for the flowers in its corners.
    static func size(for style: ThemeStyle) -> CGSize {
        CGSize(width: 560, height: style == .artNouveau ? 138 : 116)
    }

    var body: some View {
        QuickAddWindowContent(entry: entry, onSubmit: onSubmit)
            .environment(\.theme, themeSettings.theme(isDark: colorScheme == .dark))
    }
}

private struct QuickAddWindowContent: View {
    @Bindable var entry: QuickAddEntry
    let onSubmit: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(
                "New reminder",
                text: $entry.title,
                prompt: Text("New reminder").foregroundStyle(theme.palette.inkMuted.color)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 19))
            .onSubmit(onSubmit)
            .frame(height: 28)

            Rectangle().fill(theme.palette.divider.color).frame(height: 1)

            HStack(spacing: 10) {
                listMenu
                Spacer(minLength: 0)
                if let problem = entry.problem {
                    Text(problem)
                        .foregroundStyle(theme.palette.danger.color)
                        .lineLimit(2)
                        .help(problem)
                } else {
                    if let phrase = entry.timePhrase {
                        TimePhraseChip(phrase: phrase, onKeepText: entry.keepTimePhraseAsText)
                    } else {
                        Text("Due today")
                    }
                    Text("↑↓ List")
                    Text("↩ Add")
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(theme.palette.inkMuted.color)
            .frame(height: 28)
        }
        .padding(.horizontal, theme.style == .artNouveau ? 44 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(theme.palette.ink.color)
        .tint(theme.tint.color)
        .background { ThemeBackground() }
    }

    @ViewBuilder
    private var listMenu: some View {
        if let list = entry.list {
            let colors = BadgeColors(listColor: list.color, theme: theme)
            Menu {
                ForEach(entry.lists) { choice in
                    Toggle(choice.name, isOn: Binding(
                        get: { choice.id == list.id },
                        set: { _ in entry.choose(choice) }
                    ))
                }
            } label: {
                HStack(spacing: 6) {
                    Text(list.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(colors.text.color)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(colors.background.color, in: .rect(cornerRadius: 7))
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .help("Choose the list for this reminder")
            .accessibilityLabel("List: \(list.name)")
        }
    }
}
