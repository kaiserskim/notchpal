import AppKit
import NotchPalCore
import SwiftUI

struct NotesView: View {
    let notes: NotesStore
    let settings: Preferences
    let close: () -> Void

    var body: some View {
        if notes.notes.isEmpty {
            VStack(spacing: 10) {
                TabPlaceholder(symbol: "note.text", text: "Jot something down")
                newButton
            }
        } else {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 1) {
                            ForEach(notes.notes) { NoteRow(note: $0, notes: notes) }
                        }
                    }
                    .frame(maxHeight: .infinity)
                    newButton
                }
                .frame(width: 136)
                if let note = notes.selected {
                    NoteEditor(note: note, font: font, focusRequests: notes.focusRequests,
                               onChange: { notes.update(note.id, text: $0) }, onEscape: close)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private var newButton: some View {
        Button { notes.add() } label: { ActionLabel("New Note", "square.and.pencil") }
            .buttonStyle(HoverButtonStyle(shape: Capsule()))
    }

    private var font: NSFont {
        let size = CGFloat(settings.noteTextSize)
        return settings.noteMonospaced ? .monospacedSystemFont(ofSize: size, weight: .regular) : .systemFont(ofSize: size)
    }
}

private struct NoteRow: View {
    let note: Note
    let notes: NotesStore
    @State private var isHovered = false

    var body: some View {
        let isSelected = notes.selectedID == note.id
        Button { notes.select(note.id) } label: {
            Text(note.title)
                .font(.system(size: 12))
                .foregroundStyle(note.isEmpty ? Color.secondary : Color.white)
                .lineLimit(1)
                .padding(.leading, 8)
                .padding(.trailing, isHovered ? 28 : 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 25)
        }
        .buttonStyle(HoverButtonStyle(shape: RoundedRectangle(cornerRadius: 8), idleOpacity: isSelected ? 0.16 : 0))
        .accessibilityLabel(note.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .overlay(alignment: .trailing) {
            if isHovered { RemoveButton(name: note.title) { notes.remove(note) }.padding(.trailing, 5) }
        }
        .onHover { isHovered = $0 }
    }
}

/// Plain text editor. SwiftUI's own cannot be told to take the keyboard in a
/// panel of an app that is not active.
private struct NoteEditor: NSViewRepresentable {
    let note: Note
    let font: NSFont
    let focusRequests: Int
    let onChange: (String) -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = NoteTextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textColor = .white
        view.insertionPointColor = .white
        view.textContainerInset = NSSize(width: 6, height: 9)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel("Note")
        #if compiler(>=6.0)
        // These can send the text to a server.
        if #available(macOS 15, *) { view.writingToolsBehavior = .none }
        #endif
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        context.coordinator.focusRequests = focusRequests - (note.isEmpty ? 1 : 0)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NoteTextView else { return }
        let coordinator = context.coordinator
        coordinator.parent = self
        view.onEscape = onEscape
        if view.font != font { view.font = font }
        if coordinator.noteID != note.id || view.string != note.text {
            coordinator.noteID = note.id
            view.string = note.text
            // Undo must not bring the text of another note into this one.
            view.undoManager?.removeAllActions(withTarget: view.textStorage ?? view)
            view.breakUndoCoalescing()
            view.scrollToBeginningOfDocument(nil)
        }
        if coordinator.focusRequests != focusRequests {
            coordinator.focusRequests = focusRequests
            view.takeKeyboard()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteEditor
        var noteID: UUID?
        var focusRequests = 0

        init(_ parent: NoteEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.onChange(view.string)
        }

        func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
            let length = (view.string as NSString).length - range.length + ((text ?? "") as NSString).length
            guard length <= NotesStore.maximumLength else {
                NSSound.beep()
                return false
            }
            return true
        }
    }
}

private final class NoteTextView: NSTextView {
    var onEscape: () -> Void = {}
    private var wantsKeyboard = false

    /// Waits for the window if the view has only just been made. How long that
    /// takes depends on the version of macOS.
    func takeKeyboard() {
        wantsKeyboard = true
        if window != nil { DispatchQueue.main.async { [weak self] in self?.takeKeyboardNow() } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsKeyboard, window != nil { DispatchQueue.main.async { [weak self] in self?.takeKeyboardNow() } }
    }

    private func takeKeyboardNow() {
        guard wantsKeyboard, let window else { return }
        wantsKeyboard = false
        window.makeKey()
        window.makeFirstResponder(self)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        takeKeyboard()
        super.mouseDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) { onEscape() }

    /// Without entries that look the text up on the web.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [("Cut", #selector(cut(_:))), ("Copy", #selector(copy(_:))), ("Paste", #selector(pasteAsPlainText(_:))),
                                ("Select All", #selector(selectAll(_:)))] {
            menu.addItem(NSMenuItem(title: title, action: action, keyEquivalent: ""))
        }
        menu.allowsContextMenuPlugIns = false
        return menu
    }
}
