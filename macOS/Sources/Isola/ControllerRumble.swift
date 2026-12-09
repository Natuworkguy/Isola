import Combine
import IOKit.hid
import CoreHaptics
import GameController
import SwiftUI

struct RumbleSong: Codable, Identifiable {
    var title: String
    var artist: String
    var enabled = true
    var id: String { title + "\u{001F}" + artist }
}

/// All motor output goes through this service, including the settings test.
final class ControllerRumble: ObservableObject {
    static let shared = ControllerRumble()
    @Published private(set) var status = "Media rumble is off"
    @Published private(set) var songs: [RumbleSong] = []
    @Published private(set) var vibratingTrack: String?
    private var indicatorGeneration = 0
    @Published private(set) var mutedTrack: String?
    private var trackKey: String {
        let media = AppState.shared.nowPlaying
        return [media.shownBundleID ?? "", media.title, media.artist].joined(separator: "\u{001F}")
    }

    func muteCurrentSong() {
        if mutedTrack == trackKey {
            mutedTrack = nil
            vibratingTrack = trackKey
            tick()
        } else {
            mutedTrack = trackKey
            allowed = false
            stopMotors()
        }
    }

    private var browserMusicKey = ""
    private var browserMusicUntil = Date.distantPast
    private var browserMusic = false

    private var musicSource: Bool {
        let media = AppState.shared.nowPlaying
        let source = media.shownBundleID?.lowercased() ?? ""
        if ["com.apple.music", "com.spotify.client", "com.tidal.desktop", "com.deezer.deezer-desktop"].contains(source) ||
            source.contains("youtubemusic") || source.contains("youtube-music") { return true }
        guard Safari.isSafari(media.shownBundleID) else { return false }
        if browserMusicKey != trackKey || Date() >= browserMusicUntil {
            browserMusicKey = trackKey
            browserMusicUntil = Date().addingTimeInterval(2)
            browserMusic = Safari.isYouTubeMusic(title: media.title)
        }
        return browserMusic
    }

    func retryHID() { steam.stop(); steam.start(); tick() }


    func isVibrating(source: String?, title: String, artist: String) -> Bool {
        vibratingTrack == [source ?? "", title, artist].joined(separator: "\u{001F}")
    }

    func isMuted(source: String?, title: String, artist: String) -> Bool {
        mutedTrack == [source ?? "", title, artist].joined(separator: "\u{001F}")
    }
    private var engines: [ObjectIdentifier: CHHapticEngine] = [:]
    private var players: [ObjectIdentifier: CHHapticPatternPlayer] = [:]
    private var timer: Timer?
    private var audio: BeatAudioCapture?
    private var failedCapture = false
    private var allowed = false
    private var lastPulse = Date.distantPast
    private var testUntil = Date.distantPast
    private var testStatusUntil = Date.distantPast
    private let steam = SteamControllerRumble()

    func start() {
        guard timer == nil else { return }
        steam.start()
        songs = (UserDefaults.standard.string(forKey: Prefs.rumbleSongs)?.data(using: .utf8))
            .flatMap { try? JSONDecoder().decode([RumbleSong].self, from: $0) } ?? []
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func addCurrentSong() {
        let media = AppState.shared.nowPlaying
        guard !media.title.isEmpty else { return }
        let song = RumbleSong(title: media.title, artist: media.artist)
        guard !songs.contains(where: { $0.id == song.id }) else { return }
        songs.append(song)
        saveSongs()
    }

    func select(_ id: String, enabled: Bool) {
        guard let index = songs.firstIndex(where: { $0.id == id }) else { return }
        songs[index].enabled = enabled
        saveSongs()
    }

    func remove(_ id: String) {
        songs.removeAll { $0.id == id }
        saveSongs()
    }

    private func saveSongs() {
        guard let data = try? JSONEncoder().encode(songs), let text = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(text, forKey: Prefs.rumbleSongs)
    }

    func retryAudio() { failedCapture = false; tick() }

    func test() {
        guard Date() >= testUntil else { return }
        let count = pulse(strength: 1, duration: 0.18, isTest: true)
        if count > 0 { testUntil = Date().addingTimeInterval(0.2) }
        status = count > 0 ? "Rumble test sent to connected controller" : unavailableReason
        testStatusUntil = Date().addingTimeInterval(4)
    }

    private var unavailableReason: String {
        if steam.connectedCount > 0 || steam.lastError != nil { return steam.diagnostic }
        return GCController.controllers().contains { $0.haptics != nil }
            ? "No eligible motors: Steam docking state is unknown or charging"
            : steam.diagnostic
    }

    private func eligible(_ controller: GCController) -> Bool {
        guard controller.haptics != nil else { return false }
        let isSteam = (controller.vendorName ?? "").localizedCaseInsensitiveContains("steam")
        // Use one output path per Steam controller, not native plus HID pulses together.
        if isSteam && steam.connectedCount > 0 { return false }
        guard isSteam && UserDefaults.standard.bool(forKey: Prefs.rumbleSkipDocked) else { return true }
        // GameController does not expose physical dock contact. Fail closed when unreported.
        // Charging/full may also mean USB power, so this deliberately errs toward silence.
        guard let battery = controller.battery else { return false }
        return battery.batteryState == .discharging
    }

    private func tick() {
        let defaults = UserDefaults.standard
        let media = AppState.shared.nowPlaying
        let selected = songs.contains { $0.enabled && $0.title == media.title && $0.artist == media.artist }
        let enabled = defaults.bool(forKey: Prefs.rumbleMedia)
        if mutedTrack != trackKey { mutedTrack = nil }
        if vibratingTrack != trackKey { vibratingTrack = nil }
        allowed = enabled && media.isPlaying && mutedTrack != trackKey &&
            (defaults.bool(forKey: Prefs.rumbleAllMedia) || musicSource || selected)
        let current = Set(GCController.controllers().filter(eligible).map { ObjectIdentifier($0) })
        for id in Array(engines.keys) where !current.contains(id) {
            engines.removeValue(forKey: id)?.stop(completionHandler: nil)
            players.removeValue(forKey: id)
        }
        if !allowed {
            if Date() >= testUntil { stopMotors() }
            audio?.stop()
            audio = nil
            if !enabled { failedCapture = false }
            if Date() >= testStatusUntil {
                status = enabled ? "Waiting for eligible media" : "Media rumble is off"
            }
            return
        }
        guard !current.isEmpty || steam.eligibleCount(skipDocked: defaults.bool(forKey: Prefs.rumbleSkipDocked)) > 0 else {
            audio?.stop(); audio = nil
            status = unavailableReason
            return
        }
        guard audio == nil, !failedCapture else { return }
        let capture = BeatAudioCapture()
        audio = capture
        status = "Starting system audio analysis"
        capture.onBeat = { [weak self, weak capture] left, right in
            guard let self, self.audio === capture, self.allowed else { return }
            _ = self.pulse(strength: left, duration: 0.08, rightStrength: right)
        }
        capture.onStatus = { [weak self, weak capture] text, failed in
            guard let self, self.audio === capture else { return }
            self.status = text
            if failed { self.failedCapture = true; self.allowed = false; self.stopMotors(); capture?.stop(); self.audio = nil }
        }
        capture.start()
    }

    @discardableResult private func pulse(strength: Double, duration: Double, isTest: Bool = false, rightStrength: Double? = nil) -> Int {
        guard isTest || Date().timeIntervalSince(lastPulse) >= 0.20 else { return 0 }
        lastPulse = Date()
        let intensity = min(1, max(0, UserDefaults.standard.double(forKey: Prefs.rumbleIntensity))) * strength
        let rightIntensity = min(1, max(0, UserDefaults.standard.double(forKey: Prefs.rumbleIntensity))) * (rightStrength ?? strength)
        guard max(intensity, rightIntensity) > 0 else { return 0 }
        var sent = steam.pulse(intensity: intensity, rightIntensity: rightIntensity, duration: duration,
                               skipDocked: UserDefaults.standard.bool(forKey: Prefs.rumbleSkipDocked))
        for controller in GCController.controllers() where eligible(controller) {
            let id = ObjectIdentifier(controller)
            do {
                let engine: CHHapticEngine
                if let existing = engines[id] { engine = existing }
                else {
                    guard let created = controller.haptics?.createEngine(withLocality: .default) else { continue }
                    engine = created
                    engines[id] = engine
                }
                try engine.start()
                try players[id]?.stop(atTime: CHHapticTimeImmediate)
                let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(max(intensity, rightIntensity))),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.4)
                ], relativeTime: 0, duration: min(0.18, duration))
                let player = try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: []))
                players[id] = player
                try player.start(atTime: CHHapticTimeImmediate)
                sent += 1
            } catch {
                engines.removeValue(forKey: id)?.stop(completionHandler: nil)
                players.removeValue(forKey: id)
            }
        }
        if sent > 0 && !isTest {
            let media = AppState.shared.nowPlaying
            vibratingTrack = [media.shownBundleID ?? "", media.title, media.artist].joined(separator: "\u{001F}")
            // Latch for the playing song instead of flashing for each individual beat.
        }
        return sent
    }

    private func stopMotors() {
        indicatorGeneration += 1
        vibratingTrack = nil
        steam.stopMotors()
        guard !engines.isEmpty else { return }
        for engine in engines.values { engine.stop(completionHandler: nil) }
        engines.removeAll()
        players.removeAll()
    }

    func stop() {
        allowed = false
        audio?.stop(); audio = nil
        stopMotors()
        timer?.invalidate(); timer = nil
        steam.stop()
    }
}

struct ControllerRumbleSettings: View {
    @ObservedObject private var rumble = ControllerRumble.shared
    @ObservedObject private var media = AppState.shared.nowPlaying
    @AppStorage(Prefs.rumbleMedia) private var enabled = false
    @AppStorage(Prefs.rumbleAllMedia) private var all = false
    @AppStorage(Prefs.rumbleSkipDocked) private var skipDocked = true
    @AppStorage(Prefs.rumbleIntensity) private var intensity = 0.3

    var body: some View {
        Section("Controller rumble") {
            Button("Test rumble") { rumble.test() }.setting("Test rumble")
            Toggle("Vibrate to the beat while media is playing", isOn: $enabled).setting("Vibrate to the beat while media is playing")
            Toggle("Include videos and all other media", isOn: $all).setting("Include videos and all other media")
            Text("Music-only mode uses known music apps and checked songs. Browser videos are excluded unless explicitly checked. System audio is mixed, so simultaneous sounds cannot be separated.").font(.caption).foregroundStyle(.secondary)
            Toggle("Do not vibrate Steam controllers resting on the puck", isOn: $skipDocked).setting("Do not vibrate Steam controllers resting on the puck")
            Text("Steam puck controllers use their own HID rumble protocol. Dock protection uses fresh controller power reports and stays silent while charging, externally powered, or unknown. Wireless puck connection alone is not docking; USB charging is also silenced.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("Strength")
                Slider(value: $intensity, in: 0...1)
                Text("\(Int(intensity * 100))%").monospacedDigit()
            }
            .setting("Rumble strength")
            Button("Add current song to checklist") { rumble.addCurrentSong() }.setting("Add current song to checklist")
                .disabled(media.title.isEmpty)
            ForEach(rumble.songs) { song in
                HStack {
                    Toggle(song.artist.isEmpty ? song.title : "\(song.title) · \(song.artist)",
                           isOn: Binding(get: { song.enabled }, set: { rumble.select(song.id, enabled: $0) }))
                    Button("Remove") { rumble.remove(song.id) }.buttonStyle(.borderless)
                }
            }
            if rumble.songs.isEmpty { Text("Play a song, then add it here.").font(.caption) }
            Text(rumble.status).font(.caption).foregroundStyle(.secondary)
            Button("Retry audio access") { rumble.retryAudio() }.setting("Retry audio access")
            Button("Allow controller input access…") {
                IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                    NSWorkspace.shared.open(url)
                }
            }.setting("Allow controller input access…")
            Button("Retry controller access") { rumble.retryHID() }.setting("Retry controller access")
            Text("If Steam HID access fails, enable Isola in System Settings → Privacy & Security → Input Monitoring, then quit and reopen Isola.").font(.caption).foregroundStyle(.secondary)
            Text("Analyzes system output locally for bass onsets, not a fixed rhythm. No microphone, recordings or uploads. macOS asks for screen/system audio recording access. Other sounds mixed with eligible media can also trigger pulses.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
