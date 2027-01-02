import SwiftUI
import Combine

/// What the island is showing. Its shape moves from one to the next, and the content changes over inside it.
private enum Stage: Equatable {
    case open, banner(UUID), card(String), level, closed
}

struct IslandView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    /// How far the middle of the bottom edge hangs, while it melts.
    @State private var sag: CGFloat = 0
    @StateObject private var flight = ArtFlight()

    private var peeked: LiveActivity? {
        state.isExpanded || state.banner != nil ? nil : state.peekedActivity
    }

    private var stage: Stage {
        if state.isExpanded { return .open }
        if let banner = state.banner { return .banner(banner.id) }
        if let peeked { return .card(peeked.id) }
        return state.hud != nil ? .level : .closed
    }

    var body: some View {
        let floating = state.isFloating
        // Out of sight: idle and set to hide, or not down yet at launch. It draws up into the top edge.
        let away = !state.arrived || state.hiddenWhenIdle && !state.isExpanded
        let size = away ? CGSize(width: state.collapsedSize.width * 0.5, height: floating ? 8 : 0) : livingSize
        let tall = state.isExpanded || state.banner?.status == nil && state.banner != nil || peeked != nil
        let radius: CGFloat = state.isExpanded ? AppState.openRadius
            : (tall ? AppState.cardRadius : (floating ? size.height / 2 : min(size.height * 0.42, 13)))
        let shape = IslandShape(top: floating ? radius : 0, bottom: radius,
                                shoulder: floating ? 0 : (state.isExpanded ? 14 : (tall ? 10 : 6)), sag: sag)
        // Black, like the hardware it belongs to, or glass if that's chosen. Around a camera notch the closed island is
        // black either way, to be one with the notch.
        let glass = state.useGlass && !opaque && (tall || !state.onHardwareNotch)
        let shadow = AppState.shadow(expanded: tall, floating: floating || glass)

        ZStack(alignment: .top) {
            island(size: size, shape: shape, glass: glass, shadow: shadow, rim: rim(glass: glass, tall: tall))
                .animation(.easeOut(duration: 0.12).delay(away ? 0.26 : 0)) { $0.opacity(away ? 0 : 1) }
                .offset(y: away && floating ? -16 : 0)
                .animation(away ? Motion.close : Motion.open, value: away)
            if let item = state.bubble, stage == .closed, !away {
                BubbleView(item: item, diameter: state.bubbleDiameter, monitor: state.nowPlaying)
                    .offset(x: state.collapsedSize.width / 2 + AppState.bubbleGap + state.bubbleDiameter / 2,
                            y: (state.collapsedSize.height - state.bubbleDiameter) / 2)
                    .transition(.split(state.bubbleDiameter))
                    .id(item.id)
            }
        }
        .animation(state.shrinking ? Motion.close : Motion.open, value: state.collapsedSize)
        .animation(Motion.settle, value: state.bubble?.id)
        .animation(Motion.settle, value: stage)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: state.meltTrigger) { melt() }
        .onChange(of: state.isExpanded) { _, open in flight.fly(opening: open, state: state) }
        .onReceive(state.nowPlaying.$hiddenMediaApps.dropFirst()) { _ in flight.cancel(state) }
    }

    /// The size it is at rest, give or take the pointer: it swells a little as the pointer arrives, and follows the
    /// fingers as they pull it open or push it shut.
    private var livingSize: CGSize {
        var size = state.currentSize
        if state.isExpanded {
            size.width += state.pull * 18
            size.height += state.pull * 34
        } else {
            size.width += state.pull * 44 + (state.near ? 8 : 0)
            size.height += state.pull * 26 + (state.near ? 2 : 0)
        }
        return size
    }

    private func rim(glass: Bool, tall: Bool) -> Double {
        if contrast == .increased { return 0.55 }
        if glass { return 0 }
        // The key line that tells black from a dark window behind it. Around a notch there is nothing to tell apart.
        return tall || state.isFloating ? 0.12 : 0
    }

    private func island(size: CGSize, shape: IslandShape, glass: Bool,
                        shadow: (opacity: Double, radius: CGFloat, y: CGFloat), rim: Double) -> some View {
        ZStack(alignment: .top) {
            ArtGlow(monitor: state.nowPlaying, active: state.isExpanded && state.tab == .media && state.tintFromArt)
                .frame(width: state.expandedSize.width, height: state.expandedSize.height)
            content(size)
                .offset(x: state.nudge)
            if let picture = flight.picture {
                FlyingArt(progress: flight.progress, from: flight.ear, to: flight.player, image: picture)
            }
        }
        .frame(width: max(size.width, 0), height: max(size.height, 0), alignment: .top)
        .background {
            if glass { GlassLayer(shape: shape) } else { shape.fill(Color.black) }
        }
        .clipShape(shape)
        .overlay { shape.stroke(Color.white.opacity(rim), lineWidth: 2).clipShape(shape).allowsHitTesting(false) }
        .background {
            // Drawn only outside the island, or it would show through the glass.
            shape.fill(Color.black)
                .shadow(color: .black.opacity(shadow.opacity), radius: shadow.radius, y: shadow.y)
                .clipShape(OutsideShape(inner: shape), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
        }
        .contentShape(shape)
        .onTapGesture(perform: tap)
        .animation(Motion.touch, value: state.near)
        .animation(state.isExpanded ? Motion.open : Motion.close, value: state.isExpanded)
        .animation(.easeInOut(duration: 0.3), value: glass)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Isola")
        .accessibilityAction(named: state.isExpanded ? "Close" : "Open") {
            guard !ActivitiesOnly.on, IslandFeature.on || state.isExpanded else { return }
            state.heldOpen = !state.isExpanded
            state.isExpanded.toggle()
        }
    }

    /// Each kind of content is laid out at the size it ends up, and the shape uncovers it: nothing inside squeezes or
    /// wraps again while the island moves. The closed island's two ends are the exception. They ride its edges.
    @ViewBuilder private func content(_ size: CGSize) -> some View {
        switch stage {
        case .open:
            ExpandedView()
                .frame(width: state.expandedSize.width, height: state.expandedSize.height)
                .transition(.focus())
        case .banner:
            if let banner = state.banner {
                BannerView(banner: banner, topInset: state.bannerInset, notchGap: state.notchGap)
                    .frame(width: state.collapsedSize.width, height: state.collapsedSize.height)
                    .id(banner.id)
                    .transition(.focus())
            }
        case .card:
            if let peeked {
                ActivityCard(activity: peeked, topInset: state.bannerInset)
                    .frame(width: state.collapsedSize.width)
                    .transition(.focus())
            }
        case .level:
            if let hud = state.hud {
                HUDView(hud: hud, notchGap: state.notchGap)
                    .frame(width: max(size.width, 0), height: max(size.height, 0))
                    .transition(.focus(scale: 0.96, anchor: .center))
            }
        case .closed:
            CollapsedView(monitor: state.nowPlaying, artAway: flight.picture != nil)
                .frame(width: max(size.width, 0), height: max(size.height, 0))
                .transition(.focus(scale: 0.96, anchor: .center))
        }
    }

    /// A tap on a banner or card puts it away. A tap on an activity with steps shows its card; anywhere else opens the
    /// island, unless clicks are turned off (then they go through it, and never get here).
    private func tap() {
        if state.isExpanded { return }
        if state.banner != nil {
            state.dismissBanner()
        } else if peeked != nil {
            state.dismissPeek()
        } else if let activity = state.compactActivity, !activity.steps.isEmpty {
            state.peekByHand(activity.id)
        } else if OpenWith.clickOpens, !ActivitiesOnly.on, IslandFeature.on {
            state.isExpanded = true
        }
    }

    /// Shrinking or going away, the island melts: its middle hangs for a moment, as if it were wet, and the rest draws
    /// it back up into the notch.
    private func melt() {
        guard !Motion.reduced else { return }
        withAnimation(.easeOut(duration: 0.14)) { sag = 9 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(duration: 0.5, bounce: 0.3)) { sag = 0 }
        }
    }
}

// MARK: Two at once

/// The second thing going on, in a drop of its own beside the island: a song while a timer runs, or the other way
/// round. A click shows its card, or the player.
struct BubbleView: View {
    let item: LiveItem
    let diameter: CGFloat
    @ObservedObject var monitor: NowPlayingMonitor
    @EnvironmentObject var state: AppState
    @State private var hovering = false

    var body: some View {
        content
            .frame(minWidth: diameter)
            .frame(height: diameter)
            .background(Capsule().fill(Color.black))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .fixedSize()
            // It grows away from the island, not under it.
            .frame(width: diameter, alignment: .leading)
            .scaleEffect(hovering && !Motion.reduced ? 1.08 : 1)
            .contentShape(Capsule())
            .onTapGesture { state.openBubble() }
            .onHover { hovering = $0 }
            .animation(Motion.touch, value: hovering)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { state.openBubble() }
    }

    private var label: String {
        switch item {
        case .media: return "Now playing: \(monitor.title)"
        case .activity(let activity): return activity.title
        }
    }

    @ViewBuilder private var content: some View {
        switch item {
        case .media:
            ArtworkView(image: monitor.artwork, icon: monitor.sourceIcon, size: diameter - 8, radius: (diameter - 8) / 2)
        case .activity(let activity):
            if activity.progress != nil || activity.endsAt == nil && activity.since == nil && activity.trailing.isEmpty {
                ActivityGlyph(activity: activity)
                    .overlay {
                        if let progress = activity.progress {
                            ProgressRing(value: progress, colors: [activity.tint], lineWidth: 2)
                                .frame(width: diameter - 6, height: diameter - 6)
                        }
                    }
            } else {
                ActivityTrailing(activity: activity).padding(.horizontal, 8)
            }
        }
    }
}

private struct Split: ViewModifier {
    let on: Bool
    let reach: CGFloat

    func body(content: Content) -> some View {
        content.scaleEffect(on ? 0.4 : 1).offset(x: on ? -reach : 0).opacity(on ? 0 : 1)
    }
}

extension AnyTransition {
    /// Coming out of the island's side, and going back into it.
    static func split(_ reach: CGFloat) -> AnyTransition {
        Motion.reduced ? .opacity
            : .modifier(active: Split(on: true, reach: reach), identity: Split(on: false, reach: reach))
    }
}

// MARK: The cover, on its way

/// Opening the island on the player, the cover in its ear grows into the one in the player rather than one going and
/// another coming; closing, it goes back. This is that cover while it is on the way.
final class ArtFlight: ObservableObject {
    @Published private(set) var picture: NSImage?
    @Published private(set) var progress: CGFloat = 0
    private(set) var ear = CGRect.zero
    private(set) var player = CGRect.zero
    private var trip = 0

    func fly(opening: Bool, state: AppState) {
        let monitor = state.nowPlaying
        guard !Motion.reduced, monitor.artwork != nil, state.earShowsMedia else { return land() }
        trip += 1
        let mine = trip
        let size = AppState.earArt
        ear = CGRect(x: -state.collapsedSize.width / 2 + (AppState.earWidth - size) / 2,
                     y: (state.collapsedSize.height - size) / 2, width: size, height: size)
        if opening {
            depart(mine, state, tries: 8)
        } else if let place = state.artPlace {
            state.artPlace = nil
            go(mine, state, to: place, opening: false)
        } else {
            land()
        }
    }

    /// Opening, the player says where its cover is once it is laid out, which can take a frame or two.
    private func depart(_ mine: Int, _ state: AppState, tries: Int) {
        guard mine == trip, state.isExpanded else { return }
        if let place = state.artPlace { return go(mine, state, to: place, opening: true) }
        guard tries > 0 else { return land() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { self.depart(mine, state, tries: tries - 1) }
    }

    private func go(_ mine: Int, _ state: AppState, to place: CGRect, opening: Bool) {
        player = place.offsetBy(dx: -state.expandedSize.width / 2, dy: 0)
        if picture == nil { progress = opening ? 0 : 1 }
        picture = state.nowPlaying.artwork
        state.artFlying = true
        // Shown where it sets off from first, and on its way from the next frame.
        DispatchQueue.main.async {
            guard mine == self.trip else { return }
            withAnimation(opening ? Motion.open : Motion.close, completionCriteria: .removed) {
                self.progress = opening ? 1 : 0
            } completion: {
                if mine == self.trip { self.land(state) }
            }
        }
    }

    func cancel(_ state: AppState) { land(state) }

    private func land(_ state: AppState = .shared) {
        trip += 1
        picture = nil
        if state.artFlying { state.artFlying = false }
    }
}

private struct FlyingArt: View, Animatable {
    var progress: CGFloat
    let from: CGRect
    let to: CGRect
    let image: NSImage

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let mix = { (a: CGFloat, b: CGFloat) in a + (b - a) * progress }
        let size = max(mix(from.width, to.width), 1)
        ArtworkView(image: image, size: size, radius: size * mix(0.27, 0.13))
            // From the middle of the island's top edge, where its shape grows from.
            .offset(x: mix(from.midX, to.midX), y: mix(from.minY, to.minY))
    }
}

/// Where a player's cover is, inside the open island.
struct ArtPlaceKey: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = value ?? nextValue() }
}

extension View {
    /// Marks the cover that the one in the ear grows into. It waits, unseen, until that one lands on it.
    func landsArt(_ flying: Bool) -> some View {
        opacity(flying ? 0 : 1)
            .background(GeometryReader { proxy in
                Color.clear.preference(key: ArtPlaceKey.self, value: proxy.frame(in: .named("open")))
            })
    }
}

// MARK: Materials

/// The system's own glass where there is one, dark enough to read white words on; its blur before macOS 26.
struct GlassLayer: View {
    let shape: IslandShape

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular.tint(.black.opacity(0.45)), in: shape)
        } else {
            older
        }
        #else
        older
        #endif
    }

    private var older: some View {
        VisualEffectBlur().overlay(Color.black.opacity(0.45))
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// The cover's colour, low in the open island like light from the player.
struct ArtGlow: View {
    @ObservedObject var monitor: NowPlayingMonitor
    let active: Bool

    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: monitor.tint.opacity(0.3), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .opacity(active && monitor.hasTrack ? 1 : 0)
            .animation(.easeInOut(duration: 0.8), value: monitor.tint)
            .animation(.easeInOut(duration: 0.4), value: active)
            .allowsHitTesting(false)
    }
}
