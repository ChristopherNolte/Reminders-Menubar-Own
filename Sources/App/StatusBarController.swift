import AppKit
import SwiftUI

/// Owns the menu bar item: left click toggles the popover, right click opens a small menu.
@MainActor
final class StatusBarController: NSObject {
    private let model: RemindersViewModel
    private let themeSettings: ThemeSettings
    private let pomodoro: PomodoroController
    private let updater: Updater
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let contextMenu = NSMenu()
    private var systemAppearanceObservation: NSKeyValueObservation?

    init(
        model: RemindersViewModel, themeSettings: ThemeSettings, pomodoro: PomodoroController, updater: Updater
    ) {
        self.model = model
        self.pomodoro = pomodoro
        self.updater = updater
        self.themeSettings = themeSettings
        super.init()
        configurePopover()
        configureStatusItem()
        followAppearance()
    }

    private func configurePopover() {
        popover.behavior = .transient
        // Lets the theme's background run into the arrow.
        popover.hasFullSizeContent = true
        let content = NSHostingController(
            rootView: PopoverRootView(model: model, themeSettings: themeSettings, pomodoro: pomodoro, updater: updater)
        )
        // The size is fixed here, so the content must not resize the popover.
        content.sizingOptions = []
        popover.contentViewController = content
        popover.contentSize = PopoverRootView.size
    }

    private func followAppearance() {
        systemAppearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.applyAppearance() }
        }
        trackAppearanceSetting()
    }

    /// Observation reports one change at a time, so each report starts the next round.
    private func trackAppearanceSetting() {
        withObservationTracking {
            applyAppearance()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.trackAppearanceSetting() }
        }
    }

    private func applyAppearance() {
        let name: NSAppearance.Name = switch themeSettings.appearance {
        case .light: .aqua
        case .dark: .darkAqua
        // Left alone, the popover would copy the menu bar, whose appearance depends on the
        // wallpaper rather than on the system setting.
        case .auto: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) ?? .aqua
        }
        popover.appearance = NSAppearance(named: name)
    }

    /// Built each time it opens, because the timer's items change.
    private func updateContextMenu() {
        let refresh = NSMenuItem(title: "Refresh", action: #selector(refresh), keyEquivalent: "r")
        refresh.target = self
        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        let phase = pomodoro.phase.name
        let startOrPause = NSMenuItem(
            title: pomodoro.isRunning ? "Pause \(phase)" : pomodoro.isPaused ? "Resume \(phase)"
                : "Start Focus (\(pomodoro.length.focusMinutes) min)",
            action: #selector(startOrPauseTimer), keyEquivalent: ""
        )
        startOrPause.target = self
        let end = NSMenuItem(title: "End \(phase)", action: #selector(endTimer), keyEquivalent: "")
        end.target = self
        contextMenu.items = [startOrPause] + (pomodoro.isActive ? [end] : []) + [.separator(), refresh, .separator(), quit]
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        button.target = self
        button.action = #selector(statusItemClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        trackTimer()
    }

    private func trackTimer() {
        withObservationTracking {
            showTimer()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.trackTimer() }
        }
    }

    /// Shows the time left beside the icon, because the popover closes as soon as the user works elsewhere.
    private func showTimer() {
        guard let button = statusItem.button else { return }
        // The bell stands in for the custom botanical bell.
        let symbol = pomodoro.isPaused ? "pause.circle" : pomodoro.phase == .rest ? "cup.and.saucer" : "bell"
        let description = pomodoro.isPaused ? "Reminders, timer paused"
            : pomodoro.isActive ? "Reminders, \(pomodoro.phase.name)" : "Reminders"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        button.title = pomodoro.isActive ? " \(pomodoro.clock)" : ""
        button.imagePosition = pomodoro.isActive ? .imageLeading : .imageOnly
    }

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        let isSecondaryClick = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if isSecondaryClick {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        popover.performClose(nil)
        updateContextMenu()
        // A permanently assigned menu would also take over left clicks, so attach it
        // only while it is open.
        statusItem.menu = contextMenu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard !popover.isShown, let button = statusItem.button else { return }
        refresh()
        // Without activation the popover's text field can't take keyboard focus.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    @objc private func startOrPauseTimer() { pomodoro.startOrPause() }

    @objc private func endTimer() { pomodoro.end() }

    @objc private func refresh() {
        Task { await model.refresh() }
    }
}
