import AppKit
import Combine
import SwiftUI

final class NotchPanel: NSPanel {
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

final class NotchController {
    private let state: AppState
    private let panel: NotchPanel
    private let defaults = UserDefaults.standard
    private var cancellables = Set<AnyCancellable>()
    /// Runs only while the pointer has something to be followed for.
    private var pollTimer: Timer?
    private var idleTimer: Timer?
    private var pointerMonitors: [Any] = []
    private var followUntil = Date.distantPast
    private var lastPoint = NSPoint.zero
    private var mediaLeaving: DispatchWorkItem?
    private var collapseAt: Date?
    private var hoverSince: Date?
    private var currentScreen: NSScreen?
    private var floatingGap: CGFloat = 8
    private var scrollMonitor: Any?
    private var globalScrollMonitor: Any?
    private var swipe = CGPoint.zero
    private var swipeFired = false
    private var lastScroll = Date.distantPast
    /// Whether a full-screen app or video is in front on the island's display, looked at once a second.
    private var fullScreenHidden = false
    private var lastFullScreenCheck = Date.distantPast
    /// After a swipe closes the island, hovering waits for the pointer to leave before it can open it again.
    private var hoverBlocked = false

    private lazy var searchPanel: NotchPanel = {
        let search = NotchPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        search.allowsKey = true
        search.isFloatingPanel = true
        search.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        search.backgroundColor = .clear
        search.isOpaque = false
        search.hasShadow = false
        search.hidesOnDeactivate = false
        search.animationBehavior = .none
        search.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        search.contentView = NSHostingView(rootView: SearchFieldView().environmentObject(state))
        return search
    }()

    // Drag tracking, for opening on a file drag and for file and link shakes that bring up the Basket.
    private var buttonDown = false
    private var idleDragCount = NSPasteboard(name: .drag).changeCount
    private var dragStartCount = 0
    private var shakeSamples: [(x: CGFloat, time: TimeInterval)] = []
    private var shookThisDrag = false

    init(state: AppState) {
        self.state = state
        panel = NotchPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // The panel is mostly empty space; tick() lets the pointer through everywhere but the island.
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: IslandView().environmentObject(state))
    }

    func show() {
        refresh(immediate: true)
        panel.orderFrontRegardless()
        state.fit = { [weak self] in self?.fit() }

        state.$isExpanded.combineLatest(state.$hasLiveActivity)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in self?.refresh(immediate: false) }
            .store(in: &cancellables)

        state.$banner
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh(immediate: false) }
            .store(in: &cancellables)

        state.$keyboardFocus
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] wanted in self?.setKeyboard(wanted) }
            .store(in: &cancellables)

        state.$isExpanded
            .filter { !$0 }
            .sink { [weak self] _ in self?.state.keyboardFocus = false }
            .store(in: &cancellables)

        state.$searchFieldRect
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.placeSearchPanel() }
            .store(in: &cancellables)

        state.$hud
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh(immediate: false) }
            .store(in: &cancellables)

        state.nowPlaying.$isPlaying
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] playing in self?.showMedia(playing) }
            .store(in: &cancellables)

        // A hidden source should leave immediately, not linger for the
        // normal paused-media grace period. Visible players stay alone.
        state.nowPlaying.$hiddenMediaApps.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.mediaLeaving?.cancel()
                self.state.mediaShown = self.state.nowPlaying.hasTrack && self.state.nowPlaying.isPlaying
                self.fit()
            }
            .store(in: &cancellables)

        state.$mediaShown.combineLatest(state.$activities, state.$privacy)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _, _ in self?.fit() }
            .store(in: &cancellables)

        state.$peekID.combineLatest(state.$activities)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                DispatchQueue.main.async { self?.refresh(immediate: false) }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh(immediate: true) }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.refresh(immediate: true) }
            .store(in: &cancellables)

        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            // Only the island's own: a scroll in Settings, or any other of Isola's windows, is that window's to
            // scroll, not a swipe that opens the island.
            guard event.window === self.panel, self.pointerOnIsland() else {
                self.letGo()
                return event
            }
            return self.handleScroll(event) ? nil : event
        }
        // Scrolls next to the island go to the app underneath, so they are watched from outside too: set to open by
        // scrolling, one near the closed island opens it. So do scrolls over it while clicks go through it, which
        // swipes still open it with.
        globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, IslandFeature.on, !self.state.isExpanded, OpenWith.current == .scroll || self.clicksThrough,
                  self.closedArea().contains(NSEvent.mouseLocation), !self.pointerOnOwnWindow() else { return }
            _ = self.handleScroll(event)
        }

        watchPointer()
    }

    private func fit() {
        let live = state.mediaShown || !state.activities.isEmpty || !state.privacy.isEmpty
        if state.hasLiveActivity != live { state.hasLiveActivity = live }
        refresh(immediate: false)
    }

    /// What plays keeps its place for a few seconds after it stops, its bars settled, then melts away.
    private func showMedia(_ playing: Bool) {
        mediaLeaving?.cancel()
        if playing {
            state.mediaShown = true
            fit()
            return
        }
        guard state.mediaShown else { return }
        let leave = DispatchWorkItem { [weak self] in
            self?.state.mediaShown = false
            self?.fit()
        }
        mediaLeaving = leave
        DispatchQueue.main.asyncAfter(deadline: .now() + (state.nowPlaying.hasTrack ? 3 : 0.4), execute: leave)
    }

    // MARK: Watching the pointer

    /// Closely while there is something to follow, and five times a second otherwise, only to see whether it has moved.
    private func watchPointer() {
        panel.acceptsMouseMovedEvents = true
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged]
        pointerMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in self?.follow() },
            NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
                self?.follow()
                return event
            },
        ].compactMap { $0 }
        let idle = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, self.pollTimer == nil else { return }
            if NSEvent.mouseLocation != self.lastPoint || Date().timeIntervalSince(self.lastFullScreenCheck) > 1 {
                self.follow(for: NSEvent.mouseLocation == self.lastPoint ? 0 : 1)
            }
        }
        idle.tolerance = 0.05
        RunLoop.main.add(idle, forMode: .common)
        idleTimer = idle
        follow()
    }

    private func follow(for seconds: TimeInterval = 1) {
        followUntil = max(followUntil, Date().addingTimeInterval(seconds))
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        look()
    }

    private func look() {
        let point = NSEvent.mouseLocation
        if point != lastPoint {
            lastPoint = point
            followUntil = Date().addingTimeInterval(1)
        }
        tick()
        // Open, being hovered or being dragged to, it is still waiting for something.
        if Date() > followUntil, !state.isExpanded, hoverSince == nil, !buttonDown {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    private func hasNotch(_ screen: NSScreen) -> Bool {
        screen.safeAreaInsets.top > 0 && screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
    }

    private func screenUnderPointer() -> NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.insetBy(dx: -0.5, dy: -0.5).contains(point) }
    }

    private func pickScreen() -> NSScreen {
        let screens = NSScreen.screens
        switch DisplayChoice(rawValue: defaults.string(forKey: Prefs.display) ?? "") ?? .auto {
        case .pointer: return screenUnderPointer() ?? screens[0]
        case .main: return screens[0]
        case .auto: return screens.first { hasNotch($0) } ?? screens[0]
        }
    }

    private func refresh(immediate: Bool) {
        var screen = pickScreen()
        if state.isExpanded, let current = currentScreen, NSScreen.screens.contains(current) { screen = current }
        currentScreen = screen

        // Apple's own island: Isola's goes round its cutout as a capsule, never as a notch.
        let apple = AppleIsland.on(screen)
        let notched = hasNotch(screen) && !apple
        let style = IslandStyle(rawValue: defaults.string(forKey: Prefs.style) ?? "") ?? .auto
        let floating = apple || style == .floating || (style == .auto && !notched)
        let hardware = notched && !floating

        // Wide enough that the camera sits inside it, as in Apple's.
        let idleWidth = max(CGFloat(defaults.double(forKey: Prefs.idleWidth)), 60,
                            apple ? AppleIsland.cutout(screen) + 28 : 0)
        let idleHeight = max(CGFloat(defaults.double(forKey: Prefs.idleHeight)), 20)
        // With the island off, only a tool's activity (dictation listening) shows in it.
        let islandOn = IslandFeature.on
        let activity = islandOn ? state.hasLiveActivity
            : state.activities.contains { AppState.toolActivityIDs.contains($0.id) }
        let hudActive = state.hud != nil
        let ears = AppState.earWidth * 2
        let notchWidth = hardware
            ? screen.frame.width - (screen.auxiliaryTopLeftArea?.width ?? 0) - (screen.auxiliaryTopRightArea?.width ?? 0)
            : 0

        let collapsed: CGSize
        if hardware {
            let width = hudActive ? notchWidth + AppState.hudEarWidth * 2 : notchWidth + (activity ? ears : 0)
            collapsed = CGSize(width: width, height: screen.safeAreaInsets.top)
        } else {
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            let topGap = CGFloat(defaults.double(forKey: Prefs.floatingGap))
            let overhang = CGFloat(defaults.double(forKey: Prefs.menuOverhang))
            let height = (floating && menuBar > 0) ? max(menuBar - topGap + overhang, 18) : idleHeight
            let width = hudActive ? max(idleWidth, 200) : (activity ? max(idleWidth, ears + 70) : idleWidth)
            collapsed = CGSize(width: width, height: height)
        }

        let bannerActive = state.banner != nil
        let inset = hardware ? collapsed.height : 0
        let shown: CGSize
        if let banner = state.banner, let words = banner.status {
            // Beside the notch each side is as wide as the wider, to keep it in the middle.
            let sides = BannerView.statusSides(words, notch: hardware)
            let width = hardware ? notchWidth + max(sides.left, sides.right) * 2 : max(sides.left + sides.right, 200)
            shown = CGSize(width: max(collapsed.width, width), height: collapsed.height)
        } else if let banner = state.banner {
            shown = CGSize(width: max(collapsed.width, banner.width), height: inset + banner.contentHeight)
        } else if let peeked = state.peekedActivity {
            shown = CGSize(width: max(collapsed.width, ActivityCard.width), height: inset + ActivityCard.height(for: peeked))
        } else {
            shown = collapsed
        }
        floatingGap = CGFloat(defaults.double(forKey: Prefs.floatingGap))
        let hideIdle = IdleBehavior(rawValue: defaults.string(forKey: Prefs.idleBehavior) ?? "") == .hidden

        state.isFloating = floating
        state.onHardwareNotch = hardware
        state.bannerInset = hardware ? collapsed.height : 0
        state.notchGap = notchWidth
        // Shrinking or going away, the closed island melts back into the notch (IslandView draws it).
        let old = state.collapsedSize
        let shrank = shown.width < old.width - 1 || shown.height < old.height - 1
        state.contentTopInset = hardware ? collapsed.height + 2 : 14
        // With nothing to show, Apple's island is the one to see.
        let nothing = !activity && !hudActive && !bannerActive && state.peekedActivity == nil
        let hidden = (!hardware && hideIdle || ActivitiesOnly.on || !islandOn || apple && nothing)
            && !activity && !bannerActive && !hudActive && state.peekID == nil
        if !state.isExpanded, state.arrived, shrank || (hidden && !state.hiddenWhenIdle) { state.meltTrigger += 1 }
        state.shrinking = shrank
        state.collapsedSize = shown
        state.hiddenWhenIdle = hidden
        state.useGlass = IslandMaterial(rawValue: defaults.string(forKey: Prefs.material) ?? "") == .glass
        state.tintFromArt = defaults.bool(forKey: Prefs.artTint)

        let enabled = IslandTab.allCases.filter { defaults.bool(forKey: $0.prefKey) }
        state.enabledTabs = enabled.isEmpty ? [.media] : enabled
        if !state.enabledTabs.contains(state.tab) { state.tab = state.enabledTabs[0] }

        applyFrame()
    }

    private func islandRect(expanded: Bool) -> NSRect {
        let screen = currentScreen ?? pickScreen()
        let size = expanded ? state.expandedSize : state.collapsedSize
        let top = screen.frame.maxY - (state.isFloating ? floatingGap : 0)
        return NSRect(x: screen.frame.midX - size.width / 2, y: top - size.height,
                      width: size.width, height: size.height)
    }

    /// The bubble beside the closed island, or nothing.
    private func bubbleRect() -> NSRect {
        guard !state.isExpanded, state.banner == nil, state.peekID == nil, state.hud == nil, state.bubble != nil else { return .zero }
        let island = islandRect(expanded: false)
        // One showing time is wider than it is tall.
        return NSRect(x: island.maxX + AppState.bubbleGap, y: island.minY, width: state.bubbleDiameter + 30, height: island.height)
    }

    /// One fixed size that holds every state of the island and its shadow. Resizing the window while SwiftUI
    /// animated made the island vanish for a few frames and then grow from the middle, because AppKit and SwiftUI
    /// do not resize in the same frame. Now the window only moves when the screen or the settings change.
    private func panelRect() -> NSRect {
        let screen = currentScreen ?? pickScreen()
        let reach = AppState.maxShadowReach
        let width = AppState.largestOpen.width + reach * 2
        let height = AppState.largestOpen.height + reach
        let top = screen.frame.maxY - (state.isFloating ? floatingGap : 0)
        return NSRect(x: screen.frame.midX - width / 2, y: top - height, width: width, height: height)
    }

    /// The search field's own window takes the keyboard while searching. Hiding it when search closes hands typing
    /// straight back to the app underneath, the way Spotlight does, without touching the island's window: hiding and
    /// re-showing that made the whole island flash.
    private func setKeyboard(_ wanted: Bool) {
        if wanted {
            placeSearchPanel()
            searchPanel.orderFrontRegardless()
            searchPanel.makeKey()
        } else {
            searchPanel.orderOut(nil)
        }
    }

    private func placeSearchPanel() {
        let rect = state.searchFieldRect
        guard state.keyboardFocus, rect.width > 0, rect.height > 0 else { return }
        let frame = NSRect(x: panel.frame.minX + rect.minX, y: panel.frame.maxY - rect.maxY,
                           width: rect.width, height: rect.height)
        if searchPanel.frame != frame { searchPanel.setFrame(frame, display: true) }
    }

    private func applyFrame() {
        let rect = panelRect()
        if panel.frame != rect { panel.setFrame(rect, display: true) }
    }
}

extension NotchController {
    /// Clicks turned off: the closed island lets them through to whatever is under it, unless a banner or card is up
    /// to be put away. Hovering is told from the pointer's place and scrolling is watched from outside, so either
    /// still opens it.
    fileprivate var clicksThrough: Bool {
        !state.isExpanded && (!OpenWith.clickOpens || (ActivitiesOnly.on || !IslandFeature.on) && state.compactActivity == nil)
            && state.banner == nil && state.peekID == nil
    }

    fileprivate func tick() {
        let point = NSEvent.mouseLocation
        trackDrag(point)
        if Date().timeIntervalSince(lastFullScreenCheck) > 1 {
            lastFullScreenCheck = Date()
            updateFullScreen()
        }
        if fullScreenHidden && state.banner == nil {
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            return
        }

        // Clicks, hovers and drops only belong to the island; everywhere else in the panel they pass through. So do
        // clicks on the closed island when they don't open it (see clicksThrough).
        let interactive = state.isExpanded
            ? islandRect(expanded: true).insetBy(dx: -4, dy: -4)
            : islandRect(expanded: false).insetBy(dx: -12, dy: -12)
        let passThrough = (clicksThrough || !interactive.contains(point)) && !bubbleRect().contains(point)
        if panel.ignoresMouseEvents != passThrough { panel.ignoresMouseEvents = passThrough }

        if !state.isExpanded,
           DisplayChoice(rawValue: defaults.string(forKey: Prefs.display) ?? "") == .pointer,
           let under = screenUnderPointer(), under != currentScreen {
            refresh(immediate: true)
            return
        }

        if state.isExpanded {
            handleOpenIsland(point)
        } else {
            handleClosedIsland(point)
        }
    }

    private func handleOpenIsland(_ point: NSPoint) {
        hoverSince = nil
        if state.near { state.near = false }
        let zone = islandRect(expanded: true).insetBy(dx: -24, dy: -24)
        if state.heldOpen {
            // Opened from the keyboard: normal hover rules start once the pointer has been there.
            if zone.contains(point) { state.heldOpen = false }
            collapseAt = nil
            return
        }
        if state.isPinned || state.keyboardFocus || state.editingHome || zone.contains(point) {
            collapseAt = nil
        } else if let at = collapseAt {
            if Date() >= at {
                collapseAt = nil
                state.isExpanded = false
            }
        } else {
            collapseAt = Date().addingTimeInterval(0.35)
        }
    }

    private func handleClosedIsland(_ point: NSPoint) {
        collapseAt = nil
        let hot = islandRect(expanded: false).insetBy(dx: -12, dy: -12)
        let onBubble = bubbleRect().contains(point)
        guard hot.contains(point), !onBubble else {
            hoverSince = nil
            hoverBlocked = false
            state.peekIsByHand = false
            if state.near { state.near = false }
            return
        }
        // It swells to meet the pointer where a click or a hover would do something.
        let meets = IslandFeature.on && !ActivitiesOnly.on && !clicksThrough && state.banner == nil && state.peekID == nil
            && closedArea().contains(point)
        if state.near != meets { state.near = meets }
        // With the island off, it never opens from the pointer: only from the keyboard shortcut or the Ring.
        guard !hoverBlocked, !state.peekIsByHand, IslandFeature.on else { return }

        if NSEvent.pressedMouseButtons & 1 != 0 {
            if defaults.bool(forKey: Prefs.expandOnFileDrag), draggingFiles() { open(tab: .tray) }
        } else if OpenWith.current == .hover, state.banner == nil {
            // (A banner stays up under the pointer, which is probably on its way to click it or its button.)
            guard closedArea().contains(point) else {
                hoverSince = nil
                return
            }
            let since = hoverSince ?? Date()
            hoverSince = since
            if Date().timeIntervalSince(since) >= defaults.double(forKey: Prefs.hoverDelay) { open(tab: nil) }
        }
    }

    /// In a full-screen app, a game or a video played full screen, the island steps aside: it fades out and lets
    /// everything through, and comes back when the app leaves full screen. A banner (a timer ringing, a call) still
    /// shows over it. Set in Settings, Look.
    private func updateFullScreen() {
        let wanted = defaults.bool(forKey: Prefs.hideInFullScreen) && Self.fullScreenApp(on: currentScreen)
        let hide = wanted && state.banner == nil
        guard hide != (panel.alphaValue < 0.5) || wanted != fullScreenHidden else { return }
        fullScreenHidden = wanted
        if wanted && state.isExpanded && !state.isPinned { state.isExpanded = false }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            panel.animator().alphaValue = hide ? 0 : 1
        }
    }

    /// The front app has a window covering the whole of SCREEN at the normal window level: it is full screen.
    static func fullScreenApp(on screen: NSScreen?) -> Bool {
        guard let screen, let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != NSRunningApplication.current.processIdentifier,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
        let display = CGDisplayBounds(CGDirectDisplayID(number.uint32Value))
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        return windows.contains { info in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
            return abs(rect.minX - display.minX) < 1 && abs(rect.minY - display.minY) < 1
                && rect.width >= display.width - 1 && rect.height >= display.height - 1
        }
    }

    /// The pointer is over the island itself, with none of Isola's other windows (Settings, the welcome tour, the
    /// floating player) on top of it there. A scroll is only a swipe on the island then: scrolling a list in Settings
    /// that sits near the top of the screen used to open and close the island, because the island's panel is bigger
    /// than the island and scrolls landed on it.
    fileprivate func pointerOnIsland() -> Bool {
        let point = NSEvent.mouseLocation
        let area = state.isExpanded
            ? islandRect(expanded: true).insetBy(dx: -4, dy: -4)
            : islandRect(expanded: false).insetBy(dx: -12, dy: -12)
        return area.contains(point) && !pointerOnOwnWindow()
    }

    /// One of Isola's ordinary windows is under the pointer, in front of whatever else is there.
    fileprivate func pointerOnOwnWindow() -> Bool {
        let point = NSEvent.mouseLocation
        let top = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        return NSApp.windows.contains { window in
            window !== panel && window !== searchPanel && window.isVisible && window.windowNumber == top
        }
    }

    /// Where the pointer counts as at the closed island. Near, it only has to come close; on, it has to be over the
    /// island itself. Aiming at the top of the screen, the pointer runs on to its edge, so above the island counts too.
    private func closedArea() -> NSRect {
        let margin = (HoverArea(rawValue: defaults.string(forKey: Prefs.hoverArea) ?? "") ?? .near).margin
        var area = islandRect(expanded: false).insetBy(dx: -margin, dy: -margin)
        if let screen = currentScreen { area.size.height = max(area.height, screen.frame.maxY - area.minY) }
        return area
    }

    fileprivate func open(tab: IslandTab?) {
        hoverSince = nil
        guard !ActivitiesOnly.on else { return }
        if let tab, state.enabledTabs.contains(tab) { state.tab = tab }
        state.isExpanded = true
        if defaults.bool(forKey: Prefs.haptics) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    /// Opens or closes the island from the keyboard shortcut.
    func toggleFromKeyboard() {
        guard !ActivitiesOnly.on else { return }
        if state.isExpanded {
            state.heldOpen = false
            state.isExpanded = false
        } else {
            state.heldOpen = true
            open(tab: nil)
        }
    }

    /// Trackpad swipes on the island: two fingers down opens it, up (on its top edge) closes it, and sideways skips
    /// to the next or previous track while music plays. The island goes with the fingers until it goes by itself, and
    /// springs back if they let go first. A mouse wheel works too. Set to open by scrolling, a scroll either way opens
    /// it, gestures or not. True when the swipe was used.
    fileprivate func handleScroll(_ event: NSEvent) -> Bool {
        let gestures = defaults.bool(forKey: Prefs.gestures)
        let scrollOpens = !state.isExpanded && OpenWith.current == .scroll
        guard IslandFeature.on || state.isExpanded, gestures || scrollOpens, event.momentumPhase.isEmpty else { return false }
        if event.phase == .ended || event.phase == .cancelled {
            letGo()
            return false
        }
        if event.phase == .began || Date().timeIntervalSince(lastScroll) > 0.35 {
            swipe = .zero
            swipeFired = false
        }
        lastScroll = Date()
        // Measured as the fingers move: down and right are positive, whatever the scrolling direction setting.
        let flip: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
        swipe.x += event.scrollingDeltaX * flip * scale
        swipe.y += event.scrollingDeltaY * flip * scale
        guard !swipeFired else { return false }
        let vertical = abs(swipe.y) > abs(swipe.x)
        let media = state.nowPlaying
        // Fingers on a trackpad drag it along, less and less the further they go; a wheel only clicks.
        let dragging = event.hasPreciseScrollingDeltas && !Motion.reduced
        if !state.isExpanded {
            if vertical, swipe.y < -16, state.banner != nil || state.peekID != nil {
                // Up on a banner or a card puts it away.
                swipeFired = true
                hoverBlocked = true
                state.banner != nil ? state.dismissBanner() : state.dismissPeek()
                return true
            }
            if vertical && (swipe.y > 32 || scrollOpens && swipe.y < -24) {
                swipeFired = true
                state.pull = 0
                open(tab: nil)
                return true
            }
            if gestures && !vertical && abs(swipe.x) > 40 && media.isPlaying { return skip(media) }
            if dragging {
                state.pull = vertical ? Self.give(max(swipe.y, 0), 32) : 0
                state.nudge = !vertical && media.isPlaying ? Self.give(swipe.x, 40) * 10 : 0
            }
            return false
        }
        let island = islandRect(expanded: true)
        let onTopEdge = NSEvent.mouseLocation.y > island.maxY - state.contentTopInset - 46
        if vertical && swipe.y < -30 && onTopEdge && !state.isPinned && !state.editingHome {
            swipeFired = true
            hoverBlocked = true
            state.heldOpen = false
            state.pull = 0
            state.isExpanded = false
            return true
        }
        let playerUp = state.tab == .media && media.hasTrack
        if !vertical && abs(swipe.x) > 40 && playerUp { return skip(media) }
        if dragging {
            state.pull = vertical && onTopEdge && !state.isPinned && !state.editingHome ? Self.give(min(swipe.y, 0), 30) : 0
            state.nudge = !vertical && playerUp ? Self.give(swipe.x, 40) * 16 : 0
        }
        return false
    }

    /// How far something held gives for a PULL of so many points, -1 to 1: freely at first, then hardly at all.
    private static func give(_ pull: CGFloat, _ reach: CGFloat) -> CGFloat {
        (1 - exp(-abs(pull) / reach)) * (pull < 0 ? -1 : 1)
    }

    private func skip(_ media: NowPlayingMonitor) -> Bool {
        swipeFired = true
        swipe.x < 0 ? media.next() : media.previous()
        if defaults.bool(forKey: Prefs.haptics) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        letGo()
        return true
    }

    private func letGo() {
        guard state.pull != 0 || state.nudge != 0 else { return }
        withAnimation(Motion.settle) {
            state.pull = 0
            state.nudge = 0
        }
    }

    /// The drag pasteboard keeps whatever was dragged last, so a file drag only counts if the pasteboard changed
    /// after the button went down. Otherwise dragging a window would look like dragging the last file again.
    fileprivate func draggingFiles() -> Bool {
        let pasteboard = NSPasteboard(name: .drag)
        return buttonDown && pasteboard.changeCount != dragStartCount && pasteboard.canReadObject(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
    }

    private func basketDragKind() -> BasketDragKind? {
        let pasteboard = NSPasteboard(name: .drag)
        let fresh = buttonDown && pasteboard.changeCount != dragStartCount
        return BasketDragKind.detect(pasteboard, hasFreshDrag: fresh)
    }

    private func trackDrag(_ point: NSPoint) {
        let down = NSEvent.pressedMouseButtons & 1 != 0
        if !down {
            if buttonDown { state.basket.dragEnded() }
            buttonDown = false
            idleDragCount = NSPasteboard(name: .drag).changeCount
            return
        }
        if !buttonDown {
            // The count from just before the press: a drag that started within this tick still counts as new.
            buttonDown = true
            dragStartCount = idleDragCount
            shakeSamples = []
            shookThisDrag = false
        }
        guard !shookThisDrag, defaults.bool(forKey: Prefs.shakeBasket), let kind = basketDragKind() else { return }
        if detectShake(point) {
            shookThisDrag = true
            state.basket.show(at: point, kind: kind)
        }
    }

    /// A shake is the pointer swinging left and right at least three times, 30pt or more each way, within 0.8s.
    private func detectShake(_ point: NSPoint) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        shakeSamples.append((point.x, now))
        shakeSamples.removeAll { now - $0.time > 0.8 }
        guard let first = shakeSamples.first else { return false }

        var direction: CGFloat = 0
        var extreme = first.x
        var reversals = 0
        for sample in shakeSamples.dropFirst() {
            if direction == 0 {
                if abs(sample.x - extreme) >= 30 {
                    direction = sample.x > extreme ? 1 : -1
                    extreme = sample.x
                }
            } else if (sample.x - extreme) * direction > 0 {
                extreme = sample.x
            } else if abs(sample.x - extreme) >= 30 {
                reversals += 1
                direction = -direction
                extreme = sample.x
            }
        }
        return reversals >= 3
    }
}
