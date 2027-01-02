import SwiftUI

struct NowPlayingView: View {
    @ObservedObject var monitor: NowPlayingMonitor
    @EnvironmentObject private var state: AppState
    @ObservedObject private var floating = FloatingPlayer.shared
    @State private var scrubFraction: Double?
    /// The player clicked in the list, grown to fill the tab, while more than one plays.
    @State private var focusedID: String?
    @Namespace private var hero

    private static var grow: Animation { Motion.open }

    var body: some View {
        content
            .contextMenu {
                if monitor.players.count <= 1, let id = monitor.shownBundleID {
                    Button("Hide from Isola") { monitor.hideMedia(id, name: monitor.sourceName) }
                }
            }
            .onChange(of: monitor.players.map(\.id)) { _, ids in
                // It stopped, or it's the only one left: back to the list (or the one player's own view).
                if let focusedID, !ids.contains(focusedID) || ids.count < 2 {
                    withAnimation(Self.grow) { self.focusedID = nil }
                }
            }
    }

    @ViewBuilder private var content: some View {
        if monitor.players.count > 1 {
            ZStack {
                if let focusedID, let player = monitor.players.first(where: { $0.id == focusedID }) {
                    FocusedPlayer(player: player, monitor: monitor, hero: hero, count: monitor.players.count) {
                        withAnimation(Self.grow) { self.focusedID = nil }
                    }
                    .transition(.opacity)
                } else {
                    VStack(spacing: 6) {
                        // how many are playing, and the floating player, which shows them all too
                        HStack {
                            Text("\(monitor.players.count) playing")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.islandSecondary)
                            Spacer()
                            popOutButton
                        }
                        .padding(.horizontal, 4)
                        PlayerStack(monitor: monitor, hero: hero) { id in
                            withAnimation(Self.grow) { focusedID = id }
                        }
                    }
                    .transition(.opacity)
                }
            }
        } else if monitor.hasTrack {
            HStack(spacing: 20) {
                ArtworkView(image: monitor.artwork, icon: monitor.sourceIcon, size: 176, radius: AppState.innerRadius)
                    .scaleEffect(monitor.isPlaying ? 1 : 0.94)
                    .animation(Motion.settle, value: monitor.isPlaying)
                    .landsArt(state.artFlying)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        source
                        RumbleIndicator(source: monitor.shownBundleID, title: monitor.title, artist: monitor.artist, playing: monitor.isPlaying)
                    }
                    .padding(.bottom, 4)
                    Text(monitor.title)
                        .font(.system(size: 20, weight: .semibold))
                        .lineLimit(1)
                    Text(monitor.artist)
                        .font(.system(size: 14))
                        .foregroundStyle(Color.islandSecondary)
                        .lineLimit(1)
                    LyricLine(size: 13)
                        .padding(.top, 2)

                    Spacer(minLength: 6)

                    scrubber
                        .disabled(monitor.isBackground || !monitor.canSeek)
                    HStack {
                        Text(Self.format(displayPosition))
                        Spacer()
                        Text("-" + Self.format(max(monitor.duration - displayPosition, 0)))
                    }
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.islandSecondary)

                    HStack(spacing: 6) {
                        TransportButtons(playing: monitor.isPlaying, canPrevious: monitor.canPrevious, canNext: monitor.canNext,
                                         size: 26, previous: monitor.previous, toggle: monitor.togglePlayPause, next: monitor.next)
                            // A background player cannot be reached by the Mac's media commands.
                            .disabled(monitor.isBackground)
                            .opacity(monitor.isBackground ? 0.35 : 1)
                        Spacer(minLength: 0)
                        if Safari.isSafari(monitor.shownBundleID) && !monitor.isBackground {
                            SafariMediaRow(title: monitor.title)
                        }
                        popOutButton
                    }
                    .padding(.top, 2)
                }
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note.list").font(.system(size: 30))
                Text("Nothing playing").font(.system(size: 15, weight: .semibold))
                Text("Play music or a video in any app.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.islandSecondary)
            }
            .foregroundStyle(.white.opacity(0.8))
        }
    }

    /// The music in a window of its own, anywhere on the desktop.
    private var popOutButton: some View {
        Button { floating.toggle() } label: {
            Image(systemName: floating.isShown ? "pip.exit" : "pip.enter")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(floating.isShown ? Color.white : Color.islandSecondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .help(floating.isShown ? "Close the floating player" : "Open the floating player")
        .accessibilityLabel(floating.isShown ? "Close the floating player" : "Open the floating player")
    }

    /// The app it comes from, quietly.
    @ViewBuilder private var source: some View {
        if !monitor.sourceName.isEmpty {
            HStack(spacing: 5) {
                if let icon = monitor.sourceIcon {
                    Image(nsImage: icon).resizable().frame(width: 15, height: 15)
                }
                Text(monitor.isBackground ? "\(monitor.sourceName) · in the background" : monitor.sourceName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.islandSecondary)
                    .lineLimit(1)
            }
        }
    }

    private var displayPosition: Double {
        if let scrubFraction { return scrubFraction * monitor.duration }
        return monitor.position
    }

    private var fraction: Double {
        monitor.duration > 0 ? min(max(displayPosition / monitor.duration, 0), 1) : 0
    }

    private var scrubber: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule()
                    .fill(Color.white)
                    .frame(width: max(width * fraction, 0))
            }
            .frame(height: scrubFraction == nil ? 6 : 10)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard monitor.duration > 0 else { return }
                        scrubFraction = min(max(value.location.x / max(width, 1), 0), 1)
                    }
                    .onEnded { value in
                        guard monitor.duration > 0 else {
                            scrubFraction = nil
                            return
                        }
                        let target = min(max(value.location.x / max(width, 1), 0), 1)
                        monitor.seek(to: target * monitor.duration)
                        scrubFraction = nil
                    }
            )
            .animation(Motion.touch, value: scrubFraction == nil)
        }
        .frame(height: 16)
    }

    private static func format(_ seconds: Double) -> String {
        let whole = Int(max(seconds, 0))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// More than one app playing: a card each, stacked, the one on the island first.
struct PlayerStack: View {
    @ObservedObject var monitor: NowPlayingMonitor
    let hero: Namespace.ID
    let select: (String) -> Void

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 8) {
                ForEach(monitor.players) { player in
                    PlayerCard(player: player, monitor: monitor, hero: hero) { select(player.id) }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PlayerCard: View {
    let player: NowPlayer
    @ObservedObject var monitor: NowPlayingMonitor
    let hero: Namespace.ID
    /// A click on the card (not its buttons): it grows to fill the tab.
    let select: () -> Void
    @State private var hovering = false

    private static let shape = RoundedRectangle(cornerRadius: AppState.innerRadius, style: .continuous)

    var body: some View {
        HStack(spacing: 14) {
            ArtworkView(image: player.artwork, icon: player.icon, size: 58, radius: 12)
                .matchedGeometryEffect(id: "art-\(player.id)", in: hero)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if let icon = player.icon {
                        Image(nsImage: icon).resizable().frame(width: 11, height: 11)
                    }
                    RumbleIndicator(source: player.id, title: player.info.title, artist: player.info.artist, playing: player.isPlaying)
                    Text(player.controllable ? player.name : "\(player.name) · in the background")
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.islandSecondary)
                .lineLimit(1)
                Text(player.info.title.isEmpty ? player.name : player.info.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                if !player.info.artist.isEmpty {
                    Text(player.info.artist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.islandSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if player.controllable {
                TransportButtons(playing: player.isPlaying, canPrevious: player.canPrevious, canNext: player.canNext, size: 19,
                                 previous: { monitor.perform(.previous, on: player) },
                                 toggle: { monitor.perform(.playPause, on: player) },
                                 next: { monitor.perform(.next, on: player) })
            } else {
                // The Mac's media commands cannot reach this app; a click brings it forward instead.
                HStack(spacing: 10) {
                    EqualizerView(color: player.tint)
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(hovering ? 0.9 : 0.5))
                }
                .padding(.trailing, 4)
            }
        }
        .padding(10)
        .background(Self.shape.fill(hovering ? Color.islandFillHover : Color.islandFill)
            .matchedGeometryEffect(id: "card-\(player.id)", in: hero))
        .overlay(alignment: .bottom) { progress }
        .clipShape(Self.shape)
        .contentShape(Self.shape)
        .onTapGesture(perform: select)
        .contextMenu { Button("Hide from Isola") { monitor.hideMedia(player.id, name: player.name) } }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }

    /// A hairline of progress along the bottom of the card, for a track with a known length.
    @ViewBuilder private var progress: some View {
        if player.info.duration > 0 {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let fraction = NowPlayingMonitor.elapsed(player.info, at: context.date) / player.info.duration
                GeometryReader { proxy in
                    Capsule()
                        .fill(player.tint.opacity(0.9))
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1), height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .frame(height: 2)
            }
        }
    }
}

/// Back, play or pause, and on. Each has a disc that shows under the pointer, and the first one's symbol, not its disc,
/// lines up with what is above.
struct TransportButtons: View {
    let playing: Bool
    let canPrevious: Bool
    let canNext: Bool
    let size: CGFloat
    let previous: () -> Void
    let toggle: () -> Void
    let next: () -> Void
    /// Wide Home widgets center the group; other player rows keep their leading alignment.
    var centered = false

    var body: some View {
        HStack(spacing: size * 0.3) {
            TransportButton(symbol: "backward.fill", label: "Previous", size: size * 0.7, reach: size * 1.4, action: previous)
                .disabled(!canPrevious)
                .opacity(canPrevious ? 1 : 0.35)
            TransportButton(symbol: playing ? "pause.fill" : "play.fill", label: playing ? "Pause" : "Play", size: size,
                            reach: size * 1.4, action: toggle)
            TransportButton(symbol: "forward.fill", label: "Next", size: size * 0.7, reach: size * 1.4, action: next)
                .disabled(!canNext)
                .opacity(canNext ? 1 : 0.35)
        }
        .padding(.leading, centered ? 0 : -size * 0.25)
        .frame(maxWidth: centered ? .infinity : nil, alignment: .center)
    }
}

private struct TransportButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    let reach: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy(duration: 0.25), value: symbol)
                .frame(width: reach, height: reach)
                .background(Circle().fill(hovering ? Color.islandFill : Color.clear))
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .accessibilityLabel(label)
    }
}

/// One of several players, grown to fill the tab: big artwork, the whole title, where it is in the track, and its
/// controls, with a way back to the list.
struct FocusedPlayer: View {
    let player: NowPlayer
    @ObservedObject var monitor: NowPlayingMonitor
    let hero: Namespace.ID
    let count: Int
    let back: () -> Void
    @State private var shown = false

    private static let shape = RoundedRectangle(cornerRadius: AppState.innerRadius, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if shown {
                Button(action: back) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                        Text("All \(count)").font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.press)
                .help("Back to all \(count) players")
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            HStack(spacing: 20) {
                ArtworkView(image: player.artwork, icon: player.icon, size: 116, radius: 12)
                    .matchedGeometryEffect(id: "art-\(player.id)", in: hero)
                    .scaleEffect(player.isPlaying ? 1 : 0.95)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if let icon = player.icon { Image(nsImage: icon).resizable().frame(width: 12, height: 12) }
                        Text(player.controllable ? player.name : "\(player.name) · in the background")
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.islandSecondary)
                    .lineLimit(1)
                    Text(player.info.title.isEmpty ? player.name : player.info.title)
                        .font(.system(size: 18, weight: .semibold))
                        .lineLimit(2)
                    if !player.info.artist.isEmpty {
                        Text(player.info.artist)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.islandSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if player.info.duration > 0 { position }
                    actions
                }
                .opacity(shown ? 1 : 0)
                .offset(x: shown ? 0 : -12)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Self.shape.fill(Color.islandFill)
            .matchedGeometryEffect(id: "card-\(player.id)", in: hero))
        .contextMenu { Button("Hide from Isola") { monitor.hideMedia(player.id, name: player.name) } }
        .onAppear {
            withAnimation(Motion.settle.delay(0.12)) { shown = true }
        }
    }

    /// Where it is in the track, kept moving once a second.
    private var position: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = NowPlayingMonitor.elapsed(player.info, at: context.date)
            let fraction = min(max(elapsed / player.info.duration, 0), 1)
            VStack(spacing: 4) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(Color.white).frame(width: proxy.size.width * fraction)
                    }
                }
                .frame(height: 5)
                HStack {
                    Text(Self.format(elapsed))
                    Spacer()
                    Text("-" + Self.format(max(player.info.duration - elapsed, 0)))
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.islandSecondary)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if player.controllable {
            TransportButtons(playing: player.isPlaying, canPrevious: player.canPrevious, canNext: player.canNext, size: 23,
                             previous: { monitor.perform(.previous, on: player) },
                             toggle: { monitor.perform(.playPause, on: player) },
                             next: { monitor.perform(.next, on: player) })
        } else {
            // The Mac's media commands can't reach it; bring the app forward instead.
            Button { monitor.reveal(player) } label: {
                Label("Show \(player.name)", systemImage: "arrow.up.forward.app")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.press)
        }
    }

    private static func format(_ seconds: Double) -> String {
        let whole = Int(max(seconds, 0))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}
