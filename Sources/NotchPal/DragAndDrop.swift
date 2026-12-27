import AppKit
import SwiftUI

/// Root view of the panel; receives files dragged onto the notch.
final class DropContainerView: NSView {
    var onDragChange: ((Bool) -> Void)?
    var onDrop: ((NSPasteboard) -> Bool)?

    private static let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff]

    static func canAccept(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            || pasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil)
            || pasteboard.availableType(from: imageTypes) != nil
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let promises = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        registerForDraggedTypes([.fileURL] + Self.imageTypes + promises)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        for view in subviews { view.frame = bounds }
    }

    private func operation(for info: NSDraggingInfo) -> NSDragOperation {
        // Files dragged out of the shelf are already here.
        guard !(info.draggingSource is ShelfItemNSView), Self.canAccept(info.draggingPasteboard) else { return [] }
        let allowed = info.draggingSourceOperationMask
        return [NSDragOperation.copy, .generic, .link].first { allowed.contains($0) } ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = operation(for: sender)
        onDragChange?(!operation.isEmpty)
        return operation
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { operation(for: sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { onDragChange?(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { onDragChange?(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDrop?(sender.draggingPasteboard) ?? false
    }
}

/// Mouse handling for a file on the shelf: click to select, double-click to
/// open, drag to take the file (or the whole selection) out, right-click for the
/// menu. SwiftUI's `onDrag` can only carry one item.
struct ShelfItemMouseArea: NSViewRepresentable {
    var onClick: (_ extend: Bool) -> Void
    var onOpen: () -> Void
    var dragURLs: () -> [URL]
    var dragImage: () -> NSImage
    var menu: () -> NSMenu

    func makeNSView(context: Context) -> ShelfItemNSView { ShelfItemNSView(handlers: self) }
    func updateNSView(_ view: ShelfItemNSView, context: Context) { view.handlers = self }
}

final class ShelfItemNSView: NSView, NSDraggingSource {
    var handlers: ShelfItemMouseArea
    private var mouseDownEvent: NSEvent?

    init(handlers: ShelfItemMouseArea) {
        self.handlers = handlers
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        if event.clickCount == 2 { handlers.onOpen() }
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseDownEvent != nil else { return }
        mouseDownEvent = nil
        if event.clickCount == 1 {
            handlers.onClick(event.modifierFlags.contains(.command) || event.modifierFlags.contains(.shift))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownEvent else { return }
        let (a, b) = (start.locationInWindow, event.locationInWindow)
        guard hypot(a.x - b.x, a.y - b.y) > 4 else { return }
        mouseDownEvent = nil
        let image = handlers.dragImage()
        let items = handlers.dragURLs().enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let offset = CGFloat(min(index, 4)) * 4
            item.setDraggingFrame(NSRect(x: bounds.midX - 24 + offset, y: bounds.midY - 24 - offset, width: 48, height: 48),
                                  contents: image)
            return item
        }
        guard !items.isEmpty else { return }
        beginDraggingSession(with: items, event: start, source: self)
    }

    override func menu(for event: NSEvent) -> NSMenu? { handlers.menu() }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .move, .link, .generic]
    }
}

final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func run() { handler() }
}
