import SwiftUI

struct ExpandedView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                TabBar()
                // Beside a camera notch these sit up next to it, in room nothing else can use.
                corners.offset(y: state.onHardwareNotch ? -state.contentTopInset : 0)
            }
            .frame(height: 32)
            .padding(.top, state.contentTopInset)

            ZStack {
                switch state.tab {
                case .home: HomeView()
                case .media: NowPlayingView(monitor: state.nowPlaying)
                case .tray: TrayView(tray: state.tray)
                case .clipboard: ClipboardView(monitor: state.clipboard)
                case .calendar: CalendarView(monitor: state.calendar)
                case .system: SystemView(stats: state.system)
                case .tools: ToolsView()
                }
            }
            .id(state.tab)
            .transition(.blurFade)
            // min 0: a tab taller than the room left stays in its own space and never pushes the tab bar up
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .animation(Motion.settle, value: state.tab)
        }
        // The same all round, so the cards' corners follow the island's.
        .padding([.horizontal, .bottom], AppState.openMargin)
        .foregroundStyle(.white)
        .coordinateSpace(name: "open")
        .onPreferenceChange(ArtPlaceKey.self) { state.artPlace = $0 }
    }

    private var corners: some View {
        HStack(spacing: 8) {
            if state.tab == .home {
                IconButton(symbol: state.editingHome ? "checkmark" : "pencil", active: state.editingHome,
                           label: state.editingHome ? "Done" : "Arrange widgets") {
                    withAnimation(Motion.settle) { state.editingHome.toggle() }
                }
                .transition(.scale.combined(with: .opacity))
            }
            Spacer()
            IconButton(symbol: state.isPinned ? "pin.fill" : "pin", active: state.isPinned,
                       label: state.isPinned ? "Let it close" : "Keep it open") {
                state.isPinned.toggle()
            }
            IconButton(symbol: "gearshape.fill", active: false, label: "Settings") {
                NotificationCenter.default.post(name: .isolaOpenSettings, object: nil)
            }
        }
    }
}

struct TabBar: View {
    @EnvironmentObject var state: AppState
    @Namespace private var glide

    var body: some View {
        HStack(spacing: 2) {
            ForEach(state.enabledTabs) { tab in
                TabButton(tab: tab, selected: state.tab == tab, glide: glide) {
                    withAnimation(Motion.settle) { state.tab = tab }
                }
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.islandFill))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }
}

private struct TabButton: View {
    let tab: IslandTab
    let selected: Bool
    let glide: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: tab.symbol).symbolVariant(selected ? .fill : .none)
                if selected {
                    Text(tab.rawValue)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.7, anchor: .leading)))
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(selected || hovering ? Color.white : Color.islandSecondary)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background {
                if selected {
                    Capsule().fill(Color.islandFillHover).matchedGeometryEffect(id: "highlight", in: glide)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.press)
        .onHover { hovering = $0 }
        .help(tab.rawValue)
        .accessibilityLabel(tab.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct IconButton: View {
    let symbol: String
    let active: Bool
    var label = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? Color.black : (hovering ? Color.white : Color.islandSecondary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28, height: 28)
                .background(Circle().fill(active ? Color.white : (hovering ? Color.islandFillHover : Color.islandFill)))
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The closed island's two ends: a Live Activity if one outranks the music, otherwise the cover and an equaliser, with
/// the privacy dots at the far right whenever something uses the camera, microphone or screen.
struct CollapsedView: View {
    @ObservedObject var monitor: NowPlayingMonitor
    /// The cover is on its way to the player, or back.
    var artAway = false
    @EnvironmentObject var state: AppState

    var body: some View {
        let dots = !state.shownPrivacy.isEmpty
        ZStack {
            if let activity = state.compactActivity {
                HStack(spacing: 0) {
                    ActivityGlyph(activity: activity)
                        .frame(width: AppState.earWidth)
                    Spacer(minLength: 0)
                    ActivityTrailing(activity: activity)
                        .padding(.trailing, dots ? 8 : 0)
                        .frame(width: AppState.earWidth)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(activity.title)
                .id(activity.id)
                .transition(.focus(scale: 0.8, anchor: .center))
            } else if state.mediaShown {
                HStack(spacing: 0) {
                    ArtworkView(image: monitor.artwork, icon: monitor.sourceIcon, size: AppState.earArt, radius: 5.5)
                        .opacity(artAway ? 0 : 1)
                        .frame(width: AppState.earWidth)
                    Spacer(minLength: 0)
                    EqualizerView(color: monitor.tint, playing: monitor.isPlaying)
                        .padding(.trailing, dots ? 8 : 0)
                        .frame(width: AppState.earWidth)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Now playing: \(monitor.title)")
                .transition(.focus(scale: 0.8, anchor: .center))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .trailing) {
            if dots {
                PrivacyDots(indicators: state.shownPrivacy)
                    .padding(.trailing, 9)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.settle, value: state.compactActivity?.id)
        .animation(Motion.settle, value: dots)
    }
}

struct ArtworkView: View {
    let image: NSImage?
    var icon: NSImage? = nil
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            } else {
                Color(white: 0.22).overlay(placeholder)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var placeholder: some View {
        if let icon {
            Image(nsImage: icon).resizable().scaledToFit().padding(size * 0.16)
        } else {
            Image(systemName: "music.note")
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(Color.islandSecondary)
        }
    }
}

/// Bars in the cover's colour while it plays, settling to dots when it stops. Core Animation keeps them moving by
/// itself, so they stay smooth and cost Isola nothing.
struct EqualizerView: NSViewRepresentable {
    let color: Color
    var playing = true

    func makeNSView(context: Context) -> Bars { Bars() }

    func updateNSView(_ view: Bars, context: Context) {
        view.show(NSColor(color).cgColor, playing: playing && !Motion.reduced, dots: !playing)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Bars, context: Context) -> CGSize? { Bars.size }

    final class Bars: NSView {
        static let size = CGSize(width: 20, height: 14)
        private static let width: CGFloat = 2.5
        /// Each bar's heights as it dances, and how long it takes: none in step with another.
        private static let dances: [([CGFloat], Double)] = [
            ([0.35, 0.8, 0.5, 0.95, 0.4, 0.65, 0.35], 1.9), ([0.7, 0.4, 1, 0.55, 0.85, 0.45, 0.7], 1.6),
            ([1, 0.6, 0.85, 0.4, 1, 0.7, 1], 2.1), ([0.5, 0.95, 0.45, 0.8, 0.35, 0.9, 0.5], 1.75),
            ([0.4, 0.65, 0.3, 0.75, 0.5, 0.35, 0.4], 2.0),
        ]
        private var bars: [CALayer] = []
        private var state: (playing: Bool, dots: Bool)?

        override init(frame: NSRect) {
            super.init(frame: NSRect(origin: .zero, size: Self.size))
            wantsLayer = true
            let gap = (Self.size.width - Self.width * 5) / 4
            for index in 0..<5 {
                let bar = CALayer()
                bar.cornerRadius = Self.width / 2
                bar.bounds = CGRect(x: 0, y: 0, width: Self.width, height: Self.width)
                bar.position = CGPoint(x: Self.width / 2 + CGFloat(index) * (Self.width + gap), y: Self.size.height / 2)
                layer?.addSublayer(bar)
                bars.append(bar)
            }
        }

        required init?(coder: NSCoder) { nil }

        override var intrinsicContentSize: NSSize { Self.size }

        func show(_ color: CGColor, playing: Bool, dots: Bool) {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.6)
            for bar in bars { bar.backgroundColor = color }
            CATransaction.commit()
            guard state == nil || state! != (playing, dots) else { return }
            state = (playing, dots)
            dance()
        }

        /// Layers drop their animations when they leave the screen.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { dance() }
        }

        private func dance() {
            guard let state else { return }
            for (bar, dance) in zip(bars, Self.dances) {
                let now = bar.presentation()?.bounds.height ?? bar.bounds.height
                bar.removeAllAnimations()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                let rest = state.dots ? Self.width : Self.size.height * dance.0[0]
                bar.bounds.size.height = rest
                CATransaction.commit()
                let settle = CABasicAnimation(keyPath: "bounds.size.height")
                settle.fromValue = now
                settle.toValue = rest
                settle.duration = 0.25
                settle.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                bar.add(settle, forKey: "settle")
                guard state.playing else { continue }
                let move = CAKeyframeAnimation(keyPath: "bounds.size.height")
                move.values = dance.0.map { $0 * Self.size.height }
                move.calculationMode = .cubic
                move.duration = dance.1
                move.repeatCount = .infinity
                move.beginTime = CACurrentMediaTime() + 0.25
                bar.add(move, forKey: "dance")
            }
        }
    }
}
