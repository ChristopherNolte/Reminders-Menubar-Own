import Foundation

/// Runs one of macOS's command line tools and returns what it prints.
enum CommandLineTool {
    struct Failure: Error {
        let exitCode: Int32
    }

    static func run(_ path: String, _ arguments: [String], input: String = "") async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            // Off the main thread, because reading the output blocks.
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try runAndWait(path, arguments, input: input) })
            }
        }
    }

    private static func runAndWait(_ path: String, _ arguments: [String], input: String) throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        let standardInput = Pipe()
        let output = Pipe()
        process.standardInput = standardInput
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        try standardInput.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try standardInput.fileHandleForWriting.close()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure(exitCode: process.terminationStatus) }
        return String(decoding: data, as: UTF8.self)
    }
}
