import SwiftUI

struct PopoverRootView: View {
    /// Guess: the width is from docs/preview.html, the height is a starting point.
    static let size = CGSize(width: 440, height: 560)

    let model: RemindersViewModel
    let themeSettings: ThemeSettings
    let pomodoro: PomodoroController
    let updater: Updater

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        PopoverContent(model: model, themeSettings: themeSettings, pomodoro: pomodoro, updater: updater)
            .environment(\.theme, themeSettings.theme(isDark: colorScheme == .dark))
    }
}

private struct PopoverContent: View {
    @Bindable var model: RemindersViewModel
    let themeSettings: ThemeSettings
    let pomodoro: PomodoroController
    let updater: Updater

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 12) {
            CategoryMenuView(model: model)
            if model.isShowingSettings {
                SettingsView(settings: themeSettings, model: model, pomodoro: pomodoro, updater: updater) {
                    model.isShowingSettings = false
                }
            } else {
                VStack(spacing: 6) {
                    QuickAddBar(model: model)
                    if model.isShowingNewDetails { NewReminderDetails(model: model) }
                }
                .animation(.easeOut(duration: 0.16), value: model.isShowingNewDetails)
                ListTabBar(model: model)
                if let message = model.changeErrorMessage, model.loadError == nil {
                    Text("Not saved. \(message)")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.palette.danger.color)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(spacing: 8) {
                    reminderList
                    UndoBar(model: model)
                }
                .animation(.easeOut(duration: 0.16), value: model.undoableDelete?.id)
                FocusWarning(pomodoro: pomodoro) { model.isShowingSettings = true }
            }
            PopoverFooter(model: model, pomodoro: pomodoro)
        }
        .padding(theme.style == .artNouveau ? 28 : 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onEmptySpaceClick { if !model.isShowingSettings { model.closeDetails() } }
        .foregroundStyle(theme.palette.ink.color)
        .tint(theme.tint.color)
        .background { ThemeBackground() }
    }

    @ViewBuilder
    private var reminderList: some View {
        if let error = model.loadError {
            VStack(spacing: 12) {
                Text(error.localizedDescription).multilineTextAlignment(.center)
                if model.isAccessDenied {
                    Button("Open System Settings", action: openPrivacySettings)
                } else {
                    Button("Try Again") { Task { await model.refresh() } }
                }
            }
            .font(.callout)
            .foregroundStyle(theme.palette.inkMuted.color)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !model.hasLoaded {
            placeholder("Loading your reminders...\nIf macOS asks, please allow access.")
        } else if model.visibleItems.isEmpty {
            placeholder(model.category == .completed
                ? "No completed reminders here yet."
                : "All clear. Add a reminder above.")
        } else {
            ScrollViewReader { scroller in
                rows.onChange(of: model.edit?.id) { _, id in
                    guard let id else { return }
                    // Once the details have their size, bring all of them into view.
                    Task { withAnimation { scroller.scrollTo(id) } }
                }
            }
        }
    }

    private var rows: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.visibleItems) { item in
                    VStack(spacing: 0) {
                        ReminderRowView(
                            item: item,
                            list: model.list(for: item),
                            showsList: model.selectedListID == nil,
                            now: model.currentDate,
                            isEditing: model.edit?.id == item.id,
                            onToggle: { Task { await model.toggleCompletion(of: item) } },
                            onEdit: { model.toggleEdit(of: item) }
                        )
                        if model.edit?.id == item.id {
                            ReminderEditor(model: model).padding(.bottom, 8)
                        }
                        Rectangle().fill(theme.palette.divider.color).frame(height: 1).padding(.leading, 38)
                    }
                }
            }
            .animation(.easeOut(duration: 0.28), value: model.visibleItems)
            .animation(.easeOut(duration: 0.16), value: model.edit?.id)
        }
    }

    private func openPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .multilineTextAlignment(.center)
            .foregroundStyle(theme.palette.inkMuted.color)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PopoverFooter: View {
    @Bindable var model: RemindersViewModel
    let pomodoro: PomodoroController
    @Environment(\.theme) private var theme

    var body: some View {
        let progress = model.progress
        HStack(spacing: 9) {
            ProgressBar(
                fraction: Double(progress.completed) / Double(max(progress.total, 1)),
                fillCount: model.barFillCount
            )
                .accessibilityElement()
                .accessibilityLabel("List progress")
                .accessibilityValue("\(progress.completed) of \(progress.total) completed")
            Text("\(progress.completed)/\(progress.total)")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(theme.palette.inkMuted.color)
                .accessibilityHidden(true)
            PomodoroControls(pomodoro: pomodoro)
            Button { model.isShowingSettings.toggle() } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle((model.isShowingSettings ? theme.palette.ink : theme.palette.inkMuted).color)
                    .frame(width: 28, height: 28)
                    .background(model.isShowingSettings ? theme.palette.raised.color : .clear, in: .rect(cornerRadius: 8))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
            .accessibilityAddTraits(model.isShowingSettings ? .isSelected : [])
        }
    }
}

private struct ProgressBar: View {
    let fraction: Double
    let fillCount: Int
    @Environment(\.theme) private var theme

    private var height: Double { theme.style == .artNouveau ? 8 : 4 }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.palette.track.color)
                Capsule()
                    .fill(LinearGradient(
                        colors: theme.progressColors.map(\.color), startPoint: .leading, endPoint: .trailing
                    ))
                    .frame(width: geometry.size.width * min(max(fraction, 0), 1))
                if let ornament = theme.ornament {
                    Capsule().strokeBorder(ornament.metal.color.opacity(0.7))
                }
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.4), value: fraction)
        .overlay { BarCelebration(trigger: fillCount, barHeight: height) }
    }
}

#if DEBUG
#Preview {
    let model = RemindersViewModel(dataSource: MockRemindersStore())
    PopoverRootView(
        model: model, themeSettings: ThemeSettings(), pomodoro: PomodoroController(focus: FocusSwitcher()),
        updater: Updater()
    )
        .frame(width: PopoverRootView.size.width, height: PopoverRootView.size.height)
        .task { await model.refresh() }
}
#endif
