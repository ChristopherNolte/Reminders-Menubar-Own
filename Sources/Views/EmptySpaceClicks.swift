import AppKit
import SwiftUI

extension View {
    /// Runs `action` after a click that hits no control, and takes the keyboard from any text field.
    /// A click that only closes a menu or calendar open on top does not count.
    func onEmptySpaceClick(perform action: @escaping () -> Void) -> some View {
        modifier(EmptySpaceClick(action: action))
    }

    /// Keeps clicks between the controls of this view from counting as empty space.
    func blocksEmptySpaceClicks() -> some View {
        contentShape(.rect).onTapGesture {}
    }
}

private struct EmptySpaceClick: ViewModifier {
    let action: () -> Void
    @State private var clicks = ClickTracker()

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .onTapGesture {
                guard let click = clicks.latest, !click.isOnControl else { return }
                // Also closes the calendar, which is open only while its date field has the keyboard.
                click.window?.makeFirstResponder(nil)
                if !click.closesCalendar, click.time > clicks.menuClosedTime { action() }
            }
            .onAppear { clicks.start() }
            .onDisappear { clicks.stop() }
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
                clicks.menuClosedTime = ProcessInfo.processInfo.systemUptime
            }
    }
}

/// Looks at each click before it reaches a view, because by the time SwiftUI reports it, it has
/// already closed the calendar.
@MainActor
private final class ClickTracker {
    struct Click {
        let window: NSWindow?
        let time: TimeInterval
        let isOnControl: Bool
        let closesCalendar: Bool

        @MainActor
        init(_ event: NSEvent) {
            window = event.window
            time = event.timestamp
            let content = event.window?.contentView
            let point = content?.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
            let target = content?.hitTest(point)
            // AppKit's own controls and text don't stop SwiftUI's gesture.
            isOnControl = target is NSControl || target is NSText
            let field = event.window?.firstResponder as? NSDatePicker
            closesCalendar = field?.datePickerElements.contains(.yearMonthDay) == true
                && event.window?.childWindows?.contains(where: \.isVisible) == true
        }
    }

    private(set) var latest: Click?
    /// A click that closes a menu happened before this.
    var menuClosedTime: TimeInterval = 0
    private var monitor: Any?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.latest = Click(event)
            return event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
