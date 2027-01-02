import AppKit
import SwiftUI

// Snapshot the same native SwiftUI pages that Onboarding.show() hosts, without completing the tour,
// starting playback or asking for permissions. The runner stores these PNGs for visual review.
@MainActor
func smoke() throws {
    _ = NSApplication.shared
    checkMediaExclusions()
    let directory = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/isola-onboarding")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for step in 0..<6 {
        let content = OnboardingView(startAt: step) { fatalError("Snapshot must not finish the tour") }
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: 860, height: 580)
        renderer.scale = 1
        guard let image = renderer.cgImage, image.width == 860, image.height == 580 else {
            fatalError("Step \(step + 1) must draw at the actual welcome window size")
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        // Reject a blank or uniformly filled page, not just a successful compilation.
        var light = 0
        var dark = 0
        for y in stride(from: 0, to: image.height, by: 4) {
            for x in stride(from: 0, to: image.width, by: 4) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let value = max(color.redComponent, color.greenComponent, color.blueComponent)
                if value > 0.65 { light += 1 }
                if value < 0.1 { dark += 1 }
            }
        }
        guard light > 100, dark > 5000, let png = bitmap.representation(using: .png, properties: [:]) else {
            fatalError("Step \(step + 1) must show light content on a dark surface (\(light), \(dark))")
        }
        try png.write(to: directory.appendingPathComponent("Step-\(step + 1).png"))
        print("Welcome step \(step + 1): 860 × 580, dark canvas with visible content")
    }
}

// Inject media reports without discovering any real player or controlling audio.
@MainActor
func checkMediaExclusions() {
    let suite = "isola-media-test-\(UUID().uuidString)"
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let monitor = NowPlayingMonitor(preferences: prefs, discoverSystemPlayers: false)
    func info(_ id: String, source: String = "", playing: Bool = true, title: String = "Sample track") -> MediaInfo {
        MediaInfo(bundleID: id, title: title, artist: "Sample artist", isPlaying: playing,
                  duration: 60, elapsed: 1, timestamp: Date(), rate: 1, artworkData: nil, source: source)
    }
    monitor.apply(info("app.portal.ios.v1"))
    precondition(!monitor.hasTrack && !monitor.isPlaying && monitor.players.isEmpty && monitor.title.isEmpty)
    monitor.apply(info("com.example.player", source: "maccatalyst.app.portal.ios.v1"))
    precondition(!monitor.hasTrack && monitor.title.isEmpty)
    monitor.apply(info("com.example.player"))
    precondition(monitor.hasTrack && monitor.shownBundleID == "com.example.player")
    precondition(monitor.playingMediaApps.map(\.id) == ["com.example.player"])
    monitor.apply(info("com.example.player", playing: false))
    precondition(monitor.playingMediaApps.isEmpty)
    monitor.apply(info("com.example.player"))
    precondition(monitor.playingMediaApps.map(\.id) == ["com.example.player"])
    monitor.hideMedia("com.example.player", name: "Example")
    precondition(monitor.playingMediaApps.isEmpty)
    precondition(!monitor.hasTrack && !monitor.isPlaying && monitor.title.isEmpty && monitor.artwork == nil)
    monitor.apply(info("com.example.player.helper"))
    precondition(!monitor.hasTrack)
    monitor.showMedia("com.example.player")
    precondition(monitor.hasTrack)
    monitor.apply(info("app.portal.ios.v1"))
    precondition(!monitor.hasTrack)
    monitor.showMedia(MediaVisibility.portal.id)
    precondition(monitor.hasTrack && monitor.shownBundleID == "app.portal.ios.v1")
    precondition(NowPlayingMonitor(preferences: prefs, discoverSystemPlayers: false).hiddenMediaApps.isEmpty)
    monitor.hideMedia("app.portal.ios.v1")
    precondition(!monitor.hasTrack)
    precondition(monitor.playingMediaApps.isEmpty)

    // The selection is the union of the primary and active cards, not paused linked players.
    let local = info("com.example.local", title: "Local")
    let active = info("link:active", title: "Active")
    let paused = info("link:paused", playing: false, title: "Paused")
    monitor.setLinked(LinkedPlayer(info: active, name: "Active", place: "", icon: nil,
                                  canSeek: true, hasNext: true, hasPrevious: true, perform: { _ in }), id: active.bundleID)
    monitor.setLinked(LinkedPlayer(info: paused, name: "Paused", place: "", icon: nil,
                                  canSeek: true, hasNext: true, hasPrevious: true, perform: { _ in }), id: paused.bundleID)
    monitor.apply(local)
    precondition(Set(monitor.playingMediaApps.map(\.id)) == Set(["com.example.local", "link:active"]))
    monitor.hideMedia("link:active")
    precondition(monitor.playingMediaApps.map(\.id) == ["com.example.local"])
    print("Media exclusion check: Portal, helpers, arbitrary apps, hide/show and persisted opt-in")
}

try MainActor.assumeIsolated { try smoke() }
