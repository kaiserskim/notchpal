import AppKit
import NotchPalCore
import QuickLookThumbnailing
import SwiftUI

struct ShelfView: View {
    let shelf: ShelfStore
    let isDropTarget: Bool

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if shelf.items.isEmpty { emptyState } else { files }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(isDropTarget ? 0.16 : 0.06))
                if isDropTarget {
                    RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2))
                }
            }
            .animation(.easeOut(duration: 0.15), value: isDropTarget)

            if !shelf.items.isEmpty { ShelfActions(shelf: shelf) }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: isDropTarget ? "tray.and.arrow.down.fill" : "tray")
                .font(.system(size: 22))
                .foregroundStyle(isDropTarget ? Color.accentColor : Color.secondary)
            Text(isDropTarget ? "Release to add" : "Drop files here")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            if shelf.canPaste && !isDropTarget {
                Button { shelf.paste() } label: { ActionLabel("Paste", "doc.on.clipboard") }
                    .buttonStyle(HoverButtonStyle(shape: Capsule()))
            }
        }
    }

    private var files: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 4) {
                ForEach(shelf.items) { ShelfItemView(item: $0, shelf: shelf) }
            }
            .padding(.horizontal, 6)
            .frame(maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture { shelf.selection = [] }
    }
}

/// Button face used below the content of a tab.
struct ActionLabel: View {
    let title: String
    let symbol: String

    init(_ title: String, _ symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
            Text(title).font(.system(size: 12, weight: .medium))
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .frame(height: 26)
    }
}

/// The everyday actions, with everything else one level down.
private struct ShelfActions: View {
    let shelf: ShelfStore

    var body: some View {
        let formats = shelf.conversionFormats
        HStack(spacing: 6) {
            Menu {
                ForEach(formats) { format in
                    Button(format.title) { shelf.convertTargets(to: format) }
                }
            } label: {
                ActionLabel("Convert", "arrow.triangle.2.circlepath")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(HoverButtonStyle(shape: Capsule()))
            .fixedSize()
            .disabled(formats.isEmpty)
            .help(formats.isEmpty ? "These files cannot be converted to the same format. Select fewer." : "Convert to another format")

            // These two only show up when they make sense.
            if shelf.canMerge {
                Button { shelf.mergeTargets() } label: { ActionLabel("Merge", "doc.on.doc.fill") }
                    .buttonStyle(HoverButtonStyle(shape: Capsule()))
                    .help("Merge these PDFs into one")
            } else if shelf.canCopyText {
                Button { shelf.copyTextOfTargets() } label: { ActionLabel("Copy Text", "text.viewfinder") }
                    .buttonStyle(HoverButtonStyle(shape: Capsule()))
                    .help("Copy the text in the image")
            }

            Button { shelf.copy() } label: { ActionLabel("Copy", "doc.on.doc") }
                .buttonStyle(HoverButtonStyle(shape: Capsule()))

            Button { shelf.paste() } label: { ActionLabel("Paste", "doc.on.clipboard") }
                .buttonStyle(HoverButtonStyle(shape: Capsule()))
                .disabled(!shelf.canPaste)
                .help("Add the file or image on the clipboard")

            Menu {
                Button("AirDrop…") { shelf.airDrop() }
                Button("Copy to Folder…") { shelf.transferToFolder(move: false) }
                Button("Move to Folder…") { shelf.transferToFolder(move: true) }
                Button("Show in Finder") { shelf.reveal() }
                Divider()
                Button(shelf.selection.isEmpty ? "Clear Shelf" : "Remove from Shelf") { shelf.remove(shelf.targets) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).frame(width: 26, height: 26)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(HoverButtonStyle(shape: Circle()))
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")

            Spacer(minLength: 0)
            if !shelf.selection.isEmpty {
                Text("\(shelf.targets.count) selected")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}

/// Short-lived result of the last action, in a row of its own.
struct StatusRow: View {
    let status: StatusCenter
    let tab: NotchTab

    var body: some View {
        HStack(spacing: 6) {
            if let work = status.work.last(where: { $0.tab == tab }) {
                ProgressView().controlSize(.small)
                Text(work.text)
            } else if let message = status.message, message.tab == tab {
                Image(systemName: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(message.isError ? Color.orange : Color.green)
                Text(message.text).lineLimit(2).minimumScaleFactor(0.8)
                if let undo = message.undo {
                    Button {
                        status.clear()
                        undo()
                    } label: {
                        Text("Undo").fixedSize().padding(.horizontal, 8).frame(height: 20)
                    }
                    .buttonStyle(HoverButtonStyle(shape: Capsule(), idleOpacity: 0.15))
                }
            }
        }
        .font(.system(size: 11, weight: .medium))
        .frame(maxWidth: .infinity)
    }
}

struct ShelfItemView: View {
    let item: ShelfItem
    let shelf: ShelfStore
    @State private var thumbnail: NSImage?
    @State private var isHovered = false

    private var isSelected: Bool { shelf.selection.contains(item.id) }
    /// Thumbnails from before the notch was last closed.
    private static let thumbnails = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 200
        return cache
    }()

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if let image = thumbnail ?? Self.thumbnails.object(forKey: item.url as NSURL) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    Color.clear
                }
            }
            .frame(width: 46, height: 46)
            Text(item.url.lastPathComponent)
                .font(.system(size: 10))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(width: 68)
        .padding(5)
        .background(background, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            ShelfItemMouseArea(
                onClick: { extend in select(extend: extend) },
                onOpen: { shelf.open(item) },
                dragURLs: { isSelected ? shelf.targets.map(\.url) : [item.url] },
                dragImage: { thumbnail ?? NSWorkspace.shared.icon(forFile: item.url.path) },
                menu: makeMenu)
        }
        .overlay(alignment: .topTrailing) {
            if isHovered {
                RemoveButton(name: item.url.lastPathComponent) { shelf.remove([item]) }
                    .padding(2)
                    .help("Remove from the shelf. The file stays where it is.")
            }
        }
        .onHover { isHovered = $0 }
        .help(item.url.path)
        .task(id: item.url) { await loadThumbnail() }
    }

    private var background: Color {
        isSelected ? Color.accentColor.opacity(0.5) : Color.white.opacity(isHovered ? 0.1 : 0)
    }

    private func select(extend: Bool) {
        if extend {
            shelf.selection.formSymmetricDifference([item.id])
        } else {
            shelf.selection = shelf.selection == [item.id] ? [] : [item.id]
        }
    }

    private func makeMenu() -> NSMenu {
        // Like Finder: right-clicking outside the selection selects that file.
        if !isSelected { shelf.selection = [item.id] }
        let menu = NSMenu()
        menu.addItem(ActionMenuItem("Open") { shelf.open(item) })
        menu.addItem(ActionMenuItem("Show in Finder") { shelf.reveal() })
        menu.addItem(.separator())
        let formats = shelf.conversionFormats
        if !formats.isEmpty {
            let convert = NSMenuItem(title: "Convert to", action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for format in formats {
                submenu.addItem(ActionMenuItem(format.title) { shelf.convertTargets(to: format) })
            }
            convert.submenu = submenu
            menu.addItem(convert)
        }
        if shelf.canMerge { menu.addItem(ActionMenuItem("Merge PDFs") { shelf.mergeTargets() }) }
        if shelf.canCopyText { menu.addItem(ActionMenuItem("Copy Text") { shelf.copyTextOfTargets() }) }
        menu.addItem(ActionMenuItem("Copy") { shelf.copy() })
        menu.addItem(ActionMenuItem("AirDrop…") { shelf.airDrop() })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Remove from Shelf") { shelf.remove(shelf.targets) })
        return menu
    }

    private func loadThumbnail() async {
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url, size: CGSize(width: 48, height: 48), scale: 2, representationTypes: [.icon, .thumbnail])
        guard let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage else { return }
        thumbnail = image
        Self.thumbnails.setObject(image, forKey: item.url as NSURL)
    }
}
