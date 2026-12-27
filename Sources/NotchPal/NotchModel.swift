import CoreGraphics
import Foundation
import NotchPalCore
import Observation

/// The open notch shows one feature at a time.
enum NotchTab: String, CaseIterable, Identifiable {
    case music, files

    var id: Self { self }
    var title: String { self == .music ? "Music" : "Files" }
    var symbol: String { self == .music ? "music.note" : "tray.full" }
}

/// What the notch is currently showing.
@MainActor
@Observable
final class NotchModel {
    enum Mode: Equatable {
        case closed
        /// Music or files.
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
    /// Features that are turned on, and the one on show.
    var tabs = NotchTab.allCases
    var tab = NotchTab.music
    /// An extra row for the result of the last action.
    var showsNote = false

    static let bodyHeight: CGFloat = 156
    static let noteHeight: CGFloat = 36
    /// Room on each side of the notch, enough for the tabs.
    static let sideWidth: CGFloat = 156

    var wingWidth: CGFloat { showsWings ? notchSize.height + 6 : 0 }

    /// The same for every tab, so that nothing moves when switching.
    var openWidth: CGFloat { notchSize.width + 2 * Self.sideWidth }

    func contentSize(for mode: Mode) -> CGSize {
        switch mode {
        case .closed: return CGSize(width: notchSize.width + 2 * wingWidth, height: notchSize.height)
        case .open: return CGSize(width: openWidth, height: notchSize.height + Self.bodyHeight + (showsNote ? Self.noteHeight : 0))
        case .windows: return picker.size
        }
    }
}
