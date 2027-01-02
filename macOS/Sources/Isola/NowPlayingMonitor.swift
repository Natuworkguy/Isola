import AppKit
import SwiftUI

/// One app playing media, as the Media tab lists it when there is more than one.
struct NowPlayer: Identifiable {
    var id: String { info.bundleID }
    let info: MediaInfo
    let name: String
    let icon: NSImage?
    let artwork: NSImage?
    let tint: Color
    /// The app macOS reports as now playing, or Music or Spotify, which Isola asks directly: the ones it can
    /// play, pause and skip.
    let controllable: Bool
    /// Music or Spotify, when this card is one of them: commands go to the app itself.
    var script: PlayerApp? = nil
    /// Whether it has a next and a previous to go to (one from a link may have neither).
    var canNext = true
    var canPrevious = true

    var isPlaying: Bool { info.isPlaying }
}

/// What an app plays where the Mac's own media reports can't see it, with its own controls: Flash, playing on this
/// Mac with no window, on Flash Bot or on speakers (see FlashConnection). It shows like any other player.
struct LinkedPlayer {
    enum Command { case play, pause, next, previous, seek(Double) }

    /// Its bundleID is the link's own, starting "link:".
    var info: MediaInfo
    /// Its app's name, and where it plays: "Flash" and "Flash Bot".
    var name: String
    var place: String
    var icon: NSImage?
    var canSeek: Bool
    var hasNext: Bool
    var hasPrevious: Bool
    let perform: (Command) -> Void

    var label: String { place.isEmpty ? name : "\(name) · \(place)" }

    /// Whether OTHER, from the Mac itself, is this one playing: the same song through this Mac's speakers.
    func echoes(_ other: MediaInfo) -> Bool {
        !info.title.isEmpty && other.title.caseInsensitiveCompare(info.title) == .orderedSame
    }
}

final class NowPlayingMonitor: ObservableObject {
    @Published private(set) var hiddenMediaApps: [HiddenMediaApp]
    private let preferences: UserDefaults
    private let discoverSystemPlayers: Bool

    init(preferences: UserDefaults = .standard, discoverSystemPlayers: Bool = true) {
        self.preferences = preferences
        self.discoverSystemPlayers = discoverSystemPlayers
        hiddenMediaApps = MediaVisibility.decode(preferences.string(forKey: Prefs.hiddenMediaApps))
    }
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var isPlaying = false
    @Published private(set) var hasTrack = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var sourceName = ""
    @Published private(set) var sourceIcon: NSImage?
    @Published private(set) var tint: Color = Color(white: 0.7)
    /// True while showing an app macOS no longer reports as now playing (see backgroundPlayer). The Mac's media
    /// commands only reach the app macOS reports, so the controls are off meanwhile.
    @Published private(set) var isBackground = false
    @Published private(set) var artwork: NSImage? {
        didSet { tint = artwork?.vibrantColor ?? Color(white: 0.7) }
    }
    /// Every app playing, the one on screen first, when there is more than one. Empty otherwise.
    @Published private(set) var players: [NowPlayer] = []
    /// What the one on screen can do. Always true but for a linked player that says otherwise.
    @Published private(set) var canSeek = true
    @Published private(set) var canNext = true
    @Published private(set) var canPrevious = true

    fileprivate var remote: MediaRemoteStream?
    fileprivate var usingRemote = false
    fileprivate var latest: MediaInfo?
    /// What is on screen: the latest report, or a background player standing in for it.
    fileprivate var shown: MediaInfo?
    /// The app the card is showing (for Safari's own controls under it).
    var shownBundleID: String? { hasTrack ? (shown?.bundleID ?? scriptApp?.bundleID) : nil }
    /// The last report from each app that was playing when it was last heard from.
    private var remembered: [String: MediaInfo] = [:]
    /// Everything else making sound that macOS doesn't report: Music and Spotify as they say they are (asked every
    /// couple of seconds), any other app by its name.
    private var others: [(info: MediaInfo, script: PlayerApp?)] = []
    private var lastBackgroundCheck = Date.distantPast
    fileprivate var scriptApp: PlayerApp?
    fileprivate var scriptTimer: Timer?
    fileprivate var scriptArtworkKey = ""
    fileprivate var holdUntil = Date.distantPast
    private var tickTimer: Timer?
    private var sourceBundleID = ""
    private var artworkSignature = ""
    private var playersSignature = ""
    private var artworkCache: [String: (signature: String, image: NSImage?, tint: Color)] = [:]
    private var appCache: [String: (name: String, icon: NSImage?)] = [:]
    fileprivate var scriptCovers: [String: (key: String, data: Data?)] = [:]
    /// What apps play elsewhere, by their link's own bundleID.
    private var linked: [String: LinkedPlayer] = [:]
    /// The linked player on screen, if it is one.
    fileprivate var shownLink: LinkedPlayer? { shown.flatMap { linked[$0.bundleID] } }

    /// The live app choices for the media visibility settings. The primary
    /// card is represented separately when there is just one player.
    /// Hidden and paused apps never become choices, and aliases are deduplicated.
    var playingMediaApps: [HiddenMediaApp] {
        var choices: [HiddenMediaApp] = []
        if hasTrack, isPlaying, let id = shownBundleID,
           !isHidden(id), shown.map({ isHidden($0) }) != true {
            choices = MediaVisibility.adding(id, name: sourceName, to: choices)
        }
        for player in players where player.isPlaying && !isHidden(player.info) {
            choices = MediaVisibility.adding(player.id, name: player.name, to: choices)
        }
        return choices
    }

    func isHidden(_ bundleID: String) -> Bool {
        MediaVisibility.isHidden(bundleID, from: hiddenMediaApps)
    }

    private func isHidden(_ info: MediaInfo) -> Bool {
        isHidden(info.bundleID) || (!info.source.isEmpty && isHidden(info.source))
    }

    func hideMedia(_ bundleID: String, name: String? = nil) {
        changeExclusions(MediaVisibility.adding(bundleID, name: name ?? appIdentity(bundleID).name, to: hiddenMediaApps))
    }

    func showMedia(_ bundleID: String) {
        changeExclusions(MediaVisibility.removing(bundleID, from: hiddenMediaApps))
    }

    private func changeExclusions(_ list: [HiddenMediaApp]) {
        guard list != hiddenMediaApps else { return }
        hiddenMediaApps = list
        preferences.set(MediaVisibility.encode(list), forKey: Prefs.hiddenMediaApps)
        remembered = remembered.filter { !isHidden($0.value) }
        others = others.filter { !isHidden($0.info) }
        artworkCache = artworkCache.filter { !isHidden($0.key) }
        scriptCovers = scriptCovers.filter { !isHidden($0.key) }
        if shown.map({ isHidden($0) }) == true || shownBundleID.map({ isHidden($0) }) == true { clearShown() }
        if usingRemote || latest != nil { refreshBackground() } else { pollScripts() }
    }

    func start() {
        hiddenMediaApps = MediaVisibility.decode(preferences.string(forKey: Prefs.hiddenMediaApps))
        startScripts()

        NotificationCenter.default.addObserver(forName: .isolaTrimMemory, object: nil, queue: .main) { [weak self] _ in
            self?.artworkCache.removeAll()
        }
        let ticker = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(ticker, forMode: .common)
        tickTimer = ticker

        guard let stream = MediaRemoteStream() else { return }
        stream.selfTest { [weak self] passed in
            guard passed, let self else { return }
            self.stopScripts()
            stream.onInfo = { [weak self] info in self?.apply(info) }
            stream.onFailure = { [weak self] in self?.fallBackToScripts() }
            self.remote = stream
            self.usingRemote = true
            stream.start()
        }
    }

    func stop() {
        tickTimer?.invalidate()
        tickTimer = nil
        stopScripts()
        remote?.stop()
    }

    enum Command {
        case playPause, next, previous

        /// MediaRemote's command number.
        var code: Int {
            switch self {
            case .playPause: return 2
            case .next: return 4
            case .previous: return 5
            }
        }

        /// The AppleScript verb, for Music and Spotify without MediaRemote.
        var verb: String {
            switch self {
            case .playPause: return "playpause"
            case .next: return "next track"
            case .previous: return "previous track"
            }
        }
    }

    func togglePlayPause() {
        guard hasTrack, !isBackground, let id = shownBundleID, !isHidden(id), shown.map({ isHidden($0) }) != true else { return }
        let target = !isPlaying
        holdUntil = Date().addingTimeInterval(1.5)
        withAnimation(.snappy(duration: 0.25)) { isPlaying = target }
        if let link = shownLink {
            link.perform(target ? .play : .pause)
            return
        }
        send(.playPause)
    }

    func next() {
        guard hasTrack, !isBackground, canNext, let id = shownBundleID, !isHidden(id), shown.map({ isHidden($0) }) != true else { return }
        position = 0
        if let link = shownLink {
            link.perform(.next)
            return
        }
        send(.next)
    }

    func previous() {
        guard hasTrack, !isBackground, canPrevious, let id = shownBundleID, !isHidden(id), shown.map({ isHidden($0) }) != true else { return }
        position = 0
        if let link = shownLink {
            link.perform(.previous)
            return
        }
        send(.previous)
    }

    /// A command from the Media tab's list. Only the app macOS reports can take one; any other is brought forward.
    func perform(_ command: Command, on player: NowPlayer) {
        guard !isHidden(player.info) else { return }
        if let link = linked[player.id] {
            switch command {
            case .playPause: link.perform(player.isPlaying ? .pause : .play)
            case .next: if link.hasNext { link.perform(.next) }
            case .previous: if link.hasPrevious { link.perform(.previous) }
            }
            return
        }
        guard player.controllable else {
            reveal(player)
            return
        }
        if let app = player.script, player.id != latest?.bundleID {
            _ = runScript("tell application \"\(app.rawValue)\" to \(command.verb)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.refreshBackground() }
            return
        }
        // The system command addresses only its currently reported app.
        if usingRemote {
            guard let latest, latest.bundleID == player.id, !isHidden(latest) else { return }
            remote?.send(command.code)
        } else {
            scriptCommand(command.verb)
        }
    }

    func reveal(_ player: NowPlayer) {
        guard !isHidden(player.info) else { return }
        _ = NSRunningApplication.runningApplications(withBundleIdentifier: player.id).first?.activate()
    }

    private func send(_ command: Command) {
        guard let id = shownBundleID, !isHidden(id) else { return }
        if usingRemote, let app = PlayerApp(bundle: id), latest?.bundleID != id {
            _ = runScript("tell application \"\(app.rawValue)\" to \(command.verb)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.refreshBackground() }
        } else if usingRemote {
            guard let latest, latest.bundleID == id, !isHidden(latest) else { return }
            remote?.send(command.code)
        } else {
            scriptCommand(command.verb)
        }
    }

    func seek(to seconds: Double) {
        guard hasTrack, !isBackground, canSeek, let id = shownBundleID, !isHidden(id), shown.map({ isHidden($0) }) != true else { return }
        let target = max(0, min(seconds, duration))
        position = target
        if var link = shownLink {
            link.info.elapsed = target
            link.info.timestamp = Date()
            linked[link.info.bundleID] = link
            shown = link.info
            link.perform(.seek(target))
            return
        }
        if usingRemote, let app = PlayerApp(bundle: id), latest?.bundleID != id {
            _ = runScript("tell application \"\(app.rawValue)\" to set player position to \(Int(target))")
        } else if usingRemote {
            guard latest?.bundleID == id, latest.map({ isHidden($0) }) == false else { return }
            latest?.elapsed = target
            latest?.timestamp = Date()
            shown = latest
            remote?.seek(micros: Int(target * 1_000_000))
        } else if let app = scriptApp {
            _ = runScript("tell application \"\(app.rawValue)\" to set player position to \(Int(target))")
        }
    }

    private func tick() {
        // Other apps start and stop without macOS saying so: look again every couple of seconds.
        if usingRemote, Date().timeIntervalSince(lastBackgroundCheck) > 2 {
            lastBackgroundCheck = Date()
            refreshBackground()
        }
        guard usingRemote || shownLink != nil, hasTrack, let info = shown else { return }
        position = livePosition(info)
    }

    /// Shows or updates what an app plays elsewhere, or with nil puts it away.
    func setLinked(_ player: LinkedPlayer?, id: String) {
        if let player {
            linked[id] = player
        } else {
            guard linked.removeValue(forKey: id) != nil else { return }
        }
        if usingRemote {
            refreshBackground()
        } else {
            pollScripts()
        }
    }

    /// The linked player to show first: one playing, else the one heard from last.
    private func bestLink() -> LinkedPlayer? {
        linked.values.filter { !isHidden($0.info) }.max { a, b in
            a.info.isPlaying != b.info.isPlaying ? b.info.isPlaying : a.info.timestamp < b.info.timestamp
        }
    }

    private func echoesLink(_ info: MediaInfo) -> Bool {
        linked.values.contains { $0.echoes(info) }
    }

    private func livePosition(_ info: MediaInfo) -> Double {
        var value = info.elapsed
        if isPlaying { value += Date().timeIntervalSince(info.timestamp) * (info.rate > 0 ? info.rate : 1) }
        return info.duration > 0 ? min(max(value, 0), info.duration) : max(value, 0)
    }

    /// Where INFO's track is at DATE, counting on from its last report while it plays.
    static func elapsed(_ info: MediaInfo, at date: Date) -> Double {
        var value = info.elapsed
        if info.isPlaying { value += date.timeIntervalSince(info.timestamp) * (info.rate > 0 ? info.rate : 1) }
        return info.duration > 0 ? min(max(value, 0), info.duration) : max(value, 0)
    }

    func apply(_ info: MediaInfo?) {
        latest = info
        if let info {
            // One process plays one thing. A web page's first report can name WebKit's helper (com.apple.WebKit.GPU)
            // before macOS names the app it plays for: drop the entry under the other name, or it stays "playing in
            // the background" for as long as the helper lives, since its pause is reported under the app's name.
            for (key, entry) in remembered where key != info.bundleID && entry.isSameSource(as: info) {
                remembered.removeValue(forKey: key)
            }
            if info.isPlaying && !isHidden(info) {
                remembered[info.bundleID] = info
            } else {
                remembered.removeValue(forKey: info.bundleID)
            }
        }
        lastBackgroundCheck = Date()
        refreshBackground()
    }

    /// macOS reports one now-playing app: whichever started playing last. Pause it, and macOS keeps reporting it
    /// paused rather than going back to an app that never stopped, such as a wallpaper with a soundtrack. So when the
    /// reported app is paused or gone, show another app that was playing when last heard from and is still
    /// making sound.
    private func backgroundPlayers() -> [MediaInfo] {
        // Forget apps that have quit, and web pages whose WebKit process has gone.
        for (bundle, info) in remembered where hasQuit(info) {
            remembered.removeValue(forKey: bundle)
        }
        let candidates = remembered.values.filter { $0.bundleID != latest?.bundleID && !isHidden($0) }
        guard !candidates.isEmpty else { return [] }
        let playing = AudioActivity.playingBundleIDs()
        return candidates
            .filter { AudioActivity.isPlaying($0.bundleID, in: playing) }
            .sorted { $0.timestamp > $1.timestamp }
    }

    private func hasQuit(_ info: MediaInfo) -> Bool {
        if let pid = info.pid { return NSRunningApplication(processIdentifier: pid) == nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: info.bundleID).isEmpty
    }

    private func refreshBackground() {
        let background = discoverSystemPlayers ? backgroundPlayers().filter { !echoesLink($0) } : []
        others = discoverSystemPlayers ? otherPlayers(skipping: Set(background.map(\.bundleID))) : []
        let link = bestLink()
        // The Mac's own report of what a link plays (Flash playing on this Mac) is the link, with its controls.
        let own = latest.flatMap { echoesLink($0) || isHidden($0) ? nil : $0 }
        if let link, link.info.isPlaying, own?.isPlaying != true {
            show(link.info, background: false)
        } else if own?.isPlaying != true, let first = background.first {
            show(first, background: true)
        } else if let own, !(link.map { !own.isPlaying && $0.info.timestamp > own.timestamp } ?? false) {
            show(own, background: false)
        } else if let link {
            show(link.info, background: false)
        } else if let other = others.first(where: { $0.info.isPlaying && !echoesLink($0.info) })
            ?? others.first(where: { $0.script != nil && !echoesLink($0.info) }) {
            show(other.info, background: other.script == nil)
        } else {
            clearShown()
        }
        updatePlayers(background)
    }

    /// Apps making sound that macOS doesn't report and Isola hasn't heard from: what CoreAudio says is playing,
    /// helper processes counted as their app (a browser's tab plays from a helper, and a web page from WebKit's,
    /// which AudioActivity names as its app), Isola itself and system processes left out. Music and Spotify are asked
    /// what they play, so their cards have the track and controls.
    private func otherPlayers(skipping known: Set<String>) -> [(info: MediaInfo, script: PlayerApp?)] {
        let playing = AudioActivity.playingBundleIDs()
        var apps: [String] = []
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        for id in playing {
            let owner = running.first { app in
                guard let bundle = app.bundleIdentifier else { return false }
                return id == bundle || id.hasPrefix(bundle + ".")
            }?.bundleIdentifier
            guard let owner, owner != Bundle.main.bundleIdentifier, owner != latest?.bundleID,
                  !known.contains(owner), !apps.contains(owner), !isHidden(owner), !isHidden(id) else { continue }
            apps.append(owner)
        }
        // Music and Spotify paused in the background still get a card, so they can be resumed from it.
        for app in [PlayerApp.music, .spotify] where isRunning(app) && !apps.contains(app.bundleID)
            && app.bundleID != latest?.bundleID && !known.contains(app.bundleID) && !isHidden(app.bundleID) {
            apps.append(app.bundleID)
        }
        return apps.compactMap { bundle -> (info: MediaInfo, script: PlayerApp?)? in
            if let app = PlayerApp(bundle: bundle) {
                guard let line = runScript(app.infoScript) else { return nil }
                let parts = line.components(separatedBy: "|||")
                guard parts.count == 5, parts[0] != "stopped" else { return nil }
                let info = MediaInfo(bundleID: bundle, title: parts[1], artist: parts[2], isPlaying: parts[0] == "playing",
                                     duration: Double(parts[4]) ?? 0, elapsed: Double(parts[3]) ?? 0,
                                     timestamp: Date(), rate: 1, artworkData: scriptArtwork(app, title: parts[1], artist: parts[2]))
                return (info, app)
            }
            let info = MediaInfo(bundleID: bundle, title: "", artist: "Playing sound", isPlaying: true, duration: 0,
                                 elapsed: 0, timestamp: Date(), rate: 1, artworkData: nil)
            return (info, nil)
        }
    }

    /// The list for the Media tab: the app on screen first, then whatever else is playing, newest first, then the
    /// reported app if it is paused (it can still be resumed from there).
    private func updatePlayers(_ background: [MediaInfo]) {
        var entries = background.map { (info: $0, controllable: false, script: PlayerApp(bundle: $0.bundleID)) }
        for (i, entry) in entries.enumerated() where entry.script != nil { entries[i].controllable = true }
        entries += others.filter { !echoesLink($0.info) }
            .map { (info: $0.info, controllable: $0.script != nil, script: $0.script) }
        if let latest, !echoesLink(latest), !isHidden(latest) { entries.append((latest, true, PlayerApp(bundle: latest.bundleID))) }
        entries += linked.values.filter { !isHidden($0.info) }.map { (info: $0.info, controllable: true, script: PlayerApp?.none) }
        entries = entries.filter { !isHidden($0.info) }
        guard entries.count > 1 else {
            if !players.isEmpty { withAnimation(.smooth(duration: 0.3)) { players = [] } }
            playersSignature = ""
            return
        }
        let first = shown?.bundleID
        entries.sort { a, b in
            if (a.info.bundleID == first) != (b.info.bundleID == first) { return a.info.bundleID == first }
            if a.info.isPlaying != b.info.isPlaying { return a.info.isPlaying }
            return a.info.timestamp > b.info.timestamp
        }
        // A background player was playing when last heard from and still makes sound, so it counts as playing.
        let list = entries.map { entry -> NowPlayer in
            var info = entry.info
            let link = linked[info.bundleID]
            if entry.script == nil && link == nil && info.bundleID != latest?.bundleID { info.isPlaying = true }
            let app = appIdentity(info.bundleID)
            let art = artwork(for: info)
            return NowPlayer(info: info, name: app.name, icon: app.icon, artwork: art.image, tint: art.tint,
                             controllable: entry.controllable, script: entry.script,
                             canNext: link?.hasNext ?? true, canPrevious: link?.hasPrevious ?? true)
        }
        let signature = list.map { "\($0.id)|\($0.name)|\($0.info.title)|\($0.info.artist)|\($0.isPlaying)|\($0.controllable)|\($0.info.elapsed)|\($0.info.artworkData?.count ?? 0)" }
            .joined(separator: "\n")
        guard signature != playersSignature else { return }
        playersSignature = signature
        withAnimation(.smooth(duration: 0.3)) { players = list }
    }

    private func artwork(for info: MediaInfo) -> (image: NSImage?, tint: Color) {
        let signature = "\(info.title)|\(info.artist)|\(info.artworkData?.count ?? 0)"
        if let cached = artworkCache[info.bundleID], cached.signature == signature { return (cached.image, cached.tint) }
        let image = info.artworkData.flatMap { NSImage(data: $0) }
        let tint = image?.vibrantColor ?? Color(white: 0.7)
        artworkCache[info.bundleID] = (signature, image, tint)
        return (image, tint)
    }

    private func appIdentity(_ bundleID: String) -> (name: String, icon: NSImage?) {
        if let link = linked[bundleID] { return (link.label, link.icon) }
        if let cached = appCache[bundleID] { return cached }
        var identity: (name: String, icon: NSImage?) = (bundleID, nil)
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            identity = (FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                        NSWorkspace.shared.icon(forFile: url.path))
        } else if let process = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
                  let name = process.localizedName, !name.isEmpty {
            // Not an app (a helper whose app couldn't be told): its own name rather than its bundle ID.
            identity = (name, process.icon)
        }
        appCache[bundleID] = identity
        return identity
    }

    private func clearShown() {
        guard shown != nil || scriptApp != nil || hasTrack || isPlaying || !title.isEmpty || !artist.isEmpty || artwork != nil else { return }
        shown = nil
        scriptApp = nil
        scriptArtworkKey = ""
        holdUntil = .distantPast
        isBackground = false
        hasTrack = false
        isPlaying = false
        title = ""
        artist = ""
        position = 0
        duration = 0
        sourceName = ""
        sourceIcon = nil
        sourceBundleID = ""
        artworkSignature = ""
        artwork = nil
        (canSeek, canNext, canPrevious) = (true, true, true)
    }

    private func show(_ info: MediaInfo, background: Bool) {
        guard !isHidden(info) else { clearShown(); return }
        if shown?.bundleID != info.bundleID { holdUntil = .distantPast }
        shown = info
        if isBackground != background { withAnimation(.easeOut(duration: 0.2)) { isBackground = background } }
        hasTrack = true
        if background {
            isPlaying = true
        } else if Date() >= holdUntil {
            isPlaying = info.isPlaying
        }
        title = info.title
        artist = info.artist
        duration = info.duration
        position = livePosition(info)
        let link = linked[info.bundleID]
        // A link's name says where it plays, which can change: name it again each time.
        if link != nil { sourceBundleID = "" }
        resolveSource(info.bundleID)
        canSeek = link?.canSeek ?? true
        canNext = link?.hasNext ?? true
        canPrevious = link?.hasPrevious ?? true

        let signature = "\(info.bundleID)|\(info.title)|\(info.artist)|\(info.artworkData?.count ?? 0)"
        if signature != artworkSignature {
            artworkSignature = signature
            artwork = info.artworkData.flatMap { NSImage(data: $0) }
        }
    }

    fileprivate func resolveSource(_ bundleID: String) {
        guard bundleID != sourceBundleID else { return }
        sourceBundleID = bundleID
        (sourceName, sourceIcon) = appIdentity(bundleID)
    }

    fileprivate func fallBackToScripts() {
        remote?.stop()
        remote = nil
        usingRemote = false
        latest = nil
        players = []
        clearShown()
        startScripts()
    }
}

enum PlayerApp: String {
    case music = "Music"
    case spotify = "Spotify"

    init?(bundle: String) {
        switch bundle {
        case "com.apple.Music": self = .music
        case "com.spotify.client": self = .spotify
        default: return nil
        }
    }

    var bundleID: String {
        switch self {
        case .music: return "com.apple.Music"
        case .spotify: return "com.spotify.client"
        }
    }

    var infoScript: String {
        let duration = self == .spotify ? "(((duration of t) / 1000) as integer)" : "((duration of t) as integer)"
        return """
        tell application "\(rawValue)"
            if player state is stopped then return "stopped|||||||||0|||0"
            set t to current track
            return (player state as string) & "|||" & (name of t) & "|||" & (artist of t) & "|||" & ((player position) as integer) & "|||" & \(duration)
        end tell
        """
    }
}

extension NowPlayingMonitor {
    fileprivate func startScripts() {
        guard scriptTimer == nil else { return }
        pollScripts()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.pollScripts() }
        RunLoop.main.add(timer, forMode: .common)
        scriptTimer = timer
    }

    fileprivate func stopScripts() {
        scriptTimer?.invalidate()
        scriptTimer = nil
    }

    fileprivate func scriptCommand(_ verb: String) {
        guard let app = scriptApp, !isHidden(app.bundleID) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isHidden(app.bundleID) else { return }
            _ = self.runScript("tell application \"\(app.rawValue)\" to \(verb)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.pollScripts() }
        }
    }

    fileprivate func isRunning(_ app: PlayerApp) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
    }

    private func pollScripts() {
        var best: (PlayerApp, [String])?
        for app in [PlayerApp.music, .spotify] where discoverSystemPlayers && isRunning(app) && !isHidden(app.bundleID) {
            guard let line = runScript(app.infoScript) else { continue }
            let parts = line.components(separatedBy: "|||")
            guard parts.count == 5, parts[0] != "stopped" else { continue }
            if best == nil || parts[0] == "playing" { best = (app, parts) }
        }

        // What a link plays shows unless Music or Spotify plays something else.
        if let link = bestLink(), link.info.isPlaying || best == nil,
           best.map({ $0.1[0] != "playing" || link.echoes(MediaInfo(
               bundleID: $0.0.bundleID, title: $0.1[1], artist: $0.1[2], isPlaying: true, duration: 0, elapsed: 0,
               timestamp: Date(), rate: 1, artworkData: nil)) }) ?? true {
            scriptApp = nil
            scriptArtworkKey = ""
            show(link.info, background: false)
            return
        }
        shown = nil
        (canSeek, canNext, canPrevious) = (true, true, true)

        guard let (app, parts) = best else {
            clearShown()
            return
        }

        scriptApp = app
        isBackground = false
        hasTrack = true
        if Date() >= holdUntil { isPlaying = parts[0] == "playing" }
        title = parts[1]
        artist = parts[2]
        position = Double(parts[3]) ?? 0
        duration = Double(parts[4]) ?? 0
        resolveSource(app.bundleID)

        let key = "\(app.rawValue)|\(parts[1])|\(parts[2])"
        if key != scriptArtworkKey {
            scriptArtworkKey = key
            artwork = nil
            loadScriptArtwork(for: app)
        }
    }

    private func loadScriptArtwork(for app: PlayerApp) {
        switch app {
        case .music:
            let script = "tell application \"Music\" to return data of artwork 1 of current track"
            if let data = runScriptDescriptor(script)?.data, let image = NSImage(data: data) {
                artwork = image
            }
        case .spotify:
            guard let urlString = runScript("tell application \"Spotify\" to return artwork url of current track"),
                  let url = URL(string: urlString) else { return }
            let key = scriptArtworkKey
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data, let image = NSImage(data: data) else { return }
                DispatchQueue.main.async {
                    if self?.scriptArtworkKey == key && self?.isHidden(app.bundleID) == false { self?.artwork = image }
                }
            }.resume()
        }
    }

    /// The cover of what Music or Spotify plays, for its card in the list: fetched once a track.
    fileprivate func scriptArtwork(_ app: PlayerApp, title: String, artist: String) -> Data? {
        let key = "\(title)|\(artist)"
        if let cached = scriptCovers[app.bundleID], cached.key == key { return cached.data }
        scriptCovers[app.bundleID] = (key, nil)
        switch app {
        case .music:
            let data = runScriptDescriptor("tell application \"Music\" to return data of artwork 1 of current track")?.data
            scriptCovers[app.bundleID] = (key, data)
            return data
        case .spotify:
            guard let link = runScript("tell application \"Spotify\" to return artwork url of current track"),
                  let url = URL(string: link), url.scheme == "https" else { return nil }
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                DispatchQueue.main.async {
                    guard let self, !self.isHidden(app.bundleID), self.scriptCovers[app.bundleID]?.key == key else { return }
                    self.scriptCovers[app.bundleID] = (key, data)
                }
            }.resume()
            return nil
        }
    }

    private func runScriptDescriptor(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let result = script.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    fileprivate func runScript(_ source: String) -> String? {
        runScriptDescriptor(source)?.stringValue
    }
}
