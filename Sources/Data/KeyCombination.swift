import AppKit
import Carbon.HIToolbox

/// A key pressed together with modifier keys, such as ⌃⌥R.
struct KeyCombination: Codable, Hashable, Sendable {
    /// The key's position on the keyboard, which is what macOS registers.
    let keyCode: UInt32
    /// `NSEvent.ModifierFlags`, limited to ⌃⌥⇧⌘.
    let modifiers: UInt
    /// The key's name in the keyboard layout it was recorded with.
    let keyName: String

    static let quickAddDefault = KeyCombination(
        keyCode: UInt32(kVK_ANSI_R), modifiers: [.control, .option], keyName: "R"
    )

    init(keyCode: UInt32, modifiers: NSEvent.ModifierFlags, keyName: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection([.control, .option, .shift, .command]).rawValue
        self.keyName = keyName
    }

    /// Reads a key press.
    init(_ event: NSEvent) {
        self.init(
            keyCode: UInt32(event.keyCode), modifiers: event.modifierFlags,
            keyName: Self.name(of: Int(event.keyCode), characters: event.characters(byApplyingModifiers: []) ?? "")
        )
    }

    private var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    /// A shortcut takes its keys away from every app, so a single ⌘, ⌃ or ⇧ isn't enough:
    /// ⌘C, for example, would stop copying everywhere.
    var isUsableEverywhere: Bool {
        let count = [NSEvent.ModifierFlags.control, .option, .shift, .command].count { flags.contains($0) }
        return count >= 2 || flags == .option
    }

    /// "⌃⌥R", in the order macOS menus use.
    var label: String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + keyName
    }

    /// The modifiers as RegisterEventHotKey expects them.
    var carbonModifiers: UInt32 {
        let masks: [(NSEvent.ModifierFlags, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        return masks.filter { flags.contains($0.0) }.reduce(0) { $0 | UInt32($1.1) }
    }

    private static func name(of keyCode: Int, characters: String) -> String {
        switch keyCode {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default: break
        }
        guard let scalar = characters.unicodeScalars.first else { return "Key \(keyCode)" }
        // AppKit gives the function keys private characters, starting with F1.
        let functionKey = Int(scalar.value) - NSF1FunctionKey
        if (0..<35).contains(functionKey) { return "F\(functionKey + 1)" }
        let isPrintable = scalar.value > 0x20 && scalar.value != 0x7F && !(0xF700...0xF8FF).contains(scalar.value)
        return isPrintable ? characters.uppercased() : "Key \(keyCode)"
    }
}
