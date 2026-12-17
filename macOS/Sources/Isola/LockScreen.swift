import AppKit
import Combine
import UserNotifications

/// Live Activities from other apps (Flash's, through flash-isola) on the lock screen. While the screen is locked,
/// each such activity is a card under the clock in the style picked in Settings, updated as it goes: what it is
/// doing, the step it is on, how far along. macOS hides a notification's text while locked, so the cards are drawn
/// by Isola itself (LockScreenOverlay). Where that can't work, or the style is Notifications, each is one quiet
/// notification instead, updated in place. When one ends it says so and stays; unlocking clears them all.
final class LockScreen: NSObject, ObservableObject {
    static let shared = LockScreen()

    private static let prefix = "isola.lock."
    /// The kind of notification Isola posts for the lock screen, with its Dismiss button.
    private static let category = "isola.lock"
    private static let dismissAction = "isola.lock.dismiss"
    /// Updates come no closer together than this, unless the step changed or it ended.
    private static let minimumGap: TimeInterval = 6

    private var locked = false
    private var watching: AnyCancellable?
    private var switching: AnyCancellable?
    /// The switch as last seen, to act only when it flips.
    private var wasEnabled = false
    private var shown: [String: (body: String, step: String, at: Date, title: String)] = [:]
    private var asked = false
    /// Whether notifications are allowed, as Settings shows it: nil until known.
    @Published private(set) var allowed: Bool?
    /// What happened last, as Settings shows it: the lock seen, the notification shown, or why macOS refused it.
    @Published private(set) var lastSeen = ""
    /// Whether Try it is waiting for the Mac to be locked.
    @Published private(set) var trying = false
    /// Try it with a card style: the sample shows the next time the Mac locks, if that is soon.
    private var sampleArmed = false
    /// Cards of activities that ended while locked, saying they finished, until unlock.
    private var endedCards: [String: LockItem] = [:]
    private var sampleTimer: Timer?
    /// What was dismissed on the lock screen: kept away until the Mac next locks. Activities that start after that
    /// still show.
    private var dismissed: Set<String> = []

    private var enabled: Bool { UserDefaults.standard.bool(forKey: Prefs.lockScreen) }
    /// Cards over the lock screen, rather than notifications: the style asks for them and macOS lets Isola draw there.
    var usesCards: Bool { LockStyle.current != .notifications && LockScreenOverlay.shared.available }
    private var center: UNUserNotificationCenter { .current() }

    func start() {
        // Notifications need a real app bundle; run from `swift run` there is none.
        guard Bundle.main.bundleIdentifier != nil else { return }
        // Shown even while Isola is the app in front, as when its Settings are open: macOS keeps an app's own
        // notifications to itself then, unless it says otherwise.
        center.delegate = self
        // A Dismiss button on each lock screen notification; closing one counts too.
        let dismiss = UNNotificationAction(identifier: Self.dismissAction, title: "Dismiss", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [dismiss],
                                                                 intentIdentifiers: [], options: [.customDismissAction])])
        let system = DistributedNotificationCenter.default()
        system.addObserver(self, selector: #selector(didLock),
                           name: .init("com.apple.screenIsLocked"), object: nil)
        system.addObserver(self, selector: #selector(didUnlock),
                           name: .init("com.apple.screenIsUnlocked"), object: nil)
        watching = AppState.shared.$activities
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.changed($0) }
        // The switch, from Settings or the menu bar: off clears what is showing, on asks for notifications if
        // never asked, and picks up what is already running if the Mac is locked.
        wasEnabled = enabled
        switching = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.enabled != self.wasEnabled else { return }
                self.wasEnabled = self.enabled
                if self.enabled {
                    if !self.usesCards { self.askOnce() }
                    self.changed(AppState.shared.activities)
                } else {
                    self.clear()
                }
            }
        // Asked as Isola starts, with the Mac in use: not when the first activity comes, which may be just before
        // the screen locks, with the question waiting unseen behind it.
        if enabled && !usesCards { askOnce() } else { check() }
    }

    /// What the Mac lets Isola do now, for Settings.
    func check() {
        center.getNotificationSettings { settings in
            let ok = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            DispatchQueue.main.async { self.allowed = ok }
        }
    }

    /// A sample, a few seconds from now: time to lock the Mac and see it there, as Flash's progress would be.
    func tryIt() {
        trying = true
        if usesCards {
            // Shows over the lock screen as soon as the Mac locks, if within the minute.
            sampleArmed = true
            sampleTimer?.invalidate()
            sampleTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in
                guard let self, !self.locked else { return }
                self.sampleArmed = false
                self.trying = false
            }
            return
        }
        askOnce(force: true) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                guard let self else { return }
                self.trying = false
                self.post(id: "sample", title: "Flash", body: "Step 2 of 4: Run the tests", first: true)
            }
        }
    }

    /// System Settings, at Isola's notifications.
    func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")
            ?? URL(string: "x-apple.systempreferences:com.apple.preference.notifications")!
        NSWorkspace.shared.open(url)
    }

    @objc private func didLock() {
        locked = true
        dismissed = []
        let count = AppState.shared.activities.filter { ActivityLink.ids.contains($0.id) }.count
        lastSeen = "Saw the Mac lock at \(Self.time()), with \(count) activit\(count == 1 ? "y" : "ies") from apps."
        changed(AppState.shared.activities)
    }

    private static func time() -> String {
        Date().formatted(date: .omitted, time: .standard)
    }

    @objc private func didUnlock() {
        locked = false
        if sampleArmed {
            sampleArmed = false
            trying = false
        }
        clear()
    }

    /// The sample Try it shows: Flash's progress, moving through its steps while you look.
    private var sampleStep = 1

    private func sampleCard() -> LockItem {
        let steps = ["Fetch the code", "Run the tests", "Build the app", "Ship it"]
        let index = min(sampleStep, steps.count) - 1
        return LockItem(id: "isola.sample", title: "Flash", symbol: "bolt.fill", tint: .orange,
                        body: "Step \(index + 1) of \(steps.count): \(steps[index])",
                        progress: Double(index) / Double(steps.count), finished: sampleStep > steps.count)
    }

    private func advanceSample() {
        guard sampleArmed, locked else { return }
        sampleStep += 1
        changed(AppState.shared.activities)
        if sampleStep <= 4 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.advanceSample() }
        }
    }

    /// The Dismiss button over the lock screen: the cards showing go until the Mac next locks, Try it's sample too.
    func dismiss() {
        dismissed.formUnion(shownCards.keys)
        if sampleArmed {
            sampleArmed = false
            trying = false
            sampleTimer?.invalidate()
        }
        endedCards = [:]
        shownCards = [:]
        LockScreenOverlay.shared.hide(animated: true)
        lastSeen = "Dismissed the lock screen cards at \(Self.time())."
    }

    /// A notification's Dismiss, or the notification closed: it stays away until the Mac next locks.
    private func dismissNotification(_ id: String) {
        dismissed.insert(id)
        center.removeDeliveredNotifications(withIdentifiers: [Self.prefix + id])
        lastSeen = "Dismissed \"\(shown[id]?.title ?? "a notification")\" at \(Self.time())."
    }

    /// Every lock-screen card and notification of Isola's, gone.
    private func clear() {
        dismissed = []
        LockScreenOverlay.shared.hide()
        endedCards = [:]
        shownCards = [:]
        let ids = shown.keys.map { Self.prefix + $0 }
        center.removeDeliveredNotifications(withIdentifiers: ids)
        center.getDeliveredNotifications { delivered in
            let ours = delivered.map(\.request.identifier).filter { $0.hasPrefix(Self.prefix) }
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ours)
        }
        shown = [:]
    }

    private func changed(_ activities: [LiveActivity]) {
        guard enabled else { return }
        let linked = activities.filter { ActivityLink.ids.contains($0.id) }
        // Asked once, while the Mac is in use: never with a prompt waiting behind the lock screen.
        if !locked {
            if !linked.isEmpty && !usesCards { askOnce() }
            return
        }
        if usesCards {
            showCards(linked)
            return
        }
        for activity in linked where !dismissed.contains(activity.id) {
            let step = activity.steps.first { $0.state == .active }?.text ?? ""
            let body = Self.body(activity)
            if let last = shown[activity.id] {
                if last.body == body { continue }
                if last.step == step && Date().timeIntervalSince(last.at) < Self.minimumGap { continue }
            }
            let title = activity.title.isEmpty ? "Live Activity" : activity.title
            post(id: activity.id, title: title, body: body, first: shown[activity.id] == nil)
            shown[activity.id] = (body, step, Date(), title)
        }
        // Ended while locked: its notification says it finished, and stays until unlock.
        for id in shown.keys where !dismissed.contains(id) && !linked.contains(where: { $0.id == id }) {
            if let last = shown[id], last.body != Self.finished {
                post(id: id, title: last.title, body: Self.finished, first: false)
                shown[id] = (Self.finished, "", Date(), last.title)
            }
        }
    }

    private static let finished = "Finished."

    /// The cards over the lock screen: each running activity, then each that ended while locked, and Try it's sample.
    private func showCards(_ linked: [LiveActivity]) {
        var items = linked.filter { !dismissed.contains($0.id) }.map(LockItem.init)
        for (id, card) in shownCards where id != "isola.sample" && endedCards[id] == nil
            && !linked.contains(where: { $0.id == id }) {
            var done = card
            done.finished = true
            endedCards[id] = done
        }
        items += endedCards.values.sorted { $0.title < $1.title }
        if sampleArmed {
            if !shownCards.keys.contains("isola.sample") {
                sampleStep = 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.advanceSample() }
            }
            items.append(sampleCard())
            trying = false
        }
        shownCards = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        lastSeen = items.isEmpty ? lastSeen : "Showed \(items.count) card\(items.count == 1 ? "" : "s") on the lock screen at \(Self.time())."
        if items.isEmpty { LockScreenOverlay.shared.hide() } else { LockScreenOverlay.shared.show(items) }
    }

    private var shownCards: [String: LockItem] = [:]

    /// What a notification says of ACTIVITY: its subtitle, then the step it is on and how many are done, or the
    /// latest of a conversation.
    static func body(_ activity: LiveActivity) -> String {
        var parts: [String] = []
        if !activity.subtitle.isEmpty { parts.append(activity.subtitle) }
        if !activity.steps.isEmpty {
            let done = activity.steps.filter { $0.state == .done }.count
            let failed = activity.steps.first { $0.state == .failed }
            if let failed {
                parts.append("Stuck at: \(failed.text)")
            } else if let now = activity.steps.first(where: { $0.state == .active }) {
                parts.append("Step \(done + 1) of \(activity.steps.count): \(now.text)")
            } else {
                parts.append("\(done) of \(activity.steps.count) done")
            }
        } else if let line = activity.lines.last {
            parts.append(line.text)
        } else if let progress = activity.progress {
            parts.append("\(Int((progress * 100).rounded()))%")
        } else if !activity.trailing.isEmpty {
            parts.append(activity.trailing)
        }
        return parts.isEmpty ? "Working" : parts.joined(separator: "\n")
    }

    /// FIRST is its first notification: shown as notifications usually are, since a quiet ("passive") one may not
    /// show on the lock screen at all. Its updates replace it in place, quietly.
    private func post(id: String, title: String, body: String, first: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.threadIdentifier = "isola.activities"
        content.sound = nil
        content.interruptionLevel = first ? .active : .passive
        content.categoryIdentifier = Self.category
        let request = UNNotificationRequest(identifier: Self.prefix + id, content: content, trigger: nil)
        center.add(request) { error in
            DispatchQueue.main.async {
                let when = Self.time()
                if let error {
                    self.lastSeen = "macOS refused to show \"\(title)\" at \(when): \(error.localizedDescription)"
                } else {
                    self.lastSeen = "Showed \"\(title)\" at \(when)\(self.locked ? ", while locked" : "")."
                }
            }
        }
    }

    private func askOnce(force: Bool = false, then: (() -> Void)? = nil) {
        guard force || !asked else { return }
        asked = true
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else {
                self.check()
                DispatchQueue.main.async { then?() }
                return
            }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in
                self.check()
                DispatchQueue.main.async { then?() }
            }
        }
    }
}

extension LockScreen: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler:
                                @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        let action = response.actionIdentifier
        if id.hasPrefix(Self.prefix), action == Self.dismissAction || action == UNNotificationDismissActionIdentifier {
            let activity = String(id.dropFirst(Self.prefix.count))
            DispatchQueue.main.async { self.dismissNotification(activity) }
        }
        completionHandler()
    }
}
