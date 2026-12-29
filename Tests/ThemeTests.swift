import SwiftUI
import XCTest
@testable import RemindersMenuBar

@MainActor
final class ThemeTests: XCTestCase {
    private var allThemes: [Theme] {
        ThemeStyle.allCases.flatMap { style in
            style.colors.flatMap { color in
                [false, true].map { Theme(style: style, color: color, isDark: $0) }
            }
        }
    }

    private let parchment = Theme(style: .artNouveau, color: .parchment, isDark: false)

    // MARK: Settings

    func testChoicesAreSavedAsTheyChange() throws {
        let defaults = try makeDefaults()
        let settings = ThemeSettings(defaults: defaults)
        XCTAssertEqual(settings.style, .clear)
        XCTAssertEqual(settings.color, .blue)
        XCTAssertEqual(settings.appearance, .auto)

        settings.style = .artNouveau
        XCTAssertEqual(settings.color, .parchment)
        settings.color = .iris
        settings.appearance = .dark

        let reopened = ThemeSettings(defaults: defaults)
        XCTAssertEqual(reopened.style, .artNouveau)
        XCTAssertEqual(reopened.color, .iris)
        XCTAssertEqual(reopened.appearance, .dark)
    }

    func testUnknownSavedChoiceFallsBackToTheDefault() throws {
        let defaults = try makeDefaults()
        defaults.set("bauhaus", forKey: "theme.style")
        XCTAssertEqual(ThemeSettings(defaults: defaults).style, .clear)
    }

    func testColorSurvivesSwitchingThroughClear() throws {
        let settings = ThemeSettings(defaults: try makeDefaults())
        settings.style = .classic
        settings.color = .sage
        settings.style = .clear
        XCTAssertEqual(settings.theme(isDark: false).palette, .clear(isDark: false))
        settings.style = .artNouveau
        XCTAssertEqual(settings.theme(isDark: false).palette, .palette(for: .sage, isDark: false))
    }

    func testOwnColorIsSavedAndSharedByEveryStyle() throws {
        let defaults = try makeDefaults()
        let settings = ThemeSettings(defaults: defaults)
        settings.color = .own
        settings.ownColor = RGBColor(hex: 0x7A1FA2)
        settings.style = .classic
        settings.color = .sage

        let reopened = ThemeSettings(defaults: defaults)
        XCTAssertEqual(reopened.color, .sage)
        reopened.color = .own
        XCTAssertEqual(reopened.theme(isDark: false).palette, .own(RGBColor(hex: 0x7A1FA2), isDark: false))
        reopened.style = .clear
        XCTAssertEqual(reopened.color, .own)
        XCTAssertEqual(reopened.theme(isDark: true).palette, .ownClear(RGBColor(hex: 0x7A1FA2), isDark: true))
    }

    private func makeDefaults() throws -> UserDefaults {
        let name = "ThemeTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    // MARK: Colors

    func testTextIsReadableInEveryTheme() {
        for theme in allThemes {
            let palette = theme.palette
            // Parchment light keeps the original art's softer tones.
            let isOriginal = theme.color == .parchment && !theme.isDark
            let label = "\(theme.style) \(theme.color) dark: \(theme.isDark)"
            XCTAssertGreaterThanOrEqual(palette.ink.contrast(with: palette.canvas), 4.5, label)
            XCTAssertGreaterThanOrEqual(palette.inkMuted.contrast(with: palette.canvas), isOriginal ? 4.4 : 4.5, label)
            XCTAssertGreaterThanOrEqual(palette.accent.contrast(with: palette.canvas), isOriginal ? 3 : 4.5, label)
        }
    }

    func testTextIsReadableWithAnyOwnColor() {
        for color in sampledColors.map(\.rgb) {
            for style in ThemeStyle.allCases {
                for isDark in [false, true] {
                    let palette = Theme(style: style, color: .own, ownColor: color, isDark: isDark).palette
                    let label = "\(color.hexText) in \(style) dark: \(isDark)"
                    // Clear's track is see-through, so it can't be measured.
                    let backgrounds = style == .clear ? [palette.canvas] : [palette.canvas, palette.track, palette.input]
                    for background in backgrounds {
                        XCTAssertGreaterThanOrEqual(palette.ink.contrast(with: background), 7, label)
                        XCTAssertGreaterThanOrEqual(palette.inkMuted.contrast(with: background), 4.5, label)
                        XCTAssertGreaterThanOrEqual(palette.inkFaint.contrast(with: background), 2.8, label)
                    }
                    XCTAssertGreaterThanOrEqual(palette.accent.contrast(with: palette.canvas), 4.5, label)
                    XCTAssertGreaterThanOrEqual(palette.danger.contrast(with: palette.canvas), 4.5, label)
                }
            }
        }
    }

    func testReadableOwnColorIsUsedExactly() {
        let navy = RGBColor(hex: 0x1F3A6E)
        XCTAssertEqual(ThemePalette.own(navy, isDark: false).accent, navy)
        XCTAssertEqual(ThemePalette.ownClear(navy, isDark: false).accent, navy)
    }

    func testPickerAndHexCodesKeepTheColor() {
        // As the app stores them: whole steps from 0 to 255, so no channel sits halfway between two codes.
        for color in sampledColors.compactMap({ RGBColor(hexText: $0.rgb.hexText) }) {
            let hsb = HSBColor(color)
            XCTAssertEqual(hsb.rgb.hexText, color.hexText)
            let slid = HSBColor(hue: hsb.hue, vividness: hsb.vividness ?? 1, lightness: hsb.lightness)
            XCTAssertEqual(slid.rgb.hexText, color.hexText)
            XCTAssertEqual(RGBColor(hexText: color.hexText)?.hexText, color.hexText)
        }
        XCTAssertEqual(RGBColor(hexText: " 2f5596"), RGBColor(hex: 0x2F5596))
        XCTAssertNil(RGBColor(hexText: "#2F559"))
        XCTAssertNil(RGBColor(hexText: "#+F5596"))
    }

    /// Evenly through the whole picker, including black, white and greys.
    private var sampledColors: [HSBColor] {
        stride(from: 0.0, to: 1, by: 1.0 / 12).flatMap { hue in
            [0, 0.25, 0.6, 1].flatMap { saturation in
                [0, 0.25, 0.5, 0.75, 1].map { HSBColor(hue: hue, saturation: saturation, brightness: $0) }
            }
        }
    }

    func testBadgesAreReadableInEveryTheme() {
        // The sample lists, plus blue, black, white and saturated yellow for the extremes.
        for hex: UInt32 in [0x34C759, 0xFFCC00, 0xFF2D55, 0xFF9500, 0x007AFF, 0x000000, 0xFFFFFF, 0xFFFF00] {
            for theme in allThemes {
                let badge = BadgeColors(listColor: RGBColor(hex: hex), theme: theme)
                XCTAssertGreaterThanOrEqual(
                    badge.text.contrast(with: badge.background), 4.5,
                    "\(String(hex, radix: 16)) in \(theme.style) \(theme.color) dark: \(theme.isDark)"
                )
            }
        }
    }

    func testPlannedHuesUseTheirTunedColorsInParchment() {
        let badge = BadgeColors(listColor: RGBColor(hex: 0x34C759), theme: parchment)
        XCTAssertEqual(badge.background, RGBColor(hex: 0xDCE6D2))
        XCTAssertEqual(badge.text, RGBColor(hex: 0x4F6041))
    }

    func testOnlyArtNouveauHasOrnament() {
        for theme in allThemes {
            XCTAssertEqual(theme.ornament != nil, theme.style == .artNouveau)
        }
    }

    // MARK: Artwork

    func testPathReadsLinesCurvesAndClosing() {
        let path = Path(svg: "M0 0 L10 0 C10 5 5 10 0 10 Z")
        XCTAssertEqual(path.boundingRect, CGRect(x: 0, y: 0, width: 10, height: 10))
        XCTAssertEqual(path.description.filter { $0 == "h" }.count, 1)
    }

    // MARK: Celebration

    func testCelebrationShowsAndThenClears() throws {
        for style in ThemeStyle.allCases {
            let theme = Theme(style: style, color: .parchment, isDark: false)
            XCTAssertGreaterThan(try paintedPixels(theme, time: 0.8), 200, style.name)
            XCTAssertEqual(try paintedPixels(theme, time: CelebrationFrame.duration), 0)
            XCTAssertGreaterThan(
                try paintedPixels(theme, time: 0.8), try paintedPixels(theme, time: 0.8, isCalm: true)
            )
        }
    }

    private func paintedPixels(_ theme: Theme, time: Double, isCalm: Bool = false) throws -> Int {
        let frame = CelebrationFrame(time: time, barHeight: 4, isCalm: isCalm)
            .frame(width: 300, height: 4)
            .padding(70)
            .environment(\.theme, theme)
        let image = try XCTUnwrap(ImageRenderer(content: frame).cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        var count = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
                count += 1
            }
        }
        return count
    }

    // MARK: Snapshots

    /// Writes a picture of every theme when SNAPSHOT_DIR is set, as the CI workflow does.
    func testSnapshots() async throws {
        guard let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else {
            throw XCTSkip("SNAPSHOT_DIR is not set")
        }
        let url = URL(filePath: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        let model = RemindersViewModel(dataSource: MockRemindersStore())
        await model.refresh()
        let settings = ThemeSettings(defaults: try makeDefaults())
        let entry = QuickAddEntry(model: model)
        entry.title = "Buy frames for the prints in 2h"

        let clock = TestClock()
        let pomodoro = PomodoroController(
            focus: FocusSwitcher(defaults: try makeDefaults(), runShortcuts: { _ in "" }),
            defaults: try makeDefaults(), now: { clock.now }
        )
        let reminderTimer = ReminderTimer(model: model, pomodoro: pomodoro, defaults: try makeDefaults())

        let latest = #"{"tag_name": "build-2", "name": "Version 1.1", "assets": [{"id": 1, "name": "RemindersMenuBar.zip"}, "#
            + #"{"id": 2, "name": "RemindersMenuBar.zip.sig"}]}"#
        let releases = GitHubReleases { request in
            (Data(latest.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }

        for screen in ["", "settings", "timer", "break", "one-reminder", "over-estimate", "new", "edit"] {
            model.isShowingSettings = screen == "settings"
            // The widest times, to show whether they fit.
            pomodoro.length = screen == "settings" ? PomodoroLength(focusMinutes: 180, breakMinutes: 60) : .standard
            let updater = Updater(build: 1, releases: releases)
            await updater.check()
            model.newTitle = screen == "new" ? "Buy archival ink in 1h 30m" : ""
            if screen == "edit" { model.toggleEdit(of: model.items[0]) }
            if screen == "timer" {
                pomodoro.startOrPause()
                clock.now += 25 * 60
                pomodoro.advance()
                pomodoro.end()
                pomodoro.startOrPause()
                clock.now += 9 * 60 + 18
                pomodoro.advance()
            }
            if screen == "break" {
                clock.now += 17 * 60
                pomodoro.advance()
            }
            reminderTimer.mode = ["one-reminder", "over-estimate"].contains(screen) ? .reminder : .list
            if screen == "one-reminder" {
                pomodoro.end()
                reminderTimer.choose(model.items[1])
                reminderTimer.estimate = 3
                for minutes in [25.0, 5, 10] {
                    clock.now += minutes * 60
                    pomodoro.advance()
                }
            }
            if screen == "over-estimate" { reminderTimer.estimate = 1 }
            for theme in allThemes {
                settings.style = theme.style
                settings.color = theme.color
                let name = [
                    "\(theme.style)", theme.color == .blue ? nil : "\(theme.color)",
                    theme.isDark ? "dark" : "light", screen.isEmpty ? nil : screen,
                ].compactMap { $0 }.joined(separator: "-")
                let data = try snapshot(
                    PopoverRootView(
                        model: model, themeSettings: settings, pomodoro: pomodoro, reminderTimer: reminderTimer,
                        updater: updater
                    ),
                    isDark: theme.isDark
                )
                try data.write(to: url.appending(path: "\(name).png"))
                if screen == "settings", theme.color == .own {
                    let picker = ColorSettings(settings: settings, isPicking: true)
                        .padding(20)
                        .background(theme.surface.color)
                        .environment(\.theme, theme)
                    try snapshot(picker, size: CGSize(width: 440, height: 290), isDark: theme.isDark)
                        .write(to: url.appending(path: "\(name)-picker.png"))
                }
                guard screen.isEmpty else { continue }
                let quickAdd = try snapshot(
                    QuickAddWindowView(entry: entry, themeSettings: settings, onSubmit: {}),
                    size: QuickAddWindowView.size(for: theme.style), isDark: theme.isDark
                )
                try quickAdd.write(to: url.appending(path: "\(name)-quick-add.png"))
                let messages: [(String, PomodoroMessage)] = [
                    ("focus-over", .focusOver(breakMinutes: 5, finishedToday: 3)), ("break-over", .breakOver(nextFocusMinutes: 25)),
                    ("waiting", .breakOver(nextFocusMinutes: nil)),
                    ("reminder", .focusOver(breakMinutes: 5, finishedToday: 3, reminder: model.items[3].title)),
                ]
                for (message, content) in messages {
                    let card = try snapshot(
                        PomodoroCard(message: content, themeSettings: settings, onOpen: {}, onClose: {}, onDone: {}),
                        size: PomodoroCard.size(for: theme.style, message: content), isDark: theme.isDark
                    )
                    try card.write(to: url.appending(path: "\(name)-card-\(message).png"))
                }
            }
        }
    }

    private func snapshot(_ view: some View, size: CGSize = PopoverRootView.size, isDark: Bool) throws -> Data {
        let frame = CGRect(origin: .zero, size: size)
        // Clear is translucent, so stand in for the popover's material.
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.contentView = host
        host.frame = frame
        // One turn of the run loop lets SwiftUI lay out and draw.
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}
