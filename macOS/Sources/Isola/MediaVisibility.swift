import Foundation

/// A user-owned exclusion for an app, not a mute or a system playback setting.
struct HiddenMediaApp: Codable, Identifiable, Equatable {
    let id: String
    let name: String
}

enum MediaVisibility {
    // Portal Labs' App Store record 1436994560 identifies app.portal.ios.v1.
    // Match its vendor namespace (including Mac/Catalyst and app helper
    // variants) rather than accidentally hiding unrelated apps named Portal.
    static let portal = HiddenMediaApp(id: "app.portal", name: "Portal")
    static let defaults = [portal]

    static func canonical(_ bundleID: String) -> String {
        let id = bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if id == "app.portal" || id.hasPrefix("app.portal.") ||
            id == "maccatalyst.app.portal" || id.hasPrefix("maccatalyst.app.portal.") {
            return portal.id
        }
        return id
    }

    static func isHidden(_ bundleID: String, from exclusions: [HiddenMediaApp]) -> Bool {
        let id = canonical(bundleID)
        guard !id.isEmpty else { return false }
        return exclusions.contains { rule in
            let key = canonical(rule.id)
            return !key.isEmpty && (id == key || id.hasPrefix(key + "."))
        }
    }

    static func adding(_ bundleID: String, name: String, to exclusions: [HiddenMediaApp]) -> [HiddenMediaApp] {
        let id = canonical(bundleID)
        guard !id.isEmpty, !isHidden(id, from: exclusions) else { return exclusions }
        let row = id == portal.id ? portal : HiddenMediaApp(id: id, name: name.isEmpty ? bundleID : name)
        return sorted(exclusions + [row])
    }

    static func removing(_ bundleID: String, from exclusions: [HiddenMediaApp]) -> [HiddenMediaApp] {
        exclusions.filter { canonical($0.id) != canonical(bundleID) }
    }

    static func decode(_ saved: String?) -> [HiddenMediaApp] {
        guard let saved, let data = saved.data(using: .utf8),
              let rows = try? JSONDecoder().decode([HiddenMediaApp].self, from: data) else { return defaults }
        // An explicitly empty list is a preference: never silently put Portal back.
        return rows.reduce(into: [HiddenMediaApp]()) { list, row in list = adding(row.id, name: row.name, to: list) }
    }

    static func encode(_ list: [HiddenMediaApp]) -> String {
        let data = (try? JSONEncoder().encode(sorted(list))) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    private static func sorted(_ rows: [HiddenMediaApp]) -> [HiddenMediaApp] {
        rows.sorted { a, b in
            let order = a.name.localizedCaseInsensitiveCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
    }
}
