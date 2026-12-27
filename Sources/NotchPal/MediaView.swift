import NotchPalCore
import SwiftUI

struct ArtworkView: View {
    let image: NSImage?
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").foregroundStyle(.secondary)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

/// Album cover and a playing indicator on either side of the closed notch.
struct MusicWings: View {
    let media: MediaController
    let notchWidth: CGFloat
    let wingWidth: CGFloat

    var body: some View {
        HStack(spacing: notchWidth) {
            ArtworkView(image: media.artwork, cornerRadius: 5)
                .padding(6)
                .frame(width: wingWidth)
            Image(systemName: "waveform")
                .symbolEffect(.variableColor.iterative, isActive: media.nowPlaying?.isPlaying == true)
                .foregroundStyle(Color.white)
                .frame(width: wingWidth)
        }
        .accessibilityHidden(true)
    }
}

struct MediaView: View {
    let media: MediaController

    var body: some View {
        if let track = media.nowPlaying {
            HStack(spacing: 14) {
                Button(action: media.openPlayer) {
                    ArtworkView(image: media.artwork, cornerRadius: 10).frame(width: 104, height: 104)
                }
                .buttonStyle(.plain)
                .help("Open the player")
                .accessibilityLabel("Open the player")

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.headline).lineLimit(1).help(track.title)
                    Text(track.artist ?? track.album ?? " ")
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 4)
                    controls(isPlaying: track.isPlaying)
                    Spacer(minLength: 4)
                    ProgressScrubber(track: track, onSeek: media.seek)
                }
                .frame(height: 112)
            }
        } else {
            Text("Music controls are not working on this version of macOS. Check for a NotchPal update.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func controls(isPlaying: Bool) -> some View {
        HStack(spacing: 20) {
            control("backward.fill", "Previous", size: 15) { media.send(.previous) }
            control(isPlaying ? "pause.fill" : "play.fill", isPlaying ? "Pause" : "Play", size: 22) {
                media.send(.togglePlayPause)
            }
            control("forward.fill", "Next", size: 15) { media.send(.next) }
        }
        .frame(maxWidth: .infinity)
    }

    private func control(_ symbol: String, _ label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct ProgressScrubber: View {
    let track: NowPlaying
    let onSeek: (TimeInterval) -> Void
    @State private var dragFraction: Double?

    var body: some View {
        if let duration = track.duration {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let elapsed = dragFraction.map { $0 * duration } ?? track.elapsed(at: context.date)
                VStack(spacing: 3) {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.2))
                            Capsule().fill(Color.white)
                                .frame(width: geometry.size.width * min(1, elapsed / duration))
                        }
                        .frame(height: 4)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { dragFraction = min(1, max(0, $0.location.x / geometry.size.width)) }
                            .onEnded { _ in
                                if let dragFraction { onSeek(dragFraction * duration) }
                                dragFraction = nil
                            })
                    }
                    .frame(height: 12)
                    HStack {
                        Text(formatPlaybackTime(elapsed))
                        Spacer()
                        Text(formatPlaybackTime(duration))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
