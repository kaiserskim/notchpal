import Foundation

public struct ToolError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum ToolRunner {
    /// Runs a command to completion off the calling thread and returns its output.
    /// Output goes through a file, because a pipe can stay open (and block
    /// forever) if the tool leaves a child process behind.
    @discardableResult
    public static func run(_ command: ToolCommand, timeout: TimeInterval = 120) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try runBlocking(command, timeout: timeout) })
            }
        }
    }

    static func runBlocking(_ command: ToolCommand, timeout: TimeInterval) throws -> String {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("notchpal-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: log.path, contents: nil) else {
            throw ToolError("Could not create a temporary file.")
        }
        defer { try? FileManager.default.removeItem(at: log) }
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()

        let name = URL(fileURLWithPath: command.executable).lastPathComponent
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            throw ToolError("\(name) took too long and was stopped.")
        }
        let output = String(decoding: (try? Data(contentsOf: log)) ?? Data(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else {
            throw ToolError(output.isEmpty ? "\(name) failed (code \(process.terminationStatus))." : output)
        }
        return output
    }
}
