import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

/// The first run tour and its entry in Settings. Match the island's own black surface, continuous contours,
/// quiet cards and spring motion; do not show outdated recordings of the interface.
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
    @State private var step: Int
    @State private var trusted = AXIsProcessTrusted()
    @State private var screen = CGPreflightScreenCaptureAccess()
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var triedShortcut = false
    @StateObject private var keys = HeldKeys()
    /// Installer cleanup remains optional and is offered only outside the mounted installer.
    @State private var trashInstaller = !InstallerCleanup.runningFromImage
    @AppStorage(Prefs.openWith) private var openWith: OpenWith = .hover
    private let steps = ["Welcome", "Shortcut", "Opening", "Tools", "Permissions", "Finish"]
    private let tick = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    init(startAt: Int = 0, done: @escaping () -> Void) {
        self.done = done
        _step = State(initialValue: min(max(startAt, 0), 5))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                Group {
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
                .transition(.focus(scale: 0.985, anchor: .center))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.horizontal, 48)

            bar
        }
        .background(Color.black)
        .foregroundStyle(.white)
        .frame(width: 860, height: 580)
        .onReceive(NotificationCenter.default.publisher(for: .isolaHotKeyPressed)) { _ in
            guard step == 1, !triedShortcut else { return }
            withAnimation(Motion.settle) { triedShortcut = true }
        }
        .onChange(of: step) { _, now in now == 1 ? keys.start() : keys.stop() }
        .onAppear { if step == 1 { keys.start() } }
        .onDisappear { keys.stop() }
        .onReceive(tick) { _ in
            guard step == 4 else { return }
            trusted = AXIsProcessTrusted()
            screen = CGPreflightScreenCaptureAccess()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            IslandMark().frame(width: 28, height: 28).accessibilityHidden(true)
            Text("Isola").font(.system(size: 15, weight: .semibold))
            Spacer()
            Text(steps[step])
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.islandSecondary)
        }
        .padding(.top, 42)
        .padding(.horizontal, 48)
        .padding(.bottom, 16)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.islandFill).frame(height: 1).padding(.horizontal, 48) }
    }

    private var bar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                ForEach(steps.indices, id: \.self) { i in
                    Capsule().fill(.white.opacity(i == step ? 1 : 0.2))
                        .frame(width: i == step ? 24 : 7, height: 4)
                }
            }
            .accessibilityHidden(true)
            Text("\(step + 1) of \(steps.count)")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.islandSecondary)
                .accessibilityLabel("Step \(step + 1) of \(steps.count)")
            Spacer()
            if step > 0 {
                Button("Back") { go(step - 1) }
                    .buttonStyle(.press)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.islandSecondary)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
            }
            TourButton(title: step == steps.count - 1 ? "Start using Isola" : "Continue") {
                if step == steps.count - 1 {
                    if trashInstaller { InstallerCleanup.run() }
                    done()
                } else {
                    go(step + 1)
                }
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 48)
        .padding(.vertical, 20)
        .overlay(alignment: .top) { Rectangle().fill(Color.islandFill).frame(height: 1).padding(.horizontal, 48) }
    }

    private func go(_ to: Int) {
        guard steps.indices.contains(to), to != step else { return }
        withAnimation(Motion.reduced ? nil : Motion.settle) { step = to }
    }

    private func heading(_ title: String, _ detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 37, weight: .semibold))
                .tracking(-1.2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.islandSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var welcome: some View {
        HStack(spacing: 36) {
            VStack(alignment: .leading, spacing: 22) {
                heading("Your Mac,\nwithin reach.",
                        "Music, files, your clipboard, your calendar and little things happening on your Mac. A set of tools at the top of your screen.")
                Label("One island. A whole toolkit.", systemImage: "cursorarrow.rays")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.islandSecondary)
            }
            TourIslandPreview()
                .frame(width: 378, height: 284)
        }
    }

    private var shortcut: some View {
        HStack(alignment: .center, spacing: 30) {
            heading(triedShortcut ? "That's it." : "Open it from anywhere.",
                    triedShortcut
                    ? "The island opened. Press the same keys to put it away."
                    : "Control, Option and A open the island from any app, without reaching for the mouse. Try it now.")
            VStack(spacing: 22) {
                HStack(spacing: 10) {
                    BigKey(symbol: "⌃", label: "control", held: keys.control, done: triedShortcut)
                    BigKey(symbol: "⌥", label: "option", held: keys.option, done: triedShortcut)
                    BigKey(symbol: "A", label: "", held: keys.a, done: triedShortcut)
                }
                Label(triedShortcut ? "Shortcut recognized" : "Waiting for the shortcut",
                      systemImage: triedShortcut ? "checkmark.circle.fill" : "keyboard")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(triedShortcut ? Color.green : Color.islandSecondary)
                    .accessibilityLabel(triedShortcut ? "Shortcut recognized" : "Waiting for Control Option A")
            }
            .frame(width: 378, height: 284)
            .background(TourSurface(radius: 24))
        }
    }

    private var opening: some View {
        VStack(alignment: .leading, spacing: 24) {
            heading("How should it open?", "Choose how the island opens when you reach the top of the screen.")
            HStack(spacing: 12) {
                ForEach(OpenWith.allCases, id: \.self) { way in
                    OpenWayCard(way: way, chosen: openWith == way) {
                        withAnimation(Motion.reduced ? nil : Motion.settle) { openWith = way }
                    }
                }
            }
            Text("You can change this any time in Settings → Island.")
                .font(.system(size: 12)).foregroundStyle(Color.islandSecondary)
        }
    }

    private var tryThese: some View {
        VStack(alignment: .leading, spacing: 20) {
            heading("A few things to try.", "The island is also a shortcut to Isola's tools.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                tip("tray.full", "File Tray", "Drop a file at the top of the screen. Shake a file or link as you drag for the Basket.")
                tip("circle.grid.2x2.fill", "The Ring of tools", "Capture, copy text, dictate, pick a colour, snap a window.", keys: "⌃⌥Space")
                tip("rectangle.dashed", "Capture and mark up", "Add arrows, boxes, blur or text, then copy or keep it.", keys: "⌃⌥⇧S")
                tip("rectangle.split.2x1", "Snap a window", "Arrows for halves, U I J K for quarters, D F G for thirds.", keys: "⌃⌥ ←")
            }
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading("Only what you need.", "These permissions are optional. Isola will work without them, but the tools below need your permission.")
            VStack(spacing: 10) {
                permission("hand.raised.fill", "Accessibility",
                           "Snapping windows, typing what you dictate, and Isola's own volume and brightness bars.",
                           granted: trusted) {
                    PermissionHelper.show(.accessibility)
                }
                permission("rectangle.dashed.badge.record", "Screen Recording",
                           "Capturing part of the screen to mark it up or read its text.", granted: screen) {
                    PermissionHelper.show(.screenRecording)
                }
            }
            Text("Allow opens System Settings beside Isola. Microphone, speech and calendar access are requested when you first use those features.")
                .font(.system(size: 12)).foregroundStyle(Color.islandSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var finish: some View {
        HStack(spacing: 36) {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                heading("You're set.",
                        "Change anything in Settings, from the gear in the island or Isola's icon in the menu bar.")
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Make it yours")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.bottom, 6)
                Toggle(isOn: $atLogin) {
                    Text("Open Isola when I log in").font(.system(size: 13, weight: .medium))
                }
                .toggleStyle(.switch)
                .onChange(of: atLogin) { _, on in
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    atLogin = SMAppService.mainApp.status == .enabled
                }
                .padding(14)
                .background(TourSurface(radius: 16))
                if !InstallerCleanup.runningFromImage {
                    Toggle(isOn: $trashInstaller) {
                        Text("Move the Isola installer to the Trash").font(.system(size: 13, weight: .medium))
                    }
                    .toggleStyle(.switch)
                    .padding(14)
                    .background(TourSurface(radius: 16))
                }
            }
            .frame(width: 378)
        }
    }

    private func tip(_ symbol: String, _ title: String, _ detail: String, keys: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                Spacer()
                if let keys { KeyCaps(keys) }
            }
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(Color.islandSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .background(TourSurface(radius: 18))
    }

    private func permission(_ symbol: String, _ title: String, _ detail: String, granted: Bool,
                            ask: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.islandFill))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(Color.islandSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
            } else {
                TourButton(title: "Allow", small: true, action: ask)
                    .accessibilityLabel("Allow \(title)")
            }
        }
        .padding(14)
        .background(TourSurface(radius: 16))
    }
}

/// A native illustration: the same continuous shape and spring as the real island. Only example content is used;
/// clicking it does not access the playing song, open other apps or change settings.
private struct TourIslandPreview: View {
    @State private var expanded = true
    @AppStorage(Prefs.style) private var style: IslandStyle = .auto

    private var floating: Bool {
        if style == .floating { return true }
        let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
        if let screen, AppleIsland.on(screen) { return true }
        return style == .auto && (screen?.safeAreaInsets.top ?? 0) == 0
    }

    var body: some View {
        VStack(spacing: 12) {
            Button {
                withAnimation(Motion.reduced ? nil : (expanded ? Motion.close : Motion.open)) { expanded.toggle() }
            } label: {
                ZStack(alignment: .top) {
                    Rectangle().fill(Color(white: 0.23))
                    Rectangle().fill(Color.white.opacity(0.1)).frame(height: 22)
                        .overlay(alignment: .leading) {
                            Image(systemName: "apple.logo").font(.system(size: 11))
                                .padding(.leading, 14)
                        }
                        .overlay(alignment: .trailing) {
                            HStack(spacing: 6) {
                                Image(systemName: "wifi")
                                Image(systemName: "battery.100")
                                Text("9:41")
                            }
                            .font(.system(size: 9, weight: .medium))
                            .padding(.trailing, 12)
                        }
                    previewIsland.padding(.top, floating ? 4 : 0)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? "Close the example island" : "Open the example island")
            .accessibilityHint("Demonstrates the island without changing your settings")
            HStack {
                Text("Island preview")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(expanded ? "Click to close" : "Click to open")
                    .font(.system(size: 12)).foregroundStyle(Color.islandSecondary)
            }
        }
        .padding(12)
        .background(TourSurface(radius: 24))
    }

    private var previewIsland: some View {
        let radius: CGFloat = expanded ? 26 : 13
        let shape = IslandShape(top: floating ? radius : 0, bottom: floating ? radius : (expanded ? 26 : 12),
                                shoulder: floating ? 0 : (expanded ? 10 : 5))
        return ZStack(alignment: .top) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "house.fill")
                    Label("Media", systemImage: "music.note").padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(Color.islandFillHover))
                    Image(systemName: "tray")
                    Image(systemName: "gearshape")
                }
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.islandSecondary)
                .padding(3).background(Capsule().fill(Color.islandFill))
                HStack(spacing: 10) {
                    noteArtwork(size: 46, radius: 8)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Now Playing").font(.system(size: 12, weight: .semibold))
                        Text("Example track").font(.system(size: 10)).foregroundStyle(Color.islandSecondary)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 0) {
                    Capsule().fill(.white).frame(width: 78)
                    Capsule().fill(Color.islandFillHover)
                }.frame(height: 3)
                HStack(spacing: 26) {
                    Image(systemName: "backward.fill")
                    Image(systemName: "pause.fill").font(.system(size: 19))
                    Image(systemName: "forward.fill")
                }.font(.system(size: 14, weight: .medium))
            }
            .frame(width: 244)
            .padding(.top, 12)
            .opacity(expanded ? 1 : 0)

            HStack {
                noteArtwork(size: 18, radius: 5)
                Spacer()
                HStack(spacing: 2) {
                    ForEach([5.0, 10.0, 7.0], id: \.self) { h in
                        Capsule().fill(Color.green).frame(width: 2, height: CGFloat(h))
                    }
                }
            }
            .padding(.horizontal, 10).frame(width: 130, height: 26)
            .opacity(expanded ? 0 : 1)
        }
        .frame(width: expanded ? 272 : 130, height: expanded ? 158 : 26, alignment: .top)
        .background(shape.fill(.black))
        .clipShape(shape)
        .overlay {
            shape.stroke(Color.white.opacity(0.12), lineWidth: 1)
                .clipShape(shape)
        }
        .accessibilityHidden(true)
    }

    private func noteArtwork(size: CGFloat, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color(red: 0.38, green: 0.53, blue: 0.45))
            .frame(width: size, height: size)
            .overlay { Image(systemName: "music.note").font(.system(size: size * 0.43, weight: .medium)) }
    }
}

/// Real key state is preserved; visual treatment follows the island's quiet cards (no glow).
private struct BigKey: View {
    let symbol: String
    let label: String
    let held: Bool
    let done: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            shape.fill(Color(white: 0.06)).offset(y: 4)
            shape.fill(held ? Color.islandFillHover : Color.islandFill)
                .overlay(shape.strokeBorder(done ? Color.green.opacity(0.75) : Color.white.opacity(held ? 0.35 : 0.18), lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    Text(symbol).font(.system(size: 27, weight: .medium)).padding(12)
                }
                .overlay(alignment: .bottomLeading) {
                    Text(label).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.islandSecondary).padding(10)
                }
                .offset(y: held && !Motion.reduced ? 4 : 0)
        }
        .frame(width: label.isEmpty ? 76 : 94, height: 76)
        .animation(Motion.reduced ? nil : Motion.touch, value: held)
        .accessibilityLabel(label.isEmpty ? symbol : label)
        .accessibilityValue(held ? "Pressed" : "Released")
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


/// A choice drawn with the real island outline. No repeating animation, and a visible check and selected trait.
private struct OpenWayCard: View {
    let way: OpenWith
    let chosen: Bool
    let choose: () -> Void
    @State private var hovering = false

    private var open: Bool { chosen || hovering }

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 12) {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.23))
                    let shape = IslandShape(top: 0, bottom: open ? 16 : 8, shoulder: open ? 8 : 4)
                    shape.fill(Color.black)
                        .frame(width: open ? 116 : 64, height: open ? 40 : 16)
                        .overlay { shape.stroke(Color.white.opacity(0.12), lineWidth: 1).clipShape(shape) }
                    Image(systemName: pointer)
                        .font(.system(size: 18, weight: .medium))
                        .offset(x: open ? 10 : 34, y: open ? 30 : 56)
                }
                .frame(height: 86)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                HStack {
                    Text(title).font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(chosen ? Color.white : Color.islandSecondary)
                        .accessibilityHidden(true)
                }
                Text(detail).font(.system(size: 12)).foregroundStyle(Color.islandSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TourSurface(radius: 18, selected: chosen))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.pressCard)
        .onHover { inside in withAnimation(Motion.reduced ? nil : Motion.touch) { hovering = inside } }
        .accessibilityAddTraits(chosen ? .isSelected : [])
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

private struct TourSurface: View {
    let radius: CGFloat
    var selected = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(selected ? Color.islandFillHover : Color.islandFill)
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(selected ? 0.85 : contrast == .increased ? 0.35 : 0.1),
                                  lineWidth: selected ? 1.5 : 1)
            }
    }
}

private struct TourButton: View {
    let title: String
    var small = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: small ? 12 : 14, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, small ? 14 : 22)
                .frame(height: small ? 30 : 38)
                .background(Capsule().fill(.white))
        }
        .buttonStyle(.pressCard)
    }
}
