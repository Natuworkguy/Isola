import AppKit
import SwiftUI

extension Notification.Name {
    static let isolaOpenSettings = Notification.Name("IsolaOpenSettings")
    /// The open-the-island shortcut was pressed (the welcome tour waits for it).
    static let isolaHotKeyPressed = Notification.Name("IsolaHotKeyPressed")
    /// The shortcut's A let go again.
    static let isolaHotKeyReleased = Notification.Name("IsolaHotKeyReleased")
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var notch: NotchController?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private let hotKey = HotKey()

    func applicationDidFinishLaunching(_ notification: Notification) {
        replaceOtherCopies()
        Prefs.registerDefaults()

        let state = AppState.shared
        state.clipboard.start()
        state.nowPlaying.start()
        FlashConnection.shared.start()
        Lyrics.shared.follow(state.nowPlaying)
        ControllerRumble.shared.start()
        state.live.start()
        state.systemActivities.start()
        state.mediaKeys.start()
        MemoryGuard.shared.start()
        LockScreen.shared.start()
        WatchedFolders.shared.start()
        Shortcuts.shared.start()
        ShortsRemote.shared.start()
        CallControls.shared.start()
        DownloadProgress.shared.start()
        MenuBarHider.shared.start()
        Updater.shared.start()
        if !UserDefaults.standard.bool(forKey: Prefs.onboarded) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { Onboarding.show() }
        }

        notch = NotchController(state: state)
        notch?.show()
        buildStatusItem()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.72)) { state.arrived = true }
        }

        NotificationCenter.default.addObserver(
            forName: .isolaOpenSettings, object: nil, queue: .main
        ) { [weak self] _ in self?.openSettings() }

        hotKey.pressed = { [weak self] in
            self?.notch?.toggleFromKeyboard()
            NotificationCenter.default.post(name: .isolaHotKeyPressed, object: nil)
        }
        hotKey.released = { NotificationCenter.default.post(name: .isolaHotKeyReleased, object: nil) }
        hotKey.setEnabled(UserDefaults.standard.bool(forKey: Prefs.hotKey))
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.hotKey.setEnabled(UserDefaults.standard.bool(forKey: Prefs.hotKey)) }
        FloatingPlayer.shared.restore()
    }

    /// Only one Isola runs at a time: a newly launched copy quits any that is already running (a second build, or one
    /// started with `open -n`) and takes over. Links still go to the running copy, through LaunchServices.
    private func replaceOtherCopies() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let me = NSRunningApplication.current.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != me }
        guard !others.isEmpty else { return }
        others.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(3)
        while others.contains(where: { !$0.isTerminated }), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
    }

    /// isola://notify, isola://activity and isola://pair links from other apps and scripts, and files opened with Isola
    /// (`open -a Isola report.pdf`, or dropped on its icon), which go to the File Tray.
    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        if !files.isEmpty {
            let state = AppState.shared
            state.tray.add(files)
            state.showBanner(IslandBanner(
                symbol: "tray.and.arrow.down.fill", tint: .blue, title: "Added to the tray",
                subtitle: files.count == 1 ? files[0].lastPathComponent : "\(files.count) files"), for: 3)
        }
        for url in urls where !url.isFileURL {
            if url.host?.lowercased() == "activity" {
                ActivityLink.handle(url)
            } else if url.host?.lowercased() == "pair" {
                FlashConnection.handlePairLink(url)
            } else if url.host?.lowercased() == "shorts" {
                ShortsRemote.shared.handleShortcut(url)
            } else {
                NotifyLink.handle(url)
            }
        }
    }

    /// Opening Isola again while it runs, from Applications, Launchpad or Spotlight, opens Settings. Without it nothing
    /// would happen: Isola has no window of its own to bring forward.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.shared.clipboard.stop()
        AppState.shared.nowPlaying.stop()
        ControllerRumble.shared.stop()
        ShortsRemote.shared.stop()
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // The logo's i as a template image, so macOS tints it for light and dark menu bars.
        if let logo = NSImage(named: "MenuIcon") {
            logo.isTemplate = true
            logo.accessibilityDescription = "Isola"
            item.button?.image = logo
        } else {
            item.button?.image = NSImage(systemSymbolName: "circle.hexagongrid.fill", accessibilityDescription: "Isola")
        }

        let menu = NSMenu()
        add(menu, "Dynamic Island", #selector(toggleIslandFeature), "")
        menu.addItem(.separator())
        add(menu, "Toggle Island", #selector(toggleIsland), "")
        add(menu, "Pin Island Open", #selector(togglePin), "")
        add(menu, "Floating Player", #selector(toggleFloatingPlayer), "")
        add(menu, "Live Activities on Lock Screen", #selector(toggleLockScreen), "")
        menu.addItem(.separator())
        add(menu, "Clear Clipboard History", #selector(clearClipboard), "")
        add(menu, "Clear File Tray", #selector(clearTray), "")
        menu.addItem(.separator())
        add(menu, "Settings…", #selector(openSettings), ",")
        add(menu, "About Isola", #selector(showAbout), "")
        menu.addItem(.separator())
        add(menu, "Check for Updates…", #selector(checkForUpdates), "")
        add(menu, "Follow Dev Builds", #selector(toggleDevUpdates), "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Isola", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String) {
        let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        entry.target = self
    }

    @objc private func toggleIsland() {
        guard !ActivitiesOnly.on else { return }
        withAnimation { AppState.shared.isExpanded.toggle() }
    }

    @objc private func togglePin() {
        let state = AppState.shared
        guard !ActivitiesOnly.on else { return }
        state.isPinned.toggle()
        if state.isPinned { withAnimation { state.isExpanded = true } }
    }

    @objc private func toggleFloatingPlayer() { FloatingPlayer.shared.toggle() }

    @objc private func toggleIslandFeature() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: Prefs.islandOn), forKey: Prefs.islandOn)
    }

    @objc private func toggleLockScreen() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: Prefs.lockScreen), forKey: Prefs.lockScreen)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(togglePin): menuItem.state = AppState.shared.isPinned ? .on : .off
        case #selector(toggleFloatingPlayer): menuItem.state = FloatingPlayer.shared.isShown ? .on : .off
        case #selector(toggleIslandFeature):
            menuItem.state = IslandFeature.on ? .on : .off
        case #selector(toggleLockScreen):
            menuItem.state = UserDefaults.standard.bool(forKey: Prefs.lockScreen) ? .on : .off
        case #selector(toggleDevUpdates):
            menuItem.state = Updater.dev ? .on : .off
        case #selector(checkForUpdates):
            let updater = Updater.shared
            menuItem.title = updater.updating ? "Updating…"
                : updater.newer.map({ "Update to \($0.label)…" }) ?? "Check for Updates…"
            return !updater.updating
        default: break
        }
        return true
    }

    /// With something newer found, it updates; otherwise it checks, and says what it found in the island.
    @objc private func checkForUpdates() {
        let updater = Updater.shared
        if updater.newer != nil { updater.install() } else { updater.check(announce: true) }
    }

    /// Follows the dev branch rather than releases (or back), and looks at once.
    @objc private func toggleDevUpdates() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: Prefs.devUpdates), forKey: Prefs.devUpdates)
        Updater.shared.check(announce: true)
    }

    @objc private func clearClipboard() { AppState.shared.clipboard.clear() }
    @objc private func clearTray() { AppState.shared.tray.clear() }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Isola",
            .credits: NSAttributedString(string: "Made by Natuworkguy"),
        ])
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 860, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = "Isola Settings"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.minSize = NSSize(width: 820, height: 600)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView())
            window.center()
            window.setFrameAutosaveName("IsolaSettings")
            settingsWindow = window
        }
        // An ordinary app, with a Dock icon, while Settings is open. Screen Time only sees apps that come to the front:
        // this is where it asks for more time when Isola is limited, and what lists Isola so it can be Always Allowed.
        if let settingsWindow { DockPresence.show(settingsWindow) }
    }
}
