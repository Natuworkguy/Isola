import AppKit
import SwiftUI

/// Runs the island through its states and takes a picture of each, for looking at a change without a Mac at hand.
/// Only in the pictures branch.
enum Demo {
    static var out: String? { ProcessInfo.processInfo.environment["ISOLA_DEMO"] }
    static var look: String { ProcessInfo.processInfo.environment["ISOLA_LOOK"] ?? "attached" }
    static var folder: String { ProcessInfo.processInfo.environment["ISOLA_ASSETS"] ?? "." }
    private static let began = Date()
    private static var cover: Data? { try? Data(contentsOf: URL(fileURLWithPath: folder + "/cover.png")) }
    private static var notchWindow: NSWindow?

    static func log(_ text: String) {
        let line = String(format: "%.2f %@\n", Date().timeIntervalSince(began), text)
        FileHandle.standardError.write(line.data(using: .utf8)!)
    }

    /// Before anything draws: a sharp display, a made-up camera notch if asked, and the wallpaper.
    static func prepare() {
        guard out != nil else { return }
        _ = began
        let display = CGMainDisplayID()
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode]) ?? []
        for m in modes { log("mode \(m.width)x\(m.height) pixels \(m.pixelWidth)x\(m.pixelHeight)") }
        let sharp = modes.filter { $0.pixelWidth == $0.width * 2 && $0.width >= 1200 }.min { $0.width < $1.width }
            ?? modes.filter { $0.pixelWidth == $0.width * 2 }.max { $0.width < $1.width }
        if let sharp { log("set \(sharp.width) \(CGDisplaySetDisplayMode(display, sharp, nil).rawValue)") }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        if look == "notch" { fakeNotch() }
        let wall = URL(fileURLWithPath: folder + "/" + (ProcessInfo.processInfo.environment["ISOLA_WALL"] ?? "light.jpg"))
        for screen in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(wall, for: screen, options: [:]) }
        log("screen \(NSScreen.main?.frame ?? .zero) scale \(NSScreen.main?.backingScaleFactor ?? 0) os \(ProcessInfo.processInfo.operatingSystemVersionString)")
    }

    private static func fakeNotch() {
        guard let screen = NSScreen.main else { return }
        let width: CGFloat = 185, height: CGFloat = 32
        let side = (screen.frame.width - width) / 2
        let insets: @convention(block) (AnyObject) -> NSEdgeInsets = { _ in NSEdgeInsets(top: height, left: 0, bottom: 0, right: 0) }
        let left: @convention(block) (AnyObject) -> NSRect = { _ in NSRect(x: 0, y: screen.frame.maxY - height, width: side, height: height) }
        let right: @convention(block) (AnyObject) -> NSRect = { _ in NSRect(x: side + width, y: screen.frame.maxY - height, width: side, height: height) }
        for (name, block) in [("safeAreaInsets", insets as Any), ("auxiliaryTopLeftArea", left as Any), ("auxiliaryTopRightArea", right as Any)] {
            if let method = class_getInstanceMethod(NSScreen.self, NSSelectorFromString(name)) {
                method_setImplementation(method, imp_implementationWithBlock(block))
            }
        }
        // The hardware itself, over everything.
        let window = NSWindow(contentRect: NSRect(x: side, y: screen.frame.maxY - height, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.contentView = NSHostingView(rootView: UnevenRoundedRectangle(
            topLeadingRadius: 0, bottomLeadingRadius: 9, bottomTrailingRadius: 9, topTrailingRadius: 0, style: .continuous).fill(.black))
        window.orderFrontRegardless()
        notchWindow = window
    }

    private static func shot(_ name: String) {
        guard let out, let screen = NSScreen.main else { return }
        let width: CGFloat = 760, height: CGFloat = 350
        let x = Int(screen.frame.midX - width / 2)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-R", "\(x),0,\(Int(width)),\(Int(height))", "\(out)/\(look)-\(name).png"]
        try? task.run()
        log("shot \(name)")
    }

    private static func song(_ playing: Bool) {
        AppState.shared.nowPlaying.setLinked(LinkedPlayer(
            info: MediaInfo(bundleID: "link:demo", title: "Slow Tide", artist: "The Harbour Lights", isPlaying: playing,
                            duration: 224, elapsed: 71, timestamp: Date(), rate: playing ? 1 : 0, artworkData: cover),
            name: "Music", place: "", icon: NSWorkspace.shared.icon(forFile: "/System/Applications/Music.app"),
            canSeek: true, hasNext: true, hasPrevious: true, perform: { _ in }), id: "link:demo")
    }

    static func run() {
        guard out != nil else { return }
        let state = AppState.shared
        var at: TimeInterval = 2.5
        func step(_ name: String, _ hold: TimeInterval = 1.6, _ body: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + at) { log("step \(name)"); body() }
            DispatchQueue.main.asyncAfter(deadline: .now() + at + hold - 0.45) { shot(name) }
            at += hold
        }
        func open(_ tab: IslandTab) { state.heldOpen = true; state.tab = tab; withAnimation { state.isExpanded = true } }
        func close() { state.heldOpen = false; withAnimation { state.isExpanded = false } }
        let files = ["Budget.numbers", "Sketch.png", "Letter.pdf"].map { URL(fileURLWithPath: NSTemporaryDirectory() + $0) }
        for file in files { try? (cover ?? Data()).write(to: file) }

        step("01-idle") {}
        step("02-music", 2.2) { song(true) }
        step("03-music-and-timer", 2.2) { Countdown.timer.start(300) }
        step("04-open-home", 2.2) { open(.home) }
        step("04b-widgets", 1.8) { UserDefaults.standard.set("analog,world,date,month,progress", forKey: "home.widgets") }
        step("04c-widgets", 1.8) { UserDefaults.standard.set("timer,focus,stopwatch,uptime,disk", forKey: "home.widgets") }
        step("04d-widgets", 1.8) { UserDefaults.standard.set("awake,moon,dice,counter,shortcuts", forKey: "home.widgets") }
        step("05-media", 1.8) { withAnimation { state.tab = .media } }
        step("06-system", 1.8) { withAnimation { state.tab = .system } }
        step("07-tools", 1.8) { withAnimation { state.tab = .tools } }
        step("08-tray", 1.8) { state.tray.add(files); withAnimation { state.tab = .tray } }
        step("09-clipboard", 1.8) {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString("Dinner at 7, bring the good bread", forType: .string)
            withAnimation { state.tab = .clipboard }
        }
        step("10-calendar", 1.8) { withAnimation { state.tab = .calendar } }
        step("11-closed-again", 1.8) { close() }
        step("12-steps", 2.4) {
            state.setActivity(LiveActivity(id: "demo", symbol: "hammer.fill", tint: .orange, title: "Build", subtitle: "Release",
                                           steps: [.init(text: "Fetch", state: .done), .init(text: "Compile", state: .active),
                                                   .init(text: "Test", state: .pending)]), peek: true)
        }
        step("13-steps-done", 1.6) {
            var a = state.activity("demo")!; a.steps[1].state = .done; a.steps[2].state = .active; state.setActivity(a, peek: true)
        }
        step("14-after-steps", 1.6) { state.dismissPeek(); state.endActivity("demo") }
        step("15-charging", 2.2) {
            state.showBanner(IslandBanner(symbol: "battery.100percent.bolt", tint: .green, title: "Charging", subtitle: "82%"), for: 1.8)
        }
        step("16-drive", 2.6) {
            state.showBanner(IslandBanner(symbol: "externaldrive.fill", tint: .orange, title: "Backup", subtitle: "412 GB free of 1 TB",
                                          action: BannerAction(title: "Eject", symbol: "eject.fill") {}), for: 2.2)
        }
        step("17-ringing", 2.6) {
            state.showBanner(IslandBanner(symbol: "timer", tint: .orange, title: "Timer done", subtitle: "5 minutes are up",
                                          action: BannerAction(title: "Stop", symbol: "stop.fill") {},
                                          secondAction: BannerAction(title: "Repeat", symbol: "arrow.clockwise") {}, ringing: true), for: 2.2)
        }
        step("18-volume", 1.4) { state.showHUD(IslandHUD(kind: .volume, level: 0.5, muted: false)) }
        for i in 1...6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + at + Double(i) * 0.12) {
                state.showHUD(IslandHUD(kind: .volume, level: 0.5 + Double(i) * 0.0625, muted: false)) }
        }
        step("19-volume-up", 1.6) {}
        step("20-privacy", 2.4) { state.setPrivacy(.microphone, true) }
        step("21-timer-gone", 1.8) { state.setPrivacy(.microphone, false); Countdown.timer.cancel() }
        step("22-paused", 1.2) { song(false) }
        step("23-gone", 13) { state.nowPlaying.setLinked(nil, id: "link:demo") }
        DispatchQueue.main.asyncAfter(deadline: .now() + at + 0.5) { log("done"); NSApp.terminate(nil) }
    }
}
