import Foundation

public struct ToolError: LocalizedError {
    public let message: String
    public let isTimeout: Bool
    public init(_ message: String, isTimeout: Bool = false) {
        self.message = message
        self.isTimeout = isTimeout
    }
    public var errorDescription: String? { message }
}

public enum ToolRunner {
    /// All that tools get to see of the environment. Variables such as PERL5OPT
    /// or DYLD_INSERT_LIBRARIES could otherwise make them run something else.
    public static let environment: [String: String] = {
        let passed = ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "__CF_USER_TEXT_ENCODING"]
        var result = ProcessInfo.processInfo.environment.filter { passed.contains($0.key) }
        result["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        return result
    }()

    /// How much of a tool's output is read back.
    static let maximumOutput = 64 << 10

    /// Runs a command to completion off the calling thread and returns its output.
    /// Output goes through a file, because a pipe can stay open (and block
    /// forever) if the tool leaves a child process behind.
    @discardableResult
    public static func run(_ command: ToolCommand, timeout: TimeInterval = 120,
                           priority: QualityOfService = .userInitiated) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try runBlocking(command, timeout: timeout, priority: priority) })
            }
        }
    }

    static func runBlocking(_ command: ToolCommand, timeout: TimeInterval,
                            priority: QualityOfService = .userInitiated) throws -> String {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("notchpal-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw ToolError("Could not create a temporary file.")
        }
        defer { try? FileManager.default.removeItem(at: log) }
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        process.environment = environment
        process.qualityOfService = priority
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try running.start(process)
        defer { running.remove(process) }

        let name = command.name
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            // Not every tool stops when asked to.
            if finished.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            throw ToolError("\(name) took too long and was stopped.", isTimeout: true)
        }
        let reader = try? FileHandle(forReadingFrom: log)
        defer { try? reader?.close() }
        let output = String(decoding: (try? reader?.read(upToCount: maximumOutput)) ?? Data(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else {
            throw ToolError(output.isEmpty ? "\(name) failed (code \(process.terminationStatus))." : output)
        }
        return output
    }

    // MARK: Quitting

    private static let running = RunningTools()

    /// Stops everything that is still running, and lets nothing new start.
    public static func stopAll() { running.stopAll() }

    private final class RunningTools: @unchecked Sendable {
        private let lock = NSLock()
        private var processes: [ObjectIdentifier: Process] = [:]
        private var isStopped = false

        func start(_ process: Process) throws {
            lock.lock()
            defer { lock.unlock() }
            guard !isStopped else { throw CancellationError() }
            try process.run()
            processes[ObjectIdentifier(process)] = process
        }

        func remove(_ process: Process) {
            lock.lock()
            defer { lock.unlock() }
            processes[ObjectIdentifier(process)] = nil
        }

        func stopAll() {
            lock.lock()
            defer { lock.unlock() }
            isStopped = true
            for process in processes.values { process.terminate() }
        }
    }
}
