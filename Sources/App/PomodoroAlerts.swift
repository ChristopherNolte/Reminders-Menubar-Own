import AppKit
import SwiftUI

/// Tells the user that a session has started or that a session or a break is over.
///
/// The app shows its own card instead of a macOS notification. Do Not Disturb would silence that at the
/// start, and at the end it would disappear after five seconds, which is easy to miss.
@MainActor
final class PomodoroAlerts {
    /// Called when the user clicks the card.
    var onOpen: () -> Void = {}
    /// Where the open popover is, so the card doesn't cover it.
    var popoverFrame: () -> CGRect? = { nil }

    private(set) var panel: FloatingPanel?
    private let themeSettings: ThemeSettings
    private let startDuration: Duration
    private var closeTask: Task<Void, Never>?

    init(themeSettings: ThemeSettings, startDuration: Duration = .seconds(5)) {
        self.themeSettings = themeSettings
        self.startDuration = startDuration
    }

    func announceStart(focusMinutes: Int) {
        show(.started(focusMinutes: focusMinutes))
        closeTask = Task { [weak self, startDuration] in
            try? await Task.sleep(for: startDuration)
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    /// Stays until the user closes it or the timer moves on.
    func announceEnd(of phase: PomodoroPhase, breakMinutes: Int, finishedToday: Int) {
        SoundPlayer().play(.timerEnd)
        show(phase == .focus ? .focusOver(breakMinutes: breakMinutes, finishedToday: finishedToday) : .breakOver)
    }

    func close() {
        closeTask?.cancel()
        panel?.close()
        panel = nil
    }

    private func show(_ message: PomodoroMessage) {
        close()
        let size = PomodoroCard.size(for: themeSettings.style)
        let panel = FloatingPanel(title: "Pomodoro", size: size, content: PomodoroCard(
            message: message, themeSettings: themeSettings,
            onOpen: { [weak self] in
                self?.close()
                self?.onOpen()
            },
            onClose: { [weak self] in self?.close() }
        ))
        panel.appearance = themeSettings.appearance.appKitAppearance
        // Over full-screen apps too.
        panel.level = .statusBar
        let area = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrameOrigin(Self.origin(for: size, in: area, avoiding: popoverFrame()))
        self.panel = panel
        panel.orderFrontRegardless()
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: "\(message.title). \(message.detail)",
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    /// In the top right corner, or to the left of the popover if that is in the way.
    static func origin(for size: CGSize, in area: CGRect, avoiding popover: CGRect?) -> CGPoint {
        let margin = 12.0
        let corner = CGPoint(x: area.maxX - size.width - margin, y: area.maxY - size.height - margin)
        guard let popover, popover.intersects(CGRect(origin: corner, size: size)) else { return corner }
        return CGPoint(x: max(area.minX + margin, popover.minX - size.width - margin), y: corner.y)
    }
}
