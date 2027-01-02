import Foundation

/// Only announce a stable transition of a named, paired device. Connection
/// callbacks alone are not evidence of a new arrival (profile renegotiation,
/// Continuity traffic, sleep/wake and repeated notifications).
struct BluetoothArrivalLogic {
    private struct State {
        var latched: Bool
        var connectedSince: TimeInterval?
        var disconnectedSince: TimeInterval?
        var lastAnnouncement: TimeInterval?
    }
    private var devices: [String: State] = [:]
    private var lastSample: TimeInterval?
    private var quietUntil: TimeInterval = 0

    static func isUserFacing(name: String, major: Int, knownAccessory: Bool) -> Bool {
        let lower = name.lowercased()
        guard !lower.isEmpty, lower != "bluetooth device",
              major != 0x07, major != 0x02,
              !lower.contains("watch"), !lower.contains("iphone"), !lower.contains("ipad") else { return false }
        // Exclude unclassified background links, unless macOS has actually
        // identified a supported battery accessory or this is recognizable audio.
        return [0x04, 0x05, 0x06, 0x08].contains(major) || knownAccessory ||
            lower.contains("airpods") || lower.contains("headphone") || lower.contains("keyboard") ||
            lower.contains("mouse") || lower.contains("trackpad") || lower.contains("controller")
    }
    private let settle: TimeInterval = 3
    private let rearm: TimeInterval = 12
    private let cooldown: TimeInterval = 45
    private let maximumGap: TimeInterval = 10

    /// No observation (e.g. Bluetooth unavailable) is not disconnection.
    /// After startup, sleep or a failed query, seed silently again.
    mutating func observe(_ connected: [String: Bool]?, now: TimeInterval) -> [String] {
        guard let connected else {
            lastSample = nil
            return []
        }
        guard let previous = lastSample, now >= previous, now - previous <= maximumGap else {
            devices = connected.mapValues { State(latched: $0) }
            lastSample = now
            quietUntil = now + 9
            return []
        }
        lastSample = now
        if now <= quietUntil {
            devices = connected.mapValues { State(latched: $0) }
            return []
        }
        // Missing paired devices are unknown, not a confirmed disconnect.
        for id in Array(devices.keys) where connected[id] == nil {
            devices[id]?.connectedSince = nil
            devices[id]?.disconnectedSince = nil
        }

        var arrivals: [String] = []
        for (id, isConnected) in connected.sorted(by: { $0.key < $1.key }) {
            var state = devices[id] ?? State(latched: false)
            if isConnected {
                state.disconnectedSince = nil
                if !state.latched {
                    if state.connectedSince == nil { state.connectedSince = now }
                    if let since = state.connectedSince, now - since >= settle {
                        state.latched = true
                        state.connectedSince = nil
                        if state.lastAnnouncement.map({ now - $0 >= cooldown }) ?? true {
                            arrivals.append(id)
                            state.lastAnnouncement = now
                        }
                    }
                }
            } else {
                state.connectedSince = nil
                if state.latched {
                    if state.disconnectedSince == nil { state.disconnectedSince = now }
                    if let since = state.disconnectedSince, now - since >= rearm {
                        state.latched = false
                    }
                }
            }
            devices[id] = state
        }
        return arrivals
    }
}
