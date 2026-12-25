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
    let build: Int
    let version: String

    /// Called when the new version is in place.
    @ObservationIgnored var onInstalled: () -> Void = {}

    @ObservationIgnored private let releases: GitHubReleases
    @ObservationIgnored private let install: (_ archive: Data, _ signature: Data) async throws -> Void

    init(
        build: Int = Bundle.main.build,
        version: String = Bundle.main.version,
        releases: GitHubReleases = GitHubReleases(),
        install: @escaping (_ archive: Data, _ signature: Data) async throws -> Void = {
            try await UpdateInstaller.forRunningApp().install(archive: $0, signature: $1)
        }
    ) {
        self.build = build
        self.version = version
        self.releases = releases
        self.install = install
    }

    var isBusy: Bool { state == .checking || state == .installing }

    func check() async {
        guard !isBusy else { return }
        state = .checking
        await perform {
            let release = try await releases.latest()
            state = release.build > build ? .available(release) : .upToDate
        }
    }

    func installUpdate() async {
        guard case .available(let release) = state else { return }
        state = .installing
        await perform {
            let signature = try await releases.download(assetID: release.signatureID)
            let archive = try await releases.download(assetID: release.archiveID)
            try await install(archive, signature)
            // Stays on "installing" until the app restarts.
            onInstalled()
        }
    }

    private func perform(_ work: () async throws -> Void) async {
        do {
            try await work()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
