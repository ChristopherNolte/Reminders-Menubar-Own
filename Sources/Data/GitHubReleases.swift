import Foundation

struct AppRelease: Equatable, Sendable {
    let build: Int
    let archiveID: Int
    let signatureID: Int
}

/// Reads the app's releases from its private GitHub project. The Build workflow publishes them.
struct GitHubReleases: Sendable {
    typealias Loader = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static let archiveName = "RemindersMenuBar.zip"
    static let signatureName = "RemindersMenuBar.zip.sig"

    private static let api = URL(string: "https://api.github.com/repos/ChristopherNolte/Reminders-Menubar-Own/releases")!

    private let load: Loader

    init(load: @escaping Loader = Self.loadFromNetwork) {
        self.load = load
    }

    func latest(accessKey: String) async throws -> AppRelease {
        struct Response: Decodable {
            struct Asset: Decodable {
                let id: Int
                let name: String
            }
            let tag_name: String
            let assets: [Asset]
        }
        let data = try await get("latest", accept: "application/vnd.github+json", accessKey: accessKey)
        let response = try JSONDecoder().decode(Response.self, from: data)
        func assetID(_ name: String) -> Int? { response.assets.first { $0.name == name }?.id }
        guard
            let build = response.tag_name.wholeMatch(of: /build-(\d+)/).flatMap({ Int($0.1) }),
            let archiveID = assetID(Self.archiveName),
            let signatureID = assetID(Self.signatureName)
        else { throw UpdateError.incompleteRelease }
        return AppRelease(build: build, archiveID: archiveID, signatureID: signatureID)
    }

    func download(assetID: Int, accessKey: String) async throws -> Data {
        try await get("assets/\(assetID)", accept: "application/octet-stream", accessKey: accessKey)
    }

    private func get(_ path: String, accept: String, accessKey: String) async throws -> Data {
        var request = URLRequest(url: Self.api.appending(path: path))
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(accessKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await load(request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 401: throw UpdateError.keyRejected
        // GitHub also answers 404 when the key may not see the project.
        case 404: throw UpdateError.nothingFound
        case let status: throw UpdateError.server(status: status)
        }
    }

    @Sendable
    private static func loadFromNetwork(_ request: URLRequest) async throws -> (Data, URLResponse) {
        // Ephemeral, so that nothing from the private project is cached on disk.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        return try await session.data(for: request, delegate: RedirectGuard())
    }
}

/// GitHub redirects downloads to a storage server, which must not get the access key.
final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Self.redirected(request, from: task.originalRequest?.url))
    }

    static func redirected(_ request: URLRequest, from original: URL?) -> URLRequest {
        guard request.url?.host() != original?.host() else { return request }
        var request = request
        request.setValue(nil, forHTTPHeaderField: "Authorization")
        return request
    }
}
