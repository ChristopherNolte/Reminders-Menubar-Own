import SwiftUI

struct PopoverRootView: View {
    /// Guess: the width is from docs/preview.html, the height is a starting point.
    static let size = CGSize(width: 440, height: 560)

    @Bindable var model: RemindersViewModel

    var body: some View {
        VStack(spacing: 12) {
            CategoryMenuView(model: model)
            QuickAddBar(model: model)
            ListTabBar(lists: model.lists, selection: $model.selectedListID)
            reminderList
            ProgressFooter(progress: model.progress)
        }
        .padding(18)
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(ArtNouveauTheme.textPrimary.color)
        .background(ArtNouveauTheme.surfaceCanvas.color)
    }

    @ViewBuilder
    private var reminderList: some View {
        if let message = model.errorMessage {
            placeholder(message)
        } else if model.visibleItems.isEmpty {
            placeholder(model.category == .completed
                ? "No completed reminders here yet."
                : "All clear. Add a reminder above.")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.visibleItems) { item in
                        ReminderRowView(
                            item: item,
                            list: model.selectedListID == nil ? model.list(for: item) : nil,
                            now: model.currentDate
                        ) {
                            Task { await model.toggleCompletion(of: item) }
                        }
                        Divider().overlay(ArtNouveauTheme.accentGoldSoft.color)
                    }
                }
                .animation(.easeOut(duration: 0.28), value: model.visibleItems)
            }
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(ArtNouveauTheme.textSecondary.color)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ProgressFooter: View {
    let progress: (completed: Int, total: Int)

    var body: some View {
        HStack(spacing: 8) {
            // A total of 0 is invalid for ProgressView.
            ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1)))
                .tint(ArtNouveauTheme.botanicalSage.color)
                .accessibilityLabel("List progress")
            Text("\(progress.completed)/\(progress.total)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(ArtNouveauTheme.textSecondary.color)
        }
    }
}

#if DEBUG
#Preview {
    let model = RemindersViewModel(dataSource: MockRemindersStore())
    PopoverRootView(model: model)
        .task { await model.refresh() }
}
#endif
