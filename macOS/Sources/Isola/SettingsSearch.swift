import SwiftUI

/// One setting in Settings, as the sidebar's search finds it: what it is called on its page, where it is, and other
/// words someone might search it by.
struct SettingEntry: Identifiable, Hashable {
    let title: String
    let page: SettingsPage
    let section: String
    var keywords = ""

    var id: String { title }

    /// How well it matches QUERY: nil when it doesn't. Every word has to be found; the title counts most.
    func score(_ query: String) -> Int? {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return nil }
        let name = title.lowercased()
        let all = "\(name) \(section.lowercased()) \(page.title.lowercased()) \(keywords.lowercased())"
        var score = 0
        for word in words {
            guard all.contains(word) else { return nil }
            if name.hasPrefix(word) { score += 30 }
            else if name.contains(" " + word) { score += 20 }
            else if name.contains(word) { score += 12 }
            else if section.lowercased().contains(word) { score += 6 }
            else { score += 3 }
        }
        return score
    }
}

/// Every setting the search can find. A row tagged with .setting(title) in a page is where a result leads.
enum SettingsIndex {
    static let entries: [SettingEntry] = {
        var list: [SettingEntry] = [
            // General
            .init(title: "Dynamic Island", page: .general, section: "Features",
                  keywords: "island notch toolkit xntk turn off on optional hide"),
            .init(title: "Launch at login", page: .general, section: "Startup", keywords: "start startup open boot"),
            .init(title: "Memory limit", page: .general, section: "Memory", keywords: "ram cache restart slow"),
            .init(title: "Check for a new version every day", page: .general, section: "Updates", keywords: "update automatic"),
            .init(title: "Follow dev builds", page: .general, section: "Updates", keywords: "update dev branch beta latest source follow"),
            .init(title: "Check Now", page: .general, section: "Updates", keywords: "update version new"),
            .init(title: "Show the Welcome Tour", page: .general, section: "About", keywords: "onboarding tour help intro"),

            // Island
            .init(title: "Live Activities only", page: .island, section: "Opening", keywords: "never open quiet"),
            .init(title: "Open the island by", page: .island, section: "Opening", keywords: "hover click scroll"),
            .init(title: "Open when the pointer is", page: .island, section: "Opening", keywords: "hover area near mouse cursor"),
            .init(title: "Hover delay", page: .island, section: "Opening", keywords: "wait time seconds"),
            .init(title: "Clicking it opens it too", page: .island, section: "Opening", keywords: "click"),
            .init(title: "Haptic tap when it opens", page: .island, section: "Opening", keywords: "haptics vibration trackpad feedback"),
            .init(title: "Swipe down on the island to open it, up on its top edge to close it", page: .island,
                  section: "Gestures and keyboard", keywords: "gestures swipe trackpad scroll skip track"),
            .init(title: "Open and close the island with the keyboard", page: .island, section: "Gestures and keyboard",
                  keywords: "shortcut hotkey keys control option a"),
            .init(title: "Show the words of the song as it plays", page: .island, section: "Media",
                  keywords: "lyrics words song music karaoke"),
            .init(title: "Hidden media apps", page: .island, section: "Media",
                  keywords: "Portal exclude ambient hide currently playing media closed island playback apps"),
            .init(title: "Show what Flash plays", page: .island, section: "Flash",
                  keywords: "flash music bot speakers airplay media player now playing"),
            .init(title: "Pair with Flash", page: .island, section: "Flash",
                  keywords: "flash pair connect unpair"),

            // Look
            .init(title: "Hide in full-screen apps and videos", page: .look, section: "Where", keywords: "fullscreen games movies"),
            .init(title: "Show island on", page: .look, section: "Where", keywords: "display screen monitor which"),
            .init(title: "Island style", page: .look, section: "Where", keywords: "notch floating attached shape"),
            .init(title: "This Mac has Apple's Dynamic Island", page: .look, section: "Where", keywords: "camera cutout capsule"),
            .init(title: "Island material", page: .look, section: "Look", keywords: "glass black solid liquid"),
            .init(title: "Tint with album artwork", page: .look, section: "Look", keywords: "colour color art glow"),
            .init(title: "When idle", page: .look, section: "No notch", keywords: "hide pill idle external monitor"),
            .init(title: "Idle width", page: .look, section: "No notch", keywords: "size wide"),
            .init(title: "Idle height", page: .look, section: "No notch", keywords: "size tall"),
            .init(title: "Gap from the top edge", page: .look, section: "No notch", keywords: "space margin offset"),
            .init(title: "Overhang below the menu bar", page: .look, section: "No notch", keywords: "height menu bar"),

            // Live Activities
            .init(title: "Volume", page: .activities, section: "Live Activities", keywords: "sound hud speaker"),
            .init(title: "Brightness", page: .activities, section: "Live Activities", keywords: "screen hud display"),
            .init(title: "Charging and low battery", page: .activities, section: "Live Activities", keywords: "power battery plug"),
            .init(title: "Bluetooth devices connecting, with their battery, and running low", page: .activities,
                  section: "Live Activities", keywords: "headphones airpods mouse keyboard trackpad controller"),
            .init(title: "AirPods charge reminders", page: .activities, section: "Live Activities", keywords: "buds battery charging case ready low"),
            .init(title: "AirPods audio output changes", page: .activities, section: "Live Activities", keywords: "headphones switching handoff audio route"),
            .init(title: "Preview Steam Controller", page: .activities, section: "Live Activities", keywords: "gamepad"),
            .init(title: "Drives, with an Eject button", page: .activities, section: "Live Activities", keywords: "usb disk eject"),
            .init(title: "VPN connecting and disconnecting", page: .activities, section: "Live Activities", keywords: "network"),
            .init(title: "Test rumble", page: .activities, section: "Controller rumble", keywords: "controller vibrate gamepad"),
            .init(title: "Vibrate to the beat while media is playing", page: .activities, section: "Controller rumble",
                  keywords: "controller rumble music beat gamepad"),
            .init(title: "Include videos and all other media", page: .activities, section: "Controller rumble",
                  keywords: "controller rumble video"),
            .init(title: "Do not vibrate Steam controllers resting on the puck", page: .activities,
                  section: "Controller rumble", keywords: "dock charging"),
            .init(title: "Rumble strength", page: .activities, section: "Controller rumble", keywords: "intensity controller"),
            .init(title: "Add current song to checklist", page: .activities, section: "Controller rumble", keywords: "songs"),
            .init(title: "Retry audio access", page: .activities, section: "Controller rumble", keywords: "permission"),
            .init(title: "Allow controller input access…", page: .activities, section: "Controller rumble",
                  keywords: "permission input monitoring"),
            .init(title: "Retry controller access", page: .activities, section: "Controller rumble", keywords: "permission hid"),
            .init(title: "Timers ring in the island, with Stop and Repeat", page: .activities, section: "More Live Activities",
                  keywords: "timer countdown alarm"),
            .init(title: "Alarms and timers from the Clock app", page: .activities, section: "More Live Activities",
                  keywords: "clock alarm timer"),
            .init(title: "Camera and microphone in use, with privacy dots", page: .activities, section: "More Live Activities",
                  keywords: "privacy mic webcam indicator"),
            .init(title: "Downloads finishing", page: .activities, section: "More Live Activities", keywords: "download file"),
            .init(title: "Screenshots and screen recordings saved", page: .activities, section: "More Live Activities",
                  keywords: "screenshot recording"),
            .init(title: "Going offline and coming back", page: .activities, section: "More Live Activities",
                  keywords: "network internet wifi"),
            .init(title: "Displays connecting", page: .activities, section: "More Live Activities", keywords: "monitor screen"),
            .init(title: "Caps Lock", page: .activities, section: "More Live Activities", keywords: "keyboard"),
            .init(title: "Keyboard layout changing", page: .activities, section: "More Live Activities", keywords: "input language"),
            .init(title: "Meetings five minutes before they start", page: .activities, section: "More Live Activities",
                  keywords: "calendar event meeting"),
            .init(title: "Running low on storage", page: .activities, section: "More Live Activities", keywords: "disk space full"),
            .init(title: "Something new playing on your TV", page: .activities, section: "More Live Activities",
                  keywords: "tv apple tv airplay"),
            .init(title: "Focus turning on and off", page: .activities, section: "More Live Activities",
                  keywords: "do not disturb dnd focus"),
            .init(title: "Hide it and show only Isola's bar", page: .activities, section: "macOS volume and brightness overlay",
                  keywords: "hud system overlay volume brightness keys"),

            // File Tray
            .init(title: "Open when dragging files toward it", page: .tray, section: "Dragging", keywords: "drag drop files"),
            .init(title: "Shake a dragged file or link to bring up the Basket", page: .tray, section: "Dragging", keywords: "shake basket links url web"),
            .init(title: "Add a watched folder", page: .tray, section: "Watched folders", keywords: "folder downloads watch"),

            // Clipboard
            .init(title: "Clipboard history length", page: .clipboard, section: "Clipboard",
                  keywords: "keep items limit history copy paste"),

            // Tools
            .init(title: "Ring of tools around the pointer", page: .tools, section: "The Ring", keywords: "ring menu radial"),
            .init(title: "Capture an area and mark it up", page: .tools, section: "Screen",
                  keywords: "screenshot capture markup annotate"),
            .init(title: "Copy the text in an area", page: .tools, section: "Screen", keywords: "ocr text recognise read"),
            .init(title: "Dictate anywhere (again to stop)", page: .tools, section: "Dictation",
                  keywords: "dictation speech voice talk"),
            .init(title: "Type it where I was", page: .tools, section: "Dictation", keywords: "paste dictation"),
            .init(title: "Snap windows from the keyboard", page: .tools, section: "Windows",
                  keywords: "window snap halves quarters thirds tile"),
            .init(title: "Call timer, Mute and Leave in Zoom, Teams, FaceTime", page: .tools, section: "Calls",
                  keywords: "mute call meeting microphone"),
            .init(title: "Scroll Shorts with AirPods head gestures", page: .tools, section: "YouTube Shorts",
                  keywords: "head nod tilt next previous airpods"),
            .init(title: "Reverse up/down head gestures", page: .tools, section: "YouTube Shorts", keywords: "invert nod motion"),
            .init(title: "Scroll Shorts with AirPods volume swipes (experimental)", page: .tools, section: "YouTube Shorts",
                  keywords: "airpods stem swipe volume"),
            .init(title: "Hey Siri shortcuts for Shorts", page: .tools, section: "YouTube Shorts", keywords: "voice next previous siri shortcut"),
            .init(title: "Hide menu bar icons behind a chevron", page: .tools, section: "Menu bar",
                  keywords: "menu bar icons hide clean"),

            // Notifications
            .init(title: "Show banners from other apps and scripts", page: .notifications, section: "Notifications",
                  keywords: "banner notify link url"),
            .init(title: "Let apps and scripts show Live Activities", page: .notifications, section: "Notifications",
                  keywords: "activity link url"),
            .init(title: "Show Live Activities on the lock screen", page: .notifications, section: "Lock screen",
                  keywords: "locked lock screen"),
            .init(title: "Lock screen style", page: .notifications, section: "Lock screen",
                  keywords: "locked card look island glass minimal colour color notifications"),
            .init(title: "Try the lock screen", page: .notifications, section: "Lock screen", keywords: "test preview locked"),
        ]
        list += IslandTab.allCases.map {
            SettingEntry(title: "\($0.rawValue) tab", page: .island, section: "Tabs", keywords: "tab show hide")
        }
        return list
    }()

    /// The settings that match QUERY, best first.
    static func search(_ query: String) -> [SettingEntry] {
        entries.compactMap { entry in entry.score(query).map { (entry, $0) } }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }
}

/// The setting a search result opened: its row scrolls into view and glows for a moment.
final class SettingsFocus: ObservableObject {
    static let shared = SettingsFocus()
    @Published var target: String?
    /// Goes up with every result opened, so opening the same one twice scrolls and glows again.
    @Published var pulse = 0

    func show(_ entry: SettingEntry) {
        target = entry.title
        pulse += 1
        let mark = pulse
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard self?.pulse == mark else { return }
            withAnimation(.easeOut(duration: 0.5)) { self?.target = nil }
        }
    }
}

private struct SettingRow: ViewModifier {
    let title: String
    @ObservedObject private var focus = SettingsFocus.shared

    func body(content: Content) -> some View {
        content
            .id(title)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(focus.target == title ? 0.22 : 0))
                    .padding(.horizontal, -8)
                    .padding(.vertical, -4)
                    .animation(.easeInOut(duration: 0.35), value: focus.target)
                    .allowsHitTesting(false)
            }
    }
}

private struct SettingsScroll: ViewModifier {
    @ObservedObject private var focus = SettingsFocus.shared

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .onAppear { scroll(proxy, delay: 0.25) }
                .onChange(of: focus.pulse) { _, _ in scroll(proxy, delay: 0.05) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, delay: TimeInterval) {
        guard let target = focus.target else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { proxy.scrollTo(target, anchor: .center) }
        }
    }
}

extension View {
    /// Marks this row as the setting TITLE in SettingsIndex, so a search result can scroll to it and light it up.
    func setting(_ title: String) -> some View { modifier(SettingRow(title: title)) }

    /// Lets a settings page scroll to the setting a search result opened.
    func settingsScroll() -> some View { modifier(SettingsScroll()) }
}
