import Foundation

/// A volume or brightness key, as macOS packs it into a system event.
public struct MediaKeyEvent: Equatable, Sendable {
    public enum Key: Int, Sendable {
        case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
    }

    public let key: Key
    public let isDown: Bool
    public let isRepeat: Bool

    /// Nil for all other keys and anything malformed.
    public init?(data1: Int) {
        guard (0...0xFFFF_FFFF).contains(data1), let key = Key(rawValue: data1 >> 16) else { return nil }
        let state = (data1 >> 8) & 0xFF
        guard state == 0x0A || state == 0x0B else { return nil }
        self.key = key
        isDown = state == 0x0A
        isRepeat = data1 & 1 == 1
    }

    public var isVolume: Bool { key == .volumeUp || key == .volumeDown || key == .mute }
}

/// Volume or brightness, from 0 to 1.
public struct Level: Equatable, Sendable {
    public enum Kind: Sendable { case volume, brightness }

    public var kind: Kind
    public var value: Double
    public var isMuted: Bool

    public init(kind: Kind, value: Double, isMuted: Bool = false) {
        self.kind = kind
        self.value = value.isFinite ? min(1, max(0, value)) : 0
        self.isMuted = isMuted
    }

    public var percent: Int { isMuted ? 0 : Int((value * 100).rounded()) }

    /// One press of a key: a sixteenth, or a quarter of that, like macOS does it.
    /// Lands on whole steps, so that the ends are always reached.
    public static func step(_ value: Double, up: Bool, fine: Bool) -> Double {
        let steps = fine ? 64.0 : 16.0
        let position = (value.isFinite ? min(1, max(0, value)) : 0) * steps
        // Being a little off a step because of rounding does not count.
        let next = up ? (position + 0.01).rounded(.down) + 1 : (position - 0.01).rounded(.up) - 1
        return min(1, max(0, next / steps))
    }
}
