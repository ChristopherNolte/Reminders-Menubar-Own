import Foundation

enum UpdateError: LocalizedError, Equatable {
    case malformedKey
    case keyNotSaved
    case keyRejected
    case nothingFound
    case server(status: Int)
    case incompleteRelease
    case notGenuine
    case notNewer
    case wrongLocation
    case replacingBlocked

    var errorDescription: String? {
        switch self {
        case .malformedKey: "That doesn't look like a GitHub access key."
        case .keyNotSaved: "Couldn't save the access key in your keychain."
        case .keyRejected: "GitHub no longer accepts the access key. Please create a new one."
        case .nothingFound: "No update found. If this keeps happening, the access key may not include this project."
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
