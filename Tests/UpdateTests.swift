import CryptoKit
import XCTest
@testable import RemindersMenuBar

@MainActor
final class UpdateTests: XCTestCase {
    private nonisolated static func response(_ body: String, status: Int = 200, url: URL) -> (Data, URLResponse) {
        (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    /// Answers like GitHub, with a release whose downloads are the texts "archive" and "signature".
    private func releases(tag: String = "build-12", status: Int = 200) -> GitHubReleases {
        GitHubReleases { request in
            let url = request.url!
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
            switch url.lastPathComponent {
            case "latest":
                return Self.response("""
                    {"tag_name": "\(tag)", "assets": [{"id": 5, "name": "RemindersMenuBar.dmg"},
                    {"id": 7, "name": "RemindersMenuBar.zip"}, {"id": 8, "name": "RemindersMenuBar.zip.sig"}]}
                    """, status: status, url: url)
            case "7": return Self.response("archive", url: url)
            case "8": return Self.response("signature", url: url)
            default: return Self.response("", status: 404, url: url)
            }
        }
    }

    // MARK: Looking for updates

    func testFindsAndInstallsANewerVersion() async {
        var installed: [String] = []
        let updater = Updater(build: 11, releases: releases(), readKey: { "secret" }, install: { archive, signature in
            installed = [archive, signature].map { String(decoding: $0, as: UTF8.self) }
        })
        var restarts = 0
        updater.onInstalled = { restarts += 1 }

        await updater.check()
        XCTAssertEqual(updater.state, .available(AppRelease(build: 12, archiveID: 7, signatureID: 8)))
        XCTAssertEqual(restarts, 0)

        await updater.installUpdate()
        XCTAssertEqual(installed, ["archive", "signature"])
        XCTAssertEqual(restarts, 1)
    }

    func testSameOrOlderVersionIsUpToDate() async {
        for build in [12, 13] {
            let updater = Updater(build: build, releases: releases(), readKey: { "secret" })
            await updater.check()
            XCTAssertEqual(updater.state, .upToDate)
        }
    }

    func testAsksForAKeyWhenThereIsNoneOrItStopsWorking() async {
        var key: String?
        let missing = Updater(build: 1, releases: releases(), readKey: { key }, saveKey: { key = $0 })
        await missing.check()
        XCTAssertTrue(missing.needsKey)
        XCTAssertEqual(missing.state, .idle)

        await missing.connect(key: "secret")
        XCTAssertFalse(missing.needsKey)
        XCTAssertEqual(missing.state, .available(AppRelease(build: 12, archiveID: 7, signatureID: 8)))

        for (status, needsKey) in [(401, true), (404, true), (500, false)] {
            let updater = Updater(build: 1, releases: releases(status: status), readKey: { "secret" })
            await updater.check()
            XCTAssertEqual(updater.needsKey, needsKey, "\(status)")
            guard case .failed = updater.state else { return XCTFail("\(status): \(updater.state)") }
        }
    }

    func testFailedInstallDoesNotRestart() async {
        let updater = Updater(build: 1, releases: releases(), readKey: { "secret" }, install: { _, _ in
            throw UpdateError.notGenuine
        })
        updater.onInstalled = { XCTFail("Restarted") }
        await updater.check()
        await updater.installUpdate()
        XCTAssertEqual(updater.state, .failed(UpdateError.notGenuine.localizedDescription))
    }

    func testRedirectToAnotherServerDropsTheKey() {
        var request = URLRequest(url: URL(string: "https://storage.example.com/file")!)
        request.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        let github = URL(string: "https://api.github.com/file")
        XCTAssertNil(RedirectGuard.redirected(request, from: github).value(forHTTPHeaderField: "Authorization"))
        XCTAssertNotNil(RedirectGuard.redirected(request, from: request.url).value(forHTTPHeaderField: "Authorization"))
    }

    // MARK: Access key

    func testKeyIsKeptInTheKeychain() async throws {
        let service = "UpdateTests.\(UUID().uuidString)"
        addTeardownBlock {
            _ = try? await CommandLineTool.run("/usr/bin/security", ["delete-generic-password", "-s", service])
        }
        let store = UpdateAccessKey(service: service)
        let empty = await store.read()
        XCTAssertNil(empty)
        for key in ["github_pat_11ABCDEFG0123456789", "github_pat_22ABCDEFG0123456789"] {
            try await store.save(" \(key)\n")
            let saved = await store.read()
            XCTAssertEqual(saved, key)
        }
        do {
            try await store.save("github_pat_11ABCDEFG0123 -x; delete")
            XCTFail("Accepted a malformed key")
        } catch {
            XCTAssertEqual(error as? UpdateError, .malformedKey)
        }
    }

    // MARK: Installing

    private let privateKey = P256.Signing.PrivateKey()

    func testInstallsAGenuineNewerVersion() async throws {
        let app = try await makeApp(build: 1)
        try await install(try await makeApp(build: 2), over: app)
        XCTAssertEqual(try build(of: app), "2")
    }

    func testRefusesAnythingElse() async throws {
        let app = try await makeApp(build: 2)
        try await assertRefused(try await makeApp(build: 3), over: app, .notGenuine, signedBy: P256.Signing.PrivateKey())
        try await assertRefused(try await makeApp(build: 2), over: app, .notNewer)
        try await assertRefused(try await makeApp(build: 3, identifier: "com.example.other"), over: app, .notGenuine)

        let damaged = try await makeApp(build: 3)
        try Data("changed".utf8).write(to: damaged.appending(path: "Contents/Resources/file"))
        try await assertRefused(damaged, over: app, .notGenuine)
    }

    func testRefusesToUpdateInAReadOnlyPlace() async throws {
        let app = try await makeApp(build: 1)
        let folder = app.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        try await assertRefused(try await makeApp(build: 2), over: app, .wrongLocation)
    }

    func testBundledPublicKeyIsReadable() throws {
        XCTAssertNoThrow(try UpdateInstaller.forRunningApp())
    }

    private func assertRefused(
        _ update: URL, over app: URL, _ expected: UpdateError, signedBy key: P256.Signing.PrivateKey? = nil,
        line: UInt = #line
    ) async throws {
        let before = try build(of: app)
        do {
            try await install(update, over: app, signedBy: key)
            XCTFail("Installed", line: line)
        } catch {
            XCTAssertEqual(error as? UpdateError, expected, line: line)
        }
        XCTAssertEqual(try build(of: app), before, line: line)
    }

    private func install(_ update: URL, over app: URL, signedBy key: P256.Signing.PrivateKey? = nil) async throws {
        let zip = update.deletingLastPathComponent().appending(path: "update.zip")
        _ = try await CommandLineTool.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", update.path, zip.path])
        let archive = try Data(contentsOf: zip)
        let signature = try (key ?? privateKey).signature(for: archive).derRepresentation
        let installer = UpdateInstaller(
            publicKey: privateKey.publicKey, currentApp: app, currentBuild: try XCTUnwrap(Int(build(of: app)))
        )
        try await installer.install(archive: archive, signature: signature)
    }

    private func build(of app: URL) throws -> String {
        let info = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: app.appending(path: "Contents/Info.plist")), format: nil
        )
        return try XCTUnwrap((info as? [String: Any])?["CFBundleVersion"] as? String)
    }

    /// A minimal signed app in a folder of its own.
    private func makeApp(
        build: Int, identifier: String = "com.christophernolte.RemindersMenuBar"
    ) async throws -> URL {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "UpdateTests-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appending(path: "RemindersMenuBar.app")
        let contents = app.appending(path: "Contents")
        for name in ["MacOS", "Resources"] {
            try files.createDirectory(at: contents.appending(path: name), withIntermediateDirectories: true)
        }
        try files.copyItem(atPath: "/usr/bin/true", toPath: contents.appending(path: "MacOS/RemindersMenuBar").path)
        try Data("original".utf8).write(to: contents.appending(path: "Resources/file"))
        let info = [
            "CFBundleExecutable": "RemindersMenuBar", "CFBundleIdentifier": identifier,
            "CFBundlePackageType": "APPL", "CFBundleVersion": String(build),
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        _ = try await CommandLineTool.run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        return app
    }
}
