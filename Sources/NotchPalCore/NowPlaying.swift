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
public struct NowPlayingDecoder {
    /// `track` is nil when nothing is playing.
    public struct Update: Equatable, Sendable {
        public let track: NowPlaying?
    }

    private var buffer = Data()
    private var state: [String: Any] = [:]

    public init() {}

    /// Feeds raw output and returns the latest state, or nil if no complete
    /// line arrived.
    public mutating func ingest(_ data: Data, now: Date = Date()) -> Update? {
        buffer.append(data)
        var changed = false
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[buffer.startIndex..<newline])
            buffer = Data(buffer[buffer.index(after: newline)...])
            if apply(line) { changed = true }
        }
        return changed ? Update(track: snapshot(now: now)) : nil
    }

    private mutating func apply(_ line: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "data",
              let payload = object["payload"] as? [String: Any] else { return false }
        if object["diff"] as? Bool != true { state = [:] }
        for (key, value) in payload {
            state[key] = value is NSNull ? nil : value
        }
        return true
    }

    private func number(_ key: String) -> Double? { (state[key] as? NSNumber)?.doubleValue }

    private func text(_ key: String) -> String? {
        guard let value = state[key] as? String, !value.isEmpty else { return nil }
        return value
    }

    private func snapshot(now: Date) -> NowPlaying? {
        guard let title = text("title") else { return nil }
        let isPlaying = (state["playing"] as? NSNumber)?.boolValue ?? false
        let rate = number("playbackRate") ?? 1
        return NowPlaying(
            title: title,
            artist: text("artist"),
            album: text("album"),
            // Browsers play through a helper process; the parent is the real app.
            bundleIdentifier: text("parentApplicationBundleIdentifier") ?? text("bundleIdentifier"),
            isPlaying: isPlaying,
            duration: number("durationMicros").map { $0 / 1_000_000 }.flatMap { $0 > 0 ? $0 : nil },
            elapsedAtTimestamp: (number("elapsedTimeMicros") ?? 0) / 1_000_000,
            timestamp: number("timestampEpochMicros").map { Date(timeIntervalSince1970: $0 / 1_000_000) } ?? now,
            rate: rate > 0 ? rate : 1,
            artwork: text("artworkData").flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) })
    }
}

public func formatPlaybackTime(_ seconds: TimeInterval) -> String {
    guard seconds.isFinite else { return "--:--" }
    let total = Int(max(0, seconds))
    let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
