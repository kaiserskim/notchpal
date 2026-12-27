import NotchPalCore
import SwiftUI

/// Hangs from the top edge: small outward curves where it meets the edge of the
/// screen, large round corners at the bottom, like the notch itself.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { (topRadius, bottomRadius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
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

struct RootView: View {
    let model: NotchModel
    let media: MediaController
    let shelf: ShelfStore
    let openSettings: () -> Void

    var body: some View {
        let size = model.contentSize(for: model.mode)
        let isClosed = model.mode == .closed
        ZStack(alignment: .top) {
            // Without wings the closed shape must hide completely behind the notch.
            NotchShape(topRadius: isClosed ? (model.showsWings ? 5 : 0) : 10, bottomRadius: isClosed ? 10 : 24)
                .fill(Color.black)
            content
                .clipped()
        }
        .frame(width: size.width, height: size.height)
        .shadow(color: .black.opacity(isClosed ? 0 : 0.45), radius: 12, y: 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: model.showsWings)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch model.mode {
        case .closed:
            if model.showsWings {
                MusicWings(media: media, notchWidth: model.notchSize.width, wingWidth: model.wingWidth)
                    .transition(.opacity)
            }
        case .open:
            openContent.transition(.opacity)
        case .windows:
            SnapPickerView(model: model).transition(.opacity)
        }
    }

    private var openContent: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(action: openSettings) {
                    Image(systemName: "gearshape.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Settings")
                .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 20)
            .frame(height: model.notchSize.height)

            HStack(spacing: 16) {
                if media.nowPlaying != nil || media.isUnavailable {
                    MediaView(media: media).frame(width: 280)
                }
                ShelfView(shelf: shelf, isDropTarget: model.isDropTarget)
            }
            .padding(EdgeInsets(top: 4, leading: 18, bottom: 16, trailing: 18))
            .frame(height: NotchModel.bodyHeight)
        }
    }
}

struct SnapPickerView: View {
    let model: NotchModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(model.picker.tiles.enumerated()), id: \.offset) { _, tile in
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(0.07))
                    .frame(width: tile.width, height: tile.height)
                    .offset(x: tile.minX, y: tile.minY)
            }
            ForEach(model.picker.zones) { zone in
                let isHovered = zone.layout == model.hoveredLayout
                RoundedRectangle(cornerRadius: 5)
                    .fill(isHovered ? Color.accentColor : Color.white.opacity(0.2))
                    .overlay {
                        if zone.layout == .restore { Image(systemName: "arrow.uturn.backward") }
                    }
                    .padding(2)
                    .frame(width: zone.rect.width, height: zone.rect.height)
                    .offset(x: zone.rect.minX, y: zone.rect.minY)
            }
            Text(caption)
                .font(.caption)
                .foregroundStyle(model.canMoveWindows ? Color.secondary : Color.orange)
                .frame(width: model.picker.size.width, height: 20)
                .offset(y: model.picker.size.height - 23)
        }
        .frame(width: model.picker.size.width, height: model.picker.size.height, alignment: .topLeading)
        .opacity(model.canMoveWindows ? 1 : 0.8)
    }

    private var caption: String {
        guard model.canMoveWindows else { return "Drop here to give NotchPal permission to move windows" }
        return model.hoveredLayout?.title ?? "Drop the window on a layout"
    }
}
