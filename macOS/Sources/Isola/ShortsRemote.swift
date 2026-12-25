import AppKit
import ApplicationServices
import CoreAudio
import CoreMotion
import SwiftUI

/// Explicitly enabled input methods, scoped to the active Safari/Chrome Shorts player.
/// No global scroll event, browser activation, or persistent microphone listening.
final class ShortsRemote: ObservableObject {
    static let shared = ShortsRemote()

    @Published private(set) var status = "Off"
    @Published private(set) var shortcutStatus = ""
    private var timer: Timer?
    private var observation: NSObjectProtocol?
    private var active: Target?
    private var recent: (target: Target, at: Date)?
    private var motion: CMHeadphoneMotionManager?
    private var reference: CMAttitude?
    private var nod = ShortsNod()
    private var motionDevice: AudioObjectID?
    private var lastMove = Date.distantPast
    private var pendingVolume: (device: AudioObjectID, from: Double, to: Double, pid: pid_t)?
    private var volumeWork: DispatchWorkItem?
    private var ignoringVolumeUntil = Date.distantPast
    private var installing = false

    private enum Browser: String {
        case safari = "com.apple.Safari"
        case preview = "com.apple.SafariTechnologyPreview"
        case chrome = "com.google.Chrome"
        var tab: String { self == .chrome ? "active tab" : "current tab" }
    }
    private struct Target {
        let browser: Browser
        let pid: pid_t
    }
    private var defaults: UserDefaults { .standard }
    private var heads: Bool { defaults.bool(forKey: Prefs.shortsHead) }
    private var swipes: Bool { defaults.bool(forKey: Prefs.shortsSwipe) }
    private var siri: Bool { defaults.bool(forKey: Prefs.shortsSiri) }

    func start() {
        guard observation == nil else { return }
        observation = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.applyPreferences() }
        applyPreferences()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let observation { NotificationCenter.default.removeObserver(observation) }
        observation = nil
        deactivate()
        recent = nil
    }

    private func applyPreferences() {
        guard heads || swipes || siri else {
            timer?.invalidate(); timer = nil; deactivate(); recent = nil; status = "Off"; return
        }
        if !heads { stopMotion() }
        if !swipes { clearVolume() }
        guard timer == nil else { return }
        // Only inspect the current browser while at least one method is on.
        let task = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(task, forMode: .common)
        timer = task
        refresh()
    }

    private func sessionIsActive() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              !LockScreenOverlay.screenLocked() else { return false }
        return (session[kCGSessionOnConsoleKey] as? Bool) == true
    }

    private func browserFront() -> Target? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let id = front.bundleIdentifier, let browser = Browser(rawValue: id) else { return nil }
        return Target(browser: browser, pid: front.processIdentifier)
    }

    private func isShort(_ target: Target) -> Bool {
        guard let running = NSRunningApplication(processIdentifier: target.pid),
              !running.isTerminated, running.bundleIdentifier == target.browser.rawValue else { return false }
        // Only ask the supported front browser for its active tab, never enumerate tabs or history.
        let (url, _) = Safari.run("""
            tell application id "\(target.browser.rawValue)"
                if (count of windows) is 0 then return ""
                return URL of \(target.browser.tab) of front window as text
            end tell
            """)
        return url.map(ShortsAddress.isShort) ?? false
    }

    private func refresh() {
        guard sessionIsActive(), AXIsProcessTrusted() else {
            deactivate(); recent = nil; status = "Allow Accessibility and unlock the Mac."; return
        }
        guard let target = browserFront() else {
            deactivate()
            if !shortcutOverlay { recent = nil }
            status = "Open a YouTube Short in Safari or Chrome."
            return
        }
        guard isShort(target), browserFront()?.pid == target.pid else {
            deactivate(); recent = nil; status = "Open a YouTube Short in Safari or Chrome (allow browser Automation if asked)."; return
        }
        if active?.pid != target.pid { deactivate() }
        active = target; recent = (target, Date())
        if heads {
            if let route = airPodsOutput() {
                startMotion(route)
                if CMHeadphoneMotionManager.authorizationStatus() == .denied ||
                    CMHeadphoneMotionManager.authorizationStatus() == .restricted {
                    status = "Allow Motion & Fitness for Isola in System Settings."
                } else if motion?.isDeviceMotionActive == true {
                    status = "Shorts controls ready."
                } else { status = "Waiting for AirPods motion. Wear and connect your AirPods." }
            } else { stopMotion(); status = "Connect AirPods as the Mac's sound output." }
        } else { status = swipes && airPodsOutput() == nil ? "Connect AirPods as the Mac's sound output." : "Shorts controls ready." }
    }

    private var shortcutOverlay: Bool {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return id == Bundle.main.bundleIdentifier || id == "com.apple.Siri" || id == "com.apple.SiriViewService" ||
            id == "com.apple.shortcuts" || id == "com.apple.shortcuts.events"
    }

    private func deactivate() {
        active = nil; stopMotion(); clearVolume()
    }

    // MARK: Head gestures

    private func startMotion(_ device: AudioObjectID) {
        if motionDevice != device { stopMotion(); motionDevice = device }
        if motion?.isDeviceMotionActive == true { return }
        let allowed = CMHeadphoneMotionManager.authorizationStatus()
        guard allowed == .authorized || allowed == .notDetermined else { return }
        let manager = motion ?? CMHeadphoneMotionManager()
        motion = manager
        guard manager.isDeviceMotionAvailable else { return }
        reference = nil; nod.reset()
        manager.startDeviceMotionUpdates(to: .main) { [weak self, weak manager] value, _ in
            guard let self, let manager, self.motion === manager, self.heads, self.active != nil,
                  let value else { return }
            if self.reference == nil { self.reference = value.attitude.copy() as? CMAttitude }
            guard let reference = self.reference, let relative = value.attitude.copy() as? CMAttitude else { return }
            relative.multiply(byInverseOf: reference)
            let degrees = 180 / Double.pi
            if let direction = self.nod.sample(pitch: relative.pitch * degrees, roll: relative.roll * degrees,
                                               yaw: relative.yaw * degrees, time: value.timestamp) {
                guard self.airPodsOutput() == self.motionDevice else { self.stopMotion(); return }
                let result: ShortsDirection = self.defaults.bool(forKey: Prefs.shortsReverseHead)
                    ? (direction == .next ? .previous : .next) : direction
                _ = self.move(result, allowShortcut: false)
            }
        }
    }

    private func stopMotion() {
        motion?.stopDeviceMotionUpdates(); motion = nil; motionDevice = nil
        reference = nil; nod.reset()
    }

    // MARK: Inferred stem swipes

    private func airPodsOutput() -> AudioObjectID? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        var transport = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyTransportType
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr,
              transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else { return nil }
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioObjectPropertyName
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr,
              let name, (name.takeRetainedValue() as String).localizedCaseInsensitiveContains("AirPods") else { return nil }
        return device
    }

    private func masterVolumeAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                   mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private func canRestore(_ device: AudioObjectID) -> Bool {
        var address = masterVolumeAddress(), settable = DarwinBoolean(false)
        return AudioObjectHasProperty(device, &address) &&
            AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    /// CoreAudio cannot distinguish a stem swipe from other volume changes.
    /// Only the separately opted-in Shorts mode may repurpose them.
    func volumeChanged(device: AudioObjectID, from old: Double, to new: Double, muted: Bool) {
        guard swipes, !muted, Date() >= ignoringVolumeUntil, let target = active,
              browserFront()?.pid == target.pid, airPodsOutput() == device, canRestore(device),
              ShortsVolumeGesture.direction(from: old, to: new) != nil else { return }
        let initial = pendingVolume?.device == device && pendingVolume?.pid == target.pid ? pendingVolume?.from ?? old : old
        pendingVolume = (device, initial, new, target.pid)
        volumeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.finishVolume() }
        volumeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
    }

    private func finishVolume() {
        guard let change = pendingVolume else { return }
        clearVolume()
        guard swipes, active?.pid == change.pid, airPodsOutput() == change.device, canRestore(change.device),
              let direction = ShortsVolumeGesture.direction(from: change.from, to: change.to),
              move(direction, allowShortcut: false), airPodsOutput() == change.device else { return }
        // Restore the prior master volume only after sending a verified Shorts command.
        // Never change individual channels (balance) or a newly selected output.
        ignoringVolumeUntil = Date().addingTimeInterval(0.5)
        var address = masterVolumeAddress(), value = Float32(change.from)
        _ = AudioObjectSetPropertyData(change.device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
    }

    private func clearVolume() { volumeWork?.cancel(); volumeWork = nil; pendingVolume = nil }

    // MARK: The only action

    private func contentHasFocus(_ target: Target) -> Bool {
        let app = AXUIElementCreateApplication(target.pid)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        var element = focused as! AXUIElement
        for _ in 0..<14 {
            var rawRole: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &rawRole) == .success,
                  let role = rawRole as? String else { return false }
            if ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"].contains(role) { return false }
            if role == "AXWebArea" { return true }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { return false }
            element = parent as! AXUIElement
        }
        return false
    }

    @discardableResult
    private func move(_ direction: ShortsDirection, allowShortcut: Bool) -> Bool {
        guard sessionIsActive(), AXIsProcessTrusted(), Date().timeIntervalSince(lastMove) > 0.55 else { return false }
        let target: Target?
        if let front = browserFront() { target = front }
        else if allowShortcut, shortcutOverlay, let recent, Date().timeIntervalSince(recent.at) < 10 { target = recent.target }
        else { target = nil }
        guard let target, (allowShortcut || active?.pid == target.pid),
              isShort(target), contentHasFocus(target), sessionIsActive(),
              (allowShortcut ? siri : (heads || swipes)),
              browserFront()?.pid == target.pid || (allowShortcut && shortcutOverlay) else {
            status = "Open a Short in Safari or Chrome and click the video, not a text field."
            return false
        }
        // Verify the exact foreground tab and focus before sending the two events to its PID.
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: direction.key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: direction.key, keyDown: false) else { return false }
        down.flags = []; up.flags = []
        down.postToPid(target.pid); up.postToPid(target.pid)
        lastMove = Date()
        status = direction == .next ? "Next Short" : "Previous Short"
        return true
    }

    func handleShortcut(_ url: URL) {
        guard siri, let direction = ShortsAddress.shortcut(url) else { return }
        if !move(direction, allowShortcut: true) {
            AppState.shared.showToolBanner(IslandBanner(symbol: "play.rectangle", tint: .orange,
                title: "Shorts controls", subtitle: "Open a YouTube Short and click the video first."), for: 3)
        }
    }

    // MARK: Siri setup, with the system's own import confirmation

    func copyShortcut(_ direction: ShortsDirection) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(direction.link, forType: .string)
        shortcutStatus = "Link copied. In Shortcuts, add Open URLs and name it “\(direction.title)”."
        if let url = URL(string: "shortcuts://") { NSWorkspace.shared.open(url) }
    }

    func installShortcut(_ direction: ShortsDirection) {
        guard siri, !installing else { return }
        installing = true; shortcutStatus = "Preparing \(direction.title)…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("isola-shortcut-\(UUID().uuidString)")
            let raw = directory.appendingPathComponent("Unsigned.shortcut")
            let signed = directory.appendingPathComponent("\(direction.title).shortcut")
            var success = false
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let actions: [[String: Any]] = [
                    ["WFWorkflowActionIdentifier": "is.workflow.actions.url",
                     "WFWorkflowActionParameters": ["WFURLActionURL": direction.link]],
                    ["WFWorkflowActionIdentifier": "is.workflow.actions.openurl", "WFWorkflowActionParameters": [String: Any]()]
                ]
                let workflow: [String: Any] = [
                    "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
                    "WFWorkflowIcon": ["WFWorkflowIconStartColor": 4282601983, "WFWorkflowIconGlyphNumber": 59511],
                    "WFWorkflowImportQuestions": [String](), "WFWorkflowTypes": [String](),
                    "WFWorkflowActions": actions
                ]
                let bytes = try PropertyListSerialization.data(fromPropertyList: workflow, format: .binary, options: 0)
                try bytes.write(to: raw)
                let signer = Process(); signer.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                signer.arguments = ["sign", "--mode", "anyone", "--input", raw.path, "--output", signed.path]
                signer.standardOutput = FileHandle.nullDevice; signer.standardError = FileHandle.nullDevice
                try signer.run()
                let timeout = DispatchWorkItem { if signer.isRunning { signer.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: timeout)
                signer.waitUntilExit(); timeout.cancel()
                success = signer.terminationStatus == 0 && FileManager.default.fileExists(atPath: signed.path)
            } catch { }
            DispatchQueue.main.async {
                guard let self else { return }
                self.installing = false
                if success && NSWorkspace.shared.open(signed) {
                    self.shortcutStatus = "Add it in Shortcuts, then say “Hey Siri, \(direction.title)”."
                } else {
                    self.shortcutStatus = "Automatic import unavailable. Use Copy link to create the shortcut manually."
                }
                // Give Shortcuts time to finish importing this local file.
                DispatchQueue.main.asyncAfter(deadline: .now() + 600) {
                    try? FileManager.default.removeItem(at: directory)
                }
            }
        }
    }
}
