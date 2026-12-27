import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum SnapLayout: String, CaseIterable, Sendable {
    case maximize, center
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case leftThird, middleThird, rightThird
    case leftTwoThirds, rightTwoThirds
    case restore

    public var title: String {
        switch self {
        case .maximize: return "Fill screen"
        case .center: return "Center"
        case .leftHalf: return "Left half"
        case .rightHalf: return "Right half"
        case .topHalf: return "Top half"
        case .bottomHalf: return "Bottom half"
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        case .leftThird: return "Left third"
        case .middleThird: return "Middle third"
        case .rightThird: return "Right third"
        case .leftTwoThirds: return "Left two thirds"
        case .rightTwoThirds: return "Right two thirds"
        case .restore: return "Previous size"
        }
    }

    /// Fraction of the screen covered, origin top-left. `nil` for `.restore`,
    /// which depends on where the window used to be.
    public var unitRect: CGRect? {
        let t: CGFloat = 1.0 / 3.0
        switch self {
        case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .center: return CGRect(x: 0.15, y: 0.1, width: 0.7, height: 0.8)
        case .leftHalf: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeft: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: return CGRect(x: 0, y: 0, width: t, height: 1)
        case .middleThird: return CGRect(x: t, y: 0, width: t, height: 1)
        case .rightThird: return CGRect(x: 2 * t, y: 0, width: t, height: 1)
        case .leftTwoThirds: return CGRect(x: 0, y: 0, width: 2 * t, height: 1)
        case .rightTwoThirds: return CGRect(x: t, y: 0, width: 2 * t, height: 1)
        case .restore: return nil
        }
    }

    /// Target window frame. `visible` uses a top-left origin (the space the
    /// Accessibility API works in). `gap` is the space around and between windows.
    public func frame(in visible: CGRect, gap: CGFloat = 0) -> CGRect? {
        guard let unit = unitRect else { return nil }
        let half = gap / 2
        let area = visible.insetBy(dx: half, dy: half)
        let minX = (area.minX + unit.minX * area.width + half).rounded()
        let minY = (area.minY + unit.minY * area.height + half).rounded()
        let maxX = (area.minX + unit.maxX * area.width - half).rounded()
        let maxY = (area.minY + unit.maxY * area.height - half).rounded()
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Some apps enforce a minimum size. Shift such a window back so it stays on
    /// screen instead of hanging off the right or bottom edge.
    public static func keepOnScreen(origin: CGPoint, actualSize: CGSize, visible: CGRect) -> CGPoint {
        CGPoint(x: max(visible.minX, min(origin.x, visible.maxX - actualSize.width)),
                y: max(visible.minY, min(origin.y, visible.maxY - actualSize.height)))
    }
}

public enum ScreenSpace {
    /// Converts between AppKit (bottom-left origin) and Quartz/Accessibility
    /// (top-left origin) coordinates. It is its own inverse.
    public static func flip(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func flip(_ point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }
}

/// Geometry of the layout picker shown under the notch. Drawing and hit testing
/// share it because during a window drag the mouse belongs to the other app, so
/// the picker never receives events and must be hit tested by position.
public struct SnapPicker: Equatable, Sendable {
    public struct Zone: Equatable, Sendable, Identifiable {
        public let layout: SnapLayout
        /// Top-left origin, relative to the picker content.
        public let rect: CGRect
        public var id: SnapLayout { layout }
    }

    public static let tile = CGSize(width: 84, height: 56)
    static let spacing: CGFloat = 10
    static let padding: CGFloat = 24
    static let labelHeight: CGFloat = 26

    public let tiles: [CGRect]
    public let zones: [Zone]
    public let size: CGSize

    /// `showsAll` adds the less common layouts.
    public init(notchHeight: CGFloat, canRestore: Bool, showsAll: Bool = false) {
        var groups: [[SnapLayout]] = [
            [.leftHalf, .rightHalf],
            [.leftThird, .middleThird, .rightThird],
            [.topLeft, .topRight, .bottomLeft, .bottomRight],
            [.maximize],
            [.center],
        ]
        if showsAll { groups += [[.topHalf, .bottomHalf], [.leftTwoThirds], [.rightTwoThirds]] }
        if canRestore { groups.append([.restore]) }

        let top = notchHeight + 12
        var tiles: [CGRect] = []
        var zones: [Zone] = []
        for (index, group) in groups.enumerated() {
            let tile = CGRect(x: Self.padding + CGFloat(index) * (Self.tile.width + Self.spacing), y: top,
                              width: Self.tile.width, height: Self.tile.height)
            tiles.append(tile)
            for layout in group {
                let unit = layout.unitRect ?? CGRect(x: 0, y: 0, width: 1, height: 1)
                // A lone layout is easier to hit when its whole tile counts.
                zones.append(Zone(layout: layout, rect: CGRect(
                    x: tile.minX + unit.minX * tile.width, y: tile.minY + unit.minY * tile.height,
                    width: unit.width * tile.width, height: unit.height * tile.height)))
            }
        }
        self.tiles = tiles
        self.zones = zones
        self.size = CGSize(
            width: 2 * Self.padding + CGFloat(groups.count) * (Self.tile.width + Self.spacing) - Self.spacing,
            height: top + Self.tile.height + Self.labelHeight)
    }

    /// `point` is relative to the picker content, top-left origin.
    public func layout(at point: CGPoint) -> SnapLayout? {
        if let zone = zones.first(where: { $0.rect.contains(point) }) { return zone.layout }
        // Inside a tile that holds one layout, but outside the drawn part of it.
        guard let tile = tiles.first(where: { $0.contains(point) }) else { return nil }
        let inside = zones.filter { tile.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
        return inside.count == 1 ? inside[0].layout : nil
    }
}

public enum WindowMotion: Equatable, Sendable {
    case still, moved, resized

    /// Tells a window being moved from one being resized. Size alone is not
    /// enough: macOS restores the old size when a tiled window is dragged away.
    /// Resizing always leaves at least one edge on each axis where it was.
    public static func classify(from start: CGRect, to now: CGRect) -> WindowMotion {
        func same(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= 2 }
        if same(start.width, now.width) && same(start.height, now.height) {
            let distance = max(abs(start.minX - now.minX), abs(start.minY - now.minY))
            return distance > 4 ? .moved : .still
        }
        let horizontalAnchored = same(start.minX, now.minX) || same(start.maxX, now.maxX)
        let verticalAnchored = same(start.minY, now.minY) || same(start.maxY, now.maxY)
        return horizontalAnchored && verticalAnchored ? .resized : .moved
    }
}
