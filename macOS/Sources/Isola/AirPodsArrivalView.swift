import SwiftUI

/// The optional reading is separate from the existence of a connection card:
/// "Connected" is always real even when macOS hasn't reported any percentages.
struct AirPodsConnectionPresentation {
    let reading: AirPodsReading?
}

struct AirPodsArrivalView: View {
    let banner: IslandBanner
    let connection: AirPodsConnectionPresentation
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: banner.symbol)
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 48, height: 50)
                .background {
                    Circle().fill(Color.islandFill)
                }
                .scaleEffect(arrived || reduceMotion ? 1 : 0.86)
                .opacity(arrived ? 1 : 0)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(banner.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Circle().fill(.green).frame(width: 5, height: 5).accessibilityHidden(true)
                    Text("Connected").font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.islandSecondary)
                }
                if let reading = connection.reading, !reading.levels.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(AirPodsPart.allCases, id: \.self) { part in
                            if let level = reading.levels[part] {
                                charge(part, level: level)
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
            .animation(Motion.settle, value: connection.reading?.levels)
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived || reduceMotion ? 0 : 4)
        }
        .padding(.horizontal, AppState.cardMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .onAppear { withAnimation(Motion.arrive) { arrived = true } }
    }

    private func charge(_ part: AirPodsPart, level: Int) -> some View {
        let tint: Color = level <= 15 ? .orange : .green
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Text(part.label).foregroundStyle(Color.islandSecondary)
                Text("\(level)%").foregroundStyle(level <= 15 ? tint : .white).monospacedDigit()
            }
            .font(.system(size: 10, weight: .medium))
            .fixedSize(horizontal: true, vertical: false)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.islandFill)
                Capsule().fill(tint).frame(width: 46 * CGFloat(level) / 100)
            }
            .frame(width: 46, height: 3)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}
