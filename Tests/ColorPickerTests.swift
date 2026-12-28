import AppKit
import SwiftUI
import XCTest
@testable import RemindersMenuBar

/// Real clicks, drags and typing in the open color picker.
@MainActor
final class ColorPickerTests: XCTestCase {
    private var window: NSWindow!
    private var settings: ThemeSettings!
    private var defaultsName = ""

    private let size = CGSize(width: 440, height: 300)
    /// The margins below, then the row of swatches and the gap under it.
    private let shades = CGRect(x: 20, y: 54, width: 400, height: 120)
    /// A gap below the shades.
    private let hues = CGRect(x: 20, y: 184, width: 400, height: 12)
    /// Between the moon and the sun.
    private let lightness = CGRect(x: 42, y: 206, width: 356, height: 12)

    override func setUp() async throws {
        defaultsName = "ColorPickerTests.\(UUID().uuidString)"
        settings = ThemeSettings(defaults: try XCTUnwrap(UserDefaults(suiteName: defaultsName)))
        settings.color = .own
        // Takes the keyboard while the app is inactive, as it is in tests.
        window = NSPanel(
            contentRect: CGRect(origin: CGPoint(x: 200, y: 200), size: size),
            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        // Scrolls, as in Settings.
        window.contentView = NSHostingView(rootView: ScrollView {
            ColorSettings(settings: settings, isPicking: true).padding(20)
        }.frame(width: size.width, height: size.height))
        window.hidesOnDeactivate = false
        window.makeKeyAndOrderFront(nil)
        try await wait(0.4)
    }

    override func tearDown() async throws {
        window.close()
        UserDefaults.standard.removePersistentDomain(forName: defaultsName)
    }

    func testClickingAndDraggingPicksAColor() async throws {
        let hue = HSBColor(settings.ownColor).hue
        try await drag([point(0.5, 0.5, in: shades)])
        check(HSBColor(hue: hue, saturation: 0.5, brightness: 0.5))

        try await drag([point(0.5, 0.5, in: shades), point(0.6, 0.4, in: shades), point(0.75, 0.25, in: shades)])
        check(HSBColor(hue: hue, saturation: 0.75, brightness: 0.75))

        try await drag([point(0.5, 0.5, in: hues)])
        check(HSBColor(hue: 0.5, saturation: 0.75, brightness: 0.75))

        // Past the corner stays at black, which must not lose the hue.
        try await drag([point(0.5, 0.5, in: shades), point(0.5, 1.2, in: shades)])
        XCTAssertEqual(settings.ownColor.hexText, "#000000")
        try await drag([point(0.99, 0.01, in: shades)])
        check(HSBColor(hue: 0.5, saturation: 1, brightness: 1))

        let saved = ThemeSettings(defaults: try XCTUnwrap(UserDefaults(suiteName: defaultsName)))
        XCTAssertEqual(saved.ownColor.hexText, settings.ownColor.hexText)
    }

    func testSlidingFromDarkToLightKeepsTheColor() async throws {
        settings.ownColor = .defaultOwn
        let start = HSBColor(settings.ownColor)
        let vividness = try XCTUnwrap(start.vividness)
        try await drag([point(0.5, 0.5, in: lightness), point(0.8, 0.5, in: lightness)])
        check(HSBColor(hue: start.hue, vividness: vividness, lightness: 0.8))

        // Letting go at white or black and sliding back brings back the same color.
        for (end, hex) in [(1.1, "#FFFFFF"), (-0.1, "#000000")] {
            try await drag([point(0.5, 0.5, in: lightness), point(end, 0.5, in: lightness)])
            XCTAssertEqual(settings.ownColor.hexText, hex)
            try await drag([point(0.3, 0.5, in: lightness)])
            check(HSBColor(hue: start.hue, vividness: vividness, lightness: 0.3))
        }
    }

    func testTypingAHexCode() async throws {
        let field = try XCTUnwrap(textField(in: window.contentView))
        XCTAssertEqual(field.stringValue, settings.ownColor.hexText)
        let frame = field.convert(field.bounds, to: nil)
        try await drag([CGPoint(x: frame.midX, y: frame.midY)])
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)

        editor.selectAll(nil)
        editor.insertText("#ff80", replacementRange: editor.selectedRange())
        try await wait(0.2)
        XCTAssertEqual(settings.ownColor, .defaultOwn, "Unfinished codes wait")
        editor.insertText("00", replacementRange: editor.selectedRange())
        try await wait(0.2)
        XCTAssertEqual(settings.ownColor.hexText, "#FF8000")
        XCTAssertEqual(editor.string, "#ff8000", "Typing isn't rewritten")

        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await wait(0.3)
        XCTAssertEqual(field.stringValue, "#FF8000")
    }

    // MARK: Helpers

    private func check(_ expected: HSBColor, line: UInt = #line) {
        let (picked, wanted) = (settings.ownColor, expected.rgb)
        for channel in [\RemindersMenuBar.RGBColor.red, \.green, \.blue] {
            XCTAssertEqual(picked[keyPath: channel], wanted[keyPath: channel], accuracy: 0.03, line: line)
        }
    }

    /// From fractions of an area measured from the top, to the window's coordinates from the bottom.
    private func point(_ x: Double, _ y: Double, in area: CGRect) -> CGPoint {
        CGPoint(x: area.minX + x * area.width, y: size.height - (area.minY + y * area.height))
    }

    private func textField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap { self.textField(in: $0) }.first
    }

    /// Presses at the first point, moves through the rest and lets go. One point is a click.
    private func drag(_ points: [CGPoint]) async throws {
        try send(.leftMouseDown, at: points[0])
        for point in points.dropFirst() { try send(.leftMouseDragged, at: point) }
        try send(.leftMouseUp, at: points[points.count - 1])
        try await wait(0.3)
    }

    private func send(_ type: NSEvent.EventType, at point: CGPoint) throws {
        NSApp.postEvent(try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        )), atStart: false)
    }

    private func wait(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }
}
