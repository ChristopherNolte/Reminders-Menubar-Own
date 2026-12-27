import SwiftUI

/// The pages of Settings.
enum SettingsTab: String, CaseIterable, Identifiable {
    case look, pomodoro, reminders, general

    var id: Self { self }
    var name: String { rawValue.capitalized }
}

/// One page at a time, chosen in a row of tabs. Each change applies and saves at once, so Done only leads back.
struct SettingsView: View {
    let settings: ThemeSettings
    @Bindable var model: RemindersViewModel
    let pomodoro: PomodoroController
    let reminderTimer: ReminderTimer
    let updater: Updater
    let onDone: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Settings")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.palette.inkMuted.color)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done", action: onDone)
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.palette.accent.color)
                    .keyboardShortcut(.cancelAction)
            }
            SegmentedChoice(
                title: "Settings page", choices: SettingsTab.allCases, name: \.name, selection: $model.settingsTab,
                fillsWidth: true, marked: updateTab, markMeaning: "update available"
            )

            // Help texts can need more room than there is.
            ScrollView {
                VStack(alignment: .leading, spacing: 8) { page }
            }
            .scrollBounceBehavior(.basedOnSize)
            // Otherwise a page would open as far down as the last one was scrolled.
            .id(model.settingsTab)
        }
        // Here rather than on the General page, so that its tab can show that there is an update.
        .onAppear {
            // Settings may be reopened while an update is waiting to be installed.
            if case .available = updater.state { return }
            // Not `.task`, which would cancel the check when Settings closes and show that as an error.
            Task { await updater.check() }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch model.settingsTab {
        case .look: LookSettings(settings: settings)
        case .pomodoro: PomodoroSettings(pomodoro: pomodoro, reminderTimer: reminderTimer)
        case .reminders: ReminderSettings(model: model)
        case .general: GeneralSettings(updater: updater)
        }
    }

    private var updateTab: SettingsTab? {
        if case .available = updater.state { .general } else { nil }
    }
}

private struct LookSettings: View {
    @Bindable var settings: ThemeSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsRow("Style") {
                SegmentedChoice(title: "Style", choices: ThemeStyle.allCases, name: \.name, selection: $settings.style)
            }
            // The chosen color is kept while Clear hides this row.
            if settings.style.hasColors {
                SettingsRow("Color", detail: settings.color.name) {
                    ColorChoice(selection: $settings.color)
                }
            }
            SettingsRow("Appearance") {
                SegmentedChoice(
                    title: "Appearance", choices: ThemeAppearance.allCases, name: \.name, selection: $settings.appearance
                )
            }
        }
    }
}

private struct PomodoroSettings: View {
    @Bindable var pomodoro: PomodoroController
    @Bindable var reminderTimer: ReminderTimer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsRow("Pomodoro for") {
                SegmentedChoice(
                    title: "Pomodoro for", choices: PomodoroMode.allCases, name: \.name, selection: $reminderTimer.mode
                )
            }
            SettingsRow("Focus / break", detail: "minutes") {
                SegmentedChoice(
                    title: "Focus and break minutes", choices: PomodoroLength.presets, name: \.name,
                    selection: $pomodoro.length
                )
            }
            SettingsRow("Exact times", detail: "minutes") {
                MinutesField(title: "Focus", range: PomodoroLength.focusRange, minutes: $pomodoro.length.focusMinutes)
                MinutesField(title: "Break", range: PomodoroLength.breakRange, minutes: $pomodoro.length.breakMinutes)
                    .padding(.leading, 8)
            }
            SettingsRow("Do Not Disturb", detail: "during Pomodoro") {
                if pomodoro.focus.isChecking {
                    ProgressView().controlSize(.small)
                }
                Toggle("Do Not Disturb during Pomodoro", isOn: Binding(
                    get: { pomodoro.focus.isEnabled },
                    set: { isEnabled in Task { await pomodoro.setFocusEnabled(isEnabled) } }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
            }
            FocusSetUp(pomodoro: pomodoro)
        }
    }
}

/// Sounds, starting at login, and updates.
private struct GeneralSettings: View {
    let updater: Updater

    @AppStorage(SoundPlayer.volumeKey) private var volume = 1.0
    @State private var loginItem = LoginItem()
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsRow("Sounds", detail: volume == 0 ? "off" : "") {
                Image(systemName: volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.palette.inkMuted.color)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Slider(value: $volume, in: 0...1) {
                    Text("Sound volume")
                } onEditingChanged: { isEditing in
                    // A sample of the new volume, once the slider is let go.
                    if !isEditing { SoundPlayer().play(.checkOff) }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 140)
            }
            SettingsRow("Start at login") {
                Toggle("Start at login", isOn: Binding(
                    get: { loginItem.isOn }, set: { loginItem.turn(on: $0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
            }
            if let problem = loginItem.problem { SettingsNote(problem) }
            UpdateSettings(updater: updater)
        }
        .onAppear { loginItem.refresh() }
    }
}

/// A segmented control in the theme's colors.
private struct SegmentedChoice<Choice: Identifiable & Hashable>: View {
    let title: String
    let choices: [Choice]
    let name: (Choice) -> String
    @Binding var selection: Choice
    var fillsWidth = false
    /// A choice to draw attention to with a dot.
    var marked: Choice?
    var markMeaning = ""

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices) { choice in
                let isSelected = choice == selection
                Button { selection = choice } label: {
                    Text(name(choice))
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle((isSelected ? theme.palette.canvas : theme.palette.inkMuted).color)
                        .overlay(alignment: .topTrailing) {
                            if choice == marked {
                                Circle().fill(theme.palette.accent.color).frame(width: 6, height: 6).offset(x: 8)
                            }
                        }
                        .padding(.horizontal, 11)
                        .frame(maxWidth: fillsWidth ? .infinity : nil)
                        .frame(height: 22)
                        .background(isSelected ? selectedFill : .clear, in: .rect(cornerRadius: 6))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(theme.palette.input.color, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.border.color) }
        .fixedSize(horizontal: !fillsWidth, vertical: true)
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(choices) { choice in
                    Text(choice == marked ? "\(name(choice)), \(markMeaning)" : name(choice)).tag(choice)
                }
            }
        }
    }

    private var selectedFill: Color {
        (theme.style == .clear ? theme.palette.accent : theme.palette.ink).color
    }
}

/// One swatch per color scheme: the light version's accent beside the dark version's background.
private struct ColorChoice: View {
    @Binding var selection: ThemeColor
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 5) {
            ForEach(ThemeColor.allCases) { color in
                Button { selection = color } label: {
                    swatch(color)
                        .padding(3.5)
                        .overlay {
                            Circle().strokeBorder(
                                color == selection ? theme.palette.ink.color : .clear, lineWidth: 1.5
                            )
                        }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help(color.name)
            }
        }
        .accessibilityRepresentation {
            Picker("Color", selection: $selection) {
                ForEach(ThemeColor.allCases) { Text($0.name).tag($0) }
            }
        }
    }

    private func swatch(_ color: ThemeColor) -> some View {
        // Onyx's bronze accent would look like Parchment here.
        let light = color == .onyx ? RGBColor(hex: 0xC9C9C5) : ThemePalette.palette(for: color, isDark: false).accent
        let dark = ThemePalette.palette(for: color, isDark: true).canvas
        return HStack(spacing: 0) {
            Rectangle().fill(light.color)
            Rectangle().fill(dark.color)
        }
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(theme.palette.ink.color.opacity(0.3), lineWidth: 0.75) }
        .frame(width: 17, height: 17)
    }
}
