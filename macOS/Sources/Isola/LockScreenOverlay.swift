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

    /// Shows ITEMS over the lock screen, or updates the cards already there.
    func show(_ items: [LockItem]) {
        guard available else { return }
        cards.style = LockStyle.current
        withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { cards.items = items }
        if window == nil { makeWindow() }
        guard let window else { return }
        if let screen = NSScreen.screens.first, window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
        if !window.isVisible {
            window.orderFrontRegardless()
            space.adopt(window)
        }
        startWatchdog()
    }

    func hide() {
        watchdog?.invalidate()
        watchdog = nil
        cards.items = []
        window?.orderOut(nil)
    }

    private func makeWindow() {
        guard let screen = NSScreen.screens.first else { return }
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.canBecomeVisibleWithoutLogin = true
        window.level = NSWindow.Level(rawValue: Int(Int32.max - 2))
        window.collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]
        window.contentView = NSHostingView(rootView: LockCardsView(cards: cards))
        self.window = window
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

/// The cards, a little below the lock screen's clock.
struct LockCardsView: View {
    @ObservedObject var cards: LockCards

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 10) {
                ForEach(cards.items) { item in
                    LockCard(item: item, style: cards.style)
                        .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
                }
            }
            .frame(width: 380)
            .frame(maxWidth: .infinity)
            .padding(.top, geo.size.height * 0.34)
        }
        .ignoresSafeArea()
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
                    LockCard(item: LockItem(id: "preview", title: "Flash", symbol: "bolt.fill", tint: .orange,
                                            body: "Step 2 of 4: Run the tests", progress: 0.4),
                             style: style)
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
