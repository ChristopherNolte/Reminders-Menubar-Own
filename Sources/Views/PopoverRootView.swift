import SwiftUI

struct PopoverRootView: View {
    /// Guess: the width is from the first mockup, the height is a starting point.
    static let size = CGSize(width: 440, height: 560)

    let model: RemindersViewModel
    let themeSettings: ThemeSettings
    let pomodoro: PomodoroController
    let reminderTimer: ReminderTimer
    let updater: Updater
    @State var drag = ReminderDrag()

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        PopoverContent(
            model: model, themeSettings: themeSettings, pomodoro: pomodoro, reminderTimer: reminderTimer,
            updater: updater, drag: drag
        )
            .environment(\.theme, themeSettings.theme(isDark: colorScheme == .dark))
    }
}

private struct PopoverContent: View {
    @Bindable var model: RemindersViewModel
    let themeSettings: ThemeSettings
    let pomodoro: PomodoroController
    let reminderTimer: ReminderTimer
    let updater: Updater
    let drag: ReminderDrag

    @State private var scroller = Scroller()
    @State private var isOverDetails = false
    @State private var isOverTitle = false
    /// Also resets when macOS cancels the drag, which `onEnded` would miss.
    @GestureState private var isDragging = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 12) {
            CategoryMenuView(model: model)
            if model.isShowingSettings {
                SettingsView(
                    settings: themeSettings, model: model, pomodoro: pomodoro, reminderTimer: reminderTimer, updater: updater
                ) {
                    model.isShowingSettings = false
                }
            } else {
                VStack(spacing: 6) {
                    QuickAddBar(model: model)
                    if model.isShowingNewDetails { NewReminderDetails(model: model) }
                }
                .animation(.easeOut(duration: 0.16), value: model.isShowingNewDetails)
                ListTabBar(model: model, reminderDrag: drag)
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
                ReminderTimerBar(timer: reminderTimer)
                FocusWarning(pomodoro: pomodoro) { model.isShowingSettings = true }
            }
            PopoverFooter(model: model, pomodoro: pomodoro, reminderTimer: reminderTimer)
        }
        .padding(theme.style == .artNouveau ? 28 : 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) { DraggedReminder(drag: drag) }
        .coordinateSpace(.named(ReminderDrag.space))
        .onChange(of: isDragging) {
            if !isDragging { drag.end() }
        }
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
                ForEach(model.rows) { rowView(for: $0) }
            }
            // On all rows together, because a row that scrolls out of view would end its own gesture.
            // Dragging in the open details or the title above them is left to their controls.
            .highPriorityGesture(dragGesture, including: model.edit != nil && (isOverDetails || isOverTitle) ? .subviews : .all)
            .background { ScrollerAnchor(scroller: scroller) }
            .animation(.easeOut(duration: 0.28), value: model.rows)
            .animation(.easeOut(duration: 0.16), value: model.edit?.id)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ReminderDrag.space)) } action: {
            drag.listFrame = $0
        }
        .task(id: drag.item?.id) { await scrollAtEdges() }
    }

    private func rowView(for row: ReminderRow) -> some View {
        let item = row.item
        let isDragged = drag.item.map { $0.id == row.id || $0.id == row.parentID } ?? false
        return VStack(spacing: 0) {
            ReminderRowView(
                item: item,
                list: model.list(for: item),
                showsList: model.selectedListID == nil,
                now: model.currentDate,
                editedTitle: editedTitle(of: item),
                onToggle: { Task { await model.toggleCompletion(of: item) } },
                onEdit: { model.toggleEdit(of: item) },
                onSave: { Task { await model.saveEdit() } },
                onHoverTitle: { isOverTitle = $0 },
                onMove: { model.moveReminder(item.id, up: $0) },
                isSub: row.parentID != nil,
                isCollapsed: row.hasSubs ? row.isCollapsed : nil,
                onToggleSubs: { model.toggleSubs(of: row) },
                timer: item.isCompleted || reminderTimer.mode == .list ? nil : reminderTimer
            )
            .opacity(isDragged ? 0.35 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ReminderDrag.space)) } action: {
                drag.gripFrames[item.id] = $0
            }
            if model.edit?.id == item.id {
                ReminderEditor(model: model).padding(.bottom, 8)
                    .onHover { isOverDetails = $0 }
            }
            Rectangle().fill(theme.palette.divider.color).frame(height: 1)
                .padding(.leading, row.parentID == nil ? 38 : 38 + ReminderRowView.subIndent)
        }
        .overlay(alignment: .top) {
            if drag.target == .place(.before(item.id)) { dropLine }
        }
        .overlay(alignment: .bottom) {
            if drag.target == .place(.after(item.id)) { dropLine }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ReminderDrag.space)) } action: {
            drag.rowFrames[item.id] = $0
        }
        .onDisappear {
            drag.gripFrames[item.id] = nil
            drag.rowFrames[item.id] = nil
        }
    }

    private func editedTitle(of item: ReminderItem) -> Binding<String>? {
        guard model.edit?.id == item.id else { return nil }
        // Still works while the details close, when the model no longer holds the edit.
        return Binding(
            get: { model.edit.flatMap { $0.id == item.id ? $0.draft.title : nil } ?? item.title },
            set: { if model.edit?.id == item.id { model.edit?.draft.title = $0 } }
        )
    }

    /// Where the dragged reminder will land.
    private var dropLine: some View {
        Capsule().fill(theme.tint.color).frame(height: 3)
    }

    /// Starts after a few points, so that a click still opens the details.
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(ReminderDrag.space))
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                if drag.item == nil { drag.begin(at: value.startLocation, in: model) }
                drag.move(to: value.location, in: model)
            }
            .onEnded { value in
                drag.move(to: value.location, in: model)
                drop()
            }
    }

    private func drop() {
        guard let item = drag.item else { return }
        let target = drag.target
        drag.end()
        switch target {
        case .place(let place): model.moveReminder(item.id, to: place)
        case .list(let listID): Task { await model.moveReminder(item.id, toList: listID) }
        case nil: break
        }
    }

    /// Scrolls while a reminder is held at the top or bottom of the list.
    private func scrollAtEdges() async {
        while !Task.isCancelled, drag.item != nil {
            let frame = drag.listFrame
            if !drag.isOverTabs, frame.insetBy(dx: -30, dy: -8).contains(drag.pointer) {
                let step = Scroller.edgeStep(at: drag.pointer.y - frame.minY, length: frame.height)
                if step != 0 {
                    scroller.scroll(by: step, along: .vertical)
                    drag.updateTarget(in: model)
                }
            }
            try? await Task.sleep(for: .milliseconds(16))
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
    let reminderTimer: ReminderTimer
    @Environment(\.theme) private var theme

    private var barHeight: Double { theme.style == .artNouveau ? 8 : 4 }

    var body: some View {
        let progress = model.progress
        let isForReminder = reminderTimer.current != nil
        HStack(spacing: 9) {
            ZStack {
                if isForReminder {
                    PomodoroSegments(segments: reminderTimer.segments)
                        .accessibilityElement()
                        .accessibilityLabel("Reminder progress")
                        .accessibilityValue(reminderTimer.summary)
                } else {
                    ProgressBar(fraction: Double(progress.completed) / Double(max(progress.total, 1)))
                        .accessibilityElement()
                        .accessibilityLabel("List progress")
                        .accessibilityValue("\(progress.completed) of \(progress.total) completed")
                }
            }
            .frame(height: barHeight)
            // Outside, because checking off the last reminder swaps the bars.
            .overlay { BarCelebration(trigger: model.barFillCount, barHeight: barHeight) }
            if !isForReminder {
                Text("\(progress.completed)/\(progress.total)")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(theme.palette.inkMuted.color)
                    .accessibilityHidden(true)
            }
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
    @Environment(\.theme) private var theme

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
        .animation(.easeOut(duration: 0.4), value: fraction)
    }
}

#if DEBUG
#Preview {
    let model = RemindersViewModel(dataSource: MockRemindersStore())
    let pomodoro = PomodoroController(focus: FocusSwitcher())
    PopoverRootView(
        model: model, themeSettings: ThemeSettings(), pomodoro: pomodoro,
        reminderTimer: ReminderTimer(model: model, pomodoro: pomodoro), updater: Updater()
    )
        .frame(width: PopoverRootView.size.width, height: PopoverRootView.size.height)
        .task { await model.refresh() }
}
#endif
