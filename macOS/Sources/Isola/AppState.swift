import AppKit
import SwiftUI

/// A button on a banner, for Isola's own banners only (isola://notify banners never get one).
struct BannerAction {
    let title: String
    let symbol: String
    let perform: () -> Void
}

/// A short message the collapsed island grows to show, then shrinks back.
struct IslandBanner: Identifiable, Equatable {
    let id = UUID()
    let symbol: String
    let tint: Color
    var title: String
    var subtitle: String
    var action: BannerAction? = nil
    /// A second, quieter button, such as Snooze beside Stop.
    var secondAction: BannerAction? = nil
    /// An alarm or timer going off: the icon shakes like a bell until the banner goes.
    var ringing = false
    /// A controller connection or battery event gets a floating, glowing gamepad.
    var controller = false
    var steamController = false
    /// The dedicated AirPods arrival card, including a possibly unknown battery.
    var airPodsConnection: AirPodsConnectionPresentation? = nil
    /// Runs however the banner goes: a button, a tap, its time running out or another banner taking its place.
    var onDismiss: (() -> Void)? = nil
    /// From one of Isola's tools (a capture, the mic, dictation): it shows even with the island turned off.
    var fromTool = false

    static func == (lhs: IslandBanner, rhs: IslandBanner) -> Bool { lhs.id == rhs.id }

    /// News that fits in a few words, with nothing to press, stays as low as the closed island, which only widens for
    /// it: "Charging" on the left, "82%" on the right. This is the room each side's words take, or nil for a banner
    /// that needs the island to grow down.
    var status: (left: CGFloat, right: CGFloat)? {
        guard action == nil, secondAction == nil, !ringing, !controller, airPodsConnection == nil else { return nil }
        let left = Self.width(title, 13, .semibold), right = Self.width(subtitle, 13, .semibold)
        return left <= 170 && right <= 130 ? (left, right) : nil
    }

    /// How wide the island grows for one that needs it: as wide as its words and buttons, within reason.
    var contentHeight: CGFloat {
        airPodsConnection?.reading?.levels.isEmpty == false ? 88 : AppState.bannerContentHeight
    }

    var width: CGFloat {
        if airPodsConnection != nil { return 324 }
        let words = max(Self.width(title, 14, .semibold), Self.width(subtitle, 12, .regular))
        let buttons: CGFloat = ringing ? [action, secondAction].compactMap { $0 }.reduce(0) { sum, _ in sum + 44 }
            : [action, secondAction].compactMap { $0 }.reduce(0) { $0 + Self.width($1.title, 12, .semibold) + 32 }
        let margins = AppState.cardMargin * 2 + AppState.cardIcon + 12
        return min(max(margins + words + 8 + (buttons > 0 ? buttons + 12 : 0), 280), 460)
    }

    private static func width(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width)
    }
}

/// Something going on that the closed island can show: what plays, or a Live Activity.
enum LiveItem: Equatable, Identifiable {
    case media
    case activity(LiveActivity)

    var id: String {
        switch self {
        case .media: return "isola.media"
        case .activity(let activity): return activity.id
        }
    }
}

/// A Live Activity that stays in the island while it runs: a timer counting down, a call, an app's progress. The
/// highest priority one sits in the ears beside the notch, and one with steps grows into a card when it changes.
struct LiveActivity: Identifiable, Equatable {
    struct Step: Equatable {
        enum State: String { case done, active, pending, failed }
        var text: String
        var state: State
    }

    let id: String
    var symbol: String
    var tint: Color
    var title: String
    var subtitle = ""
    /// Short text for the right ear, such as "2/5", when it is not counting.
    var trailing = ""
    /// Counts down to this moment in the right ear, like a timer.
    var endsAt: Date?
    /// Counts up from this moment in the right ear, like a stopwatch.
    var since: Date?
    var progress: Double?
    var steps: [Step] = []
    /// A conversation, as it goes: who said what, oldest first.
    var lines: [Line] = []
    /// Media playing counts as 1: an activity above that takes the ears from it.
    var priority = 2
    /// What it is doing with the microphone. Anything but off stands in for Isola's own microphone dot and banner.
    var mic: Mic = .off

    /// On: it is using the microphone. Listening: waiting for you to speak. Talking: hearing you now.
    enum Mic: String { case off, on, listening, talking }

    struct Line: Equatable {
        var speaker: String
        var text: String
    }
}

/// The coloured dots that say something is using the camera, the microphone or the screen.
enum PrivacyIndicator: String, CaseIterable, Comparable {
    case camera, microphone, screen

    var color: Color {
        switch self {
        case .camera: return .green
        case .microphone: return .orange
        case .screen: return .purple
        }
    }

    static func < (lhs: PrivacyIndicator, rhs: PrivacyIndicator) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

enum IslandTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case media = "Media"
    case tray = "File Tray"
    case clipboard = "Clipboard"
    case calendar = "Calendar"
    case system = "System"
    case tools = "Tools"

    var id: String { rawValue }
    var prefKey: String { "tab." + rawValue }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .media: return "play.rectangle"
        case .tray: return "tray.full"
        case .clipboard: return "doc.on.clipboard"
        case .calendar: return "calendar"
        case .system: return "cpu"
        case .tools: return "wand.and.stars"
        }
    }
}

final class AppState: ObservableObject {
    static let shared = AppState()
    static let earWidth: CGFloat = 46
    /// The cover in the closed island's ear.
    static let earArt: CGFloat = 20
    /// Each ear's width while volume or brightness shows beside the notch: icon on the left, bar on the right.
    static let hudEarWidth: CGFloat = 88
    /// The open island: its corners, and the margin inside it. Cards in it round their corners by the difference, so
    /// the two run side by side.
    static let openRadius: CGFloat = 40
    static let openMargin: CGFloat = 20
    static let innerRadius: CGFloat = 20
    /// A banner or a card: a round icon as far from the end as from the top and bottom.
    static let cardRadius: CGFloat = 32
    static let cardMargin: CGFloat = 14
    static let cardIcon: CGFloat = 36
    /// Room for a banner's content: below the notch on notched screens, the whole banner everywhere else.
    static let bannerContentHeight: CGFloat = 64
    /// Between the island and the bubble beside it.
    static let bubbleGap: CGFloat = 6

    @Published var isExpanded = false
    @Published var isPinned = false
    /// Opened from the keyboard: stays open until the pointer has visited it, or the shortcut is pressed again.
    @Published var heldOpen = false
    @Published var tab: IslandTab = .home
    /// True while the Home tab is being arranged: the island stays open, as if pinned.
    @Published var editingHome = false
    @Published var isDropTargeted = false

    @Published var collapsedSize = CGSize(width: 150, height: 30)
    @Published var isFloating = false
    /// True when the island sits around a MacBook's camera notch.
    @Published var onHardwareNotch = false
    @Published var contentTopInset: CGFloat = 34
    @Published var hiddenWhenIdle = false
    /// Goes up by one each time the closed island shrinks or goes away, so it can melt back into the notch.
    @Published var meltTrigger = 0
    /// The closed island's last change of size made it smaller.
    @Published var shrinking = false
    /// The pointer is at the closed island, which swells to meet it.
    @Published var near = false
    /// How far fingers have pulled the island: down towards open, or up towards closed, before it goes.
    @Published var pull: CGFloat = 0
    /// How far a sideways swipe has pushed the music along.
    @Published var nudge: CGFloat = 0
    /// Something is playing, or stopped only a moment ago: a pause between songs never takes the music away.
    @Published var mediaShown = false
    /// The cover is on its way between the ear and the player.
    @Published var artFlying = false
    /// Where the player's cover is in the open island, or nil with no player in sight.
    var artPlace: CGRect?
    /// The card showing was asked for by a click, so the pointer resting on it doesn't open the island over it.
    var peekIsByHand = false
    @Published var hasLiveActivity = false
    @Published var enabledTabs: [IslandTab] = IslandTab.allCases
    @Published var useGlass = true
    @Published var tintFromArt = true
    @Published var banner: IslandBanner?
    /// False until the island has slid down into place at launch.
    @Published var arrived = false
    /// Space at the top of a banner that the camera notch covers. Zero on screens without one.
    @Published var bannerInset: CGFloat = 0
    @Published var hud: IslandHUD?
    /// Live Activities that stay while they run, newest first.
    @Published var activities: [LiveActivity] = []
    /// The activity grown into a card for a moment, after it changed or was clicked.
    @Published var peekID: String?
    @Published var privacy: Set<PrivacyIndicator> = []
    /// True while the clipboard search is open. The island itself never takes the keyboard: the search field lives in
    /// a small window of its own over the search bar, so clicking the island never steals typing from another app.
    @Published var keyboardFocus = false
    @Published var clipboardQuery = ""
    /// Where the search field sits, in the island window's coordinates (top-left origin).
    @Published var searchFieldRect: CGRect = .zero
    /// Width of the camera notch the collapsed island sits around. Zero on screens without one.
    @Published var notchGap: CGFloat = 0

    let clipboard = ClipboardMonitor()
    let nowPlaying = NowPlayingMonitor()
    let tray = FileTray()
    let calendar = CalendarMonitor()
    let system = SystemStats()
    let live = LiveActivities()
    let systemActivities = SystemActivities()
    let mediaKeys = MediaKeys()
    let basket = Basket()
    /// Fits the island to what it shows. Called along with each change, so the shape and what is in it set off together.
    var fit: (() -> Void)?
    private var hudDismiss: DispatchWorkItem?
    private var peekDismiss: DispatchWorkItem?

    var currentSize: CGSize { isExpanded ? expandedSize : collapsedSize }

    /// The open island: the space at its top (more under a camera notch), the tabs, and what they show.
    var expandedSize: CGSize { CGSize(width: 640, height: contentTopInset + 254) }
    static let largestOpen = CGSize(width: 640, height: 310)

    /// How far the island's shadow can reach past its edges (blur radius twice, plus offset). The panel keeps this
    /// much room around the open island, or the window edge would cut the shadow off into a visible rectangle.
    static let maxShadowReach: CGFloat = 48

    static func shadow(expanded: Bool, floating: Bool) -> (opacity: Double, radius: CGFloat, y: CGFloat) {
        if expanded { return (0.32, 20, 10) }
        return floating ? (0.18, 5, 2) : (0, 0, 0)
    }

    /// Live Activities that belong to a tool, so they show even with the island turned off.
    static let toolActivityIDs: Set<String> = ["isola.dictation"]

    /// Whether the closed island may show this activity: all of them, or with the island off only a tool's.
    static func shows(activity id: String) -> Bool { IslandFeature.on || toolActivityIDs.contains(id) }

    /// A banner from one of Isola's tools, shown even with the island turned off.
    func showToolBanner(_ banner: IslandBanner, for seconds: TimeInterval) {
        var banner = banner
        banner.fromTool = true
        showBanner(banner, for: seconds)
    }

    func showBanner(_ banner: IslandBanner, for seconds: TimeInterval) {
        // With the island off, only a tool's banner shows, or one that rings (a timer you set has to be stoppable).
        guard IslandFeature.on || banner.fromTool || banner.ringing else { return }
        if let old = self.banner, old.id != banner.id { old.onDismiss?() }
        self.banner = banner
        fit?()
        // Said aloud with VoiceOver on, since nothing takes the focus.
        AccessibilityNotification.Announcement([banner.title, banner.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")).post()
        if UserDefaults.standard.bool(forKey: Prefs.haptics) {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard self?.banner?.id == banner.id else { return }
            self?.dismissBanner()
        }
    }

    /// Add a freshly read battery to the current arrival in place. This
    /// does not restart its timer, haptics or arrival animation; if it left
    /// the island while System Information was reading, nothing reappears.
    func updateAirPodsArrival(_ reading: AirPodsReading, id: UUID) {
        guard var current = banner, current.id == id, current.airPodsConnection != nil,
              !reading.levels.isEmpty else { return }
        current.title = AirPodsReading.preferredName(reading.name, current.title)
        current.airPodsConnection = AirPodsConnectionPresentation(reading: reading)
        current.subtitle = "Connected · \(reading.summary)"
        banner = current
        fit?()
        AccessibilityNotification.Announcement(reading.summary).post()
    }

    /// Shows volume or brightness in the ears; each new change keeps it up a little longer.
    func showHUD(_ hud: IslandHUD) {
        guard IslandFeature.on else { return }
        self.hud = hud
        fit?()
        hudDismiss?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.hud = nil
            self?.fit?()
        }
        hudDismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    func dismissBanner() {
        banner?.onDismiss?()
        banner = nil
        fit?()
    }

    // MARK: Live Activities

    /// The activity shown in the ears, or nil for media (or nothing).
    var compactActivity: LiveActivity? {
        var best: LiveActivity?
        for activity in activities where Self.shows(activity: activity.id)
            && activity.priority > (best?.priority ?? Int.min) { best = activity }
        guard let best else { return nil }
        return IslandFeature.on && mediaShown && best.priority <= 1 ? nil : best
    }

    /// The closed island's own ends show what plays, rather than an activity.
    var earShowsMedia: Bool { mediaShown && compactActivity == nil }

    /// The next thing going on, beside the island: what plays while an activity has the island, or the activity that
    /// comes after.
    var bubble: LiveItem? {
        guard IslandFeature.on, !hiddenWhenIdle else { return nil }
        let first = compactActivity
        if first != nil, mediaShown { return .media }
        guard first != nil || mediaShown else { return nil }
        let rest = activities.filter { $0.id != first?.id }
        return rest.max { $0.priority < $1.priority }.map { .activity($0) }
    }

    var bubbleDiameter: CGFloat { max(min(collapsedSize.height - (isFloating ? 0 : 5), 36), 18) }

    /// A click on it: the player for what plays, an activity's card for an activity.
    func openBubble() {
        switch bubble {
        case .media:
            if enabledTabs.contains(.media) { tab = .media }
            guard !ActivitiesOnly.on else { return }
            isExpanded = true
        case .activity(let activity): peekByHand(activity.id)
        case nil: break
        }
    }

    var peekedActivity: LiveActivity? {
        guard let peekID else { return nil }
        return activities.first { $0.id == peekID }
    }

    /// Starts an activity, or updates the one with the same id in place.
    func setActivity(_ activity: LiveActivity, peek: Bool = false) {
        withAnimation(Motion.settle) {
            if let index = activities.firstIndex(where: { $0.id == activity.id }) {
                activities[index] = activity
            } else {
                activities.insert(activity, at: 0)
            }
            fit?()
        }
        if peek { peekActivity(activity.id) }
    }

    func activity(_ id: String) -> LiveActivity? {
        activities.first { $0.id == id }
    }

    func endActivity(_ id: String) {
        withAnimation(Motion.close) {
            activities.removeAll { $0.id == id }
            if peekID == id { peekID = nil }
            fit?()
        }
    }

    /// Grows the activity into its card for a few seconds.
    func peekActivity(_ id: String, for seconds: TimeInterval = 5) {
        guard activities.contains(where: { $0.id == id }), Self.shows(activity: id) else { return }
        if peekID != id { peekIsByHand = false }
        peekID = id
        fit?()
        peekDismiss?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard self?.peekID == id else { return }
            self?.peekID = nil
            self?.fit?()
        }
        peekDismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// The card a click asked for, up for longer.
    func peekByHand(_ id: String) {
        peekActivity(id, for: 8)
        peekIsByHand = peekID == id
    }

    func dismissPeek() {
        peekDismiss?.cancel()
        peekID = nil
        fit?()
    }

    /// Whether a Live Activity already shows the microphone in use, so Isola's own dot and banner stay away.
    var microphoneShown: Bool { activities.contains { $0.mic != .off } }

    /// The privacy dots to show: the microphone's only when no Live Activity shows it already.
    var shownPrivacy: Set<PrivacyIndicator> {
        microphoneShown ? privacy.subtracting([.microphone]) : privacy
    }

    func setPrivacy(_ indicator: PrivacyIndicator, _ on: Bool) {
        guard privacy.contains(indicator) != on else { return }
        withAnimation(Motion.settle) {
            if on { privacy.insert(indicator) } else { privacy.remove(indicator) }
            fit?()
        }
    }
}
