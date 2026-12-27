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
    /// Album cover beside the closed notch.
    var showsWings = false
    /// Which parts the open notch has.
    var showsMusic = false
    var showsFiles = true
    /// An extra row for the result of the last action.
    var showsNote = false

    static let bodyHeight: CGFloat = 156
    static let noteHeight: CGFloat = 32
    static let musicWidth: CGFloat = 290
    static let maximumWidth: CGFloat = 690

    var wingWidth: CGFloat { showsWings ? notchSize.height + 6 : 0 }

    private var openWidth: CGFloat {
        switch (showsMusic, showsFiles) {
        case (true, true): return Self.maximumWidth
        case (false, true): return 460
        default: return 340
        }
    }

    func contentSize(for mode: Mode) -> CGSize {
        switch mode {
        case .closed: return CGSize(width: notchSize.width + 2 * wingWidth, height: notchSize.height)
        case .open: return CGSize(width: openWidth, height: notchSize.height + Self.bodyHeight + (showsNote ? Self.noteHeight : 0))
        case .windows: return picker.size
        }
    }
}
