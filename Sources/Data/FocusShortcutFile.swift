import AppKit

/// Makes the two shortcuts that switch Do Not Disturb, so that the user only has to click Add Shortcut.
enum FocusShortcutFile {
    typealias Opener = @MainActor (_ name: String) async throws -> Void

    /// Shortcuts opens only signed files. This Mac signs them itself, which needs an iCloud account.
    @MainActor
    static func signAndOpen(_ name: String) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "FocusShortcuts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The file's name becomes the shortcut's name.
        let signed = folder.appending(path: "\(name).shortcut")
        let unsigned = folder.appending(path: "unsigned.shortcut")
        try contents(turnsOn: name == FocusSwitcher.onShortcut).write(to: unsigned)

        _ = try await ShortcutsCommand.run(
            ["sign", "--mode", "people-who-know-me", "--input", unsigned.path(percentEncoded: false),
             "--output", signed.path(percentEncoded: false)]
        )
        try FileManager.default.removeItem(at: unsigned)
        _ = try await NSWorkspace.shared.open(
            [signed], withApplicationAt: URL(filePath: "/System/Applications/Shortcuts.app"),
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    /// One Set Focus action. Leaving out `Enabled` turns the Focus off.
    static func contents(turnsOn: Bool) throws -> Data {
        var parameters: [String: Any] = [
            "FocusModes": [
                "DisplayString": "Do Not Disturb", "Identifier": "com.apple.donotdisturb.mode.default",
            ],
        ]
        if turnsOn { parameters["Enabled"] = 1 }
        let shortcut: [String: Any] = [
            "WFWorkflowClientVersion": "3036.0.4",
            "WFWorkflowMinimumClientVersion": 900,
            "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowImportQuestions": [Any](),
            "WFWorkflowInputContentItemClasses": [Any](),
            "WFWorkflowOutputContentItemClasses": [Any](),
            "WFWorkflowTypes": [Any](),
            "WFWorkflowIcon": ["WFWorkflowIconGlyphNumber": 59446, "WFWorkflowIconStartColor": 1_440_408_063],
            "WFWorkflowActions": [
                [
                    "WFWorkflowActionIdentifier": "is.workflow.actions.dnd.set",
                    "WFWorkflowActionParameters": parameters,
                ],
            ],
        ]
        return try PropertyListSerialization.data(fromPropertyList: shortcut, format: .binary, options: 0)
    }
}
