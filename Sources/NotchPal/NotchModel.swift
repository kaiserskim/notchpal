import CoreGraphics
import Foundation
import NotchPalCore
import Observation

/// The open notch shows one feature at a time.
enum NotchTab: String, CaseIterable, Identifiable {
    case music, files, clipboard, notes, windows

    var id: Self { self }

    var title: String {
        switch self {
        case .music: return "Music"
        case .files: return "Files"
        case .clipboard: return "Clipboard"
        case .notes: return "Notes"
        case .windows: return "Windows"
        }
    }

    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .files: return "tray.full"
        case .clipboard: return "list.clipboard"
        case .notes: return "note.text"
        case .windows: return "macwindow.on.rectangle"
        }
    }
}

/// What the notch is currently showing.
@MainActor
@Observable
final class NotchModel {
    enum Mode: Equatable {
        case closed
        /// One of the tabs.
        case open
        /// Layout picker, shown while a window is being dragged.
        case windows
    }

    var mode: Mode = .closed
    var kind = NotchGeometry.Kind.notch
    var notchSize = CGSize(width: 200, height: 32)
    /// A file is being dragged over the notch.
    var isDropTarget = false
    var picker = SnapPicker(notchHeight: 32, canRestore: false)
    var hoveredLayout: SnapLayout?
    var canMoveWindows = true
    /// Album cover beside the closed notch.
    var showsWings = false
    /// Volume or brightness, for a moment after it changed.
    var level: Level?
    /// Features that are turned on, and the one on show.
    var tabs = NotchTab.allCases
    var tab = NotchTab.music
    /// An extra row for the result of the last action.
    var showsNote = false

    static let bodyHeight: CGFloat = 156
    static let noteHeight: CGFloat = 36
    /// Room on each side of the notch, enough for all tabs.
    static let sideWidth: CGFloat = 156
    private static let levelWidth: CGFloat = 88

    /// How far the closed notch reaches out on each side. Nothing does beside an
    /// island, because macOS shows its own things there.
    var wingWidth: CGFloat {
        guard kind == .notch else { return 0 }
        return level != nil ? Self.levelWidth : showsWings ? notchSize.height + 6 : 0
    }

    /// The same for every tab, so that nothing moves when switching. With the
    /// largest text the notch is only 125 points wide, but the tabs are not smaller.
    var openWidth: CGFloat { max(notchSize.width + 2 * Self.sideWidth, 496) }

    /// The row with the tabs, level with the notch.
    var headerHeight: CGFloat { kind == .notch ? max(notchSize.height, 28) : 38 }

    /// Nothing to be seen: behind the notch, or gone.
    var isAtRest: Bool { mode == .closed && level == nil && wingWidth == 0 }

    func contentSize(for mode: Mode) -> CGSize {
        switch mode {
        case .closed:
            // A little smaller than the notch, so that not a single pixel shows around it.
            if kind == .notch { return isAtRest ? CGSize(width: notchSize.width - 2, height: notchSize.height - 1)
                : CGSize(width: notchSize.width + 2 * wingWidth, height: notchSize.height) }
            return level == nil ? CGSize(width: notchSize.width, height: 20) : CGSize(width: 2 * Self.levelWidth + 24, height: 34)
        case .open: return CGSize(width: openWidth, height: headerHeight + Self.bodyHeight + (showsNote ? Self.noteHeight : 0))
        case .windows: return picker.size
        }
    }
}
