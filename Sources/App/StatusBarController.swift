import AppKit
import SwiftUI

/// Owns the menu bar item: left click toggles the popover, right click opens a small menu.
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let model: RemindersViewModel
    private let themeSettings: ThemeSettings
    private let pomodoro: PomodoroController
    private let reminderTimer: ReminderTimer
    private let updater: Updater
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    private let popoverAnchor = PopoverAnchor()
    private let contextMenu = NSMenu()
    private var systemAppearanceObservation: NSKeyValueObservation?

    init(
        model: RemindersViewModel, themeSettings: ThemeSettings, pomodoro: PomodoroController,
        reminderTimer: ReminderTimer, updater: Updater
    ) {
        self.model = model
        self.pomodoro = pomodoro
        self.reminderTimer = reminderTimer
        self.updater = updater
        self.themeSettings = themeSettings
        super.init()
        configurePopover()
        configureStatusItem()
        followAppearance()
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.delegate = self
        // Lets the theme's background run into the arrow.
        popover.hasFullSizeContent = true
        let content = NSHostingController(
            rootView: PopoverRootView(
                model: model, themeSettings: themeSettings, pomodoro: pomodoro, reminderTimer: reminderTimer,
                updater: updater
            )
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
        // Left alone, the popover would copy the menu bar, whose appearance depends on the
        // wallpaper rather than on the system setting.
        popover.appearance = themeSettings.appearance.appKitAppearance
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

    private func showTimer() {
        guard let button = statusItem.button else { return }
        Self.show(pomodoro, on: button)
    }

    /// Shows the time left beside the icon, because the popover closes as soon as the user works elsewhere.
    static func show(_ pomodoro: PomodoroController, on button: NSButton) {
        let symbol = pomodoro.isPaused ? "pause.circle" : pomodoro.phase == .rest ? "cup.and.saucer" : "checklist"
        let description = pomodoro.isPaused ? "Reminders, timer paused"
            : pomodoro.isActive ? "Reminders, \(pomodoro.phase.name)" : "Reminders"
        button.image = icon(symbol, description: description)
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        button.title = pomodoro.isActive ? "\(pomodoro.clock) " : ""
        // Menu bar items grow to the left, so on the right the icon stays put as the time changes.
        button.imagePosition = pomodoro.isActive ? .imageTrailing : .imageOnly
    }

    /// The symbols differ in width, so each is centered in the same space.
    private static func icon(_ symbol: String, description: String) -> NSImage? {
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description) else { return nil }
        let size = NSSize(width: 20, height: 18)
        let icon = NSImage(size: size, flipped: false) { _ in
            image.draw(at: NSPoint(x: (size.width - image.size.width) / 2, y: (size.height - image.size.height) / 2),
                       from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = description
        return icon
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

    var popoverFrame: CGRect? {
        popover.isShown ? popover.contentViewController?.view.window?.frame : nil
    }

    func showPopover() {
        guard !popover.isShown, let button = statusItem.button, let anchor = popoverAnchor.contentView else { return }
        refresh()
        // Without activation the popover's text field can't take keyboard focus.
        NSApp.activate()
        popoverAnchor.place(over: button)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        popoverAnchor.orderOut(nil)
    }

    @objc private func startOrPauseTimer() { pomodoro.startOrPause() }

    @objc private func endTimer() { pomodoro.end() }

    @objc private func refresh() {
        Task { await model.refresh() }
    }
}

/// An invisible window over the menu bar icon, for the popover to hang from. A popover that hangs from the
/// icon itself moves along whenever the time beside the icon appears, changes its width or goes away.
private final class PopoverAnchor: NSPanel {
    private static let width = 28.0

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        level = .statusBar
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = NSView()
    }

    /// Goes to the icon, which is at the button's right end.
    func place(over button: NSStatusBarButton) {
        guard let window = button.window else { return }
        var icon = button.convert(button.bounds, to: nil)
        icon.origin.x = icon.maxX - Self.width
        icon.size.width = Self.width
        setFrame(window.convertToScreen(icon), display: false)
        orderFrontRegardless()
    }
}
