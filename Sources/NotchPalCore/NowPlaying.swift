import Foundation

public struct NowPlaying: Equatable, Sendable {
    public var title: String
    public var artist: String?
    public var album: String?
    public var bundleIdentifier: String?
    public var isPlaying: Bool
    public var duration: TimeInterval?
    public var elapsedAtTimestamp: TimeInterval
    public var timestamp: Date
    public var rate: Double
    public var artwork: Data?

    public func elapsed(at now: Date) -> TimeInterval {
        var value = elapsedAtTimestamp
        if isPlaying { value += max(0, now.timeIntervalSince(timestamp)) * rate }
        if let duration { value = min(value, duration) }
        return max(0, value)
    }
}

/// Decodes the output of `mediaremote-adapter.pl … stream --micros`: one JSON
/// object per line, where `diff: true` lines only carry the changed keys.
///
/// Any web page can choose what ends up in here, so nothing is taken at face
/// value: numbers may be absurd and text or covers may be huge.
public struct NowPlayingDecoder {
    /// `track` is nil when nothing is playing.
    public struct Update: Equatable, Sendable {
        public let track: NowPlaying?
    }

    /// Longer lines are skipped. Covers take up to a few megabytes.
    static let maximumLineLength = 32 << 20
    static let maximumTextLength = 300
    /// Anything longer is a live stream or nonsense, and has no position to show.
    static let maximumDuration: TimeInterval = 1_000 * 3600

    private var buffer = Data()
    private var isSkippingLine = false
    private var state: [String: Any] = [:]
    /// Kept apart from `state` so that it is decoded once, not on every update.
    private var artwork: Data?

    public init() {}

    /// Feeds raw output and returns the latest state, or nil if no complete
    /// line arrived.
    public mutating func ingest(_ data: Data, now: Date = Date()) -> Update? {
        var changed = false
        // Only the new part can contain a line break.
        var rest = data[...]
        while let newline = rest.firstIndex(of: 0x0A) {
            collect(rest[..<newline])
            if !isSkippingLine, apply(buffer) { changed = true }
            isSkippingLine = false
            buffer = Data()
            rest = rest[(newline + 1)...]
        }
        collect(rest)
        return changed ? Update(track: snapshot(now: now)) : nil
    }

    private mutating func collect(_ part: Data) {
        guard !isSkippingLine else { return }
        if buffer.count + part.count > Self.maximumLineLength {
            isSkippingLine = true
            buffer = Data()
        } else {
            buffer.append(part)
        }
    }

    private mutating func apply(_ line: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "data",
              let payload = object["payload"] as? [String: Any] else { return false }
        if object["diff"] as? Bool != true {
            state = [:]
            artwork = nil
        }
        for (key, value) in payload {
            if key == "artworkData" {
                artwork = (value as? String).flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
            } else {
                state[key] = value is NSNull ? nil : value
            }
        }
        return true
    }

    private func number(_ key: String) -> Double? {
        (state[key] as? NSNumber).map(\.doubleValue).flatMap { $0.isFinite ? $0 : nil }
    }

    private func text(_ key: String) -> String? {
        guard let value = state[key] as? String, !value.isEmpty else { return nil }
        // Counted in scalars, because a single character can be endless too.
        return String(String.UnicodeScalarView(value.unicodeScalars.prefix(Self.maximumTextLength)))
    }

    private func snapshot(now: Date) -> NowPlaying? {
        guard let title = text("title") else { return nil }
        let isPlaying = (state["playing"] as? NSNumber)?.boolValue ?? false
        let rate = number("playbackRate") ?? 1
        let seconds = 0...Self.maximumDuration
        return NowPlaying(
            title: title,
            artist: text("artist"),
            album: text("album"),
            // Browsers play through a helper process; the parent is the real app.
            bundleIdentifier: text("parentApplicationBundleIdentifier") ?? text("bundleIdentifier"),
            isPlaying: isPlaying,
            duration: number("durationMicros").map { $0 / 1_000_000 }.flatMap { $0 > 0 && seconds.contains($0) ? $0 : nil },
            elapsedAtTimestamp: number("elapsedTimeMicros").map { $0 / 1_000_000 }.flatMap { seconds.contains($0) ? $0 : nil } ?? 0,
            timestamp: number("timestampEpochMicros").map { Date(timeIntervalSince1970: $0 / 1_000_000) } ?? now,
            rate: rate > 0 && rate <= 100 ? rate : 1,
            artwork: artwork)
    }
}

/// Position to send to the player, in the microseconds it expects.
public func seekPosition(_ seconds: TimeInterval) -> Int {
    guard seconds.isFinite else { return 0 }
    return Int(min(max(0, seconds), NowPlayingDecoder.maximumDuration) * 1_000_000)
}

public func formatPlaybackTime(_ seconds: TimeInterval) -> String {
    // Converting a larger number to an integer would crash.
    guard seconds.isFinite, seconds <= 1_000_000_000 else { return "--:--" }
    let total = Int(max(0, seconds))
    let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
