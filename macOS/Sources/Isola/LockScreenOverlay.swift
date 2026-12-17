import AppKit
import SwiftUI

/// One Live Activity as the lock screen shows it.
struct LockItem: Identifiable, Equatable {
    let id: String
    var title: String
    var symbol: String
    var tint: Color
    var body: String
    /// How far along, 0 to 1, when the activity says.
    var progress: Double?
    var finished = false

    init(id: String, title: String, symbol: String, tint: Color, body: String, progress: Double?, finished: Bool = false) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.body = body
        self.progress = progress
        self.finished = finished
    }

    init(_ activity: LiveActivity) {
        var progress = activity.progress
        if progress == nil, !activity.steps.isEmpty {
            progress = Double(activity.steps.filter { $0.state == .done }.count) / Double(activity.steps.count)
        }
        self.init(id: activity.id, title: activity.title.isEmpty ? "Live Activity" : activity.title,
                  symbol: activity.symbol, tint: activity.tint, body: LockScreen.body(activity), progress: progress)
    }
}

final class LockCards: ObservableObject {
    @Published var items: [LockItem] = []
    @Published var style: LockStyle = .island
}

/// Cards drawn over the lock screen, under the clock, where notifications lose their text. macOS lets no ordinary
/// window show there, so the window goes into a space of its own at the level the lock screen's notifications use,
/// through SkyLight, the window server's private framework. If SkyLight isn't there or changes, `available` is
/// false and the lock screen falls back to notifications.
final class LockScreenOverlay {
    static let shared = LockScreenOverlay()

    let cards = LockCards()
    private var window: NSWindow?
    private var watchdog: Timer?
    private lazy var space = LockSpace()

    var available: Bool { space.ready }

    /// How wide the cards are.
    static let cardWidth: CGFloat = 380
    /// Room around the cards inside the window, for their shadows.
    static let margin: CGFloat = 24
    /// Where the cards start, down from the top of the screen: a little below the lock screen's clock.
    private static let top: CGFloat = 0.34
    /// The height the cards and their button take, as last measured.
    private var contentHeight: CGFloat = 0

    /// Shows ITEMS over the lock screen, or updates the cards already there.
    func show(_ items: [LockItem]) {
        guard available else { return }
        let more = items.count > cards.items.count
        cards.style = LockStyle.current
        withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { cards.items = items }
        if window == nil { makeWindow() }
        guard let window else { return }
        // The window is only as big as the cards, so the rest of the lock screen still takes clicks. A new card gets
        // room at once; the measured height follows as soon as it is drawn.
        if more || !window.isVisible {
            place(max(contentHeight, Self.margin * 2 + 36 + CGFloat(items.count) * 92))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, !self.cards.items.isEmpty, self.contentHeight > 0 else { return }
                self.place(self.contentHeight)
            }
        }
        if !window.isVisible {
            window.orderFrontRegardless()
            space.adopt(window)
        }
        startWatchdog()
    }

    /// Takes the cards away: at once, or ANIMATED out, as when they are dismissed.
    func hide(animated: Bool = false) {
        watchdog?.invalidate()
        watchdog = nil
        guard animated, window?.isVisible == true else {
            cards.items = []
            window?.orderOut(nil)
            return
        }
        withAnimation(.easeOut(duration: 0.3)) { cards.items = [] }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.cards.items.isEmpty else { return }
            self.window?.orderOut(nil)
        }
    }

    private func makeWindow() {
        let window = LockPanel(contentRect: NSRect(x: 0, y: 0, width: Self.cardWidth + Self.margin * 2, height: 200),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.isReleasedWhenClosed = false
        window.canBecomeVisibleWithoutLogin = true
        window.level = NSWindow.Level(rawValue: Int(Int32.max - 2))
        window.collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]
        let view = LockCardsView(cards: cards,
                                 dismiss: { LockScreen.shared.dismiss() },
                                 fit: { [weak self] height in self?.fit(height) })
        let host = LockHostingView(rootView: view)
        host.sizingOptions = []
        window.contentView = host
        self.window = window
    }

    /// The window, HEIGHT tall, its top a little below the clock, in the middle of the main screen.
    private func place(_ height: CGFloat) {
        guard let window, let screen = NSScreen.screens.first?.frame, height > 0 else { return }
        let width = Self.cardWidth + Self.margin * 2
        let top = screen.maxY - (screen.height * Self.top).rounded() + Self.margin
        let frame = NSRect(x: (screen.midX - width / 2).rounded(), y: top - height.rounded(.up),
                           width: width, height: height.rounded(.up))
        if window.frame != frame { window.setFrame(frame, display: true) }
    }

    /// The cards were drawn HEIGHT tall: the window grows at once, and shrinks once a card on its way out has gone.
    private func fit(_ height: CGFloat) {
        DispatchQueue.main.async { [weak self] in
            guard let self, height > 0 else { return }
            self.contentHeight = height
            guard let window = self.window, window.isVisible, abs(window.frame.height - height) > 0.5 else { return }
            if height > window.frame.height {
                self.place(height)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    guard let self, self.contentHeight == height else { return }
                    self.place(height)
                }
            }
        }
    }

    /// Never left over the desktop: if the unlock was missed, the cards go as soon as the session is unlocked.
    private func startWatchdog() {
        guard watchdog == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, !Self.screenLocked() else { return }
            self.hide()
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    static func screenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        if let locked = session["CGSSessionScreenIsLocked"] as? Bool { return locked }
        return ((session["CGSSessionScreenIsLocked"] as? Int) ?? 0) != 0
    }
}

/// The window the cards are drawn in. It takes the Dismiss button's click without making Isola the app in front, and
/// never takes the keyboard from the lock screen's password field.
private final class LockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// A click lands on the first try, though Isola isn't the app in front.
private final class LockHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A space above the lock screen, from SkyLight. Every function is looked up by name and checked, so a macOS that
/// lacks one leaves `ready` false rather than crashing.
private final class LockSpace {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, UnsafeRawPointer?) -> UInt64
    private typealias SpaceSetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    /// The level of the notifications shown over the lock screen; the lock screen itself is 300.
    private static let notificationsAtLockLevel: Int32 = 400

    private var connection: Int32 = 0
    private var space: UInt64 = 0
    private var addWindows: AddWindows?
    private(set) var ready = false

    init() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let main = dlsym(handle, "SLSMainConnectionID"),
              let create = dlsym(handle, "SLSSpaceCreate"),
              let level = dlsym(handle, "SLSSpaceSetAbsoluteLevel"),
              let show = dlsym(handle, "SLSShowSpaces"),
              let add = dlsym(handle, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return }
        connection = unsafeBitCast(main, to: MainConnection.self)()
        space = unsafeBitCast(create, to: SpaceCreate.self)(connection, 1, nil)
        guard connection != 0, space != 0 else { return }
        _ = unsafeBitCast(level, to: SpaceSetLevel.self)(connection, space, Self.notificationsAtLockLevel)
        _ = unsafeBitCast(show, to: ShowSpaces.self)(connection, [NSNumber(value: space)] as CFArray)
        addWindows = unsafeBitCast(add, to: AddWindows.self)
        ready = true
    }

    func adopt(_ window: NSWindow) {
        guard ready, let addWindows, window.windowNumber > 0 else { return }
        _ = addWindows(connection, space, [NSNumber(value: window.windowNumber)] as CFArray, 7)
    }
}

/// The cards, with the button that dismisses them above, at their right edge.
struct LockCardsView: View {
    @ObservedObject var cards: LockCards
    let dismiss: () -> Void
    /// Told the height the cards take, margins included, each time it changes.
    let fit: (CGFloat) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            if !cards.items.isEmpty {
                LockDismissButton(style: cards.style, action: dismiss)
                    .transition(.opacity)
            }
            ForEach(cards.items) { item in
                LockCard(item: item, style: cards.style)
                    .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
            }
        }
        .frame(width: LockScreenOverlay.cardWidth)
        .padding(LockScreenOverlay.margin)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { geo in
            Color.clear.preference(key: LockStackHeight.self, value: geo.size.height)
        })
        .onPreferenceChange(LockStackHeight.self) { fit($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
    }
}

private struct LockStackHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Sends the cards on the lock screen away until the Mac locks again.
struct LockDismissButton: View {
    let style: LockStyle
    var action: () -> Void = {}
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                Text("Dismiss")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(.white.opacity(hovering ? 0.32 : 0.16), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        .onHover { hovering = $0 }
        .animation(.easeInOut(duration: 0.15), value: hovering)
        .accessibilityLabel("Dismiss the cards on the lock screen")
    }

    private var fill: Color {
        style == .island ? Color.black : Color.white.opacity(hovering ? 0.26 : 0.16)
    }
}

/// One activity's card, in the chosen style.
struct LockCard: View {
    let item: LockItem
    let style: LockStyle

    var body: some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(item.finished ? "Finished." : item.body)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(style == .colour ? 0.9 : 0.72))
                    .lineLimit(2)
                if let progress = item.progress, !item.finished {
                    ProgressBar(value: progress, tint: style == .colour ? .white : item.tint)
                        .frame(height: 4)
                        .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, style == .minimal ? 4 : 16)
        .padding(.vertical, style == .minimal ? 4 : 13)
        .background { background }
        .shadow(color: .black.opacity(style == .minimal ? 0.6 : 0.25), radius: style == .minimal ? 4 : 14, y: 4)
        .animation(.easeInOut(duration: 0.3), value: item)
    }

    private var icon: some View {
        ZStack {
            Circle().fill(style == .colour ? AnyShapeStyle(Color.white.opacity(0.22)) : AnyShapeStyle(item.tint.gradient))
            Image(systemName: item.finished ? "checkmark" : item.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 36, height: 36)
    }

    @ViewBuilder private var background: some View {
        let shape = RoundedRectangle(cornerRadius: style == .island ? 26 : 20, style: .continuous)
        switch style {
        case .island:
            shape.fill(Color.black)
                .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1))
        case .glass:
            shape.fill(Color.white.opacity(0.12))
                .overlay(shape.fill(RadialGradient(colors: [item.tint.opacity(0.45), .clear],
                                                   center: .topLeading, startRadius: 0, endRadius: 260)))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.08)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
        case .colour:
            shape.fill(LinearGradient(colors: [item.tint, item.tint.opacity(0.7)], startPoint: .topLeading,
                                      endPoint: .bottomTrailing))
                .overlay(shape.strokeBorder(.white.opacity(0.2), lineWidth: 1))
        case .minimal, .notifications:
            Color.clear
        }
    }
}

private struct ProgressBar: View {
    let value: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(tint).frame(width: max(4, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .animation(.easeInOut(duration: 0.4), value: value)
    }
}

/// Settings' preview of a style: a card over a strip of lock screen, with the time above it.
struct LockCardPreview: View {
    let style: LockStyle

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.42), Color(red: 0.52, green: 0.3, blue: 0.5),
                                    Color(red: 0.9, green: 0.55, blue: 0.45)],
                           startPoint: .top, endPoint: .bottom)
            VStack(spacing: 10) {
                Text("9:41")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.9))
                if style == .notifications {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.85)).frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Isola").font(.system(size: 12, weight: .semibold))
                            Text("Notification").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .frame(width: 300)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.7)))
                    .foregroundStyle(.black)
                } else {
                    VStack(alignment: .trailing, spacing: 8) {
                        LockDismissButton(style: style)
                            .allowsHitTesting(false)
                        LockCard(item: LockItem(id: "preview", title: "Flash", symbol: "bolt.fill", tint: .orange,
                                                body: "Step 2 of 4: Run the tests", progress: 0.4),
                                 style: style)
                    }
                    .frame(width: 300)
                }
            }
            .padding(.vertical, 16)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: style)
    }
}
