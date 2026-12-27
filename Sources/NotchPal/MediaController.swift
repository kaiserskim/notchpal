import AppKit
import NotchPalCore
import Observation

/// Now playing information and playback control for any player, including
/// browsers. macOS has no public API for this and since 15.4 only lets Apple's
/// own binaries use the private one, so it goes through mediaremote-adapter,
/// a helper hosted by /usr/bin/perl (see Vendor/mediaremote-adapter).
@MainActor
@Observable
final class MediaController {
    enum Command: Int {
        case togglePlayPause = 2
        case next = 4
        case previous = 5
    }

    private(set) var nowPlaying: NowPlaying?
    private(set) var artwork: NSImage?
    /// The helper could not be started, e.g. because a macOS update broke it.
    private(set) var isUnavailable = false

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var failures = 0
    /// Nil while music is turned off. Tells the current helper process from
    /// earlier ones that are still shutting down.
    @ObservationIgnored private var session: Int?
    @ObservationIgnored private var lastSession = 0

    private static var baseArguments: [String]? {
        guard let script = Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl"),
              let framework = Bundle.main.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework"),
              FileManager.default.fileExists(atPath: framework.path) else { return nil }
        return [script.path, framework.path]
    }

    func start() {
        guard session == nil else { return }
        failures = 0
        launch()
    }

    private func launch() {
        lastSession += 1
        let session = lastSession
        self.session = session
        guard let base = Self.baseArguments else {
            isUnavailable = true
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = base + ["stream", "--micros", "--debounce=50"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe

        let reader = StreamReader()
        pipe.fileHandleForReading.readabilityHandler = { @Sendable [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            guard let update = reader.decoder.ingest(data) else { return }
            Task { @MainActor in self?.receive(update.track, session: session) }
        }
        process.terminationHandler = { @Sendable [weak self] _ in
            Task { @MainActor in self?.streamEnded(session: session) }
        }
        do {
            try process.run()
            self.process = process
        } catch {
            streamEnded(session: session)
        }
    }

    func stop() {
        session = nil
        process?.terminate()
        process = nil
        nowPlaying = nil
        artwork = nil
        isUnavailable = false
    }

    private func receive(_ track: NowPlaying?, session: Int) {
        guard session == self.session else { return }
        failures = 0
        isUnavailable = false
        if track?.artwork != nowPlaying?.artwork {
            artwork = track?.artwork.flatMap(NSImage.init(data:))
        }
        nowPlaying = track
    }

    private func streamEnded(session: Int) {
        guard session == self.session else { return }
        process = nil
        nowPlaying = nil
        artwork = nil
        failures += 1
        guard failures <= 5 else {
            isUnavailable = true
            return
        }
        let delay = Double(failures * failures)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, session == self.session else { return }
            self.launch()
        }
    }

    // MARK: Control

    func send(_ command: Command) { run(["send", String(command.rawValue)]) }

    func seek(to seconds: TimeInterval) {
        // Reflect the change right away; the stream confirms it shortly after.
        nowPlaying?.elapsedAtTimestamp = seconds
        nowPlaying?.timestamp = Date()
        run(["seek", String(Int(max(0, seconds) * 1_000_000))])
    }

    private func run(_ arguments: [String]) {
        guard let base = Self.baseArguments else { return }
        Task {
            // Players without e.g. a next track make the helper fail. That needs no message.
            _ = try? await ToolRunner.run(
                ToolCommand(executable: "/usr/bin/perl", arguments: base + arguments), timeout: 10)
        }
    }

    var playerURL: URL? {
        nowPlaying?.bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }

    func openPlayer() {
        guard let playerURL else { return }
        NSWorkspace.shared.openApplication(at: playerURL, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Only touched from the pipe's readability handler, which is serial.
private final class StreamReader: @unchecked Sendable {
    var decoder = NowPlayingDecoder()
}
