import SwiftUI

struct ReminderRowView: View {
    let item: ReminderItem
    /// Set only in the All tab, where rows show which list they belong to.
    let list: ReminderList?
    let now: Date
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onToggle) {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle((item.isCompleted ? ArtNouveauTheme.botanicalSage : ArtNouveauTheme.accentGold).color)
                    .frame(width: 30, height: 36)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.isCompleted ? "Mark incomplete" : "Complete"): \(item.title)")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if item.priority != .none {
                        Text(item.priority.marks).foregroundStyle(ArtNouveauTheme.accentGold.color)
                    }
                    Text(item.title)
                        .strikethrough(item.isCompleted)
                        .foregroundStyle((item.isCompleted ? ArtNouveauTheme.textCompleted : ArtNouveauTheme.textPrimary).color)
                }
                .font(.system(size: 13.5))
                metadata
            }

            Spacer(minLength: 8)

            if let list {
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
            if item.isFlagged {
                Image(systemName: "flag").accessibilityLabel("Flagged")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(ArtNouveauTheme.textSecondary.color)
    }
}

private struct ListBadge: View {
    let list: ReminderList

    var body: some View {
        let colors = BadgeColors(listColor: list.color)
        Text(list.name)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(colors.text.color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(colors.background.color, in: .capsule)
    }
}
