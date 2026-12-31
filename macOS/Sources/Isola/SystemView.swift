import SwiftUI

struct SystemView: View {
    @ObservedObject var stats: SystemStats

    var body: some View {
        HStack(spacing: 12) {
            gauge("CPU", value: stats.cpu, detail: "\(ProcessInfo.processInfo.activeProcessorCount) cores", color: .green)
            gauge("Memory", value: stats.memory, detail: stats.memoryText, color: .orange)
            gauge("Disk", value: stats.disk, detail: stats.diskText, color: .blue)
            if let level = stats.battery {
                gauge("Battery", value: Double(level) / 100, detail: stats.isCharging ? "Charging" : "On battery",
                      color: level <= 20 && !stats.isCharging ? .red : .green)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { stats.start() }
        .onDisappear { stats.stop() }
    }

    private func gauge(_ title: String, value: Double, detail: String, color: Color) -> some View {
        VStack(spacing: 12) {
            ZStack {
                ProgressRing(value: value, colors: [color], lineWidth: 9)
                    .animation(.smooth(duration: 0.6), value: value)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(Int(value * 100))")
                        .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: value))
                        .animation(.smooth(duration: 0.4), value: Int(value * 100))
                    Text("%").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Color.islandSecondary)
                }
            }
            .frame(width: 92, height: 92)

            VStack(spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.islandSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: AppState.innerRadius, style: .continuous).fill(Color.islandFill))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int(value * 100)) percent, \(detail)")
    }
}
