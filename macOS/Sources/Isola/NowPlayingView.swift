import SwiftUI

struct NowPlayingView: View {
    @ObservedObject var monitor: NowPlayingMonitor
    @ObservedObject private var floating = FloatingPlayer.shared
    @State private var scrubFraction: Double?
    /// The player clicked in the list, grown to fill the tab, while more than one plays.
    @State private var focusedID: String?
    @Namespace private var hero

    private static let grow = Animation.spring(response: 0.5, dampingFraction: 0.84)

    var body: some View {
        content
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
                                .foregroundStyle(.white.opacity(0.55))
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
            HStack(spacing: 24) {
                ArtworkView(image: monitor.artwork, icon: monitor.sourceIcon, size: 132, radius: 20)
                    .shadow(color: monitor.tint.opacity(0.55), radius: 24, y: 8)
                    .scaleEffect(monitor.isPlaying ? 1 : 0.94)
                    .animation(.spring(response: 0.5, dampingFraction: 0.7), value: monitor.isPlaying)

                VStack(alignment: .leading, spacing: 3) {
                    HStack { sourceChip; RumbleIndicator(source: monitor.shownBundleID, title: monitor.title, artist: monitor.artist, playing: monitor.isPlaying) }
                    Text(monitor.title)
                        .font(.system(size: 20, weight: .bold))
                        .lineLimit(1)
                    Text(monitor.artist)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                    LyricLine(size: 12.5)
                        .padding(.top, 2)

                    Spacer(minLength: 6)

                    scrubber
                        .disabled(monitor.isBackground || !monitor.canSeek)
                    HStack {
                        Text(Self.format(displayPosition))
                        Spacer()
                        Text("-" + Self.format(max(monitor.duration - displayPosition, 0)))
                    }
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.5))

                    HStack(spacing: 30) {
                        control("backward.fill", 17, monitor.previous)
                            .disabled(!monitor.canPrevious)
                            .opacity(monitor.canPrevious ? 1 : 0.35)
                        control(monitor.isPlaying ? "pause.fill" : "play.fill", 25, monitor.togglePlayPause)
                        control("forward.fill", 17, monitor.next)
                            .disabled(!monitor.canNext)
                            .opacity(monitor.canNext ? 1 : 0.35)
                    }
                    // A background player cannot be reached by the Mac's media commands.
                    .disabled(monitor.isBackground)
                    .opacity(monitor.isBackground ? 0.35 : 1)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
                    if Safari.isSafari(monitor.shownBundleID) && !monitor.isBackground {
                        SafariMediaRow(title: monitor.title)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: 300)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) { popOutButton }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note.list").font(.system(size: 30))
                Text("Nothing playing").font(.system(size: 15, weight: .semibold))
                Text("Play music or a video in any app.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .foregroundStyle(.white.opacity(0.8))
        }
    }

    /// The music in a window of its own, anywhere on the desktop.
    private var popOutButton: some View {
        Button { floating.toggle() } label: {
            Image(systemName: floating.isShown ? "pip.exit" : "pip.enter")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(floating.isShown ? 0.9 : 0.55))
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(floating.isShown ? "Close the floating player" : "Open the floating player")
    }

    @ViewBuilder private var sourceChip: some View {
        if !monitor.sourceName.isEmpty {
            HStack(spacing: 5) {
                if let icon = monitor.sourceIcon {
                    Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                }
                Text(monitor.isBackground ? "\(monitor.sourceName) · in the background" : monitor.sourceName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.12)))
            .padding(.bottom, 3)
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
                    .shadow(color: monitor.tint.opacity(0.8), radius: scrubFraction == nil ? 0 : 6)
            }
            .frame(height: scrubFraction == nil ? 5 : 8)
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
            .animation(.easeOut(duration: 0.15), value: scrubFraction == nil)
        }
        .frame(height: 16)
    }

    private func control(_ symbol: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 34, height: 30)
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy(duration: 0.25), value: symbol)
        }
        .buttonStyle(.plain)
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

    private static let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        HStack(spacing: 14) {
            ArtworkView(image: player.artwork, icon: player.icon, size: 58, radius: 12)
                .matchedGeometryEffect(id: "art-\(player.id)", in: hero)
                .shadow(color: player.tint.opacity(0.45), radius: 10, y: 4)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if let icon = player.icon {
                        Image(nsImage: icon).resizable().frame(width: 11, height: 11)
                    }
                    RumbleIndicator(source: player.id, title: player.info.title, artist: player.info.artist, playing: player.isPlaying)
                    Text(player.controllable ? player.name : "\(player.name) · in the background")
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                Text(player.info.title.isEmpty ? player.name : player.info.title)
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
                if !player.info.artist.isEmpty {
                    Text(player.info.artist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if player.controllable {
                HStack(spacing: 14) {
                    control("backward.fill", 13, .previous)
                        .disabled(!player.canPrevious)
                        .opacity(player.canPrevious ? 1 : 0.35)
                    control(player.isPlaying ? "pause.fill" : "play.fill", 19, .playPause)
                    control("forward.fill", 13, .next)
                        .disabled(!player.canNext)
                        .opacity(player.canNext ? 1 : 0.35)
                }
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
        .background(Self.shape.fill(Color.white.opacity(hovering ? 0.11 : 0.07))
            .matchedGeometryEffect(id: "card-\(player.id)", in: hero))
        .overlay(alignment: .bottom) { progress }
        .clipShape(Self.shape)
        .contentShape(Self.shape)
        .onTapGesture(perform: select)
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

    private func control(_ symbol: String, _ size: CGFloat, _ command: NowPlayingMonitor.Command) -> some View {
        Button {
            monitor.perform(command, on: player)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 26, height: 26)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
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

    private static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if shown {
                Button(action: back) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold))
                        Text("All \(count)").font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Back to all \(count) players")
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            HStack(spacing: 20) {
                ArtworkView(image: player.artwork, icon: player.icon, size: 116, radius: 18)
                    .matchedGeometryEffect(id: "art-\(player.id)", in: hero)
                    .shadow(color: player.tint.opacity(0.5), radius: 20, y: 8)
                    .scaleEffect(player.isPlaying ? 1 : 0.95)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if let icon = player.icon { Image(nsImage: icon).resizable().frame(width: 12, height: 12) }
                        Text(player.controllable ? player.name : "\(player.name) · in the background")
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                    Text(player.info.title.isEmpty ? player.name : player.info.title)
                        .font(.system(size: 18, weight: .bold))
                        .lineLimit(2)
                    if !player.info.artist.isEmpty {
                        Text(player.info.artist)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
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
        .background(Self.shape.fill(Color.white.opacity(0.07))
            .matchedGeometryEffect(id: "card-\(player.id)", in: hero))
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.85).delay(0.12)) { shown = true }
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
                .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if player.controllable {
            HStack(spacing: 28) {
                control("backward.fill", 16, .previous)
                    .disabled(!player.canPrevious)
                    .opacity(player.canPrevious ? 1 : 0.35)
                control(player.isPlaying ? "pause.fill" : "play.fill", 23, .playPause)
                control("forward.fill", 16, .next)
                    .disabled(!player.canNext)
                    .opacity(player.canNext ? 1 : 0.35)
            }
            .frame(maxWidth: .infinity)
        } else {
            // The Mac's media commands can't reach it; bring the app forward instead.
            Button { monitor.reveal(player) } label: {
                Label("Show \(player.name)", systemImage: "arrow.up.forward.app")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
        }
    }

    private func control(_ symbol: String, _ size: CGFloat, _ command: NowPlayingMonitor.Command) -> some View {
        Button { monitor.perform(command, on: player) } label: {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 32, height: 28)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
    }

    private static func format(_ seconds: Double) -> String {
        let whole = Int(max(seconds, 0))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}
