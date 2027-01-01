import AppKit
import SwiftUI

/// `isola://notify` links: any app or script can make the island show a short banner, for example
///
///     open -g "isola://notify?title=Build%20done&text=All%20tests%20pass&symbol=checkmark.circle.fill&color=green"
///
/// | Parameter  | Meaning |
/// | ---------- | ------- |
/// | `title`    | First line, bold. |
/// | `text`     | Second line. With no title it becomes the only line. |
/// | `symbol`   | An SF Symbol name. Default `bell.fill`. |
/// | `color`    | A colour name (green, red, orange…) or hex like `ff9500`. Default mint. |
/// | `duration` | Seconds on screen, 1 to 30. Default 4. |
/// | `sound`    | A macOS sound name, such as Glass or Ping. Default none. |
///
/// Since anything can open the link, it only ever shows text: no buttons, no links, nothing it runs.
enum NotifyLink {
    struct Request: Equatable {
        let banner: IslandBanner
        let seconds: TimeInterval
        let sound: String?
    }

    static let maxTitle = 80
    static let maxText = 200

    private static let colors: [String: Color] = [
        "red": .red, "orange": .orange, "yellow": .yellow, "green": .green, "mint": .mint, "teal": .teal,
        "cyan": .cyan, "blue": .blue, "indigo": .indigo, "purple": .purple, "pink": .pink, "brown": .brown,
        "gray": .gray, "grey": .gray,
    ]

    static func handle(_ url: URL) {
        guard UserDefaults.standard.bool(forKey: Prefs.notifyLinks), let request = parse(url) else { return }
        AppState.shared.showBanner(request.banner, for: request.seconds)
        if let sound = request.sound { NSSound(named: NSSound.Name(sound))?.play() }
    }

    static func parse(_ url: URL) -> Request? {
        guard url.scheme?.lowercased() == "isola", url.host?.lowercased() == "notify" else { return nil }
        let values = query(url)

        let title = clean(values["title"], maxTitle)
        let text = clean(values["text"] ?? values["message"], maxText)
        guard !title.isEmpty || !text.isEmpty else { return nil }

        var symbol = "bell.fill"
        if let wanted = values["symbol"], wanted.count <= 64,
           NSImage(systemSymbolName: wanted, accessibilityDescription: nil) != nil {
            symbol = wanted
        }

        let seconds = min(max(Double(values["duration"] ?? "") ?? 4, 1), 30)

        var sound: String?
        if let name = values["sound"], !name.isEmpty, name.count <= 32,
           name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) {
            sound = name
        }

        return Request(
            banner: IslandBanner(
                symbol: symbol,
                tint: color(values["color"]) ?? .mint,
                title: title.isEmpty ? text : title,
                subtitle: title.isEmpty ? "" : text
            ),
            seconds: seconds,
            sound: sound
        )
    }

    /// A link's parameters by lowercased name, the first of each, decoded.
    static func query(_ url: URL) -> [String: String] {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [:] }
        var values: [String: String] = [:]
        for item in components.percentEncodedQueryItems ?? [] {
            let key = item.name.lowercased()
            guard values[key] == nil else { continue }
            // Accept form encoding too, where a space is written as +.
            let raw = (item.value ?? "").replacingOccurrences(of: "+", with: " ")
            values[key] = raw.removingPercentEncoding ?? raw
        }
        return values
    }

    static func symbol(_ value: String?) -> String? {
        guard let value, value.count <= 64, NSImage(systemSymbolName: value, accessibilityDescription: nil) != nil else { return nil }
        return value
    }

    static func clean(_ value: String?, _ limit: Int) -> String {
        let words = untagged(value ?? "").split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        return String(words.joined(separator: " ").prefix(limit))
    }

    /// A voice's cues ("[warm]", "[ laugh ]"), a device's ("[bot:love]") and stage directions ("*laughs*"): meant for
    /// a voice or a device, never words to show. A markdown link's "[words](address)" is left alone.
    private static let tags = try! NSRegularExpression(
        pattern: #"\[\s*[A-Za-z][A-Za-z _:-]{0,40}\](?!\()|\*(?:laughs?|chuckles?|sighs?|smiles?|grins?)\*|\((?:laughs?|chuckles?|sighs?|smiles?)\)"#,
        options: [.caseInsensitive]
    )

    /// TEXT without its cues.
    static func untagged(_ text: String) -> String {
        guard text.contains("[") || text.contains("*") || text.contains("(") else { return text }
        let out = tags.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
        guard out != text else { return text }
        // "Okay [laugh], sure": no space left before the comma.
        return out.replacingOccurrences(of: #"\s+([,.!?;:])"#, with: "$1", options: .regularExpression)
    }

    static func color(_ value: String?) -> Color? {
        guard let value = value?.lowercased().trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if let named = colors[value] { return named }
        let hex = value.hasPrefix("#") ? String(value.dropFirst()) : value
        guard hex.count == 6, let number = UInt32(hex, radix: 16) else { return nil }
        return Color(
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255
        )
    }
}

/// `isola://activity` links: any app or script can show its own Live Activity, a checklist that updates in place,
/// for example
///
///     open -g "isola://activity?id=build&title=Build&subtitle=Release&symbol=hammer.fill&color=orange&steps=done:Fetch|active:Compile|todo:Test"
///     open -g "isola://activity/end?id=build"
///
/// | Parameter   | Meaning |
/// | ----------- | ------- |
/// | `id`        | Required: letters, digits, `.`, `-` and `_`, up to 64. The same id updates the activity in place. |
/// | `title`     | The card's first words, bold. |
/// | `subtitle`  | After a dot, in the activity's colour. |
/// | `symbol`    | An SF Symbol name. Default `sparkles`. |
/// | `color`     | A colour name or hex, as for notify. Default mint. |
/// | `steps`     | Up to 12, separated by `|`, each `done:`, `active:`, `todo:` or `failed:` and its text. |
/// | `lines`     | A conversation as it goes: up to 6, separated by `|`, each a speaker, `:`, and what they said. |
/// | `progress`  | 0 to 1: a ring in the ears, a bar on the card. Empty clears it. |
/// | `trailing`  | Up to 8 characters for the right ear. |
/// | `countdown` | Seconds to count down from in the ears. `elapsed` counts up from that many instead. Empty clears. |
/// | `priority`  | `low` lets music keep the ears while this runs. |
/// | `mic`       | `talking`, `listening`, `on` or `off`: it is using the microphone, in place of Isola's own dot and banner. Listening and talking show live bars for its icon. |
/// | `peek`      | `1` shows its card now, `0` keeps it in the ears. By default the card shows when it starts and when its steps or lines change. |
/// | `ttl`       | Seconds it lasts without another link, 10 to 7200. Default 300. Kept until a link changes it. |
/// | `pid`       | The process keeping it: it ends as soon as that process quits. |
///
/// Only the parameters given change. The app keeps its activity going: one that hears nothing for `ttl` seconds
/// ends (a countdown runs out first), as does one whose `pid` quits, so an app that stopped or crashed never leaves
/// it behind. A link with only the id keeps it going and changes nothing. At most eight from links run at once.
/// Like notify links, an activity only ever shows text.
enum ActivityLink {
    static let maxActivities = 8
    /// How long an activity lasts without a link, unless it says.
    static let defaultLife: TimeInterval = 300
    private static var updated: [String: Date] = [:]
    /// Each activity's own `ttl`, where it gave one.
    private static var lives: [String: TimeInterval] = [:]
    /// The process keeping each activity, where it named one.
    private static var owners: [String: pid_t] = [:]
    private static var sweeper: Timer?
    /// The activities other apps keep going through links (Flash, through flash-isola), as the lock screen shows.
    static var ids: Set<String> { Set(updated.keys) }

    static func handle(_ url: URL) {
        guard UserDefaults.standard.bool(forKey: Prefs.activityLinks) else { return }
        guard url.scheme?.lowercased() == "isola", url.host?.lowercased() == "activity" else { return }
        let values = NotifyLink.query(url)
        guard let id = values["id"], (1...64).contains(id.count), !id.lowercased().hasPrefix("isola."),
              id.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0) })
        else { return }
        let state = AppState.shared
        if url.path.lowercased().hasPrefix("/end") {
            forget(id)
            state.endActivity(id)
            return
        }
        let existing = state.activity(id)
        guard existing != nil || updated.count < maxActivities else { return }
        var activity = existing ?? LiveActivity(id: id, symbol: "sparkles", tint: .mint, title: "")
        apply(values, to: &activity)
        let stepsChanged = existing?.steps != activity.steps
        let linesChanged = existing?.lines != activity.lines
        let peek = values["peek"] == "1"
            || (values["peek"] != "0" && (existing == nil || (stepsChanged && !activity.steps.isEmpty)
                || (linesChanged && !activity.lines.isEmpty)))
        updated[id] = Date()
        if let raw = values["ttl"], let seconds = Double(raw), seconds.isFinite {
            lives[id] = min(max(seconds, 10), 7200)
        }
        if let raw = values["pid"], let pid = Int32(raw), pid > 1 { owners[id] = pid }
        state.setActivity(activity, peek: peek)
        startSweeping()
    }

    private static func forget(_ id: String) {
        updated[id] = nil
        lives[id] = nil
        owners[id] = nil
    }

    /// Whether the activity ID has been left behind: nothing heard for its life (a countdown still running keeps it),
    /// or the process keeping it has quit.
    private static func stale(_ id: String, heard: Date, now: Date) -> Bool {
        if let pid = owners[id], kill(pid, 0) != 0, errno == ESRCH { return true }
        if let ends = AppState.shared.activity(id)?.endsAt, ends > now { return false }
        return now.timeIntervalSince(heard) > (lives[id] ?? defaultLife)
    }

    static func apply(_ values: [String: String], to activity: inout LiveActivity) {
        if let title = values["title"] { activity.title = NotifyLink.clean(title, NotifyLink.maxTitle) }
        if let subtitle = values["subtitle"] { activity.subtitle = NotifyLink.clean(subtitle, NotifyLink.maxTitle) }
        if let symbol = NotifyLink.symbol(values["symbol"]) { activity.symbol = symbol }
        if let tint = NotifyLink.color(values["color"]) { activity.tint = tint }
        if let trailing = values["trailing"] { activity.trailing = NotifyLink.clean(trailing, 8) }
        if let raw = values["steps"] { activity.steps = steps(raw) }
        if let raw = values["lines"] { activity.lines = lines(raw) }
        if let raw = values["progress"] { activity.progress = Double(raw).map { min(max($0, 0), 1) } }
        if let raw = values["countdown"] {
            activity.endsAt = Double(raw).map { Date().addingTimeInterval(min(max($0, 0), 86_400)) }
        }
        if let raw = values["elapsed"] {
            activity.since = Double(raw).map { Date().addingTimeInterval(-min(max($0, 0), 86_400)) }
        }
        if let priority = values["priority"] { activity.priority = priority.lowercased() == "low" ? 1 : 2 }
        if let raw = values["mic"] {
            let word = raw.lowercased()
            activity.mic = LiveActivity.Mic(rawValue: word) ?? (word == "1" ? .on : .off)
        }
    }

    static func steps(_ raw: String) -> [LiveActivity.Step] {
        raw.split(separator: "|").prefix(12).compactMap { part in
            var text = String(part)
            var state = LiveActivity.Step.State.pending
            if let colon = text.firstIndex(of: ":") {
                let word = text[..<colon].lowercased().trimmingCharacters(in: .whitespaces)
                let known: [String: LiveActivity.Step.State] = [
                    "done": .done, "active": .active, "now": .active, "todo": .pending, "pending": .pending,
                    "failed": .failed, "error": .failed,
                ]
                if let found = known[word] {
                    state = found
                    text = String(text[text.index(after: colon)...])
                }
            }
            let cleaned = NotifyLink.clean(text, 100)
            return cleaned.isEmpty ? nil : LiveActivity.Step(text: cleaned, state: state)
        }
    }

    /// A conversation: each part a speaker, a colon and what they said. The newest six are kept.
    static func lines(_ raw: String) -> [LiveActivity.Line] {
        let parsed: [LiveActivity.Line] = raw.split(separator: "|").compactMap { part in
            let text = String(part)
            guard let colon = text.firstIndex(of: ":") else {
                let said = NotifyLink.clean(text, 200)
                return said.isEmpty ? nil : LiveActivity.Line(speaker: "", text: said)
            }
            let speaker = NotifyLink.clean(String(text[..<colon]), 24)
            let said = NotifyLink.clean(String(text[text.index(after: colon)...]), 200)
            return said.isEmpty ? nil : LiveActivity.Line(speaker: speaker, text: said)
        }
        return Array(parsed.suffix(6))
    }

    /// Ends activities from links that their app has stopped keeping going, a few seconds after.
    private static func startSweeping() {
        guard sweeper == nil else { return }
        let timer = Timer(timeInterval: 5, repeats: true) { _ in
            let now = Date()
            // One that ended some other way is no longer kept.
            for id in updated.keys where AppState.shared.activity(id) == nil { forget(id) }
            for (id, heard) in updated where stale(id, heard: heard, now: now) {
                forget(id)
                AppState.shared.endActivity(id)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sweeper = timer
    }
}

/// What the island shows for a moment when something happens. A few words stay as low as the closed island, one either
/// side of the notch; anything longer, or with buttons, grows it down. A ringing one (a timer or alarm going off)
/// shakes its bell until it is answered.
struct BannerView: View {
    let banner: IslandBanner
    let topInset: CGFloat
    var notchGap: CGFloat = 0

    static func statusSides(_ words: (left: CGFloat, right: CGFloat), notch: Bool) -> (left: CGFloat, right: CGFloat) {
        BannerLayout.statusSides(words, notch: notch)
    }

    var body: some View {
        Group {
            if let connection = banner.airPodsConnection {
                AirPodsArrivalView(banner: banner, connection: connection)
                    .padding(.top, topInset)
            } else if banner.status != nil { status } else { card }
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var status: some View {
        if notchGap > 0 {
            // Equal ears with a real empty camera gap. Center within each ear
            // rather than letting a flexible spacer move text across the notch.
            GeometryReader { geometry in
                let ear = BannerLayout.earWidth(total: geometry.size.width, notchGap: notchGap)
                HStack(spacing: 0) {
                    HStack(spacing: BannerLayout.statusGap) {
                        statusGlyph
                        if !banner.subtitle.isEmpty { statusTitle }
                    }
                    .padding(.horizontal, BannerLayout.statusMargin)
                    .frame(width: ear, height: geometry.size.height)
                    Color.clear.frame(width: notchGap)
                        .accessibilityHidden(true)
                    Group {
                        if banner.subtitle.isEmpty { statusTitle } else { statusDetail }
                    }
                    .padding(.horizontal, BannerLayout.statusMargin)
                    .frame(width: ear, height: geometry.size.height)
                }
            }
        } else {
            // Natural-width row, centered even when idleWidth or the minimum
            // banner width is larger than the text (e.g. Caps Lock on).
            HStack(spacing: BannerLayout.statusGap) {
                statusGlyph
                statusTitle
                if !banner.subtitle.isEmpty {
                    statusDetail.padding(.leading, BannerLayout.detailGap - BannerLayout.statusGap)
                }
            }
            .padding(.horizontal, BannerLayout.statusMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private var statusGlyph: some View {
        Image(systemName: banner.symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(banner.tint)
            .frame(width: BannerLayout.statusIcon)
            .modifier(Arriving())
    }

    private var statusTitle: some View {
        Text(banner.title)
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
    }

    private var statusDetail: some View {
        // A figure is the news, so it gets the colour; words only add to it.
        Text(banner.subtitle)
            .font(.system(size: 13, weight: .semibold).monospacedDigit())
            .foregroundStyle(banner.subtitle.first?.isNumber == true ? banner.tint : Color.islandSecondary)
            .lineLimit(1)
    }

    private var card: some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 1) {
                Text(banner.title)
                    .font(.system(size: 14, weight: .semibold))
                if !banner.subtitle.isEmpty {
                    Text(banner.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.islandSecondary)
                }
            }
            .lineLimit(1)
            if banner.action != nil || banner.secondAction != nil {
                HStack(spacing: 8) {
                    if let second = banner.secondAction { button(second, primary: false) }
                    if let action = banner.action { button(action, primary: true) }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, AppState.cardMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(.top, topInset)
    }

    @ViewBuilder private var icon: some View {
        if banner.controller {
            ControllerGlyph(tint: banner.tint, steam: banner.steamController)
        } else {
            CardIcon(symbol: banner.symbol, tint: banner.tint).modifier(Ringing(on: banner.ringing))
        }
    }

    /// Something ringing wants an answer at once: two round buttons, big enough to hit without aiming. Otherwise a word.
    @ViewBuilder private func button(_ action: BannerAction, primary: Bool) -> some View {
        Button {
            action.perform()
            AppState.shared.dismissBanner()
        } label: {
            if banner.ringing {
                Image(systemName: action.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(primary ? Color.white : banner.tint)
                    .frame(width: AppState.cardIcon, height: AppState.cardIcon)
                    .background(Circle().fill(primary ? AnyShapeStyle(Color.red) : AnyShapeStyle(banner.tint.opacity(0.24))))
                    .contentShape(Circle())
            } else {
                Text(action.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(primary ? Color.black : Color.white)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(Capsule().fill(primary ? Color.white : Color.islandFillHover))
                    .contentShape(Capsule())
            }
        }
        .buttonStyle(.press)
        .fixedSize()
        .help(action.title)
        .accessibilityLabel(action.title)
    }
}

/// The round icon at the start of a banner or a card.
struct CardIcon: View {
    let symbol: String
    let tint: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tint)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: AppState.cardIcon, height: AppState.cardIcon)
            .background(Circle().fill(tint.opacity(0.22)))
            .accessibilityHidden(true)
    }
}

/// A symbol that gives one small bounce as it shows.
private struct Arriving: ViewModifier {
    @State private var here = false

    func body(content: Content) -> some View {
        content
            .symbolEffect(.bounce, options: .nonRepeating, value: here)
            .onAppear { if !Motion.reduced { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { here = true } } }
    }
}

/// Shaken like a bell: two quick shakes, then a pause.
private struct Ringing: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on && !Motion.reduced {
            content.keyframeAnimator(initialValue: 0.0, repeating: true) { view, angle in
                view.rotationEffect(.degrees(angle))
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(14, duration: 0.07)
                    CubicKeyframe(-12, duration: 0.12)
                    CubicKeyframe(9, duration: 0.12)
                    CubicKeyframe(-6, duration: 0.12)
                    CubicKeyframe(0, duration: 0.12)
                    LinearKeyframe(0, duration: 0.75)
                }
            }
        } else {
            content
        }
    }
}
