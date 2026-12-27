import CoreGraphics
import Foundation
import NotchPalCore
import Observation

/// What the notch is currently showing.
@MainActor
@Observable
final class NotchModel {
    enum Mode: Equatable {
        case closed
        /// Music and shelf.
        case open
        /// Layout picker, shown while a window is being dragged.
        case windows
    }

    var mode: Mode = .closed
    var notchSize = CGSize(width: 200, height: 32)
    /// A file is being dragged over the notch.
    var isDropTarget = false
    var picker = SnapPicker(notchHeight: 32, canRestore: false)
    var hoveredLayout: SnapLayout?
    var canMoveWindows = true
    var showsWings = false

    static let bodyHeight: CGFloat = 158

    var wingWidth: CGFloat { showsWings ? notchSize.height + 6 : 0 }

    func contentSize(for mode: Mode) -> CGSize {
        switch mode {
        case .closed: return CGSize(width: notchSize.width + 2 * wingWidth, height: notchSize.height)
        case .open: return CGSize(width: 660, height: notchSize.height + Self.bodyHeight)
        case .windows: return picker.size
        }
    }
}
