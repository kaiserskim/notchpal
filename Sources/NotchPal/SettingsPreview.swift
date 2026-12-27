import NotchPalCore
import SwiftUI

/// A small picture of the screen on top of each page. It shows what the options
/// below do, and changes along with them.
struct SettingsPreview: View {
    let page: SettingsPage
    let settings: Preferences
    let isIsland: Bool

    private static let height: CGFloat = 148

    var body: some View {
        let isOn = page.features.isEmpty || page.features.contains { settings[keyPath: $0.isOn] }
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.36, green: 0.55, blue: 0.95), Color(red: 0.62, green: 0.45, blue: 0.93),
                                    Color(red: 0.96, green: 0.58, blue: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if page == .windows { windows.padding(.top, 14) }
            Rectangle().fill(.white.opacity(0.22)).frame(height: 14)
            notch
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .saturation(isOn ? 1 : 0)
        .opacity(isOn ? 1 : 0.55)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .listRowInsets(EdgeInsets())
        .environment(\.colorScheme, .dark)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: settings.tabs)
        .accessibilityHidden(true)
    }

    // MARK: The notch

    @ViewBuilder private var notch: some View {
        switch page {
        case .general:
            if let tab = settings.tabs.first { open(tab) { symbol(settings.openingTab ?? tab) } } else { closed { EmptyView() } }
        case .music:
            HStack(alignment: .top, spacing: 26) {
                if !isIsland { closed(wing: settings.showMusicInNotch ? 18 : 0) { wings } }
                open(.music, width: 236) { player }
            }
        case .files: open(.files) { files }
        case .clipboard: open(.clipboard) { clipboard }
        case .notes: open(.notes) { note }
        case .windows: closed { EmptyView() }
        case .levels: closed(wing: 58) { level }
        }
    }

    private static let camera = CGSize(width: 74, height: 14)

    private func closed(wing: CGFloat = 0, @ViewBuilder content: () -> some View) -> some View {
        ZStack {
            NotchShape(topRadius: 3, bottomRadius: 6).fill(.black)
            content()
        }
        .frame(width: Self.camera.width + 2 * wing, height: Self.camera.height + (wing > 0 ? 4 : 0))
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: wing)
    }

    private func open(_ tab: NotchTab, width: CGFloat = 330, @ViewBuilder content: () -> some View) -> some View {
        let shape = NotchShape(topRadius: 5, bottomRadius: 17)
        return VStack(spacing: 0) {
            HStack(spacing: 7) {
                ForEach(settings.tabs) { item in
                    Image(systemName: item.symbol)
                        .foregroundStyle(item == tab ? .white : .white.opacity(0.5))
                        .transition(.scale.combined(with: .opacity))
                }
                Spacer()
                Image(systemName: "gearshape.fill").foregroundStyle(.white.opacity(0.8))
            }
            .font(.system(size: 9, weight: .medium))
            .padding(.horizontal, 12)
            .frame(height: 20)
            content().frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 14).padding(.bottom, 10)
        }
        .frame(width: width, height: 122)
        .background {
            shape.fill(LinearGradient(stops: [.init(color: .black, location: 0.12), .init(color: .black.opacity(0.62), location: 0.45)],
                                      startPoint: .top, endPoint: .bottom))
            shape.stroke(.white.opacity(0.12), lineWidth: 0.5)
        }
        // The colors of the album end where the notch does.
        .clipShape(shape)
    }

    private func symbol(_ tab: NotchTab) -> some View {
        VStack(spacing: 5) {
            Image(systemName: tab.symbol).font(.system(size: 20))
            Text(tab.title).font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(.white.opacity(0.75))
    }

    // MARK: Music

    private static let cover = LinearGradient(colors: [.orange, .pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)

    private var wings: some View {
        HStack {
            RoundedRectangle(cornerRadius: 3).fill(Self.cover).frame(width: 11, height: 11)
            Spacer()
            Image(systemName: "waveform").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
        }
        .padding(.horizontal, 5)
        .opacity(settings.showMusicInNotch ? 1 : 0)
    }

    private var player: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 9).fill(Self.cover).frame(width: 66, height: 66)
            VStack(alignment: .leading, spacing: 6) {
                line(82, 0.9)
                line(54, 0.45)
                HStack(spacing: 14) {
                    ForEach(["backward.fill", "pause.fill", "forward.fill"], id: \.self) { Image(systemName: $0) }
                }
                .font(.system(size: 11)).foregroundStyle(.white).frame(maxWidth: .infinity)
                line(nil, 0.3).overlay(alignment: .leading) { line(48, 0.9) }
            }
        }
        .background {
            if settings.tintWithArtwork {
                Ellipse().fill(Self.cover).frame(width: 190, height: 84).blur(radius: 26).opacity(0.75).offset(x: -46)
            }
        }
    }

    private func line(_ width: CGFloat?, _ opacity: Double) -> some View {
        Capsule().fill(.white.opacity(opacity)).frame(width: width, height: 4)
    }

    // MARK: Files, clipboard and notes

    private var files: some View {
        VStack(spacing: 9) {
            HStack(spacing: 16) {
                ForEach(["doc.richtext.fill", "photo.fill", "doc.text.fill"], id: \.self) { name in
                    Image(systemName: name).font(.system(size: 17)).foregroundStyle(.white.opacity(0.85))
                        .frame(width: 38, height: 38).background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            HStack(spacing: 6) {
                chip("Convert")
                if settings.mergePDFs { chip("Merge") }
                if settings.copyTextFromImages { chip("Copy Text") }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: [settings.mergePDFs, settings.copyTextFromImages])
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.system(size: 9, weight: .medium)).foregroundStyle(.white)
            .padding(.horizontal, 9).frame(height: 18).background(.white.opacity(0.18), in: Capsule())
            .transition(.scale.combined(with: .opacity))
    }

    private var clipboard: some View {
        VStack(spacing: 4) {
            clip("safari.fill", line(150, 0.7))
            clip("envelope.fill", line(196, 0.7))
            if settings.clipboardImages {
                clip("photo.fill", RoundedRectangle(cornerRadius: 3).fill(Self.cover).frame(width: 30, height: 13))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: settings.clipboardImages)
    }

    private func clip(_ symbol: String, _ content: some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 9)).foregroundStyle(.white.opacity(0.8)).frame(width: 14)
            content
            Spacer()
        }
        .padding(.horizontal, 9).frame(height: 22)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
    }

    /// In the real font and size.
    private var note: some View {
        Text("Groceries\nMilk, eggs, 2 lemons")
            .font(.system(size: CGFloat(settings.noteTextSize), design: settings.noteMonospaced ? .monospaced : .default))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(10)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
    }

    // MARK: Windows and levels

    private var windows: some View {
        // Twice the size it would have at this scale, or it would not be seen.
        let gap = settings.windowGap / 2
        return HStack(spacing: gap) {
            ForEach(0..<2, id: \.self) { index in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 4) {
                        ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0).frame(width: 6, height: 6) }
                    }
                    ForEach([88.0, 120, 70], id: \.self) { Capsule().fill(.black.opacity(0.13)).frame(width: $0, height: 5) }
                    Spacer(minLength: 0)
                }
                .padding(9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(index == 0 ? Color.white : Color(white: 0.95), in: RoundedRectangle(cornerRadius: gap > 0 ? 8 : 0))
            }
        }
        .padding(gap)
        .animation(.easeOut(duration: 0.15), value: gap)
    }

    private var level: some View {
        let level = Level(kind: settings.showVolume || !settings.showBrightness ? .volume : .brightness, value: 0.6)
        return HStack {
            Image(systemName: level.symbol).font(.system(size: 9)).foregroundStyle(.white)
            Spacer()
            LevelValue(level: level, asNumber: settings.levelAsNumber)
                .scaleEffect(settings.levelAsNumber ? 0.72 : 1, anchor: .trailing)
                .frame(width: 40, alignment: .trailing)
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 8)
    }
}
