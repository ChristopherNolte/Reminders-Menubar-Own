import AppKit
import SwiftUI

/// Owns the menu bar item: left click toggles the popover, right click opens a small menu.
@MainActor
final class StatusBarController: NSObject {
    private let model: RemindersViewModel
    private let themeSettings: ThemeSettings
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let contextMenu = NSMenu()
    private var systemAppearanceObservation: NSKeyValueObservation?

    init(model: RemindersViewModel, themeSettings: ThemeSettings) {
        self.model = model
        self.themeSettings = themeSettings
        super.init()
        configurePopover()
        configureContextMenu()
        configureStatusItem()
        followAppearance()
    }

    private func configurePopover() {
        popover.behavior = .transient
        // Lets the theme's background run into the arrow.
        popover.hasFullSizeContent = true
        let content = NSHostingController(rootView: PopoverRootView(model: model, themeSettings: themeSettings))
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

    private func configureContextMenu() {
        let refresh = NSMenuItem(title: "Refresh", action: #selector(refresh), keyEquivalent: "r")
        refresh.target = self
        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        contextMenu.items = [refresh, .separator(), quit]
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        // Stands in for the custom botanical bell.
        button.image = NSImage(systemSymbolName: "bell", accessibilityDescription: "Reminders")
        button.target = self
        button.action = #selector(statusItemClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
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
        // A permanently assigned menu would also take over left clicks, so attach it
        // only while it is open.
        statusItem.menu = contextMenu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem.button else { return }
        refresh()
        // Without activation the popover's text field can't take keyboard focus.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    @objc private func refresh() {
        Task { await model.refresh() }
    }
}
