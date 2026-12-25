import AppKit
import SwiftUI

/// Opens the quick add window with the global shortcut, over whatever app is in front.
@MainActor
final class QuickAddController: NSObject, NSWindowDelegate {
    let entry: QuickAddEntry
    private(set) var panel: QuickAddPanel?
    private let model: RemindersViewModel
    private let themeSettings: ThemeSettings
    private var settings: QuickAddSettings { model.quickAddSettings }

    init(model: RemindersViewModel, themeSettings: ThemeSettings) {
        self.model = model
        self.themeSettings = themeSettings
        entry = QuickAddEntry(model: model)
    }

    /// Registers the shortcut, and again whenever the user changes it.
    func startListening() {
        GlobalHotKey.shared.onPress = { [weak self] in self?.toggle() }
        trackShortcut()
    }

    private func trackShortcut() {
        let shortcut = withObservationTracking {
            settings.isRecordingShortcut ? nil : settings.shortcut
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.trackShortcut() }
        }
        settings.isShortcutRefused = !GlobalHotKey.shared.register(shortcut)
    }

    func toggle() {
        if panel == nil { show() } else { close() }
    }

    func show() {
        guard panel == nil else { return }
        // Picks up new lists, and clears the message of an earlier failure.
        Task { await model.refresh() }

        let size = QuickAddWindowView.size(for: themeSettings.style)
        let panel = QuickAddPanel(size: size, content: QuickAddWindowView(
            entry: entry, themeSettings: themeSettings, onSubmit: { [weak self] in self?.submit() }
        ))
        panel.appearance = themeSettings.appearance.appKitAppearance
        panel.delegate = self
        panel.onCancel = { [weak self] in
            self?.entry.clear()
            self?.close()
        }
        panel.onMoveChoice = { [entry] in entry.moveChoice(by: $0) }
        panel.setFrameOrigin(Self.origin(for: size))
        self.panel = panel
        // Takes the keyboard without bringing the app forward, so the app in front stays there.
        panel.makeKeyAndOrderFront(nil)
        panel.focusTextField()
    }

    func close() {
        // Cleared first, because closing the key window reports back through windowDidResignKey.
        let closing = panel
        panel = nil
        closing?.close()
    }

    /// A click elsewhere closes the window, but what was typed is there again next time.
    func windowDidResignKey(_ notification: Notification) { close() }

    private func submit() {
        guard !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let submittedPanel = panel
        Task {
            // The window may have been closed and opened again meanwhile.
            if await entry.submit(), panel === submittedPanel { close() }
        }
    }

    /// In the upper part of the screen that has the pointer.
    private static func origin(for size: CGSize) -> CGPoint {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? .main
        let area = screen?.visibleFrame ?? .zero
        return CGPoint(x: area.midX - size.width / 2, y: area.maxY - area.height * 0.25 - size.height)
    }
}

/// A floating window without a title bar that can take the keyboard while another app is active.
final class QuickAddPanel: NSPanel {
    var onCancel: (() -> Void)?
    var onMoveChoice: ((Int) -> Void)?

    private static let cornerRadius = 14.0

    init(size: CGSize, content: some View) {
        super.init(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        title = "Quick Add"
        isReleasedWhenClosed = false
        // Panels hide while their app is inactive, which is when this one is needed.
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true

        // Clear is translucent. The other styles cover this.
        let material = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        material.material = .popover
        material.state = .active
        material.maskImage = Self.roundedMask
        let host = NSHostingView(rootView: content.clipShape(.rect(cornerRadius: Self.cornerRadius)))
        host.sizingOptions = []
        host.frame = material.bounds
        host.autoresizingMask = [.width, .height]
        material.addSubview(host)
        contentView = material
    }

    override var canBecomeKey: Bool { true }

    /// SwiftUI's own focus state isn't reliable while the app is inactive.
    func focusTextField() {
        contentView?.layoutSubtreeIfNeeded()
        func field(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap(field(in:)).first
        }
        if let field = contentView.flatMap(field(in:)) { makeFirstResponder(field) }
    }

    /// The text field would otherwise use these keys itself.
    override func sendEvent(_ event: NSEvent) {
        let isPlain = event.type == .keyDown
            && event.modifierFlags.isDisjoint(with: [.control, .option, .shift, .command])
        // Input methods, such as the one for Japanese, need the same keys while composing.
        let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() == true
        if isPlain, !isComposing {
            if event.specialKey == .upArrow {
                onMoveChoice?(-1)
                return
            }
            if event.specialKey == .downArrow {
                onMoveChoice?(1)
                return
            }
            if event.charactersIgnoringModifiers == "\u{1B}" {
                onCancel?()
                return
            }
        }
        super.sendEvent(event)
    }

    /// Rounds the material, and with it the window's shadow. The middle stretches.
    private static var roundedMask: NSImage {
        let side = 2 * cornerRadius + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(
            top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius
        )
        image.resizingMode = .stretch
        return image
    }
}
