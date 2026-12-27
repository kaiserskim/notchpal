import AppKit
import SwiftUI

/// Solid black where it continues the notch, turning into glass below it.
struct NotchBackground: View {
    let model: NotchModel
    let artwork: NSImage?

    /// Black left over the glass, just enough for white text on a white window.
    private static let dimming: Double = {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { return 0.35 }
        #endif
        return 0.2
    }()

    var body: some View {
        let isClosed = model.mode == .closed
        let isIsland = model.kind == .island
        // The corners of the notch grow with it. At rest the shape must hide
        // behind them completely, so it is rounder than they are.
        let scale = model.notchSize.height / 32
        let shape = isIsland ? NotchShape(topRadius: 0, bottomRadius: isClosed ? 17 : 26, isFloating: true)
            : NotchShape(topRadius: isClosed ? (model.isAtRest ? 0 : 5) : 10,
                         bottomRadius: isClosed ? (model.isAtRest ? 15 : 11) * scale : 28)
        let height = model.contentSize(for: model.mode).height
        let notchPart = model.notchSize.height / height
        ZStack {
            if !isClosed || isIsland { GlassLayer(shape: shape).transition(.opacity) }
            if model.mode == .open, model.tab == .music, let artwork {
                // A hint of the album's colors behind the player. An overlay, because
                // it is taller than the notch and must not make that any larger.
                Color.clear
                    .overlay(alignment: .leading) {
                        Image(nsImage: artwork).resizable().frame(width: 280, height: 200).blur(radius: 50).opacity(0.4)
                    }
                    .clipShape(shape)
                    .transition(.opacity)
            }
            if isIsland { shape.fill(Color.black.opacity(Self.dimming)) } else { shape.fill(LinearGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: min(1, notchPart)),
                    .init(color: .black.opacity(isClosed ? 1 : Self.dimming), location: min(1, notchPart + 36 / height)),
                    .init(color: .black.opacity(isClosed ? 1 : Self.dimming), location: 1),
                ],
                startPoint: .top, endPoint: .bottom)) }
        }
    }
}

/// Liquid Glass on macOS 26 and later, a blurred material before that.
private struct GlassLayer: View {
    let shape: NotchShape

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            // The regular kind is almost black in dark mode.
            Color.clear.glassEffect(.clear, in: shape)
        } else {
            material
        }
        #else
        material
        #endif
    }

    private var material: some View {
        BlurredMaterial()
            .clipShape(shape)
            .overlay { shape.stroke(Color.white.opacity(0.12), lineWidth: 1) }
            .shadow(color: .black.opacity(0.4), radius: 14, y: 5)
    }
}

private struct BlurredMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        // The panel is never the key window, which would otherwise dim it.
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Button that lights up under the pointer. It is a plain fill because glass is
/// not meant to be stacked on glass.
struct HoverButtonStyle<S: Shape>: ButtonStyle {
    let shape: S
    var idleOpacity = 0.1

    func makeBody(configuration: Configuration) -> some View {
        HoverButton(configuration: configuration, shape: shape, idleOpacity: idleOpacity)
    }
}

private struct HoverButton<S: Shape>: View {
    let configuration: ButtonStyleConfiguration
    let shape: S
    let idleOpacity: Double
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .background(Color.white.opacity(isHovered && isEnabled ? idleOpacity + 0.12 : idleOpacity), in: shape)
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.35)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}
