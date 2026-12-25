import SwiftUI

/// Theme, timer and adding choices, and updates. Each change applies and saves at once, so Done only leads back.
struct SettingsView: View {
    @Bindable var settings: ThemeSettings
    let model: RemindersViewModel
    @Bindable var pomodoro: PomodoroController
    let updater: Updater
    let onDone: () -> Void

    @Environment(\.theme) private var theme
    @AppStorage(SoundPlayer.volumeKey) private var volume = 1.0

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
            Rectangle().fill(theme.palette.divider.color).frame(height: 1)

            // Help texts and the access key can need more room than there is.
            ScrollView { choices }
                .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Style") {
                SegmentedChoice(title: "Style", choices: ThemeStyle.allCases, name: \.name, selection: $settings.style)
            }
            // The chosen color is kept while Clear hides this row.
            if settings.style.hasColors {
                row("Color", detail: settings.color.name) {
                    ColorChoice(selection: $settings.color)
                }
            }
            row("Appearance") {
                SegmentedChoice(
                    title: "Appearance", choices: ThemeAppearance.allCases, name: \.name, selection: $settings.appearance
                )
            }
            row("Sounds", detail: volume == 0 ? "off" : "") {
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
            Rectangle().fill(theme.palette.divider.color).frame(height: 1)

            row("Focus / break", detail: "minutes") {
                SegmentedChoice(
                    title: "Focus and break minutes", choices: PomodoroLength.allCases, name: \.name,
                    selection: $pomodoro.length
                )
            }
            row("Do Not Disturb", detail: "during focus") {
                if pomodoro.focus.isChecking {
                    ProgressView().controlSize(.small)
                }
                Toggle("Do Not Disturb during focus", isOn: Binding(
                    get: { pomodoro.focus.isEnabled },
                    set: { isEnabled in Task { await pomodoro.setFocusEnabled(isEnabled) } }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .disabled(pomodoro.focus.isChecking)
            }
            if let problem = pomodoro.focus.problem {
                focusHelp(problem)
            }
            Rectangle().fill(theme.palette.divider.color).frame(height: 1)

            AddSettings(model: model)
            Rectangle().fill(theme.palette.divider.color).frame(height: 1)

            UpdateSettings(updater: updater)
        }
    }

    private func focusHelp(_ problem: FocusSwitcher.Problem) -> some View {
        let on = FocusSwitcher.onShortcut
        let off = FocusSwitcher.offShortcut
        let text = switch problem {
        case .missingShortcuts:
            "This needs two shortcuts, named \(on) and \(off). In Shortcuts, create each one with the "
                + "Set Focus action: one turns Do Not Disturb on, the other off. Then switch this on again."
        case .failed(let shortcut):
            "The shortcut \(shortcut) didn't work. Try running it in Shortcuts."
        case .shortcutsUnavailable:
            "Couldn't read your shortcuts. Please try again."
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            Button("Open Shortcuts") {
                if let url = URL(string: "shortcuts://") { NSWorkspace.shared.open(url) }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(theme.palette.inkMuted.color)
    }

    private func row(_ title: String, detail: String = "", @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 5) {
            Text(title).fontWeight(.medium).foregroundStyle(theme.palette.ink.color)
            Text(detail).foregroundStyle(theme.palette.inkMuted.color)
            Spacer(minLength: 8)
            control()
        }
        .font(.system(size: 12.5))
        .frame(minHeight: 28)
    }
}

/// A segmented control in the theme's colors.
private struct SegmentedChoice<Choice: Identifiable & Hashable>: View {
    let title: String
    let choices: [Choice]
    let name: (Choice) -> String
    @Binding var selection: Choice

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices) { choice in
                let isSelected = choice == selection
                Button { selection = choice } label: {
                    Text(name(choice))
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle((isSelected ? theme.palette.canvas : theme.palette.inkMuted).color)
                        .padding(.horizontal, 11)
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
        .fixedSize()
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(choices) { Text(name($0)).tag($0) }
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
