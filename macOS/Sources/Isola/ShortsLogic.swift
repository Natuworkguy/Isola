import Foundation

enum ShortsDirection: String {
    case next, previous
    var title: String { self == .next ? "Next Short in Isola" : "Previous Short in Isola" }
    var link: String { "isola://shorts/\(rawValue)" }
    var key: UInt16 { self == .next ? 125 : 126 }  // down / up
}

/// Do not mistake a search, normal video, music page or similarly named host for the Shorts player.
enum ShortsAddress {
    static func isShort(_ address: String) -> Bool {
        guard let url = URLComponents(string: address), url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), ["youtube.com", "www.youtube.com", "m.youtube.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return false }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true)
        return parts.count == 2 && parts[0] == "shorts" && !parts[1].isEmpty && parts[1].count <= 64 &&
            parts[1].utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) ||
                (97...122).contains($0) || $0 == 45 || $0 == 95 }
    }

    static func shortcut(_ url: URL) -> ShortsDirection? {
        guard url.scheme?.lowercased() == "isola", url.host?.lowercased() == "shorts",
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil else { return nil }
        return [ShortsDirection.next, .previous].first { url.path == "/" + $0.rawValue }
    }
}

/// A deliberate nod: neutral -> tilt past the threshold -> return to neutral.
/// Holding your head down, shaking/rolling, long movements and missing samples do nothing.
struct ShortsNod {
    private var armed = false
    private var candidate: (direction: ShortsDirection, time: TimeInterval)?
    private var previous: TimeInterval?
    private var cooledUntil: TimeInterval = 0

    mutating func reset() { self = ShortsNod() }

    mutating func sample(pitch: Double, roll: Double, yaw: Double, time: TimeInterval) -> ShortsDirection? {
        guard pitch.isFinite, roll.isFinite, yaw.isFinite, time.isFinite else { reset(); return nil }
        if let previous, time <= previous || time - previous > 0.30 { armed = false; candidate = nil }
        previous = time
        guard abs(roll) < 22, abs(yaw) < 27 else { armed = false; candidate = nil; return nil }
        if time < cooledUntil { armed = false; candidate = nil; return nil }
        if abs(pitch) < 7 {
            defer { candidate = nil; armed = true }
            if let candidate, time - candidate.time >= 0.10, time - candidate.time <= 0.85 {
                cooledUntil = time + 0.70
                return candidate.direction
            }
            return nil
        }
        if let candidate {
            if time - candidate.time > 0.85 ||
                (candidate.direction == .next && pitch > 7) || (candidate.direction == .previous && pitch < -7) {
                self.candidate = nil; armed = false
            }
        } else if armed && abs(pitch) >= 18 && abs(pitch) < 60 {
            candidate = (pitch < 0 ? .next : .previous, time)
            armed = false
        }
        return nil
    }
}

/// Volume swipes are inferred from Apple's reported output volume, not a raw touch signal.
/// The direction is based on the net change, after coalescing duplicate channel updates.
enum ShortsVolumeGesture {
    static func direction(from old: Double, to new: Double) -> ShortsDirection? {
        guard old.isFinite, new.isFinite, (0...1).contains(old), (0...1).contains(new),
              abs(new - old) >= 0.015 else { return nil }
        return new > old ? .next : .previous
    }
}
