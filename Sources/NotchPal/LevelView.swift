import NotchPalCore
import SwiftUI

extension Level {
    var symbol: String {
        switch kind {
        case .brightness: return value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if isMuted || value == 0 { return "speaker.slash.fill" }
            return value < 0.34 ? "speaker.wave.1.fill" : value < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        }
    }

    var title: String { kind == .volume ? "Volume" : "Brightness" }
}

/// Icon and level on either side of the closed notch.
struct LevelWings: View {
    let level: Level
    let asNumber: Bool
    let notchWidth: CGFloat
    let wingWidth: CGFloat

    var body: some View {
        HStack(spacing: notchWidth) {
            Image(systemName: level.symbol)
                .font(.system(size: 14, weight: .medium))
                // As wide as the widest, so that it does not jump.
                .frame(width: 24, alignment: .leading)
                .frame(width: wingWidth - 32, alignment: .leading)
                .padding(.horizontal, 16)
            LevelValue(level: level, asNumber: asNumber)
                .frame(width: wingWidth - 28, alignment: .trailing)
                .padding(.horizontal, 14)
        }
        .foregroundStyle(Color.white)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.title)
        .accessibilityValue("\(level.percent)%")
    }
}

/// The same in one piece, below an island.
struct LevelCapsule: View {
    let level: Level
    let asNumber: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: level.symbol).font(.system(size: 14, weight: .medium)).frame(width: 22)
            if asNumber { Spacer() }
            LevelValue(level: level, asNumber: asNumber)
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 16)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.title)
        .accessibilityValue("\(level.percent)%")
    }
}

struct LevelValue: View {
    let level: Level
    let asNumber: Bool

    var body: some View {
        if asNumber {
            Text("\(level.percent)%").font(.system(size: 13, weight: .semibold).monospacedDigit())
        } else {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25))
                    Capsule().fill(Color.white)
                        .frame(width: geometry.size.width * CGFloat(level.isMuted ? 0 : level.value))
                }
            }
            .frame(height: 5)
            .animation(.easeOut(duration: 0.12), value: level)
        }
    }
}
