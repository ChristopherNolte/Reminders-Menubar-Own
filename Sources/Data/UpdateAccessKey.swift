import Foundation

/// Keeps the GitHub access key in the login keychain.
///
/// It goes through macOS's `security` tool. An item that the app saved itself would belong to
/// that exact build, because the app is signed ad hoc, and macOS would ask for the Mac's password
/// after every update.
struct UpdateAccessKey: Sendable {
    /// Opens GitHub's form with the right settings. Only the project has to be picked there.
    /// GitHub refuses more than 365 days.
    static let creationPage = URL(
        string: "https://github.com/settings/personal-access-tokens/new"
            + "?name=Reminders%20Menu%20Bar%20updates&expires_in=360&contents=read"
    )!

    var service = "com.christophernolte.RemindersMenuBar.updates"
    private let account = "github"

    init(service: String? = nil) {
        if let service { self.service = service }
    }

    func read() async -> String? {
        let output = try? await CommandLineTool.run(
            "/usr/bin/security", ["find-generic-password", "-s", service, "-a", account, "-w"]
        )
        guard let key = output?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return nil }
        return key
    }

    func save(_ text: String) async throws {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Also keeps the key from being read as part of the command below.
        guard key.wholeMatch(of: /[A-Za-z0-9_]{20,}/) != nil else { throw UpdateError.malformedKey }
        // Sent as input, because other programs can see a command's arguments.
        _ = try? await CommandLineTool.run(
            "/usr/bin/security", ["-i"],
            input: "add-generic-password -U -s \(service) -a \(account) -w \(key)\n"
        )
        guard await read() == key else { throw UpdateError.keyNotSaved }
    }
}
