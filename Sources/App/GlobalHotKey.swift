import Carbon.HIToolbox

/// A keyboard shortcut that works while any app is in front.
///
/// Carbon is old, but it is the only way that needs no permission. Watching the keyboard with
/// NSEvent or an event tap needs Accessibility or Input Monitoring.
@MainActor
final class GlobalHotKey {
    /// The app needs only one, and the Carbon callback can't carry a reference safely.
    static let shared = GlobalHotKey()

    var onPress: (() -> Void)?
    private var registration: EventHotKeyRef?
    private var isHandlerInstalled = false

    private init() {}

    /// Replaces the current shortcut. Nil only removes it. Returns false if macOS refuses the new one.
    @discardableResult
    func register(_ shortcut: KeyCombination?) -> Bool {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        guard let shortcut else { return true }
        installHandler()
        // "RMBQ". Any code that is unique within the app will do.
        let id = EventHotKeyID(signature: 0x524D_4251, id: 1)
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.carbonModifiers, id, GetEventDispatcherTarget(), 0, &registration
        )
        return status == noErr
    }

    private func installHandler() {
        guard !isHandlerInstalled else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
            // Carbon delivers events on the main thread.
            MainActor.assumeIsolated { GlobalHotKey.shared.onPress?() }
            return noErr
        }, 1, &pressed, nil, nil)
        isHandlerInstalled = status == noErr
    }
}
