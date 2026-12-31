import SwiftUI

/// An activity's icon in the left ear, in its colour, or live bars while it listens.
struct ActivityGlyph: View {
    let activity: LiveActivity

    var body: some View {
        if activity.mic == .listening || activity.mic == .talking {
            ListeningBars(color: activity.tint, talking: activity.mic == .talking, height: 14)
        } else {
            Image(systemName: activity.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(activity.tint)
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

/// Bars like a voice, tallest in the middle: lively while you talk, barely stirring while it waits for you.
struct ListeningBars: View {
    let color: Color
    let talking: Bool
    let height: CGFloat

    private static let shape: [CGFloat] = [0.55, 0.8, 1, 0.8, 0.55]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<Self.shape.count, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: max(2.5, height * Self.shape[index] * level(index, t)))
                }
            }
            .frame(height: height)
        }
        .animation(.easeOut(duration: 0.25), value: talking)
    }

    private func level(_ index: Int, _ t: TimeInterval) -> CGFloat {
        let phase = Double(index) * 1.7
        if talking {
            // Two waves out of step, so it moves like speech rather than a metronome.
            let wave = (sin(t * 9 + phase) + sin(t * 5.3 + phase * 1.9)) / 4 + 0.5
            return 0.3 + 0.7 * CGFloat(wave)
        }
        return 0.25 + 0.12 * CGFloat((sin(t * 2.2 + phase) + 1) / 2)
    }
}

/// The right ear: a countdown, a progress ring, a count up, a short label, or a dot.
struct ActivityTrailing: View {
    let activity: LiveActivity
    /// On its card there is room for it to be the biggest thing there.
    var large = false

    var body: some View {
        Group {
            if let endsAt = activity.endsAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    label(Countdown.format(max(endsAt.timeIntervalSince(context.date), 0)), down: true)
                }
            } else if let progress = activity.progress {
                ProgressRing(value: progress, colors: [activity.tint], lineWidth: large ? 3.5 : 2.5)
                    .frame(width: large ? 26 : 16, height: large ? 26 : 16)
                    .animation(Motion.settle, value: progress)
            } else if let since = activity.since {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    label(Countdown.format(max(context.date.timeIntervalSince(since), 0)), down: false)
                }
            } else if !activity.trailing.isEmpty {
                label(activity.trailing, down: false)
            } else if !large {
                Circle().fill(activity.tint).frame(width: 6, height: 6)
            }
        }
    }

    private func label(_ text: String, down: Bool) -> some View {
        Text(text)
            .font(.system(size: large ? 20 : 12, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(activity.tint)
            .contentTransition(.numericText(countsDown: down))
            .animation(Motion.reduced ? nil : .smooth(duration: 0.3), value: text)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
    }
}

/// Green for the camera, orange for the microphone, purple for the screen, as on iPhone.
struct PrivacyDots: View {
    let indicators: Set<PrivacyIndicator>

    var body: some View {
        VStack(spacing: 3) {
            ForEach(indicators.sorted(), id: \.self) { indicator in
                Circle()
                    .fill(indicator.color)
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(indicators.sorted().map(\.words).joined(separator: ", "))
    }
}

extension PrivacyIndicator {
    var words: String {
        switch self {
        case .camera: return "Camera in use"
        case .microphone: return "Microphone in use"
        case .screen: return "Screen being recorded"
        }
    }
}

/// An activity grown into a card: its icon, title and what it is at on top, its time or progress at the end where the
/// closed island has it, then its conversation as it goes, or its steps as a checklist that updates in place.
struct ActivityCard: View {
    let activity: LiveActivity
    let topInset: CGFloat

    static let width: CGFloat = 380
    private static let rowHeight: CGFloat = 22
    private static let gap: CGFloat = 12

    /// At most four steps: the latest finished ones, the current one and the next.
    static func visibleSteps(_ steps: [LiveActivity.Step]) -> ArraySlice<LiveActivity.Step> {
        guard steps.count > 4 else { return steps[...] }
        let anchor = steps.firstIndex { $0.state == .active || $0.state == .failed }
            ?? steps.lastIndex { $0.state == .done } ?? 0
        let end = min(steps.count, max(anchor + 2, 4))
        return steps[(end - 4)..<end]
    }

    /// The latest three lines of a conversation.
    static func visibleLines(_ lines: [LiveActivity.Line]) -> ArraySlice<LiveActivity.Line> {
        lines.suffix(3)
    }

    /// One line of text, or two for a long one: the card fits about 42 characters a line beside the speaker.
    static func lineHeight(_ line: LiveActivity.Line) -> CGFloat {
        line.text.count > 42 ? 32 : 18
    }

    /// The header alone is as tall as a banner; the conversation, steps or progress go below it.
    static func height(for activity: LiveActivity) -> CGFloat {
        let header = AppState.bannerContentHeight
        if !activity.lines.isEmpty {
            let shown = visibleLines(activity.lines)
            return header + shown.reduce(0) { $0 + lineHeight($1) } + CGFloat(shown.count - 1) * 6 + 18
        }
        if !activity.steps.isEmpty {
            return header + CGFloat(visibleSteps(activity.steps).count) * rowHeight + 14
        }
        return activity.progress == nil ? header : header + 6 + 16
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Self.gap) {
                if activity.mic == .listening || activity.mic == .talking {
                    ListeningBars(color: activity.tint, talking: activity.mic == .talking, height: 16)
                        .frame(width: AppState.cardIcon, height: AppState.cardIcon)
                        .background(Circle().fill(activity.tint.opacity(0.22)))
                } else {
                    CardIcon(symbol: activity.symbol, tint: activity.tint)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(activity.title)
                        .font(.system(size: 14, weight: .semibold))
                    if !activity.subtitle.isEmpty {
                        Text(activity.subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.islandSecondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                ActivityTrailing(activity: activity, large: true)
                    .padding(.trailing, 6)
            }
            .frame(height: AppState.bannerContentHeight)
            if !activity.lines.isEmpty {
                dialogue
            } else if !activity.steps.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(Self.visibleSteps(activity.steps).enumerated()), id: \.offset) { _, step in
                        HStack(spacing: Self.gap) {
                            StepIcon(state: step.state, tint: activity.tint)
                                .frame(width: AppState.cardIcon)
                            Text(step.text)
                                .font(.system(size: 13, weight: step.state == .active ? .semibold : .regular))
                                .foregroundStyle(step.state == .active ? Color.white : Color.islandSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .frame(height: Self.rowHeight)
                        .transition(.opacity)
                    }
                }
            } else if let progress = activity.progress {
                WidgetBar(value: progress, color: activity.tint, height: 6)
                    .padding(.horizontal, 6)
                    .animation(Motion.settle, value: progress)
            }
        }
        .padding(.horizontal, AppState.cardMargin)
        .padding(.top, topInset)
        .foregroundStyle(.white)
        .animation(Motion.settle, value: activity.steps)
        .animation(Motion.settle, value: activity.lines)
    }

    /// The conversation: each line its speaker, then what they said, the activity's own speaker (the one its title
    /// names) in its colour, and the newest line brightest.
    private var dialogue: some View {
        let shown = Array(Self.visibleLines(activity.lines))
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, line in
                let own = line.speaker.caseInsensitiveCompare(activity.title) == .orderedSame
                HStack(alignment: .firstTextBaseline, spacing: Self.gap) {
                    Text(line.speaker)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(own ? activity.tint : Color.islandSecondary)
                        .lineLimit(1)
                        .frame(width: 48, alignment: .leading)
                    Text(line.text)
                        .font(.system(size: 13))
                        .foregroundStyle(index == shown.count - 1 ? Color.white : Color.islandSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(minHeight: 18, alignment: .top)
                .transition(.opacity)
            }
        }
        .padding(.leading, 6)
    }
}

/// A step's mark, which changes over in place as the step is done.
private struct StepIcon: View {
    let state: LiveActivity.Step.State
    let tint: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(colour)
            .contentTransition(.symbolEffect(.replace))
    }

    private var symbol: String {
        switch state {
        case .done: return "checkmark.circle.fill"
        case .active: return "circle.inset.filled"
        case .pending: return "circle"
        case .failed: return "xmark.circle.fill"
        }
    }

    private var colour: Color {
        switch state {
        case .done, .active: return tint
        case .pending: return .white.opacity(0.3)
        case .failed: return .red
        }
    }
}
