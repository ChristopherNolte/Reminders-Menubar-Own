import AppKit
import SwiftUI

/// Owns the menu bar item: left click toggles the popover, right click opens a small menu.
@MainActor
final class StatusBarController: NSObject {
    private let model: RemindersViewModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let contextMenu = NSMenu()

    init(model: RemindersViewModel) {
        self.model = model
        super.init()
        configurePopover()
        configureContextMenu()
        configureStatusItem()
    }

    private func configurePopover() {
        popover.behavior = .transient
        // The parchment palette is light only, so don't follow the system's dark mode.
        popover.appearance = NSAppearance(named: .aqua)
        popover.contentSize = PopoverRootView.size
        popover.contentViewController = NSHostingController(rootView: PopoverRootView(model: model))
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
