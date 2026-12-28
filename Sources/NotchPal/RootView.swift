import NotchPalCore
import SwiftUI

/// Hangs from the top edge: small outward curves where it meets the edge of the
/// screen, large round corners at the bottom, like the notch itself. Below an
/// island it floats, with four round corners.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    var isFloating = false

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { (topRadius, bottomRadius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        if isFloating {
            return Path(roundedRect: rect, cornerRadius: min(bottomRadius, rect.height / 2), style: .continuous)
        }
        let top = min(topRadius, rect.height / 2)
        let bottom = min(bottomRadius, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX - top, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + top), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - bottom))
        path.addQuadCurve(to: CGPoint(x: rect.minX + bottom, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - bottom, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - bottom), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + top))
        path.addQuadCurve(to: CGPoint(x: rect.maxX + top, y: rect.minY), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// Everything the tabs show.
@MainActor
struct Features {
    let settings: Preferences
    let status: StatusCenter
    let media: MediaController
    let shelf: ShelfStore
    let clipboard: ClipboardStore
    let notes: NotesStore
    let arrangements: ArrangementStore
    let levels: LevelMonitor
}

struct RootView: View {
    let model: NotchModel
    let features: Features
    let close: () -> Void
    let openSettings: () -> Void
    @State private var hoveredTab: NotchTab?

    private var settings: Preferences { features.settings }
    private var media: MediaController { features.media }

    var body: some View {
        let size = model.contentSize(for: model.mode)
        ZStack(alignment: .top) {
            NotchBackground(model: model, artwork: settings.tintWithArtwork ? media.artwork : nil)
            content.clipped()
        }
        .opacity(model.isAtRest && model.kind == .island ? 0 : 1)
        // From the top, so that nothing that is too large can push the tabs up.
        .frame(width: size.width, height: size.height, alignment: .top)
        // Room for the shadow, and for an animation to overshoot.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: size)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch model.mode {
        case .closed:
            if let level = model.level, model.kind == .island {
                LevelCapsule(level: level, asNumber: settings.levelAsNumber).transition(.opacity)
            } else if let level = model.level {
                LevelWings(level: level, asNumber: settings.levelAsNumber,
                           notchWidth: model.notchSize.width, wingWidth: model.wingWidth)
                    .transition(.opacity)
            } else if model.showsWings {
                MusicWings(media: media, notchWidth: model.notchSize.width, wingWidth: model.wingWidth)
                    .transition(.opacity)
            }
        case .open:
            openContent.transition(.opacity)
        case .windows:
            SnapPickerView(model: model).transition(.opacity)
        }
    }

    /// There is only room for names with two tabs.
    private var hasTabTitles: Bool { model.tabs.count == 2 }

    private var openContent: some View {
        VStack(spacing: 0) {
            // The notch itself sits in the gap.
            HStack(spacing: 2) {
                if model.tabs.count > 1 {
                    ForEach(model.tabs) { tab in
                        TabButton(tab: tab, isSelected: tab == model.tab, showsTitle: hasTabTitles) { settings.selectedTab = tab }
                            .onHover { isHovered in
                                if isHovered { hoveredTab = tab } else if hoveredTab == tab { hoveredTab = nil }
                            }
                    }
                }
                Spacer()
                if let level = model.level {
                    Image(systemName: level.symbol).font(.system(size: 11)).frame(width: 20)
                    LevelValue(level: level, asNumber: settings.levelAsNumber).frame(width: 56).padding(.trailing, 6)
                } else if model.tabs.count > 1, !hasTabTitles {
                    // Says what an icon stands for, right when it is pointed at.
                    Text((hoveredTab ?? model.tab).title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4)
                        .accessibilityHidden(true)
                }
                Button(action: openSettings) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 12))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(HoverButtonStyle(shape: Circle(), idleOpacity: 0))
                .help("Settings")
                .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 12)
            .frame(height: model.headerHeight)

            Group {
                switch model.tab {
                case .music: MediaView(media: media)
                case .files: ShelfView(shelf: features.shelf, isDropTarget: model.isDropTarget)
                case .clipboard: ClipboardView(clipboard: features.clipboard)
                case .notes: NotesView(notes: features.notes, settings: settings, close: close)
                case .windows: ArrangementView(store: features.arrangements)
                }
            }
            .transition(.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(EdgeInsets(top: 6, leading: 18, bottom: 16, trailing: 18))
            .frame(height: NotchModel.bodyHeight)

            if model.showsNote {
                StatusRow(status: features.status, tab: model.tab)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
                    .frame(height: NotchModel.noteHeight)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: model.tab)
    }
}

private struct TabButton: View {
    let tab: NotchTab
    let isSelected: Bool
    let showsTitle: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: tab.symbol).font(.system(size: showsTitle ? 10 : 12, weight: showsTitle ? .semibold : .medium))
                if showsTitle { Text(tab.title).font(.system(size: 11, weight: .medium)) }
            }
            .foregroundStyle(isSelected ? Color.white : Color.secondary)
            .fixedSize()
            .padding(.horizontal, showsTitle ? 9 : 0)
            .frame(width: showsTitle ? nil : 27, height: 22)
        }
        .buttonStyle(HoverButtonStyle(shape: Capsule(), idleOpacity: isSelected ? 0.2 : 0))
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SnapPickerView: View {
    let model: NotchModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(model.picker.tiles.enumerated()), id: \.offset) { _, tile in
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: tile.width, height: tile.height)
                    .offset(x: tile.minX, y: tile.minY)
            }
            ForEach(model.picker.zones) { zone in
                let isHovered = zone.layout == model.hoveredLayout
                RoundedRectangle(cornerRadius: 7)
                    .fill(isHovered ? Color.accentColor : Color.white.opacity(0.22))
                    .overlay {
                        if zone.layout == .restore {
                            Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .semibold))
                        }
                    }
                    .padding(3)
                    .frame(width: zone.rect.width, height: zone.rect.height)
                    .offset(x: zone.rect.minX, y: zone.rect.minY)
                    .animation(.easeOut(duration: 0.12), value: isHovered)
            }
            Text(caption)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(model.canMoveWindows ? Color.secondary : Color.orange)
                .frame(width: model.picker.size.width, height: 20)
                .offset(y: model.picker.size.height - 23)
        }
        .frame(width: model.picker.size.width, height: model.picker.size.height, alignment: .topLeading)
    }

    private var caption: String {
        guard model.canMoveWindows else { return AppControl.isTrusted ? "Needs permission for this app. Drop here to allow it." : "Needs permission to move windows. Drop here to allow it." }
        return model.hoveredLayout?.title ?? "Drop the window on a layout"
    }
}
