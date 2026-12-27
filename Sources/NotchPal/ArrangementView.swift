import NotchPalCore
import SwiftUI

struct ArrangementView: View {
    let store: ArrangementStore

    var body: some View {
        if store.arrangements.isEmpty {
            VStack(spacing: 10) {
                TabPlaceholder(symbol: "macwindow.on.rectangle", text: "Save where your windows are, and get them back with one click")
                saveButton
            }
        } else {
            VStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 4) {
                        ForEach(store.arrangements) { ArrangementCard(arrangement: $0, store: store) }
                    }
                    .padding(.horizontal, 6)
                    .frame(maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                HStack {
                    saveButton
                    Spacer()
                    if !store.isTrusted {
                        Text("Needs permission to move windows").font(.system(size: 11)).foregroundStyle(Color.orange)
                        Button { WindowMover.requestAccess() } label: { ActionLabel("Allow…", "lock.open") }
                            .buttonStyle(HoverButtonStyle(shape: Capsule()))
                    }
                }
            }
        }
    }

    private var saveButton: some View {
        Button { store.saveCurrent() } label: { ActionLabel("Save Current Windows", "plus") }
            .buttonStyle(HoverButtonStyle(shape: Capsule()))
    }
}

private struct ArrangementCard: View {
    let arrangement: WindowArrangement
    let store: ArrangementStore
    @State private var isHovered = false
    @State private var name = ""
    @FocusState private var isNaming: Bool

    var body: some View {
        VStack(spacing: 4) {
            Button { store.apply(arrangement) } label: { ArrangementPicture(windows: arrangement.windows) }
                .buttonStyle(HoverButtonStyle(shape: RoundedRectangle(cornerRadius: 7), idleOpacity: 0.08))
                .help("Put these windows back in place")
                .accessibilityLabel("Arrange \(arrangement.name)")
            if store.renaming == arrangement.id {
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.center)
                    .focused($isNaming)
                    .onSubmit { store.rename(arrangement.id, to: name) }
                    .onExitCommand { store.renaming = nil }
                    .onAppear {
                        name = arrangement.name
                        takeKeyboard()
                    }
                    // The panel may only get the keyboard after the field is there.
                    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in takeKeyboard() }
            } else {
                Text(arrangement.name).lineLimit(1).truncationMode(.middle)
            }
        }
        .font(.system(size: 10))
        .frame(width: 92)
        .padding(5)
        .overlay(alignment: .topTrailing) {
            if isHovered { RemoveButton(name: arrangement.name) { store.remove(arrangement) }.padding(2) }
        }
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Arrange Windows") { store.apply(arrangement) }
            Button("Replace with Current Windows") { store.update(arrangement) }
            Button("Rename…") { store.renaming = arrangement.id }
            Divider()
            Button("Remove") { store.remove(arrangement) }
        }
    }

    /// Asking for the focus again only does something if it was given up before.
    private func takeKeyboard() {
        isNaming = false
        Task { isNaming = true }
    }
}

/// Small drawing of where the windows go, one rectangle per display.
private struct ArrangementPicture: View {
    let windows: [WindowArrangement.Window]

    var body: some View {
        let displays = windows.reduce(into: [String]()) { if !$0.contains($1.display) { $0.append($1.display) } }.prefix(3)
        HStack(spacing: 3) {
            ForEach(Array(displays), id: \.self) { display in
                GeometryReader { geometry in
                    // The list starts with the window in front.
                    ForEach(Array(windows.enumerated().reversed()), id: \.offset) { _, window in
                        if window.display == display { picture(of: window, in: geometry.size) }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        .padding(4)
        .frame(width: 88, height: 52)
    }

    private func picture(of window: WindowArrangement.Window, in size: CGSize) -> some View {
        let frame = window.frame(in: CGRect(origin: .zero, size: size)).insetBy(dx: 0.75, dy: 0.75)
        let icon = min(16, frame.width - 4, frame.height - 4)
        return RoundedRectangle(cornerRadius: 3)
            .fill(Color(white: 0.42))
            .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5) }
            .overlay { if icon > 6 { AppIcon(identifier: window.app).frame(width: icon, height: icon) } }
            .frame(width: max(1, frame.width), height: max(1, frame.height))
            .offset(x: frame.minX, y: frame.minY)
    }
}
