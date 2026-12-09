import AppKit
import SwiftUI

/// The Ring: a circle of Isola's tools around the pointer (⌃⌥Space). Click one, or press its number; Escape or a
/// click anywhere else puts it away.
final class RingMenu {
    static let shared = RingMenu()

    struct Item: Identifiable {
        let id: Int
        let title: String
        let symbol: String
        let tint: Color
        let perform: () -> Void
    }

    private var panel: NSPanel?
    private var model = RingModel()
    private var monitors: [Any] = []
    /// The app that was in front, for window snapping to act on it rather than on Isola.
    private var frontApp: NSRunningApplication?

    lazy var items: [Item] = [
        Item(id: 1, title: "Capture", symbol: "camera.viewfinder", tint: .blue) { Capture.markup() },
        Item(id: 2, title: "Copy Text", symbol: "text.viewfinder", tint: .teal) { Capture.text() },
        Item(id: 3, title: "Dictate", symbol: "waveform", tint: .pink) { Dictation.shared.toggle() },
        Item(id: 4, title: "Colour", symbol: "eyedropper", tint: .orange) { RingMenu.pickColour() },
        Item(id: 5, title: "File Tray", symbol: "tray.full.fill", tint: .indigo) { RingMenu.openIsland(.tray) },
        Item(id: 6, title: "Clipboard", symbol: "doc.on.clipboard.fill", tint: .mint) { RingMenu.openIsland(.clipboard) },
        Item(id: 7, title: "Left Half", symbol: "rectangle.lefthalf.filled", tint: .purple) { [weak self] in self?.snap(.left) },
        Item(id: 8, title: "Right Half", symbol: "rectangle.righthalf.filled", tint: .purple) { [weak self] in self?.snap(.right) },
    ]

    func toggle() {
        panel == nil ? show() : hide()
    }

    private func show() {
        frontApp = NSWorkspace.shared.frontmostApplication
        let size: CGFloat = 300
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        var origin = CGPoint(x: mouse.x - size / 2, y: mouse.y - size / 2)
        if let frame = screen?.visibleFrame {
            origin.x = min(max(origin.x, frame.minX), frame.maxX - size)
            origin.y = min(max(origin.y, frame.minY), frame.maxY - size)
        }
        let panel = KeyPanel(contentRect: CGRect(origin: origin, size: CGSize(width: size, height: size)),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let model = RingModel()
        self.model = model
        panel.contentView = NSHostingView(rootView: RingView(items: items, model: model) { [weak self] item in
            self?.choose(item)
        })
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel

        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hide()
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { self.hide(); return nil }  // Escape
            if let digit = Int(event.charactersIgnoringModifiers ?? ""), let item = self.items.first(where: { $0.id == digit }) {
                self.choose(item)
                return nil
            }
            return event
        } as Any)
    }

    /// Puts the Ring away: the tools fold back into the middle as the disc shrinks and fades, and a chosen tool
    /// swells and fades where it was. The panel goes once that has played.
    private func hide() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        guard let closing = panel else { return }
        panel = nil
        closing.ignoresMouseEvents = true
        withAnimation(.easeIn(duration: 0.2)) { model.shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + RingModel.vanish) { closing.orderOut(nil) }
    }

    private func choose(_ item: Item) {
        model.chosen = item.id
        hide()
        // the ring gone before a capture starts, so it isn't in the picture
        DispatchQueue.main.asyncAfter(deadline: .now() + RingModel.vanish + 0.04) { item.perform() }
    }

    private func snap(_ spot: WindowSnap.Spot) {
        frontApp?.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { WindowSnap.snap(spot) }
    }

    static func openIsland(_ tab: IslandTab) {
        let state = AppState.shared
        state.tab = tab
        state.heldOpen = true
        state.isExpanded = true
    }

    /// The colour under the pointer, picked with macOS's magnifier, copied as a hex code.
    static func pickColour() {
        NSColorSampler().show { picked in
            guard let rgb = picked?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X", Int(round(rgb.redComponent * 255)),
                             Int(round(rgb.greenComponent * 255)), Int(round(rgb.blueComponent * 255)))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            AppState.shared.showToolBanner(IslandBanner(symbol: "eyedropper", tint: Color(nsColor: rgb),
                                                    title: "Copied \(hex)", subtitle: ""), for: 2)
        }
    }
}

/// A borderless panel that can still take the keyboard, for Escape and the numbers.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Whether the Ring is out, and the tool picked as it goes away.
final class RingModel: ObservableObject {
    /// How long the Ring takes to go away.
    static let vanish: TimeInterval = 0.26
    @Published var shown = false
    @Published var chosen: Int?
}

struct RingView: View {
    let items: [RingMenu.Item]
    @ObservedObject var model: RingModel
    let choose: (RingMenu.Item) -> Void
    @State private var hovered: Int?

    var body: some View {
        let shown = model.shown
        ZStack {
            RingBackdrop()
                .scaleEffect(shown ? 1 : (model.chosen == nil ? 0.6 : 0.85))
                .opacity(shown ? 1 : 0)
                .animation(shown ? .spring(response: 0.34, dampingFraction: 0.78) : .easeIn(duration: 0.2), value: shown)
            RingCentre(title: centreTitle, hint: centreHint)
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown ? 1 : 0.8)
                .animation(.easeOut(duration: shown ? 0.25 : 0.12), value: shown)
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                RingButton(item: item, index: index, count: items.count, shown: shown, chosen: model.chosen == item.id,
                           hovered: hovered == item.id, choose: choose) { inside in
                    if inside {
                        hovered = item.id
                    } else if hovered == item.id {
                        hovered = nil
                    }
                }
            }
        }
        .frame(width: 300, height: 300)
        .onAppear { model.shown = true }
    }

    private var centreTitle: String {
        guard let hovered, let item = items.first(where: { $0.id == hovered }) else { return "Isola" }
        return item.title
    }

    private var centreHint: String {
        guard let hovered else { return "Pick a tool" }
        return "Press \(hovered)"
    }
}

private struct RingBackdrop: View {
    var body: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            .frame(width: 270, height: 270)
            .shadow(color: Color.black.opacity(0.35), radius: 18, y: 6)
    }
}

private struct RingCentre: View {
    let title: String
    let hint: String

    var body: some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(hint).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(width: 92)
    }
}

private struct RingButton: View {
    let item: RingMenu.Item
    let index: Int
    let count: Int
    let shown: Bool
    /// Picked: it stays in place as the Ring goes, swelling as it fades.
    let chosen: Bool
    let hovered: Bool
    let choose: (RingMenu.Item) -> Void
    let hover: (Bool) -> Void

    var body: some View {
        let angle: Double = Double(index) / Double(count) * 2 * Double.pi - Double.pi / 2
        let radius: CGFloat = shown || chosen ? 98 : 30
        let size: CGFloat = hovered ? 54 : 46
        // Out in order round the ring; back in the other way round, quicker.
        let delay = shown ? Double(index) * 0.015 : Double(count - 1 - index) * 0.012
        Button { choose(item) } label: {
            ZStack {
                Circle()
                    .fill(item.tint.gradient)
                    .frame(width: size, height: size)
                    .shadow(color: item.tint.opacity(0.5), radius: hovered ? 8 : 3)
                Image(systemName: item.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
        }
        .buttonStyle(.plain)
        .onHover(perform: hover)
        .scaleEffect(shown ? 1 : (chosen ? 1.35 : 0.5))
        .offset(x: CGFloat(cos(angle)) * radius, y: CGFloat(sin(angle)) * radius)
        .opacity(shown ? 1 : 0)
        .animation(shown ? .spring(response: 0.32, dampingFraction: 0.72).delay(delay)
                         : .easeIn(duration: chosen ? 0.22 : 0.17).delay(chosen ? 0 : delay), value: shown)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovered)
    }
}
