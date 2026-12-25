import AppKit
import AVFoundation
import ApplicationServices
import ServiceManagement
import SwiftUI

/// The welcome tour, the first time Isola starts (and from Settings, General): what the island does, the shortcuts
/// worth knowing, the permissions some features need, and starting at login.
enum Onboarding {
    private static var window: NSWindow?

    static func show() {
        if let window {
            DockPresence.show(window)
            return
        }
        let made = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 860, height: 580),
                            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        made.titlebarAppearsTransparent = true
        made.titleVisibility = .hidden
        made.isMovableByWindowBackground = true
        made.isReleasedWhenClosed = false
        // Always dark: the film and the type are made for it, as Apple's own welcome screens are.
        made.appearance = NSAppearance(named: .darkAqua)
        made.backgroundColor = .black
        made.contentView = NSHostingView(rootView: OnboardingView { close() })
        made.center()
        made.title = "Welcome to Isola"
        window = made
        DockPresence.show(made)
    }

    static func close() {
        UserDefaults.standard.set(true, forKey: Prefs.onboarded)
        window?.close()
        window = nil
    }
}

struct OnboardingView: View {
    let done: () -> Void
    @State private var step = 0
    @State private var forward = true
    @State private var layer = 0
    @State private var trusted = AXIsProcessTrusted()
    @State private var screen = CGPreflightScreenCaptureAccess()
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var triedShortcut = false
    @StateObject private var keys = HeldKeys()
    /// On the last page: put the downloaded installer in the Trash when the tour closes. Ticked unless running
    /// from the installer's own disk image, which can't be thrown away from inside.
    @State private var trashInstaller = !InstallerCleanup.runningFromImage
    @AppStorage(Prefs.openWith) private var openWith: OpenWith = .hover
    private let steps = 6
    private let tick = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()
    static let ease = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.7)
    /// The picture behind each page after the first (Resources/Tour-*.jpg).
    static let pictures: [Int: String] = [1: "Tour-Shortcut", 2: "Tour-Opening", 3: "Tour-Try",
                                          4: "Tour-Perms", 5: "Tour-Finish"]

    var body: some View {
        ZStack {
            // The film, made in Riptide: the island opening into a music card and a charging pill, over a drifting
            // wallpaper. It is on the first page only, gone (not frozen) behind the others.
            Color.black.ignoresSafeArea()
            LoopingVideo(name: "Welcome", playing: step == 0)
                .opacity(step == 0 ? 1 : 0)
                .animation(.easeInOut(duration: 0.6), value: step)
                .ignoresSafeArea()
            // Each page after it has a picture of its own, in the film's style: the island at the top doing what
            // the page is about, over a wallpaper of the page's colours. The new one fades in on top of the old,
            // which stays whole until it is nearly covered, so nothing behind shows through, forward or back.
            ZStack {
                if let picture = Self.pictures[step] {
                    TourPicture(name: picture).id(step)
                        .zIndex(Double(layer))
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.easeInOut(duration: 0.6)),
                            removal: .opacity.animation(.easeInOut(duration: 0.35).delay(0.5))))
                }
            }
            .ignoresSafeArea()
            if Self.pictures[step] != nil {
                // Darker to the left and at the bottom, where the words are.
                LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.12)], startPoint: .leading,
                               endPoint: UnitPoint(x: 0.7, y: 0.5))
                    .ignoresSafeArea()
            }
            LinearGradient(colors: [.clear, .black.opacity(step == 0 ? 0.75 : 0.55)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    switch step {
                    case 0: welcome
                    case 1: shortcut
                    case 2: opening
                    case 3: tryThese
                    case 4: permissions
                    default: finish
                    }
                }
                .id(step)
                .transition(.asymmetric(
                    insertion: .offset(x: forward ? 60 : -60).combined(with: .opacity).combined(with: .blurIn),
                    removal: .offset(x: forward ? -60 : 60).combined(with: .opacity).combined(with: .blurIn)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.horizontal, 56)
                .padding(.top, 48)

                bar
            }
        }
        .foregroundStyle(.white)
        .frame(width: 860, height: 580)
        .animation(Self.ease, value: step)
        .onReceive(NotificationCenter.default.publisher(for: .isolaHotKeyPressed)) { _ in
            guard step == 1, !triedShortcut else { return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { triedShortcut = true }
        }
        // The big keys follow the real ones while the shortcut page is up: Option alone puts Option down.
        .onChange(of: step) { _, now in now == 1 ? keys.start() : keys.stop() }
        .onDisappear { keys.stop() }
        .onReceive(tick) { _ in
            trusted = AXIsProcessTrusted()
            screen = CGPreflightScreenCaptureAccess()
        }
    }

    private var bar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                ForEach(0..<steps, id: \.self) { i in
                    Capsule().fill(.white.opacity(i <= step ? 0.95 : 0.22))
                        .frame(width: i == step ? 28 : 8, height: 4)
                }
            }
            Text(String(format: "%02d / %02d", step + 1, steps))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.5))
            Spacer()
            if step > 0 {
                Button("Back") { go(step - 1) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 10)
            }
            PillButton(title: step == steps - 1 ? "Start using Isola" : "Continue") {
                if step == steps - 1 {
                    if trashInstaller { InstallerCleanup.run() }
                    done()
                } else {
                    go(step + 1)
                }
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 56)
        .padding(.top, 22)
        .padding(.bottom, 30)
    }

    private func go(_ to: Int) {
        forward = to > step
        layer += 1
        withAnimation(Self.ease) { step = to }
    }

    // MARK: pages

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("Welcome to Isola", delay: 0.05)
            Reveal(delay: 0.12) { Headline("Your notch,", size: 76) }
            Reveal(delay: 0.22) {
                Headline("but alive.", size: 76)
                    .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.62, blue: 0.42), Color(red: 1, green: 0.38, blue: 0.62),
                                                              Color(red: 0.62, green: 0.5, blue: 1)],
                                                     startPoint: .leading, endPoint: .trailing))
            }
            Reveal(delay: 0.34) {
                Text("Music, files, your clipboard, your calendar and what your Mac is doing, at the top of the screen. Point at it to open it.")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineSpacing(3)
                    .frame(maxWidth: 440, alignment: .leading)
                    .padding(.top, 18)
            }
        }
    }

    /// As the best Mac apps do on their first run: the one shortcut worth learning, on big keys, and a moment to
    /// try it. The keys go down when it's pressed, and the island opens.
    private var shortcut: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("From anywhere", delay: 0.05)
            Reveal(delay: 0.1) { Headline(triedShortcut ? "That's it." : "Press it once.", size: 58) }
            Reveal(delay: 0.16) {
                Text(triedShortcut
                     ? "The island opened. Press the same keys to put it away, from any app."
                     : "Control, Option and A open the island from any app, without reaching for the mouse. Try it now.")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: 480, alignment: .leading)
                    .padding(.top, 8)
            }
            Reveal(delay: 0.24) {
                HStack(spacing: 14) {
                    BigKey(symbol: "⌃", label: "control", held: keys.control, done: triedShortcut)
                    BigKey(symbol: "⌥", label: "option", held: keys.option, done: triedShortcut)
                    BigKey(symbol: "A", label: "", held: keys.a, done: triedShortcut)
                    if triedShortcut {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.leading, 8)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                .padding(.top, 30)
            }
        }
    }

    /// How the island opens, chosen with a picture of each.
    private var opening: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("Your way", delay: 0.05)
                Reveal(delay: 0.1) { Headline("How should it open?", size: 52) }
            }
            HStack(spacing: 12) {
                ForEach(Array(OpenWith.allCases.enumerated()), id: \.element) { index, way in
                    Reveal(delay: 0.18 + Double(index) * 0.07) {
                        OpenWayCard(way: way, chosen: openWith == way) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { openWith = way }
                        }
                    }
                }
            }
            Reveal(delay: 0.4) {
                Text("Change it whenever you like, in Settings, Island.")
                    .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private var tryThese: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("Four things to try", delay: 0.05)
                Reveal(delay: 0.1) { Headline("Try these first.", size: 52) }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                tip(1, "Drag a file to the top of the screen", "It drops into the File Tray. Shake a file or web link as you drag for the Basket.", keys: nil)
                tip(2, "The Ring of tools", "Capture, copy text, dictate, pick a colour, snap a window.", keys: "⌃⌥Space")
                tip(3, "Capture and mark up", "Arrows, boxes, blur and text, then copy it or keep it.", keys: "⌃⌥⇧S")
                tip(4, "Snap a window", "Halves with the arrows, quarters with U I J K, thirds with D F G.", keys: "⌃⌥ ←")
            }
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("Permissions", delay: 0.05)
                Reveal(delay: 0.1) { Headline("Two switches.", size: 52) }
                Reveal(delay: 0.16) {
                    Text("Only for the tools that need them. Nothing you do in Isola leaves this Mac.")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                        .padding(.top, 6)
                }
            }
            VStack(spacing: 10) {
                permission(0, "hand.raised.fill", "Accessibility",
                           "Snapping windows, typing what you dictate, and Isola's own volume and brightness bars.",
                           granted: trusted) {
                    PermissionHelper.show(.accessibility)
                }
                permission(1, "rectangle.dashed.badge.record", "Screen Recording",
                           "Capturing part of the screen to mark it up or read its text.", granted: screen) {
                    PermissionHelper.show(.screenRecording)
                }
            }
            Reveal(delay: 0.4) {
                Text("Allow opens System Settings with Isola beside it: drag it into the list and turn it on. The microphone, speech and your calendar are asked for the first time you use them.")
                    .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private var finish: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("All done", delay: 0.05)
            Reveal(delay: 0.12) {
                Headline("You're set.", size: 92)
                    .foregroundStyle(LinearGradient(colors: [.white, Color(red: 1, green: 0.75, blue: 0.62)],
                                                     startPoint: .top, endPoint: .bottom))
            }
            Reveal(delay: 0.24) {
                Text("Change anything in Settings: the gear in the island, or Isola's icon in the menu bar.")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: 460, alignment: .leading)
                    .padding(.top, 14)
            }
            Reveal(delay: 0.34) {
                Toggle(isOn: $atLogin) {
                    Text("Open Isola when I log in").font(.system(size: 13, weight: .semibold))
                }
                .toggleStyle(.switch)
                .onChange(of: atLogin) { _, on in
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    atLogin = SMAppService.mainApp.status == .enabled
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Glass(radius: 14))
                .padding(.top, 26)
            }
            if !InstallerCleanup.runningFromImage {
                Reveal(delay: 0.4) {
                    Toggle(isOn: $trashInstaller) {
                        Text("Move the Isola installer to the Trash").font(.system(size: 13, weight: .semibold))
                    }
                    .toggleStyle(.switch)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Glass(radius: 14))
                    .padding(.top, 10)
                }
            }
        }
    }

    // MARK: pieces

    private func tip(_ n: Int, _ title: String, _ text: String, keys: String?) -> some View {
        Reveal(delay: 0.16 + Double(n) * 0.06) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(String(format: "%02d", n))
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    if let keys { KeyCaps(keys).foregroundStyle(.white) }
                }
                Text(title).font(.system(size: 14, weight: .bold))
                Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .background(Glass(radius: 18))
        }
    }

    private func permission(_ i: Int, _ symbol: String, _ title: String, _ text: String, granted: Bool,
                            ask: @escaping () -> Void) -> some View {
        Reveal(delay: 0.24 + Double(i) * 0.08) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(.white.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .bold))
                    Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.62))
                }
                Spacer()
                if granted {
                    Label("Allowed", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    PillButton(title: "Allow", small: true, action: ask)
                }
            }
            .padding(14)
            .background(Glass(radius: 16))
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: granted)
        }
    }
}

/// A big keyboard key, lit from above, that sinks when pressed.
private struct BigKey: View {
    let symbol: String
    let label: String
    /// The real key is down right now.
    let held: Bool
    /// The shortcut worked: the keys glow green.
    let done: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            shape.fill(Color(white: 0.06)).offset(y: 6)
            shape.fill(LinearGradient(colors: held ? [Color(white: 0.22), Color(white: 0.13)]
                                                   : [Color(white: 0.28), Color(white: 0.17)],
                                      startPoint: .top, endPoint: .bottom))
                .overlay(shape.stroke(.white.opacity(held ? 0.4 : 0.22), lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    Text(symbol).font(.system(size: 30, weight: .semibold, design: .rounded)).padding(14)
                }
                .overlay(alignment: .bottomLeading) {
                    Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7)).padding(12)
                }
                .offset(y: held ? 5 : 0)
                .shadow(color: done ? .green.opacity(0.35) : (held ? .white.opacity(0.18) : .clear), radius: 18)
        }
        .frame(width: label.isEmpty ? 92 : 118, height: 92)
        .animation(.spring(response: held ? 0.1 : 0.22, dampingFraction: held ? 0.9 : 0.55), value: held)
        .animation(.easeOut(duration: 0.3), value: done)
    }
}

/// Which of Control, Option and A are down, watched about 60 times a second while the shortcut page shows. The
/// modifiers come from the window server; A from the shortcut itself (pressed and released), from typing in the
/// tour's own window, or from the keyboard's state where macOS shares it.
final class HeldKeys: ObservableObject {
    @Published private(set) var control = false
    @Published private(set) var option = false
    @Published private(set) var a = false
    private var timer: Timer?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var typedA = false
    private var shortcutA = false

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            if event.keyCode == 0 { self?.typedA = event.type == .keyDown }
            return event
        }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .isolaHotKeyPressed, object: nil, queue: .main) { [weak self] _ in
                self?.shortcutA = true
                self?.poll()
            },
            center.addObserver(forName: .isolaHotKeyReleased, object: nil, queue: .main) { [weak self] _ in
                self?.shortcutA = false
                self?.poll()
            },
        ]
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        typedA = false
        shortcutA = false
        control = false
        option = false
        a = false
    }

    private func poll() {
        let flags = NSEvent.modifierFlags
        let control = flags.contains(.control)
        let option = flags.contains(.option)
        // A release can go missing while the island opens: the shortcut's A only counts while both are held.
        if shortcutA && !(control && option) { shortcutA = false }
        let a = typedA || shortcutA || CGEventSource.keyState(.combinedSessionState, key: 0)
        if control != self.control { self.control = control }
        if option != self.option { self.option = option }
        if a != self.a { self.a = a }
    }
}

/// The installer, put away once Isola is set up: the Isola disk image, ejected if it's still open, goes to the
/// Trash. Nothing happens when Isola is running from the disk image itself.
enum InstallerCleanup {
    /// Isola was opened straight from its disk image, not copied to Applications first.
    static var runningFromImage: Bool {
        let parts = URL(fileURLWithPath: Bundle.main.bundlePath).pathComponents
        return parts.count > 2 && parts[1] == "Volumes" && parts[2].lowercased().hasPrefix("isola")
    }

    static func run() {
        guard !runningFromImage else { return }
        DispatchQueue.global(qos: .utility).async {
            var images = mountedImages()
            if images.isEmpty, let newest = newestDownload() { images = [(newest, [])] }
            for (image, mounts) in images {
                for mount in mounts { _ = shell("/usr/bin/hdiutil", ["detach", mount, "-quiet"]) }
                DispatchQueue.main.async {
                    NSWorkspace.shared.recycle([image]) { _, _ in }
                }
            }
        }
    }

    /// Open disk images of Isola's: each image file, with where its volumes are mounted.
    private static func mountedImages() -> [(URL, [String])] {
        guard let data = shell("/usr/bin/hdiutil", ["info", "-plist"]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let images = plist["images"] as? [[String: Any]] else { return [] }
        return images.compactMap { image in
            guard let path = image["image-path"] as? String else { return nil }
            let mounts = (image["system-entities"] as? [[String: Any]] ?? []).compactMap { $0["mount-point"] as? String }
            let file = URL(fileURLWithPath: path)
            let isIsola = file.lastPathComponent.lowercased().hasPrefix("isola")
                || mounts.contains { URL(fileURLWithPath: $0).lastPathComponent.lowercased().hasPrefix("isola") }
            guard isIsola, file.pathExtension.lowercased() == "dmg",
                  FileManager.default.fileExists(atPath: path) else { return nil }
            return (file, mounts)
        }
    }

    /// The newest Isola disk image in Downloads from the last week, if the image is no longer open.
    private static func newestDownload() -> URL? {
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first,
              let files = try? FileManager.default.contentsOfDirectory(
                at: downloads, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        let week = Date().addingTimeInterval(-7 * 24 * 3600)
        return files
            .filter { $0.lastPathComponent.lowercased().hasPrefix("isola") && $0.pathExtension.lowercased() == "dmg" }
            .compactMap { url -> (URL, Date)? in
                guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      date > week else { return nil }
                return (url, date)
            }
            .max { $0.1 < $1.1 }?.0
    }

    private static func shell(_ tool: String, _ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }
}

/// One way to open the island, as a card with a small moving picture of it.
private struct OpenWayCard: View {
    let way: OpenWith
    let chosen: Bool
    let choose: () -> Void
    @State private var phase = false

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 12) {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.06))
                    Capsule().fill(.black)
                        .frame(width: phase ? 120 : 64, height: phase ? 40 : 16)
                        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.5))
                        .padding(.top, 8)
                    Image(systemName: pointer)
                        .font(.system(size: 18, weight: .semibold))
                        .offset(x: phase ? 6 : 34, y: phase ? 26 : 62)
                }
                .frame(height: 96)
                .clipped()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .bold))
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(12)
            .background(Glass(radius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(chosen ? Color.white : .clear, lineWidth: 2))
            .scaleEffect(chosen ? 1.02 : 1)
        }
        .buttonStyle(.plain)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true).delay(0.4)) { phase = true }
        }
    }

    private var title: String {
        switch way {
        case .hover: return "Point at it"
        case .click: return "Click it"
        case .scroll: return "Scroll on it"
        }
    }

    private var detail: String {
        switch way {
        case .hover: return "Opens as the pointer arrives."
        case .click: return "Opens only when you click."
        case .scroll: return "Two fingers down to open."
        }
    }

    private var pointer: String {
        switch way {
        case .hover: return "cursorarrow"
        case .click: return "cursorarrow.click"
        case .scroll: return "hand.draw"
        }
    }
}

/// Heavy display type, tight as a poster's.
private struct Headline: View {
    let text: String
    let size: CGFloat
    init(_ text: String, size: CGFloat) { self.text = text; self.size = size }
    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .black))
            .tracking(-size * 0.035)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .shadow(color: .black.opacity(0.18), radius: 20, y: 8)
    }
}

/// The small label over a headline: spaced capitals, set in mono.
private struct Eyebrow: View {
    let text: String
    let delay: Double
    init(_ text: String, delay: Double) { self.text = text; self.delay = delay }
    var body: some View {
        Reveal(delay: delay) {
            HStack(spacing: 8) {
                Capsule().fill(.white).frame(width: 18, height: 2)
                Text(text.uppercased())
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .tracking(2.4)
            }
            .foregroundStyle(.white.opacity(0.8))
            .padding(.bottom, 10)
        }
    }
}

/// Comes in once, a beat after the page: up a little, out of a blur, into focus.
private struct Reveal<Content: View>: View {
    let delay: Double
    @ViewBuilder let content: Content
    @State private var shown = false
    var body: some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 18)
            .blur(radius: shown ? 0 : 10)
            .onAppear { withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.9).delay(delay)) { shown = true } }
    }
}

/// Frosted glass with a hairline edge, lighter at the top as if lit from above.
private struct Glass: View {
    let radius: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(.ultraThinMaterial)
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.02)], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
    }
}

/// White capsule, black type: the one thing on the page to press. It gives a little under the pointer.
private struct PillButton: View {
    let title: String
    var small = false
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: small ? 12 : 14, weight: .bold))
                .foregroundStyle(.black)
                .padding(.horizontal, small ? 16 : 24)
                .frame(height: small ? 30 : 40)
                .background(Capsule().fill(.white))
                .shadow(color: .white.opacity(hovering ? 0.35 : 0), radius: 16)
                .scaleEffect(pressed ? 0.95 : hovering ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { hovering = inside } }
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in withAnimation(.easeOut(duration: 0.1)) { pressed = true } }
            .onEnded { _ in withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false } })
    }
}

private struct BlurModifier: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View { content.blur(radius: radius) }
}

extension AnyTransition {
    /// Out of focus as it comes and goes.
    static var blurIn: AnyTransition {
        .modifier(active: BlurModifier(radius: 14), identity: BlurModifier(radius: 0))
    }
}

/// A film from the app's resources, playing on a loop with no sound, filling its frame.
/// A page's picture, filling the window, drifting a little closer while it is shown. Without the file it is the
/// frosted film, as the pages had before.
private struct TourPicture: View {
    let name: String
    @State private var near = false

    var body: some View {
        if let url = Bundle.main.url(forResource: name, withExtension: "jpg"), let image = NSImage(contentsOf: url) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .scaleEffect(near ? 1.045 : 1.0)
                .clipped()
                .onAppear { withAnimation(.easeOut(duration: 14)) { near = true } }
        } else {
            Rectangle().fill(.ultraThinMaterial)
        }
    }
}

struct LoopingVideo: NSViewRepresentable {
    let name: String
    var playing = true

    final class PlayerView: NSView {
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?
        private let layerOfPlayer = AVPlayerLayer()

        init(url: URL?) {
            super.init(frame: .zero)
            wantsLayer = true
            layer = CALayer()
            layer?.backgroundColor = NSColor.black.cgColor
            layerOfPlayer.player = player
            layerOfPlayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(layerOfPlayer)
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            if let url {
                looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            }
        }

        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layerOfPlayer.frame = bounds
            CATransaction.commit()
        }

        var playing = true {
            didSet { if playing != oldValue { apply() } }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        /// Plays while it is wanted and on screen; otherwise holds the frame it is on.
        private func apply() {
            playing && window != nil ? player.play() : player.pause()
        }
    }

    func makeNSView(context: Context) -> PlayerView {
        PlayerView(url: Bundle.main.url(forResource: name, withExtension: "mp4"))
    }

    func updateNSView(_ view: PlayerView, context: Context) { view.playing = playing }
}
