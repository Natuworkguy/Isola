import Foundation

/// A component is only present if macOS actually provided its percentage.
enum AirPodsPart: String, CaseIterable, Hashable {
    case left, right, earbuds, chargingCase

    var label: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .earbuds: return "Earbuds"
        case .chargingCase: return "Case"
        }
    }
}

struct AirPodsReading: Equatable {
    let name: String
    let address: String?
    let levels: [AirPodsPart: Int]

    var id: String { address ?? "name:" + name.lowercased() }
    var summary: String {
        AirPodsPart.allCases.compactMap { part in
            levels[part].map { "\(part.label) \($0)%" }
        }.joined(separator: " · ")
    }

    static func isAirPods(_ name: String) -> Bool {
        name.localizedCaseInsensitiveContains("AirPods") && !name.localizedCaseInsensitiveContains("AirPods Max")
    }

    /// Names are observed on the same Bluetooth device, never synthesized
    /// from an account name or borrowed from another set of earbuds.
    static func cleanName(_ value: String?) -> String? {
        guard let value, address(value) == nil else { return nil }
        let safe = value.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) &&
            !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value)
        }
        let title = String(String.UnicodeScalarView(safe)).trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : String(title.prefix(80))
    }

    static func preferredName(_ observedNames: String?...) -> String {
        let names = observedNames.compactMap(cleanName)
        // Product model strings describe hardware, not the user's name.
        // A custom device name may be completely unlike the model.
        let product = #"(?i)^airpods(?:\s*(?:pro|max|\d+|\(.*\)|with .*|generation.*|gen.*))*$"#
        return names.first { $0.range(of: product, options: .regularExpression) == nil } ?? "AirPods"
    }

    static func address(_ value: String?) -> String? {
        guard let value else { return nil }
        let raw = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.allSatisfy({ "0123456789abcdef:-".contains($0) }) else { return nil }
        let cleaned = raw.filter { "0123456789abcdef".contains($0) }
        guard cleaned.count == 12, cleaned != "000000000000" else { return nil }
        return cleaned
    }

    /// System Information sometimes omits a sleeping bud or case. Unknown,
    /// malformed and out-of-range values stay unknown, not empty or full.
    static func percentage(_ value: Any?) -> Int? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.dropLast().trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix("%"), !digits.isEmpty, digits.allSatisfy({ "0123456789".contains($0) }),
              let number = Int(digits),
              (0...100).contains(number) else { return nil }
        return number
    }

    static func fromProfile(name: String, info: [String: Any], bluetoothName: String? = nil) -> AirPodsReading? {
        guard !name.localizedCaseInsensitiveContains("AirPods Max"),
              bluetoothName?.localizedCaseInsensitiveContains("AirPods Max") != true,
              isAirPods(name) || bluetoothName.map(isAirPods) == true else { return nil }
        var levels: [AirPodsPart: Int] = [:]
        levels[.left] = percentage(info["device_batteryLevelLeft"])
        levels[.right] = percentage(info["device_batteryLevelRight"])
        levels[.chargingCase] = percentage(info["device_batteryLevelCase"])
        // Don't invent a missing left/right value from an aggregate.
        if levels[.left] == nil && levels[.right] == nil {
            levels[.earbuds] = percentage(info["device_batteryLevelMain"]) ?? percentage(info["device_batteryLevel"])
        }
        return AirPodsReading(name: preferredName(bluetoothName, name), address: address(info["device_address"] as? String), levels: levels)
    }
}

enum AirPodsChargeNotice: Equatable {
    case low([AirPodsPart])
    case ready
}

/// Per-device and per-component hysteresis. Missing readings do not clear
/// warnings; only a measured recovery does. Both buds must have been observed
/// together with at least one below the readiness threshold, then reported above it after a rise.
struct AirPodsChargeLogic {
    private struct History {
        var low: Set<AirPodsPart> = []
        var readyArmed = false
        var lastSeen: Date
    }
    private var histories: [String: History] = [:]

    mutating func observe(_ reading: AirPodsReading, now: Date = Date()) -> [AirPodsChargeNotice] {
        // Don't let an ancient observation of a similarly named device
        // manufacture a "ready" event after a long absence.
        histories = histories.filter { now.timeIntervalSince($0.value.lastSeen) <= 48 * 3600 }
        var history = histories[reading.id] ?? History(lastSeen: now)
        history.lastSeen = now
        var notices: [AirPodsChargeNotice] = []
        var newlyLow: [AirPodsPart] = []
        for part in AirPodsPart.allCases {
            guard let level = reading.levels[part] else { continue }
            if level <= 15 {
                if !history.low.contains(part) {
                    history.low.insert(part)
                    newlyLow.append(part)
                }
            } else if level >= 30 {
                history.low.remove(part)
            }
        }
        if !newlyLow.isEmpty { notices.append(.low(newlyLow)) }
        if let left = reading.levels[.left], let right = reading.levels[.right] {
            let minimum = min(left, right)
            if minimum <= 70 { history.readyArmed = true }
            if minimum >= 80 && history.readyArmed {
                history.readyArmed = false
                notices.append(.ready)
            }
        }
        histories[reading.id] = history
        return notices
    }
}

struct AirPodsAudioRoute: Equatable {
    let name: String
    let isBluetooth: Bool
    var identifiedAirPods = false
    var isAirPods: Bool { isBluetooth && (identifiedAirPods || AirPodsReading.isAirPods(name)) }
}

/// A route change is a local observation, not proof of a handoff to an
/// iPhone, iPad, Watch or any other remote destination.
struct AirPodsRouteLogic {
    private(set) var last: AirPodsAudioRoute?

    mutating func observe(_ route: AirPodsAudioRoute?) -> (from: String, to: String)? {
        // Transient Core Audio query errors mean unknown, not disconnected.
        guard let route else { return nil }
        defer { last = route }
        guard let old = last, old.isAirPods,
              old.name.caseInsensitiveCompare(route.name) != .orderedSame else { return nil }
        return (old.name, route.name)
    }
}
