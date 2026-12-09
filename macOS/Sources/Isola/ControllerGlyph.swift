import SwiftUI

struct ControllerGlyph: View {
    let tint: Color
    var steam = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let wave = reduceMotion ? 0 : sin(context.date.timeIntervalSinceReferenceDate * 3)
            ZStack {
                Circle().stroke(tint.opacity(0.3), lineWidth: 1)
                    .scaleEffect(1.1 + wave * 0.08)
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(tint.gradient)
                    .rotationEffect(.degrees(wave * 8))
                    .offset(y: wave * 2)
                if steam {
                    HStack(spacing: 9) {
                        Circle().stroke(.white.opacity(0.8), lineWidth: 1)
                        Circle().stroke(.white.opacity(0.8), lineWidth: 1)
                    }
                    .frame(width: 25, height: 8)
                    .rotationEffect(.degrees(wave * 8))
                    .offset(y: wave * 2)
                }
            }
            .frame(width: 38, height: 38)
            .shadow(color: tint.opacity(0.6), radius: 6 + wave * 2)
        }
        .accessibilityHidden(true)
    }
}
