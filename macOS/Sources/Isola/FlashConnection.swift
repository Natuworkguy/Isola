import AppKit
import Security
import SwiftUI

/// Isola as one of Flash's paired devices, for the music Flash plays itself: on this Mac with no window, on Flash
/// Bot, or on speakers. Flash hands Isola a six-digit code in an isola://pair link,
/// traded once for a key kept in the keychain. Isola then asks what plays, follows Flash's event stream for every change, and shows it in the island
/// like any other player. Play and pause, seek, previous and next go back to Flash.
///
/// The protocol is Flash's own (docs/NOW_PLAYING.md in Flash): `music-now` once, `now-playing` events after, and
/// `music-player` to drive it, each request with the key in `X-Flash-Device`. It also carries songs other apps on this
/// Mac play (`out` "app"): the Mac reports those itself, under their own names, so they are left out here.
final class FlashConnection: NSObject, ObservableObject, URLSessionDataDelegate {
    static let shared = FlashConnection()
    /// Flash on this Mac, where it listens unless told another port.
    static let defaultAddress = "http://127.0.0.1:7433"
    /// The player's own bundleID in NowPlayingMonitor.
    private static let player = "link:flash"
    /// What Isola says it is to Flash: a paired device, named Isola on Flash's Devices page.
    private static let agent = "FlashDevice/1.0 Isola"

    enum Status: Equatable {
        /// Not paired yet, or unpaired.
        case unpaired
        /// Paired, with "Show what Flash plays" off.
        case off
        case connecting
        case connected
        /// Flash can't be reached now, with why: Isola tries again by itself.
        case unreachable(String)
        /// Flash took Isola's key back: it has to be paired again.
        case signedOut
    }

    @Published private(set) var status: Status = .unpaired
    @Published private(set) var isPaired = false
    @Published private(set) var pairing = false
    @Published var pairError = ""

    private lazy var streaming: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        // Flash says something at least every 15 seconds; quiet for longer, the stream is gone.
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 7 * 24 * 3600
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()
    private let requests: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()
    private var key: String?
    private var stream: URLSessionDataTask?
    private var buffer = Data()
    private var wait: TimeInterval = 2
    private var retry: Timer?
    private var now: [String: Any] = [:]
    private var art: (address: String, data: Data?) = ("", nil)
    private lazy var icon: NSImage? = {
        // Flash's own app on this Mac, when it has one.
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "app.flash.open")
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
    }()

    var address: String {
        get { UserDefaults.standard.string(forKey: Prefs.flashAddress) ?? Self.defaultAddress }
        set { UserDefaults.standard.set(newValue, forKey: Prefs.flashAddress) }
    }

    /// At launch: follows Flash if paired, and again after the Mac wakes.
    func start() {
        key = FlashKey.read()
        isPaired = key != nil
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.status != .signedOut else { return }
            self.wait = 2
            self.refresh()
        }
        refresh()
    }

    /// Connects or lets go, as the setting and the key say.
    func refresh() {
        retry?.invalidate()
        retry = nil
        stream?.cancel()
        stream = nil
        guard key != nil else {
            if status != .signedOut { status = .unpaired }
            clear()
            return
        }
        guard UserDefaults.standard.bool(forKey: Prefs.flashMedia) else {
            status = .off
            clear()
            return
        }
        connect()
    }

    // MARK: Pairing

    /// An isola://pair?address=…&code=… link, opened by Flash on this Mac: Isola pairs itself, no typing. Only an
    /// address on this Mac is taken, so a web page can't point Isola at a Flash somewhere else.
    static func handlePairLink(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
        guard let base = normalized(value("address")), let host = URLComponents(string: base)?.host?.lowercased(),
              ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host) else { return }
        shared.pair(code: value("code"), address: base)
    }

    /// Trades CODE, which Flash handed over in its pair link, for a key, at ADDRESS.
    func pair(code: String, address typed: String) {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else {
            pairError = "That pairing link had no code in it."
            return
        }
        guard let base = Self.normalized(typed) else {
            pairError = "That isn't an address, like \(Self.defaultAddress)."
            return
        }
        guard let url = URL(string: base + "/api/pair") else { return }
        pairing = true
        pairError = ""
        let computer = Host.current().localizedName ?? "this Mac"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.agent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "code": digits, "name": String("Isola on \(computer)".prefix(40)),
            // Software, not a device: listed with the apps where it pairs.
            "kind": "app",
        ])
        requests.dataTask(with: request) { [weak self] data, response, error in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async {
                guard let self else { return }
                self.pairing = false
                if code == 200, let key = json?["key"] as? String, !key.isEmpty {
                    FlashKey.save(key)
                    self.key = key
                    self.isPaired = true
                    self.address = base
                    self.status = .connecting
                    self.wait = 2
                    self.refresh()
                } else if let said = json?["error"] as? String, !said.isEmpty {
                    self.pairError = said
                } else if error != nil {
                    self.pairError = "Flash didn't answer at \(base). Is it running there?"
                } else {
                    self.pairError = "That didn't work. Restart Flash and it pairs Isola again."
                }
            }
        }.resume()
    }

    /// Forgets the key. Flash still lists Isola on its Devices page until it is removed there.
    func unpair() {
        FlashKey.delete()
        key = nil
        isPaired = false
        status = .unpaired
        refresh()
    }

    /// "http://127.0.0.1:7433" from what was typed: a scheme added if missing, no path, no trailing slash.
    static func normalized(_ typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { text = defaultAddress }
        if !text.contains("://") { text = "http://" + text }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = parts.host, !host.isEmpty else { return nil }
        var made = URLComponents()
        made.scheme = scheme
        made.host = host
        made.port = parts.port
        return made.string
    }

    // MARK: Following what plays

    private func connect() {
        guard let key, let url = URL(string: address + "/api/events") else { return }
        if status != .connected { status = .connecting }
        var request = URLRequest(url: url)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        sign(&request, key)
        buffer.removeAll()
        let task = streaming.dataTask(with: request)
        stream = task
        task.resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard dataTask === stream else {
            completionHandler(.cancel)
            return
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            completionHandler(.cancel)
            stream = nil
            if code == 403 {
                // Taken off Flash's Devices page: the key is no good.
                signedOut()
            } else {
                gone(code == 421 ? "Flash doesn't answer to \(address). Pair again with its address."
                     : "Flash answered \(code).")
            }
            return
        }
        completionHandler(.allow)
        status = .connected
        wait = 2
        // What plays now, in case it changed while Isola wasn't following.
        command(["name": "music-now"]) { [weak self] json, _ in
            guard let self, let json else { return }
            self.now = json["now"] as? [String: Any] ?? [:]
            self.show()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask === stream else { return }
        buffer.append(data)
        let end = Data("\n\n".utf8)
        while let range = buffer.range(of: end) {
            let block = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<range.upperBound)
            handle(block)
        }
        // A stream that never ends an event is not Flash's.
        if buffer.count > 2_000_000 { refresh() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard task === stream else { return }
        stream = nil
        gone("Flash isn't answering at \(address).")
    }

    /// One server-sent event: Flash's `now-playing` changes what shows; anything else is for others.
    private func handle(_ block: Data) {
        guard let text = String(data: block, encoding: .utf8) else { return }
        var name = ""
        var lines: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("event:") {
                name = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                lines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
        }
        guard name.isEmpty || name == "message", !lines.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: Data(lines.joined(separator: "\n").utf8)) as? [String: Any],
              json["type"] as? String == "now-playing" else { return }
        now = json["now"] as? [String: Any] ?? [:]
        show()
    }

    /// The stream ended: nothing shows from Flash until it is back. Looks again soon, then less often.
    private func gone(_ why: String) {
        guard key != nil, UserDefaults.standard.bool(forKey: Prefs.flashMedia), status != .signedOut else { return }
        status = .unreachable(why)
        clear()
        retry?.invalidate()
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in self?.connect() }
        RunLoop.main.add(timer, forMode: .common)
        retry = timer
        wait = min(wait * 2, 30)
    }

    private func signedOut() {
        FlashKey.delete()
        key = nil
        isPaired = false
        status = .signedOut
        clear()
    }

    private func clear() {
        now = [:]
        AppState.shared.nowPlaying.setLinked(nil, id: Self.player)
    }

    /// What Flash plays, in the island: nothing when nothing plays, or when another app on this Mac plays it itself,
    /// which shows as that app's already.
    private func show() {
        let monitor = AppState.shared.nowPlaying
        let title = text("title")
        guard status == .connected, !title.isEmpty, text("out") != "app" else {
            monitor.setLinked(nil, id: Self.player)
            return
        }
        let live = flag("live")
        let duration = live ? 0 : max(number("duration"), 0)
        let at = number("at")
        let info = MediaInfo(
            bundleID: Self.player, title: title, artist: text("artist"), isPlaying: !flag("paused"),
            duration: duration, elapsed: max(number("position"), 0),
            timestamp: at > 0 ? Date(timeIntervalSince1970: at) : Date(), rate: 1, artworkData: artwork())
        // On this Mac it is just Flash; anywhere else, where too ("Flash · Flash Bot").
        let place = text("out") == "computer" ? "" : text("where")
        // Another app's song, which Flash only sends on to a device, goes by that app's name ("Music · Kitchen").
        let another = now["own"] != nil && !flag("own") && !text("player").isEmpty
        let name = another ? text("player") : "Flash"
        let player = LinkedPlayer(
            info: info, name: name, place: place, icon: another ? appIcon(text("player_id")) : icon,
            canSeek: flag("can_seek") && duration > 0, hasNext: flag("has_next"), hasPrevious: flag("has_previous"),
            perform: { [weak self] in self?.control($0) })
        monitor.setLinked(player, id: Self.player)
    }

    /// The icon of the app with this bundle ID, when it is on this Mac.
    private func appIcon(_ bundleID: String) -> NSImage? {
        guard !bundleID.isEmpty else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    /// The cover, once it has been fetched: an https address only.
    private func artwork() -> Data? {
        let address = text("art")
        guard let url = URL(string: address), url.scheme?.lowercased() == "https" else {
            art = ("", nil)
            return nil
        }
        if art.address == address { return art.data }
        art = (address, nil)
        requests.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, data.count < 8_000_000, NSImage(data: data) != nil else { return }
            DispatchQueue.main.async {
                guard let self, self.art.address == address else { return }
                self.art.data = data
                self.show()
            }
        }.resume()
        return nil
    }

    // MARK: Driving it

    private func control(_ command: LinkedPlayer.Command) {
        var body: [String: Any] = ["name": "music-player"]
        switch command {
        case .play: body["arg"] = "resume"
        case .pause: body["arg"] = "pause"
        case .next: body["arg"] = "next"
        case .previous: body["arg"] = "previous"
        case .seek(let seconds):
            body["arg"] = "seek"
            body["value"] = seconds
        }
        self.command(body) { [weak self] json, failure in
            guard let self else { return }
            if let json {
                self.now = json["now"] as? [String: Any] ?? [:]
            } else if let failure {
                AppState.shared.showBanner(IslandBanner(
                    symbol: "exclamationmark.triangle.fill", tint: .orange, title: "Flash", subtitle: failure), for: 4)
            }
            // Either way what Flash says now replaces what the button showed.
            self.show()
        }
    }

    private func command(_ body: [String: Any], done: @escaping ([String: Any]?, String?) -> Void) {
        guard let key, let url = URL(string: address + "/api/command"),
              let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        sign(&request, key)
        requests.dataTask(with: request) { [weak self] data, response, error in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async {
                if code == 200, let json {
                    done(json, nil)
                } else if code == 403 {
                    self?.signedOut()
                    done(nil, nil)
                } else {
                    done(nil, (json?["error"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                         ?? (error == nil ? "Flash couldn't do that." : "Flash didn't answer."))
                }
            }
        }.resume()
    }

    private func sign(_ request: inout URLRequest, _ key: String) {
        request.setValue(key, forHTTPHeaderField: "X-Flash-Device")
        request.setValue(Self.agent, forHTTPHeaderField: "User-Agent")
    }

    private func text(_ name: String) -> String {
        (now[name] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func number(_ name: String) -> Double {
        let value = (now[name] as? NSNumber)?.doubleValue ?? 0
        return value.isFinite ? value : 0
    }

    private func flag(_ name: String) -> Bool {
        (now[name] as? NSNumber)?.boolValue ?? false
    }
}

/// Isola's key for Flash, in the keychain.
enum FlashKey {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "Isola: Flash",
        kSecAttrAccount as String: "device key",
    ]

    static func read() -> String? {
        var ask = query
        ask[kSecReturnData as String] = true
        ask[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(ask as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String) {
        delete()
        var item = query
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

/// Settings, Island: Flash's music in the island. Flash pairs Isola by itself, through an isola://pair link, so
/// there is nothing to type here: once paired, where it stands, and Unpair.
struct FlashSettings: View {
    @AppStorage(Prefs.flashMedia) private var flashMedia = true
    @ObservedObject private var flash = FlashConnection.shared

    var body: some View {
        Section("Flash") {
            Toggle("Show what Flash plays", isOn: $flashMedia).setting("Show what Flash plays")
                .onChange(of: flashMedia) { _, _ in flash.refresh() }
            Text("Music Flash plays itself shows in the island like any other player, with its controls: on this Mac, on Flash Bot or on speakers. Songs from other apps show as those apps.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if flash.isPaired {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Paired with Flash at \(flash.address)")
                        Text(statusLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Button("Unpair") { flash.unpair() }
                }
                .setting("Pair with Flash")
            } else {
                HStack(spacing: 12) {
                    Text(flash.pairing ? "Pairing\u{2026}" : "Not paired")
                    if flash.pairing { ProgressView().controlSize(.small) }
                    Spacer(minLength: 0)
                }
                .setting("Pair with Flash")
                Text(flash.pairError.isEmpty
                     ? "Flash pairs Isola by itself when it starts on this Mac, with nothing to type."
                     : flash.pairError)
                    .font(.caption)
                    .foregroundStyle(flash.pairError.isEmpty ? Color.secondary : Color.orange)
            }
        }
    }

    private var statusLine: String {
        switch flash.status {
        case .off: return "Turned off above."
        case .connecting: return "Connecting…"
        case .connected: return "Connected."
        case .unreachable(let why): return "\(why) Trying again."
        case .unpaired, .signedOut: return ""
        }
    }
}
