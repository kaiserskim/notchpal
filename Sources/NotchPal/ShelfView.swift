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
                if shelf.items.isEmpty {
                    Text(isDropTarget ? "Release to add" : "Drop files here to copy, move or convert them")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(shelf.items) { ShelfItemView(item: $0, shelf: shelf) }
                        }
                        .padding(.horizontal, 8)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(isDropTarget ? 0.14 : 0.05))
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isDropTarget ? Color.accentColor : Color.white.opacity(0.12),
                                  style: StrokeStyle(lineWidth: 1, dash: shelf.items.isEmpty ? [5, 4] : []))
            }
            .contentShape(Rectangle())
            .onTapGesture { shelf.selection = [] }

            toolbar.frame(height: 26)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            ShelfButton("Paste files or an image from the clipboard", "doc.on.clipboard") { shelf.paste() }
            if !shelf.items.isEmpty {
                ShelfButton("Copy to the clipboard", "doc.on.doc") { shelf.copy() }
                convertMenu
                ShelfButton("Copy to a folder…", "folder.badge.plus") { shelf.transferToFolder(move: false) }
                ShelfButton("Move to a folder…", "folder") { shelf.transferToFolder(move: true) }
                ShelfButton("AirDrop", "dot.radiowaves.left.and.right") { shelf.airDrop() }
                ShelfButton("Take off the shelf (originals are kept)", "xmark") { shelf.removeTargets() }
            }
            Spacer(minLength: 4)
            status
        }
    }

    @ViewBuilder private var convertMenu: some View {
        let formats = shelf.conversionFormats
        Menu {
            ForEach(formats) { format in
                Button(format.title) { shelf.convertTargets(to: format) }
            }
        } label: {
            Image(systemName: "arrow.triangle.2.circlepath")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 26, height: 24)
        .disabled(formats.isEmpty)
        .help(formats.isEmpty ? "These files have no format in common to convert to" : "Convert")
        .accessibilityLabel("Convert")
    }

    @ViewBuilder private var status: some View {
        if shelf.runningConversions > 0 {
            ProgressView().controlSize(.small)
            Text("Converting…").font(.caption).foregroundStyle(.secondary)
        } else if let message = shelf.message {
            Text(message.text)
                .font(.caption2)
                .foregroundStyle(message.isError ? Color.orange : Color.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .help(message.text)
        } else if !shelf.items.isEmpty {
            let count = shelf.targets.count
            Text(shelf.selection.isEmpty ? "All \(count)" : "\(count) selected")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct ShelfButton: View {
    let label: String
    let symbol: String
    let action: () -> Void
    @State private var isHovered = false

    init(_ label: String, _ symbol: String, action: @escaping () -> Void) {
        self.label = label
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 26, height: 24)
                .background(Color.white.opacity(isHovered ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct ShelfItemView: View {
    let item: ShelfItem
    let shelf: ShelfStore
    @State private var thumbnail: NSImage?

    private var isSelected: Bool { shelf.selection.contains(item.id) }
    private var image: NSImage { thumbnail ?? NSWorkspace.shared.icon(forFile: item.url.path) }

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 48, height: 48)
            Text(item.url.lastPathComponent)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(width: 68)
        .padding(5)
        .background(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            ShelfItemMouseArea(
                onClick: { extend in select(extend: extend) },
                onOpen: { shelf.open(item) },
                dragURLs: { isSelected ? shelf.targets.map(\.url) : [item.url] },
                dragImage: { image },
                menu: makeMenu)
        }
        .help(item.url.path)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.url.lastPathComponent)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .task(id: item.url) { await loadThumbnail() }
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
        menu.addItem(ActionMenuItem("Copy") { shelf.copy() })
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
        menu.addItem(ActionMenuItem("Copy to Folder…") { shelf.transferToFolder(move: false) })
        menu.addItem(ActionMenuItem("Move to Folder…") { shelf.transferToFolder(move: true) })
        menu.addItem(ActionMenuItem("AirDrop") { shelf.airDrop() })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Take off the Shelf") { shelf.removeTargets() })
        return menu
    }

    private func loadThumbnail() async {
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url, size: CGSize(width: 48, height: 48), scale: 2, representationTypes: .thumbnail)
        thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}
