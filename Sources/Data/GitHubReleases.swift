import Foundation

struct AppRelease: Equatable, Sendable {
    /// Counts every build. It decides which release is newer.
    let build: Int
    /// What the user sees, such as 1.2.
    let version: String
    let archiveID: Int
    let signatureID: Int
}

/// Reads the app's releases from its public GitHub project. The Build workflow publishes them.
struct GitHubReleases: Sendable {
    typealias Loader = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static let archiveName = "RemindersMenuBar.zip"
    static let signatureName = "RemindersMenuBar.zip.sig"

    private static let api = URL(string: "https://api.github.com/repos/ChristopherNolte/Reminders-Menubar-Own/releases")!

    private let load: Loader

    init(load: @escaping Loader = Self.loadFromNetwork) {
        self.load = load
    }

    func latest() async throws -> AppRelease {
        struct Response: Decodable {
            struct Asset: Decodable {
                let id: Int
                let name: String
            }
            let tag_name: String
            let name: String?
            let assets: [Asset]
        }
        let data = try await get("latest", accept: "application/vnd.github+json")
        let response = try JSONDecoder().decode(Response.self, from: data)
        func assetID(_ name: String) -> Int? { response.assets.first { $0.name == name }?.id }
        guard
            let build = response.tag_name.wholeMatch(of: /build-(\d+)/).flatMap({ Int($0.1) }),
            let archiveID = assetID(Self.archiveName),
            let signatureID = assetID(Self.signatureName)
        else { throw UpdateError.incompleteRelease }
        let version = response.name?.wholeMatch(of: /Version (.+)/).map { String($0.1) } ?? String(build)
        return AppRelease(build: build, version: version, archiveID: archiveID, signatureID: signatureID)
    }

    func download(assetID: Int) async throws -> Data {
        try await get("assets/\(assetID)", accept: "application/octet-stream")
    }

    private func get(_ path: String, accept: String) async throws -> Data {
        var request = URLRequest(url: Self.api.appending(path: path))
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let (data, response) = try await load(request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 404: throw UpdateError.nothingFound
        case let status: throw UpdateError.server(status: status)
        }
    }

    @Sendable
    private static func loadFromNetwork(_ request: URLRequest) async throws -> (Data, URLResponse) {
        // Without the cache, which could hide a version that was just published.
        var request = request
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return try await URLSession.shared.data(for: request)
    }
}
