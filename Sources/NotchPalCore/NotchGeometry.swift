import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the notch is, in AppKit global coordinates (origin bottom-left).
public struct NotchGeometry: Equatable, Sendable {
    public let screenFrame: CGRect
    public let notch: CGRect

    /// Everything is derived from what macOS reports for the screen, so no
    /// MacBook model or display scaling needs to be hardcoded.
    ///
    /// Returns nil when the screen has no notch. That includes the "Scale to
    /// fit below built-in camera" setting, which reports no top inset.
    public init?(screenFrame: CGRect, topInset: CGFloat, leftAreaWidth: CGFloat?, rightAreaWidth: CGFloat?) {
        guard topInset > 0 else { return nil }
        var width: CGFloat = 200
        var x = screenFrame.midX - width / 2
        if let left = leftAreaWidth, let right = rightAreaWidth {
            let measured = screenFrame.width - left - right
            if measured > 0 {
                width = measured
                x = screenFrame.minX + left
            }
        }
        self.screenFrame = screenFrame
        self.notch = CGRect(x: x, y: screenFrame.maxY - topInset, width: width, height: topInset)
    }

    /// Content hangs from the top edge of the screen, centred on the notch.
    public func contentFrame(size: CGSize) -> CGRect {
        CGRect(x: notch.midX - size.width / 2, y: screenFrame.maxY - size.height,
               width: size.width, height: size.height)
    }

    /// Hit area for a frame touching the top edge. The pointer reports
    /// `y == maxY` when pushed against the top of the screen, which
    /// `CGRect.contains` would otherwise treat as outside.
    public static func hitArea(_ frame: CGRect, side: CGFloat = 0, below: CGFloat = 0) -> CGRect {
        CGRect(x: frame.minX - side, y: frame.minY - below,
               width: frame.width + 2 * side, height: frame.height + below + 2)
    }

    /// Dragged files open the notch from a little way off.
    public var fileTrigger: CGRect { Self.hitArea(notch, side: 50, below: 36) }

    /// Tighter than for files: the pointer must go up into the notch itself.
    /// Title bars of windows at the top of the screen are just below it, and
    /// moving those sideways should not bring up the layouts.
    public var windowTrigger: CGRect { Self.hitArea(notch, side: 10, below: 4) }
}
