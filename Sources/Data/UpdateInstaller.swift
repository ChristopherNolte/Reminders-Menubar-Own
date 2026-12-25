import CryptoKit
import Foundation
import Security

/// Checks that a downloaded update is genuine, and puts it in the place of the current app.
struct UpdateInstaller: Sendable {
    let publicKey: P256.Signing.PublicKey
    let currentApp: URL
    let currentBuild: Int

    func install(archive: Data, signature: Data) async throws {
        // The app's own signature is ad hoc, which anyone can make. Only this one proves the origin.
        guard
            let signature = try? P256.Signing.ECDSASignature(derRepresentation: signature),
            publicKey.isValidSignature(signature, for: archive)
        else { throw UpdateError.notGenuine }

        let files = FileManager.default
        // Also false for a copy that runs from the disk image, or that macOS runs from a hidden
        // read-only place because it was never moved out of Downloads.
        guard files.isWritableFile(atPath: currentApp.deletingLastPathComponent().path) else {
            throw UpdateError.wrongLocation
        }

        // On the same disk as the app, so that the swap below only renames.
        let folder = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: currentApp, create: true
        )
        defer { try? files.removeItem(at: folder) }
        let zip = folder.appending(path: GitHubReleases.archiveName)
        try archive.write(to: zip)
        let unpacked = folder.appending(path: "new")
        _ = try await CommandLineTool.run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
        let newApp = unpacked.appending(path: "RemindersMenuBar.app")
        try check(newApp)

        let oldApp = folder.appending(path: "old.app")
        do {
            try files.moveItem(at: currentApp, to: oldApp)
        } catch {
            throw UpdateError.replacingBlocked
        }
        do {
            try files.moveItem(at: newApp, to: currentApp)
        } catch {
            try files.moveItem(at: oldApp, to: currentApp)
            throw UpdateError.replacingBlocked
        }
    }

    private func check(_ app: URL) throws {
        let info = try? PropertyListSerialization.propertyList(
            from: Data(contentsOf: app.appending(path: "Contents/Info.plist")), format: nil
        ) as? [String: Any]
        // A genuine but older version could bring back a bug that was already fixed.
        guard let build = (info?["CFBundleVersion"] as? String).flatMap(Int.init), build > currentBuild else {
            throw UpdateError.notNewer
        }
        guard try satisfiesOwnRequirement(app) else { throw UpdateError.notGenuine }
    }

    /// macOS ties the Reminders permission to the app's designated requirement, so an update that
    /// doesn't meet it would lose the permission. This also finds damaged files.
    private func satisfiesOwnRequirement(_ app: URL) throws -> Bool {
        var ownCode: SecCode?
        var ownStaticCode: SecStaticCode?
        var requirement: SecRequirement?
        var newCode: SecStaticCode?
        guard
            SecCodeCopySelf([], &ownCode) == errSecSuccess, let ownCode,
            SecCodeCopyStaticCode(ownCode, [], &ownStaticCode) == errSecSuccess, let ownStaticCode,
            SecCodeCopyDesignatedRequirement(ownStaticCode, [], &requirement) == errSecSuccess, let requirement,
            SecStaticCodeCreateWithPath(app as CFURL, [], &newCode) == errSecSuccess, let newCode
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(newCode, flags, requirement) == errSecSuccess
    }
}

extension UpdateInstaller {
    /// Replaces the app that is running.
    static func forRunningApp() throws -> UpdateInstaller {
        guard let url = Bundle.main.url(forResource: "update-public-key", withExtension: "pem") else {
            throw UpdateError.notGenuine
        }
        return UpdateInstaller(
            publicKey: try P256.Signing.PublicKey(pemRepresentation: String(contentsOf: url, encoding: .utf8)),
            currentApp: Bundle.main.bundleURL,
            currentBuild: Bundle.main.build
        )
    }
}

extension Bundle {
    /// The version the user sees, such as 1.2.
    var version: String { infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    var build: Int { (infoDictionary?["CFBundleVersion"] as? String).flatMap(Int.init) ?? 0 }
}
