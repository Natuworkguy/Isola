import SwiftUI

struct IslandView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        let size = state.currentSize
        let floating = state.isFloating
        let peeked = state.isExpanded || state.banner != nil ? nil : state.peekedActivity
        let hasBanner = (state.banner != nil || peeked != nil) && !state.isExpanded
        let radius: CGFloat = state.isExpanded ? 36 : (hasBanner ? 26 : (floating ? size.height / 2 : 12))
        let topRadius: CGFloat = floating ? radius : 0
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: topRadius,
            bottomLeadingRadius: radius,
            bottomTrailingRadius: radius,
            topTrailingRadius: topRadius,
            style: .continuous
        )
        // Glass in every style, floating or attached to the top edge. Only around a MacBook's camera notch does the
        // closed island stay black, so it blends with the notch itself.
        let glassOn = state.useGlass && (state.isExpanded || hasBanner || !state.onHardwareNotch)
        let showRim = state.isExpanded || floating || hasBanner || glassOn
        let shadow = AppState.shadow(expanded: state.isExpanded || hasBanner, floating: floating || glassOn)
        // Attached to the top edge, the island's top is the edge of the screen. The glass is drawn taller so its
        // edge highlights fall above the screen, and the rim leaves the top edge out, so neither marks the corners.
        let bleed: CGFloat = floating ? 0 : 40
        let hidden = state.hiddenWhenIdle && !state.isExpanded

        ZStack(alignment: .top) {
            Color.black.opacity(glassOn ? 0 : 1)
            AmbientGlow(monitor: state.nowPlaying, active: state.isExpanded && state.tintFromArt)

            if state.isExpanded {
                ExpandedView()
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else if let banner = state.banner {
                BannerView(banner: banner, topInset: state.bannerInset)
                    .transition(.opacity)
            } else if let peeked {
                ActivityCard(activity: peeked, topInset: state.bannerInset)
                    .transition(.opacity)
            } else if let hud = state.hud {
                HUDView(hud: hud, notchGap: state.notchGap)
                    .transition(.opacity)
            } else {
                CollapsedView(monitor: state.nowPlaying)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(alignment: .top) {
            LiquidGlassLayer(shape: shape)
                .frame(width: size.width, height: size.height + bleed)
                .offset(y: -bleed)
                .opacity(glassOn ? 1 : 0)
        }
        .clipShape(shape)
        .overlay(
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(glassOn ? 0.55 : 0.16), .white.opacity(0.04), .white.opacity(glassOn ? 0.2 : 0.07)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
                .mask(alignment: .top) { Rectangle().padding(.top, floating ? 0 : 1.5) }
                .opacity(showRim ? 1 : 0)
        )
        .background(
            // Drawn only outside the island. A plain .shadow also showed through the translucent glass.
            shape.fill(Color.black)
                .shadow(color: .black.opacity(shadow.opacity), radius: shadow.radius, y: shadow.y)
                .clipShape(OutsideShape(inner: shape), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
        )
        // Shrinking or going away, the island melts: it sags, a drop hangs from its middle, and it all draws back up
        // into the notch.
        .keyframeAnimator(initialValue: Melt(), trigger: state.meltTrigger) { content, melt in
            content
                .scaleEffect(x: melt.squeeze, y: melt.sag, anchor: .top)
                .overlay(alignment: .bottom) {
                    Droplet()
                        .fill(Color.black.opacity(glassOn ? 0.6 : 1))
                        .frame(width: 22, height: melt.drip)
                        .scaleEffect(x: melt.squeeze, y: 1, anchor: .top)
                        .offset(y: size.height * (melt.sag - 1))
                        .alignmentGuide(.bottom) { $0[.top] }
                        .opacity(melt.drip > 0.5 ? 1 : 0)
                        .allowsHitTesting(false)
                }
        } keyframes: { _ in
            KeyframeTrack(\.sag) {
                CubicKeyframe(1.08, duration: 0.16)
                CubicKeyframe(0.9, duration: 0.2)
                SpringKeyframe(1, duration: 0.38)
            }
            KeyframeTrack(\.squeeze) {
                CubicKeyframe(0.95, duration: 0.16)
                CubicKeyframe(1.02, duration: 0.2)
                SpringKeyframe(1, duration: 0.38)
            }
            KeyframeTrack(\.drip) {
                CubicKeyframe(16, duration: 0.22)
                CubicKeyframe(0, duration: 0.2)
            }
        }
        // Gone, it has drawn up into the top edge rather than faded where it was.
        .scaleEffect(x: hidden ? 0.55 : 1, y: hidden ? 0.04 : 1, anchor: .top)
        .opacity(hidden ? 0 : 1)
        // At launch the island waits above the top edge of the screen, then slides down into place.
        .offset(y: state.arrived ? 0 : -(size.height + AppState.maxShadowReach))
        .contentShape(shape)
        .onTapGesture {
            // A tap on a banner or card puts it away. A tap on an activity with steps shows its card; anywhere else
            // opens the island, unless clicks are turned off (then they go through it, and never get here).
            if state.banner != nil && !state.isExpanded {
                state.dismissBanner()
            } else if peeked != nil {
                state.dismissPeek()
            } else if !state.isExpanded, let activity = state.compactActivity, !activity.steps.isEmpty {
                state.peekActivity(activity.id, for: 8)
            } else if !state.isExpanded, OpenWith.clickOpens, !ActivitiesOnly.on, IslandFeature.on {
                state.isExpanded = true
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: state.banner)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: state.peekID)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: state.isExpanded)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: state.collapsedSize)
        .animation(.easeInOut(duration: 0.3), value: glassOn)
        .animation(hidden ? .timingCurve(0.55, 0, 0.75, 0.3, duration: 0.42).delay(0.14)
                          : .spring(response: 0.45, dampingFraction: 0.8), value: hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// How far into its melt the island is: SAG stretches it down, SQUEEZE narrows it, DRIP is the drop's length.
struct Melt {
    var sag: CGFloat = 1
    var squeeze: CGFloat = 1
    var drip: CGFloat = 0
}

/// A drop hanging from the island's bottom edge: wide where it joins, round at the end.
struct Droplet: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, cx = rect.midX
        let r = min(w * 0.3, h / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: cx - r, y: h - r), control: CGPoint(x: cx - r * 0.7, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: cx, y: h), control: CGPoint(x: cx - r, y: h))
        path.addQuadCurve(to: CGPoint(x: cx + r, y: h - r), control: CGPoint(x: cx + r, y: h))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: cx + r * 0.7, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// Everything around the island, so its shadow can be clipped to the outside.
struct OutsideShape: Shape {
    var inner: UnevenRoundedRectangle

    var animatableData: UnevenRoundedRectangle.AnimatableData {
        get { inner.animatableData }
        set { inner.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -AppState.maxShadowReach, dy: -AppState.maxShadowReach))
        path.addPath(inner.path(in: rect))
        return path
    }
}

struct LiquidGlassLayer: View {
    let shape: UnevenRoundedRectangle

    var body: some View {
        ZStack {
            base
            shape.fill(Color.black.opacity(0.34))
            shape.fill(
                LinearGradient(
                    colors: [.white.opacity(0.18), .white.opacity(0.03), .clear],
                    startPoint: .top,
                    endPoint: .center
                )
            )
            shape.fill(
                RadialGradient(
                    colors: [.white.opacity(0.10), .clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: 260
                )
            )
        }
    }

    @ViewBuilder private var base: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.clear, in: shape)
        } else {
            VisualEffectBlur()
        }
        #else
        VisualEffectBlur()
        #endif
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

struct AmbientGlow: View {
    @ObservedObject var monitor: NowPlayingMonitor
    let active: Bool

    var body: some View {
        ZStack {
            RadialGradient(colors: [monitor.tint.opacity(0.55), .clear], center: .bottomLeading, startRadius: 0, endRadius: 340)
            RadialGradient(colors: [monitor.tint.opacity(0.28), .clear], center: .topTrailing, startRadius: 0, endRadius: 260)
        }
        .blur(radius: 24)
        .opacity(active && monitor.hasTrack ? 1 : 0)
        .animation(.easeInOut(duration: 0.8), value: monitor.tint)
        .animation(.easeInOut(duration: 0.5), value: active)
        .allowsHitTesting(false)
    }
}
