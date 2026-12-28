import NotchPalCore
import SwiftUI

struct ClipboardView: View {
    let clipboard: ClipboardStore

    var body: some View {
        if clipboard.history.entries.isEmpty {
            TabPlaceholder(symbol: "list.clipboard", text: clipboard.isBlocked
                ? "Set NotchPal to Allow in System Settings › Privacy & Security › Paste from Other Apps."
                : "What you copy next shows up here")
        } else {
            VStack(spacing: 8) {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(clipboard.history.entries) { ClipboardRow(entry: $0, clipboard: clipboard) }
                    }
                    .padding(4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                HStack {
                    Text("Click to copy again").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Button { clipboard.clear() } label: { ActionLabel("Clear", "trash") }
                        .buttonStyle(HoverButtonStyle(shape: Capsule()))
                        .help("Forget everything in this list")
                }
            }
        }
    }
}

private struct ClipboardRow: View {
    let entry: ClipboardEntry
    let clipboard: ClipboardStore
    @State private var isHovered = false
    @State private var thumbnail: NSImage?

    var body: some View {
        Button { clipboard.copy(entry) } label: {
            HStack(spacing: 8) {
                AppIcon(identifier: entry.source).frame(width: 16, height: 16)
                if case .image = entry.content {
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 3)).frame(maxWidth: 60, maxHeight: 18)
                    }
                    Text(entry.title).foregroundStyle(.secondary)
                } else {
                    Text(entry.title)
                }
                Spacer(minLength: 0)
                if clipboard.current == entry.id {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.green)
                }
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .padding(.leading, 8)
            .padding(.trailing, 30)
            // Four of them fit without cutting one off.
            .frame(height: 23)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(HoverButtonStyle(shape: RoundedRectangle(cornerRadius: 7), idleOpacity: 0))
        .accessibilityLabel(entry.title)
        .overlay(alignment: .trailing) {
            if isHovered { RemoveButton(name: entry.title) { clipboard.remove(entry) }.padding(.trailing, 6) }
        }
        .onHover { isHovered = $0 }
        .task {
            if case .image = entry.content { thumbnail = await clipboard.thumbnail(of: entry) }
        }
    }
}

/// Shown where a tab has nothing to show yet.
struct TabPlaceholder: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 22))
            Text(text).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: 380)
    }
}

/// The small × on something the pointer is over.
struct RemoveButton: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 8, weight: .bold))
                .frame(width: 18, height: 18)
                .background(Color.black.opacity(0.7), in: Circle())
        }
        .buttonStyle(HoverButtonStyle(shape: Circle(), idleOpacity: 0.15))
        .accessibilityLabel("Remove \(name)")
    }
}

struct AppIcon: View {
    let identifier: String?
    @MainActor private static var icons: [String: NSImage] = [:]

    var body: some View {
        Image(nsImage: Self.icon(identifier ?? "")).resizable()
    }

    @MainActor private static func icon(_ identifier: String) -> NSImage {
        if let icon = icons[identifier] { return icon }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
        // Drawn at its smallest size, the large ones take megabytes.
        let small = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { icon.draw(in: $0); return true }
        icons[identifier] = small
        return small
    }
}
