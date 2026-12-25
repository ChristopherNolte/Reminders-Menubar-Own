import Foundation

enum UpdateError: LocalizedError, Equatable {
    case nothingFound
    case server(status: Int)
    case incompleteRelease
    case notGenuine
    case notNewer
    case wrongLocation
    case replacingBlocked

    var errorDescription: String? {
        switch self {
        case .nothingFound: "No published version found on GitHub."
        case .server(let status): "GitHub answered with error \(status). Please try again later."
        case .incompleteRelease: "The newest version isn't complete on GitHub yet. Please try again later."
        case .notGenuine: "The download isn't a genuine update, so it wasn't installed."
        case .notNewer: "The download isn't newer than this version, so it wasn't installed."
        case .wrongLocation: "Quit the app, move it to the Applications folder, and open it from there to update it."
        case .replacingBlocked:
            "macOS blocked the update. Allow this app under Privacy & Security, App Management, then try again."
        }
    }
}
