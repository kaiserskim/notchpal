import SwiftUI

/// What can be turned on and off, in the order of the menu and of Settings.
enum Feature: CaseIterable, Identifiable {
    case music, files, clipboard, notes, arrangements, layouts, levels

    var id: Self { self }

    var title: String {
        switch self {
        case .music: return "Music"
        case .files: return "Files"
        case .clipboard: return "Clipboard History"
        case .notes: return "Notes"
        case .arrangements: return "Saved Arrangements"
        case .layouts: return "Window Layouts"
        case .levels: return "Volume & Brightness"
        }
    }

    var detail: String {
        switch self {
        case .music: return "Control what is playing"
        case .files: return "Drop files on the notch to keep, convert or move them"
        case .clipboard: return "Get back what you copied before"
        case .notes: return "Jot something down without leaving what you are doing"
        case .arrangements: return "Put all windows back where they were with one click"
        case .layouts: return "Drag a window to the notch to arrange it"
        case .levels: return "Show them beside the notch when they change"
        }
    }

    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .files: return "tray.full.fill"
        case .clipboard: return "list.clipboard.fill"
        case .notes: return "note.text"
        case .arrangements: return "macwindow.on.rectangle"
        case .layouts: return "rectangle.split.2x1.fill"
        case .levels: return "speaker.wave.2.fill"
        }
    }

    var color: Color {
        switch self {
        case .music: return .pink
        case .files: return .blue
        case .clipboard: return .teal
        case .notes: return .orange
        case .arrangements, .layouts: return .indigo
        // Not gray, which stands for a feature that is off.
        case .levels: return .green
        }
    }

    @MainActor var isOn: ReferenceWritableKeyPath<Preferences, Bool> {
        switch self {
        case .music: return \.showMusic
        case .files: return \.showFiles
        case .clipboard: return \.showClipboard
        case .notes: return \.showNotes
        case .arrangements: return \.showArrangements
        case .layouts: return \.windowSnapping
        case .levels: return \.showLevels
        }
    }

    init(_ tab: NotchTab) {
        switch tab {
        case .music: self = .music
        case .files: self = .files
        case .clipboard: self = .clipboard
        case .notes: self = .notes
        case .windows: self = .arrangements
        }
    }
}
