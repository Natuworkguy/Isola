import Foundation

struct MediaInfo {
    /// The app playing: for a web page, Safari or the app whose web view it is, not WebKit's helper.
    var bundleID: String
    var title: String
    var artist: String
    var isPlaying: Bool
    var duration: Double
    var elapsed: Double
    var timestamp: Date
    var rate: Double
    var artworkData: Data?
    /// The process macOS reported, by bundle ID and process ID: the app itself, or a helper such as com.apple.WebKit.GPU.
    var source = ""
    var pid: pid_t? = nil

    /// True when OTHER came from the same process, which plays one thing at a time.
    func isSameSource(as other: MediaInfo) -> Bool {
        if let pid, let otherPID = other.pid { return pid == otherPID }
        return !source.isEmpty && source == other.source
    }
}

final class MediaRemoteStream {
    var onInfo: ((MediaInfo?) -> Void)?
    var onFailure: (() -> Void)?

    private let script: URL
    private let framework: URL
    private let testClient: URL
    private let perl = URL(fileURLWithPath: "/usr/bin/perl")
    private let queue = DispatchQueue(label: "isola.mediaremote")
    private var process: Process?
    private var buffer = Data()
    private var state: [String: Any] = [:]
    private var artworkText = ""
    private var artworkBytes: Data?
    private var owner: (key: String, app: String?) = ("", nil)
    private var stopping = false

    init?() {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let directory = resources.appendingPathComponent("Adapter")
        script = directory.appendingPathComponent("mediaremote-adapter.pl")
        framework = directory.appendingPathComponent("MediaRemoteAdapter.framework")
        testClient = directory.appendingPathComponent("MediaRemoteAdapterTestClient")
        let binary = framework.appendingPathComponent("MediaRemoteAdapter")
        let manager = FileManager.default
        guard manager.fileExists(atPath: script.path), manager.fileExists(atPath: binary.path) else { return nil }
    }

    func selfTest(_ completion: @escaping (Bool) -> Void) {
        guard FileManager.default.fileExists(atPath: testClient.path) else {
            completion(false)
            return
        }
        queue.async { [self] in
            let process = Process()
            process.executableURL = perl
            process.arguments = [script.path, framework.path, testClient.path, "test"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            var passed = false
            do {
                try process.run()
                process.waitUntilExit()
                passed = process.terminationStatus == 0
            } catch {
                passed = false
            }
            DispatchQueue.main.async { completion(passed) }
        }
    }

    func start() {
        stopping = false
        let process = Process()
        process.executableURL = perl
        process.arguments = [script.path, framework.path, "stream", "--micros", "--debounce=80"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self?.queue.async { self?.consume(data) }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, !self.stopping else { return }
                self.onFailure?()
            }
        }

        do {
            try process.run()
            self.process = process
        } catch {
            onFailure?()
        }
    }

    func stop() {
        stopping = true
        process?.terminate()
        process = nil
    }

    func send(_ command: Int) {
        run(["send", String(command)])
    }

    func seek(micros: Int) {
        run(["seek", String(micros)])
    }

    private func run(_ arguments: [String]) {
        queue.async { [self] in
            let process = Process()
            process.executableURL = perl
            process.arguments = [script.path, framework.path] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !line.isEmpty,
                  let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let payload = object["payload"] as? [String: Any] else { continue }
            merge(payload, isDiff: (object["diff"] as? Bool) ?? false)
        }
    }

    private func merge(_ payload: [String: Any], isDiff: Bool) {
        if isDiff {
            for (key, value) in payload {
                if value is NSNull {
                    state.removeValue(forKey: key)
                } else {
                    state[key] = value
                }
            }
        } else {
            state = payload.filter { !($0.value is NSNull) }
        }
        let info = makeInfo()
        DispatchQueue.main.async { [weak self] in self?.onInfo?(info) }
    }

    private func number(_ key: String) -> Double? {
        (state[key] as? NSNumber)?.doubleValue
    }

    private func makeInfo() -> MediaInfo? {
        guard let bundleID = state["bundleIdentifier"] as? String,
              let title = state["title"] as? String else { return nil }

        var artwork: Data?
        if let text = state["artworkData"] as? String {
            if text != artworkText {
                artworkText = text
                artworkBytes = Data(base64Encoded: text, options: .ignoreUnknownCharacters)
            }
            artwork = artworkBytes
        } else {
            artworkText = ""
            artworkBytes = nil
        }

        let stamp = (number("timestampEpochMicros") ?? Date().timeIntervalSince1970 * 1_000_000) / 1_000_000
        let pid = (state["processIdentifier"] as? NSNumber).map { pid_t(truncatingIfNeeded: $0.intValue) }
        // A helper that can't be put down to an app (com.apple.WebKit.GPU with no app to name) is never media of its
        // own: nothing shows until macOS or Isola can say whose it is.
        guard let appID = (state["parentApplicationBundleIdentifier"] as? String) ?? app(for: bundleID, pid: pid),
              !ProcessOwner.isHelper(bundleID: appID, pid: nil) else { return nil }
        return MediaInfo(
            bundleID: appID,
            title: title,
            artist: (state["artist"] as? String) ?? "",
            isPlaying: (state["playing"] as? Bool) ?? false,
            duration: (number("durationMicros") ?? 0) / 1_000_000,
            elapsed: (number("elapsedTimeMicros") ?? 0) / 1_000_000,
            timestamp: Date(timeIntervalSince1970: stamp),
            rate: number("playbackRate") ?? 1,
            artworkData: artwork,
            source: bundleID,
            pid: pid
        )
    }

    /// The app a report is for. A web page reports through WebKit's helper (com.apple.WebKit.GPU), and macOS names
    /// the app it plays for in a later report, if at all: name it from the first one, so the player keeps one name.
    private func app(for bundle: String, pid: pid_t?) -> String? {
        let key = "\(bundle)|\(pid ?? 0)"
        if owner.key != key { owner = (key, ProcessOwner.appBundleID(bundleID: bundle, pid: pid)) }
        if let app = owner.app { return app }
        return ProcessOwner.isHelper(bundleID: bundle, pid: pid) ? nil : bundle
    }
}
