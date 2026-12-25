import SwiftUI

/// The title. It opens a menu of Today, Scheduled and Completed. In Settings it leads back instead.
struct CategoryMenuView: View {
    @Bindable var model: RemindersViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            if let ornament = theme.ornament {
                scroll(ornament)
            }
            if model.isShowingSettings {
                Button { model.isShowingSettings = false } label: { title(showsChevron: false) }
                    .buttonStyle(.plain)
                    .help("Back to reminders")
                    .accessibilityLabel("Back to reminders")
            } else {
                menu
            }
            if let ornament = theme.ornament {
                scroll(ornament).scaleEffect(x: -1)
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.style == .clear ? .leading : .center)
        .frame(height: 34)
    }

    private var menu: some View {
        Menu {
            ForEach(ReminderCategory.menuChoices) { category in
                Toggle(isOn: Binding(
                    get: { model.category == category },
                    set: { _ in model.toggleCategory(category) }
                )) {
                    Text("\(category.label) (\(model.count(for: category)))")
                }
            }
        } label: {
            title(showsChevron: true)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Category: \(model.category.label)")
    }

    private func title(showsChevron: Bool) -> some View {
        HStack(spacing: 7) {
            Text(model.category.heading)
                .font(theme.headingFont)
                .tracking(theme.style == .artNouveau ? 3 : 0)
                .textCase(theme.style == .artNouveau ? .uppercase : nil)
                .foregroundStyle(theme.palette.ink.color)
            // Kept in place in Settings, so the title doesn't move.
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.palette.inkMuted.color)
                .opacity(showsChevron ? 1 : 0)
        }
        .contentShape(.rect)
    }

    private func scroll(_ ornament: BotanicalPalette) -> some View {
        Ornament.scroll(ornament).frame(width: 40, height: 18)
    }
}
