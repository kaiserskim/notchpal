import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the camera sits in the screen, in AppKit global coordinates (origin
/// bottom-left).
///
/// Everything is derived from what macOS reports for the screen, so no MacBook
/// model or display scaling is hardcoded. The same notch is 125 points wide
/// with the largest text and 220 with the most space.
public struct NotchGeometry: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Part of the top edge of the screen.
        case notch
        /// A hole in the screen that floats below the top edge. macOS draws its
        /// own Dynamic Island over it, so this place is not free.
        case island
    }

    public let kind: Kind
    public let screenFrame: CGRect
    /// From the top edge of the screen to the lower end of the camera.
    public let notch: CGRect
    /// What hangs below an island starts under the menu bar.
    let menuBarHeight: CGFloat

    /// Returns nil when the screen has no notch. That includes the "Scale to
    /// fit below built-in camera" setting, which reports no top inset.
    public init?(screenFrame: CGRect, topInset: CGFloat, leftAreaWidth: CGFloat?, rightAreaWidth: CGFloat?,
                 menuBarHeight: CGFloat = 0) {
        guard topInset > 0, topInset < screenFrame.height / 4, screenFrame.width > 0 else { return nil }
        var width = min(200, screenFrame.width / 4)
        var x = screenFrame.midX - width / 2
        if let left = leftAreaWidth, let right = rightAreaWidth, left > 0, right > 0 {
            let measured = screenFrame.width - left - right
            if measured > 0, measured < screenFrame.width / 2 {
                width = measured
                x = screenFrame.minX + left
            }
        }
        // By shape rather than size, because the size changes with the scaling.
        // A notch is almost six times as wide as it is high, the hole 1.5 times.
        kind = width < 3 * topInset ? .island : .notch
        self.screenFrame = screenFrame
        notch = CGRect(x: x, y: screenFrame.maxY - topInset, width: width, height: topInset)
        // Zero while the menu bar hides itself.
        self.menuBarHeight = max(topInset, min(menuBarHeight, 2 * topInset))
    }

    /// The hole itself, which starts as far below the top edge as the menu bar
    /// reaches below the hole.
    public var hole: CGRect {
        guard kind == .island else { return notch }
        let top = min(max(1, menuBarHeight - notch.height), notch.height / 3)
        return CGRect(x: notch.minX, y: notch.minY, width: notch.width, height: notch.height - top)
    }

    /// Content hangs from the top edge of the screen, or below an island.
    public var contentTop: CGFloat { kind == .notch ? screenFrame.maxY : screenFrame.maxY - menuBarHeight - 6 }

    /// Centred on the camera, but always on the screen.
    public func contentFrame(size: CGSize) -> CGRect {
        let x = min(max(notch.midX - size.width / 2, screenFrame.minX), max(screenFrame.minX, screenFrame.maxX - size.width))
        return CGRect(x: x, y: contentTop - size.height, width: size.width, height: size.height)
    }

    /// Hit area for a frame touching the top edge. The pointer reports
    /// `y == maxY` when pushed against the top of the screen, which
    /// `CGRect.contains` would otherwise treat as outside.
    public static func hitArea(_ frame: CGRect, side: CGFloat = 0, below: CGFloat = 0) -> CGRect {
        CGRect(x: frame.minX - side, y: frame.minY - below,
               width: frame.width + 2 * side, height: frame.height + below + 2)
    }

    /// Whether the pointer is on open content, or on its way there from the island.
    public func contains(_ point: CGPoint, content: CGRect, side: CGFloat = 0, below: CGFloat = 0) -> Bool {
        if Self.hitArea(content, side: side, below: below).contains(point) { return true }
        guard kind == .island else { return false }
        let reach = Self.usualWidth / 2 + side
        return CGRect(x: notch.midX - reach, y: content.maxY, width: 2 * reach, height: screenFrame.maxY + 2 - content.maxY)
            .contains(point)
    }

    /// Dragged things need a target of a decent size, however small the camera is.
    private static let usualWidth: CGFloat = 185
    private func trigger(side: CGFloat, below: CGFloat) -> CGRect {
        Self.hitArea(notch, side: side + max(0, Self.usualWidth - notch.width) / 2, below: below)
    }

    /// Dragged files open the notch from a little way off.
    public var fileTrigger: CGRect { trigger(side: 50, below: 36) }

    /// Tighter than for files: title bars of windows at the top of the screen are
    /// just below the notch, and moving those sideways should not bring up the
    /// layouts. A window that comes from below stops at the menu bar, with the
    /// pointer on its title bar, so then that is close enough.
    public func isWindowTrigger(_ point: CGPoint, from start: CGPoint) -> Bool {
        trigger(side: 10, below: 4).contains(point)
            || (point.y - start.y >= 40 && trigger(side: 30, below: 32).contains(point))
    }
}
