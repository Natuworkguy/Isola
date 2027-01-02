import AppKit

enum Prefs {
    static let openWith = "openWith"
    static let hoverDelay = "hoverDelay"
    static let hoverArea = "hoverArea"
    static let clickOpens = "clickOpens"
    static let expandOnFileDrag = "expandOnFileDrag"
    static let haptics = "haptics"
    static let display = "display"
    static let style = "style"
    static let appleIsland = "appleIsland"
    static let material = "material"
    static let idleBehavior = "idleBehavior"
    static let idleWidth = "idleWidth"
    static let idleHeight = "idleHeight"
    static let floatingGap = "topGap"
    static let menuOverhang = "menuOverhang"
    static let artTint = "artTint"
    static let clipboardLimit = "clipboardLimit"
    static let memoryLimit = "memoryLimit"
    static let notifyLinks = "notifyLinks"
    static let liveVolume = "live.volume"
    static let liveBrightness = "live.brightness"
    static let hideSystemHUD = "live.hideSystemHUD"
    static let liveCharging = "live.charging"
    static let liveHeadphones = "live.headphones"
    static let airPodsCharge = "live.airPodsCharge"
    static let airPodsAudioRoute = "live.airPodsAudioRoute"
    static let hideInFullScreen = "island.hideInFullScreen"
    static let lyrics = "media.lyrics"
    static let hiddenMediaApps = "media.hiddenApps"
    static let rumbleMedia = "controller.mediaRumble"
    static let rumbleAllMedia = "controller.allMedia"
    static let rumbleSkipDocked = "controller.skipDocked"
    static let rumbleIntensity = "controller.intensity"
    static let rumbleSongs = "controller.songs"
    static let liveDrives = "live.drives"
    static let liveVPN = "live.vpn"
    static let shakeBasket = "shakeBasket"
    static let liveTimers = "live.timers"
    static let liveClockApp = "live.clockApp"
    static let livePrivacy = "live.privacy"
    static let liveDownloads = "live.downloads"
    static let liveScreenshots = "live.screenshots"
    static let liveNetwork = "live.network"
    static let liveDisplays = "live.displays"
    static let liveCapsLock = "live.capsLock"
    static let liveKeyboard = "live.keyboard"
    static let liveCalendar = "live.calendar"
    static let liveDiskSpace = "live.diskSpace"
    static let liveFocus = "live.focus"
    static let liveTV = "live.tv"
    static let activityLinks = "activityLinks"
    /// What Flash plays itself, in the island, once Isola is paired with Flash (see FlashConnection).
    static let flashMedia = "flash.media"
    /// Where Flash listens: http://127.0.0.1:7433 when it runs on this Mac.
    static let flashAddress = "flash.address"
    static let activitiesOnly = "activitiesOnly"
    static let lockScreen = "lockScreen"
    /// How the lock screen shows linked Live Activities: a card drawn over the lock screen, or notifications.
    static let lockStyle = "lockScreen.style"
    /// The Dynamic Island itself. Off, Isola is a toolkit: its tools, tray and clipboard stay, and the island only
    /// appears when opened from the keyboard or the Ring, or to show what a tool just did.
    static let islandOn = "island.on"
    static let gestures = "gestures"
    static let hotKey = "hotKey"
    static let floatingPlayer = "floatingPlayer"
    static let homeWidgets = "home.widgets"
    static let homeCounter = "home.counter"
    /// Folders whose new files go into the File Tray, one path a line.
    static let watchedFolders = "watchedFolders"
    // Tools, each with its own keyboard shortcut (Shortcuts.swift), and each can be turned off.
    static let toolRing = "tool.ring"
    static let toolCapture = "tool.capture"
    static let toolCaptureText = "tool.captureText"
    static let toolDictate = "tool.dictate"
    static let dictatePastes = "tool.dictate.pastes"
    static let toolSnap = "tool.snap"
    static let toolMenuBar = "tool.menuBar"
    static let shortsHead = "shorts.head"
    static let shortsReverseHead = "shorts.reverseHead"
    static let shortsSwipe = "shorts.swipe"
    static let shortsSiri = "shorts.siri"
    static let liveCalls = "live.calls"
    static let checkUpdates = "checkUpdates"
    /// Updates from the dev branch rather than releases; on to begin with for a copy installed from dev.
    static let devUpdates = "devUpdates"
    static let onboarded = "onboarded"

    static func registerDefaults() {
        var defaults: [String: Any] = [
            // Before there was a choice, the island opened on hover unless that was turned off, and then on a click.
            openWith: UserDefaults.standard.object(forKey: "expandOnHover") as? Bool == false
                ? OpenWith.click.rawValue : OpenWith.hover.rawValue,
            hoverDelay: 0.12,
            hoverArea: HoverArea.near.rawValue,
            clickOpens: true,
            activitiesOnly: false,
            lockScreen: true,
            lockStyle: LockStyle.island.rawValue,
            islandOn: true,
            expandOnFileDrag: true,
            haptics: true,
            display: DisplayChoice.auto.rawValue,
            style: IslandStyle.auto.rawValue,
            appleIsland: AppleIsland.auto.rawValue,
            material: IslandMaterial.solid.rawValue,
            idleBehavior: IdleBehavior.visible.rawValue,
            idleWidth: 150.0,
            idleHeight: 30.0,
            floatingGap: 3.0,
            menuOverhang: 8.0,
            artTint: true,
            clipboardLimit: 50,
            memoryLimit: 1024,
            notifyLinks: true,
            liveVolume: true,
            liveBrightness: true,
            hideSystemHUD: true,
            liveCharging: true,
            liveHeadphones: true,
            airPodsCharge: true,
            airPodsAudioRoute: true,
            hideInFullScreen: true,
            lyrics: false,
            hiddenMediaApps: MediaVisibility.encode(MediaVisibility.defaults),
            rumbleMedia: false,
            rumbleAllMedia: false,
            rumbleSkipDocked: true,
            rumbleIntensity: 0.3,
            rumbleSongs: "[]",
            liveDrives: true,
            liveVPN: true,
            shakeBasket: true,
            liveTimers: true,
            liveClockApp: true,
            livePrivacy: true,
            liveDownloads: true,
            liveScreenshots: true,
            liveNetwork: true,
            liveDisplays: true,
            liveCapsLock: true,
            liveKeyboard: true,
            liveCalendar: true,
            liveDiskSpace: true,
            liveFocus: true,
            liveTV: true,
            activityLinks: true,
            flashMedia: true,
            gestures: true,
            hotKey: true,
            floatingPlayer: false,
            homeWidgets: HomeWidget.save(HomeWidget.defaults),
            watchedFolders: "",
            toolRing: true,
            toolCapture: true,
            toolCaptureText: true,
            toolDictate: true,
            dictatePastes: true,
            toolSnap: true,
            toolMenuBar: false,
            shortsHead: false,
            shortsReverseHead: false,
            shortsSwipe: false,
            shortsSiri: false,
            liveCalls: true,
            checkUpdates: true,
            devUpdates: Updater.channel == "dev",
            onboarded: false,
        ]
        for tab in IslandTab.allCases { defaults[tab.prefKey] = true }
        UserDefaults.standard.register(defaults: defaults)
    }
}

enum DisplayChoice: String, CaseIterable, Identifiable {
    case auto, main, pointer
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Automatic (notched display first)"
        case .main: return "Main display"
        case .pointer: return "Follow the pointer"
        }
    }
}

enum IslandStyle: String, CaseIterable, Identifiable {
    case auto, notch, floating
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Automatic"
        case .notch: return "Attached to the top edge"
        case .floating: return "Floating capsule in the menu bar"
        }
    }
}

/// MacBooks from late 2026 have Apple's own Dynamic Island: a small camera cutout in place of the notch, that macOS
/// draws an island around. There, Isola's island is a capsule around the cutout, the same shape as Apple's, and with
/// nothing to show it gets out of the way, so Apple's is the one you see.
enum AppleIsland: String, CaseIterable, Identifiable {
    case auto, yes, no
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Automatic"
        case .yes: return "Yes"
        case .no: return "No"
        }
    }

    /// A cutout this much narrower than a notch is Apple's island's: a notch is about 180 points wide.
    static let widestCutout: CGFloat = 150

    static var current: AppleIsland {
        AppleIsland(rawValue: UserDefaults.standard.string(forKey: Prefs.appleIsland) ?? "") ?? .auto
    }

    /// Whether SCREEN has Apple's island, as set, or as its shape says.
    static func on(_ screen: NSScreen) -> Bool {
        switch current {
        case .yes: return screen.safeAreaInsets.top > 0 || screen == NSScreen.screens.first
        case .no: return false
        case .auto:
            guard ProcessInfo.processInfo.isOperatingSystemAtLeast(
                OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)),
                screen.safeAreaInsets.top > 0,
                let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea
            else { return false }
            let cutout = screen.frame.width - left.width - right.width
            return cutout > 0 && cutout < widestCutout
        }
    }

    /// The width of SCREEN's camera cutout, or 0.
    static func cutout(_ screen: NSScreen) -> CGFloat {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return 0 }
        return max(0, screen.frame.width - left.width - right.width)
    }
}

/// Black is what Apple's island is, and the default. Glass takes on the colours of what is behind it.
enum IslandMaterial: String, CaseIterable, Identifiable {
    case solid, glass
    var id: String { rawValue }
    var title: String { self == .glass ? "Dynamic Glass" : "Black" }
}

/// What opens the closed island. A click opens it with hover too.
enum OpenWith: String, CaseIterable, Identifiable {
    case hover, click, scroll
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hover: return "Hovering over it"
        case .click: return "Clicking it"
        case .scroll: return "Scrolling over it"
        }
    }
    static var current: OpenWith {
        OpenWith(rawValue: UserDefaults.standard.string(forKey: Prefs.openWith) ?? "") ?? .hover
    }
    /// Whether a click on the closed island opens it: always when it opens by clicking, and otherwise unless that's
    /// turned off. Turned off, clicks go through the closed island to whatever is under it.
    static var clickOpens: Bool {
        current == .click || UserDefaults.standard.bool(forKey: Prefs.clickOpens)
    }
}

/// Live Activities only: the island never opens, by any means, and shows
/// nothing but Live Activities (and banners) as they come and go, hidden
/// in between. A quiet companion for the notch.
enum ActivitiesOnly {
    static var on: Bool { UserDefaults.standard.bool(forKey: Prefs.activitiesOnly) }
}

/// The Dynamic Island, one of Isola's features. Off, the island stays out of sight: no hover, no system HUD, no
/// Live Activities in the notch. It still opens from the keyboard shortcut or the Ring, and still shows what a
/// tool did (a capture copied, the microphone muted, dictation listening).
enum IslandFeature {
    static var on: Bool { UserDefaults.standard.bool(forKey: Prefs.islandOn) }
}

/// What the lock screen shows for a linked Live Activity.
enum LockStyle: String, CaseIterable, Identifiable {
    case island, glass, minimal, colour, notifications
    var id: String { rawValue }
    var title: String {
        switch self {
        case .island: return "Island"
        case .glass: return "Glass"
        case .minimal: return "Minimal"
        case .colour: return "Colour"
        case .notifications: return "Notifications"
        }
    }
    var blurb: String {
        switch self {
        case .island: return "A black pill under the clock, like the island itself."
        case .glass: return "A frosted card, lit by the activity's colour."
        case .minimal: return "Just the icon and the text, nothing around them."
        case .colour: return "A bold card in the activity's colour."
        case .notifications: return "macOS notifications. macOS may hide their text while locked."
        }
    }
    static var current: LockStyle { LockStyle(rawValue: UserDefaults.standard.string(forKey: Prefs.lockStyle) ?? "") ?? .island }
}

/// How close the pointer has to come for the island to open.
enum HoverArea: String, CaseIterable, Identifiable {
    case near, on
    var id: String { rawValue }
    var title: String { self == .near ? "Near the island" : "On the island" }
    /// How far around the island the pointer counts, in points.
    var margin: CGFloat { self == .near ? 12 : 0 }
}

enum IdleBehavior: String, CaseIterable, Identifiable {
    case visible, hidden
    var id: String { rawValue }
    var title: String { self == .visible ? "Show a small pill" : "Hide until the pointer arrives" }
}
