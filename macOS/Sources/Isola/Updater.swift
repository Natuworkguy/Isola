import AppKit
import SwiftUI

/// Keeping Isola up to date. Once a day (and from Settings) it looks for something newer: the latest release, or with
/// Dev builds on, the newest commit on the dev branch that changes the Mac app. Finding one, it says so in the island,
/// and Update puts it in place with the project's own installer, which quits Isola, installs the new one where this one
/// is and opens it. A release arrives ready built; a dev build is built on this Mac, so it takes a few minutes.
final class Updater: ObservableObject {
    static let shared = Updater()
    private static let repo = "Natuworkguy/Isola"
    private static let api = "https://api.github.com/repos/\(repo)"

    /// Something newer: what to call it, where to read about it, and whether it's a dev build.
    struct Update: Equatable {
        let label: String
        let page: URL
        let dev: Bool
    }

    @Published private(set) var status = ""
    @Published private(set) var newer: Update?
    @Published private(set) var updating = false
    /// Counts checks, so an answer that comes back after a newer check (Dev builds turned on or off meanwhile) is let go.
    private var generation = 0
    /// The check was asked for from the menu, so its answer shows in the island whatever it is.
    private var announcing = false
    private var timer: Timer?

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// The commit this copy was built from, stamped in by build_app.sh ("" when it wasn't known).
    static var commit: String {
        (Bundle.main.object(forInfoDictionaryKey: "IsolaCommit") as? String ?? "").lowercased()
    }

    /// "dev" for a copy built from the dev branch (by install.sh --dev, or by CI for a push to dev), "" otherwise.
    /// It decides where Dev builds starts: on for a copy installed from dev.
    static var channel: String {
        Bundle.main.object(forInfoDictionaryKey: "IsolaChannel") as? String ?? ""
    }

    /// The version, with the dev build's commit when there is one: 0.3.0 (dev 1a2b3c4).
    static var versionText: String {
        channel == "dev" && !commit.isEmpty ? "\(version) (dev \(commit.prefix(7)))" : version
    }

    /// Following the dev branch rather than releases.
    static var dev: Bool { UserDefaults.standard.bool(forKey: Prefs.devUpdates) }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.check(quietly: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            self?.check(quietly: true)
        }
    }

    /// QUIETLY: only something newer is worth a banner; asked from Settings, the answer shows there either way.
    /// ANNOUNCE: asked from the menu, where there's nowhere else to show it, so the answer shows in the island.
    func check(quietly: Bool = false, announce: Bool = false) {
        guard !quietly || UserDefaults.standard.bool(forKey: Prefs.checkUpdates), !updating else { return }
        generation += 1
        // Kept until an answer comes: Settings may start a newer check for the same change before this one answers.
        if announce { announcing = true }
        let dev = Self.dev
        if newer.map({ $0.dev != dev }) ?? false { newer = nil }
        status = "Checking…"
        if dev { checkDev(generation) } else { checkRelease(generation) }
    }

    private func fetch(_ url: String, done: @escaping (Int, [String: Any]?) -> Void) {
        var request = URLRequest(url: URL(string: url)!, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async { done(code, json) }
        }.resume()
    }

    private func checkRelease(_ mine: Int) {
        fetch("\(Self.api)/releases/latest") { [weak self] _, release in
            guard let self, mine == self.generation else { return }
            guard let tag = release?["tag_name"] as? String,
                  let page = (release?["html_url"] as? String).flatMap(URL.init(string:)) else {
                self.settled("Couldn't reach GitHub to check.", failed: true)
                return
            }
            let found = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            if Self.isNewer(found, than: Self.version) {
                self.found(Update(label: found, page: page, dev: false), title: "Isola \(found) is out",
                           subtitle: "You have \(Self.version)", status: "Isola \(found) is out.")
            } else {
                self.newer = nil
                self.settled("Isola \(Self.version) is the latest.")
            }
        }
    }

    /// The dev branch, against the commit this copy was built from. Only commits that change the Mac app count, so a
    /// change to the Windows app alone doesn't ask for a rebuild here.
    private func checkDev(_ mine: Int) {
        let branch = URL(string: "https://github.com/\(Self.repo)/commits/dev")!
        // A copy that doesn't know its commit (or knows one GitHub doesn't) can't tell, so it offers the latest dev
        // build; that one is stamped, so after it updates only when dev moves on.
        guard !Self.commit.isEmpty else {
            found(Update(label: "the latest dev build", page: branch, dev: true), title: "Get the dev build of Isola",
                  subtitle: "Builds the latest from dev",
                  status: "This copy doesn't say which commit it was built from, so Update gets the latest dev build.")
            return
        }
        fetch("\(Self.api)/compare/\(Self.commit)...dev") { [weak self] code, compare in
            guard let self, mine == self.generation else { return }
            if code == 404 {
                self.found(Update(label: "the latest dev build", page: branch, dev: true), title: "Get the dev build of Isola",
                           subtitle: "Builds the latest from dev",
                           status: "This copy was built from a commit that isn't on GitHub, so Update gets the latest dev build.")
                return
            }
            guard let compare, let state = compare["status"] as? String else {
                self.settled("Couldn't reach GitHub to check.", failed: true)
                return
            }
            let ahead = compare["ahead_by"] as? Int ?? 0
            let files = (compare["files"] as? [[String: Any]] ?? []).compactMap { $0["filename"] as? String }
            // GitHub lists at most 300 files: a longer list is taken to touch the Mac app too.
            let forMac = files.count >= 300 || files.contains { $0.hasPrefix("macOS/") }
            guard state == "ahead" || state == "diverged", ahead > 0, forMac else {
                self.newer = nil
                self.settled("You have the latest dev build (\(Self.commit.prefix(7))).")
                return
            }
            let head = ((compare["commits"] as? [[String: Any]])?.last?["sha"] as? String).map { String($0.prefix(7)) } ?? "dev"
            let page = (compare["html_url"] as? String).flatMap(URL.init(string:)) ?? branch
            let commits = "\(ahead) new commit\(ahead == 1 ? "" : "s")"
            self.found(Update(label: "dev \(head)", page: page, dev: true), title: "A new dev build of Isola",
                       subtitle: "\(commits) on dev", status: "Dev has \(commits) since yours.")
        }
    }

    private func found(_ update: Update, title: String, subtitle: String, status: String) {
        let again = newer == update && !announcing
        newer = update
        self.status = status
        announcing = false
        guard !again else { return }
        var banner = IslandBanner(symbol: "arrow.down.circle.fill", tint: .blue, title: title, subtitle: subtitle)
        banner.action = BannerAction(title: "Update", symbol: "arrow.down") { [weak self] in self?.install() }
        banner.secondAction = BannerAction(title: "What's new", symbol: "doc.text") { NSWorkspace.shared.open(update.page) }
        show(banner)
    }

    /// Nothing newer (or no answer): said in Settings, and in the island too when the menu asked.
    private func settled(_ text: String, failed: Bool = false) {
        status = text
        guard announcing else { return }
        announcing = false
        show(IslandBanner(symbol: failed ? "wifi.exclamationmark" : "checkmark.circle.fill", tint: failed ? .orange : .green,
                          title: failed ? "Couldn't check for updates" : "Isola is up to date",
                          subtitle: failed ? "GitHub didn't answer" : (Self.dev ? "On the dev branch" : "You have \(Self.versionText)")), for: 4)
    }

    /// Isola's own news, so like a tool's banner it shows even with the island turned off.
    private func show(_ banner: IslandBanner, for seconds: TimeInterval = 10) {
        var banner = banner
        banner.fromTool = true
        AppState.shared.showBanner(banner, for: seconds)
    }

    /// Where the update writes what it does, for when it stops.
    static let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Isola-update.log")

    /// Runs the installer from GitHub (main's for a release, dev's with --dev for a dev build), in the background. It
    /// quits Isola only once the new one is ready, so if anything stops it, this copy is still here to say so.
    func install() {
        guard !updating else { return }
        let dev = newer?.dev ?? Self.dev
        var env = ProcessInfo.processInfo.environment
        env["ISOLA_LOG"] = Self.log.path
        // Into the folder this copy is in, when that's an Applications folder, rather than wherever install.sh picks.
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().path
        if folder == "/Applications" || folder == NSHomeDirectory() + "/Applications" { env["ISOLA_DEST"] = folder }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", Self.downloadInstaller, "isola-update", dev ? "dev" : "release"]
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            DispatchQueue.main.async { self?.stopped(finished.terminationStatus) }
        }
        do {
            try process.run()
        } catch {
            status = "Couldn't start the update."
            return
        }
        updating = true
        status = dev ? "Building the new dev version. Isola restarts when it's ready." : "Downloading the update. Isola restarts when it's ready."
        show(IslandBanner(symbol: "arrow.down.circle.fill", tint: .blue, title: "Updating Isola",
                          subtitle: dev ? "Building it takes a few minutes" : "It restarts when it's ready"), for: 5)
    }

    /// Both endpoints are GitHub-owned and serve the same tracked installer. A transient raw CDN error (503)
    /// must not make dev updates retry the same broken URL twice. Download completely before running anything.
    static let downloadInstaller = #"""
        exec >"$ISOLA_LOG" 2>&1
        set -o pipefail
        tmp="$(mktemp -d)" || exit 1
        trap 'rm -rf "$tmp"' EXIT
        installer="$tmp/install.sh"
        repo="Natuworkguy/Isola"
        fetch() {
            curl -fsSL --retry 2 --retry-delay 1 --retry-max-time 25 --connect-timeout 10 --max-time 30 \
                --proto '=https' --proto-redir '=https' "$@" -o "$installer"
        }
        valid() {
            [ -s "$installer" ] &&
                head -n 1 "$installer" | grep -Fxq '#!/usr/bin/env bash' &&
                grep -Fq '# Isola installer for macOS.' "$installer" &&
                /bin/bash -n "$installer"
        }
        install_from() {
            local ref="$1"
            echo "Downloading the Isola installer ($ref)."
            if fetch "https://raw.githubusercontent.com/$repo/$ref/install.sh" && valid; then
                return 0
            fi
            echo "Raw download unavailable; trying the GitHub API."
            if fetch -H 'Accept: application/vnd.github.raw+json' \
                "https://api.github.com/repos/$repo/contents/install.sh?ref=$ref" && valid; then
                return 0
            fi
            return 1
        }
        if [ "$1" = dev ]; then
            install_from dev || { echo "Could not download the dev installer from GitHub. Try again later."; exit 1; }
            /bin/bash "$installer" --dev
        else
            install_from main || install_from dev || { echo "Could not download the installer from GitHub. Try again later."; exit 1; }
            /bin/bash "$installer"
        fi
        """#

    /// The installer quits Isola when it succeeds, so getting here means it stopped (or left this copy running).
    private func stopped(_ code: Int32) {
        updating = false
        guard code != 0 else { status = ""; return }
        status = "The update stopped. What happened is in Isola-update.log, in your Logs folder."
        var banner = IslandBanner(symbol: "exclamationmark.triangle.fill", tint: .orange, title: "Couldn't update Isola",
                                  subtitle: "The log says what happened")
        banner.action = BannerAction(title: "Show log", symbol: "doc.text") { NSWorkspace.shared.open(Self.log) }
        show(banner)
    }

    /// Version numbers compared part by part: 1.10.0 is newer than 1.9.2.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}
