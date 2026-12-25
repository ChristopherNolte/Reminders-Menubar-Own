import XCTest

/// The tests run inside the app, so `Bundle.main` is the app itself.
final class AppNameTests: XCTestCase {
    func testFinderShowsTheNameWithSpaces() {
        let shown = FileManager.default.displayName(atPath: Bundle.main.bundlePath)
        // Finder can be set to show the file extension.
        XCTAssertEqual(shown.replacing(/\.app$/, with: ""), "Reminders Menu Bar")
    }

    func testFileKeepsTheNameOlderVersionsLookFor() {
        XCTAssertEqual(Bundle.main.bundleURL.lastPathComponent, "RemindersMenuBar.app")
    }
}
