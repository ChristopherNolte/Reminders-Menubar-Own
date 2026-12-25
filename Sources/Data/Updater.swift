import Foundation
import Observation

/// Looks for a newer version of the app and installs it.
@MainActor
@Observable
final class Updater {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(AppRelease)
        case installing
        case failed(String)
    }

    private(set) var state = State.idle
    /// Whether the user has to enter an access key first.
    private(set) var needsKey = false
    let build: Int

    /// Called when the new version is in place.
    @ObservationIgnored var onInstalled: () -> Void = {}

    @ObservationIgnored private let releases: GitHubReleases
    @ObservationIgnored private let readKey: () async -> String?
    @ObservationIgnored private let saveKey: (String) async throws -> Void
    @ObservationIgnored private let install: (_ archive: Data, _ signature: Data) async throws -> Void

    init(
        build: Int = Bundle.main.build,
        releases: GitHubReleases = GitHubReleases(),
        readKey: @escaping () async -> String? = { await UpdateAccessKey().read() },
        saveKey: @escaping (String) async throws -> Void = { try await UpdateAccessKey().save($0) },
        install: @escaping (_ archive: Data, _ signature: Data) async throws -> Void = {
            try await UpdateInstaller.forRunningApp().install(archive: $0, signature: $1)
        }
    ) {
        self.build = build
        self.releases = releases
        self.readKey = readKey
        self.saveKey = saveKey
        self.install = install
    }

    var isBusy: Bool { state == .checking || state == .installing }

    func check() async {
        guard !isBusy else { return }
        state = .checking
        await perform { key in
            let release = try await releases.latest(accessKey: key)
            state = release.build > build ? .available(release) : .upToDate
        }
    }

    func installUpdate() async {
        guard case .available(let release) = state else { return }
        state = .installing
        await perform { key in
            let signature = try await releases.download(assetID: release.signatureID, accessKey: key)
            let archive = try await releases.download(assetID: release.archiveID, accessKey: key)
            try await install(archive, signature)
            // Stays on "installing" until the app restarts.
            onInstalled()
        }
    }

    func connect(key: String) async {
        do {
            try await saveKey(key)
        } catch {
            state = .failed(error.localizedDescription)
            return
        }
        await check()
    }

    private func perform(_ work: (_ key: String) async throws -> Void) async {
        guard let key = await readKey() else {
            needsKey = true
            state = .idle
            return
        }
        needsKey = false
        do {
            try await work(key)
        } catch {
            // Without access GitHub reports the project as missing, so offer to replace the key then too.
            needsKey = [.keyRejected, .nothingFound].contains(error as? UpdateError)
            state = .failed(error.localizedDescription)
        }
    }
}
