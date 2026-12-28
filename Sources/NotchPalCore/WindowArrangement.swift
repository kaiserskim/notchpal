import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where windows were, without saying what was in them: window titles are left
/// out because they can be private.
public struct WindowArrangement: Codable, Identifiable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        /// Bundle identifier.
        public var app: String
        /// Which display it was on, if there was more than one.
        public var display: String
        /// Fractions of the usable part of that display, origin top-left, so
        /// that it still fits after the resolution changed.
        public var x, y, width, height: Double

        public init(app: String, display: String, frame: CGRect, in visible: CGRect) {
            self.app = app
            self.display = display
            x = Double((frame.minX - visible.minX) / visible.width)
            y = Double((frame.minY - visible.minY) / visible.height)
            width = Double(frame.width / visible.width)
            height = Double(frame.height / visible.height)
        }

        public var unitRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

        public func frame(in visible: CGRect) -> CGRect {
            CGRect(x: (visible.minX + CGFloat(x) * visible.width).rounded(), y: (visible.minY + CGFloat(y) * visible.height).rounded(),
                   width: (CGFloat(width) * visible.width).rounded(), height: (CGFloat(height) * visible.height).rounded())
        }

        /// The file could have been edited or damaged.
        var isSensible: Bool {
            [x, y, width, height].allSatisfy(\.isFinite) && abs(x) <= 4 && abs(y) <= 4
                && (0.01...4).contains(width) && (0.01...4).contains(height) && !app.isEmpty && app.utf8.count <= 300
        }
    }

    public static let maximumWindows = 60
    public static let maximumNameLength = 40

    public var id: UUID
    public var name: String
    public var windows: [Window]

    public init(id: UUID = UUID(), name: String, windows: [Window]) {
        self.id = id
        self.name = name
        self.windows = Array(windows.prefix(Self.maximumWindows))
    }

    /// Without anything that makes no sense, or nil if nothing is left.
    public func checked() -> WindowArrangement? {
        let windows = windows.filter(\.isSensible)
        guard !windows.isEmpty else { return nil }
        return WindowArrangement(id: id, name: Self.name(name) ?? "Arrangement", windows: windows)
    }

    /// Trimmed to one short line. Nil if that leaves nothing.
    public static func name(_ text: String) -> String? {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : String(String.UnicodeScalarView(line.unicodeScalars.prefix(maximumNameLength)))
    }

    /// "Safari", "Safari & Notes" or "Safari + 2", in the order given.
    public static func suggestedName(apps: [String]) -> String {
        var unique: [String] = []
        for app in apps where !unique.contains(app) { unique.append(app) }
        switch unique.count {
        case 0: return "Arrangement"
        case 1: return name(unique[0]) ?? "Arrangement"
        case 2: return name("\(unique[0]) & \(unique[1])") ?? "Arrangement"
        default: return name("\(unique[0]) + \(unique.count - 1)") ?? "Arrangement"
        }
    }

    /// Which window goes where: pairs of indices into both lists. The closest
    /// go first, so that windows already in place stay there.
    public static func match(_ current: [CGRect], to targets: [CGRect]) -> [(window: Int, target: Int)] {
        var pairs: [(window: Int, target: Int, distance: CGFloat)] = []
        for (w, a) in current.enumerated() {
            for (t, b) in targets.enumerated() {
                let distance = abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height)
                pairs.append((w, t, distance))
            }
        }
        pairs.sort { ($0.distance, $0.window, $0.target) < ($1.distance, $1.window, $1.target) }
        var windows = Set<Int>(), taken = Set<Int>()
        return pairs.compactMap { pair in
            guard !windows.contains(pair.window), !taken.contains(pair.target) else { return nil }
            windows.insert(pair.window)
            taken.insert(pair.target)
            return (pair.window, pair.target)
        }
    }
}
