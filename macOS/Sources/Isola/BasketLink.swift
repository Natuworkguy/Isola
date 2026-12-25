import AppKit
import UniformTypeIdentifiers

/// A link shake uses the same Basket as a file shake, but offers actions for web addresses.
enum BasketDragKind: Equatable {
    case files, links

    static func detect(hasFreshDrag: Bool, hasFiles: Bool, hasURLs: Bool) -> Self? {
        guard hasFreshDrag else { return nil }
        if hasFiles { return .files }  // File URLs are also URLs; keep the original file action set.
        return hasURLs ? .links : nil
    }

    static func detect(_ pasteboard: NSPasteboard, hasFreshDrag: Bool) -> Self? {
        guard hasFreshDrag else { return nil }
        let files = pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        let urls = !files && pasteboard.canReadObject(forClasses: [NSURL.self], options: [:])
        return detect(hasFreshDrag: hasFreshDrag, hasFiles: files, hasURLs: urls)
    }
}

enum BasketLink {
    /// Do not treat file, script or app deep-link URLs as web links.
    static func isWeb(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    static func uniqueWebURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<URL>()
        return urls.filter { isWeb($0) && seen.insert($0).inserted }
    }

    /// Loads only what was actually dropped, never the current page or the clipboard.
    static func load(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) -> Bool {
        let links = providers.filter {
            !$0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) &&
            $0.hasItemConformingToTypeIdentifier(UTType.url.identifier)
        }
        guard !links.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var loaded = [Int: URL]()
        for (index, provider) in links.enumerated() {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                let url: URL?
                if let direct = item as? URL { url = direct }
                else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else if let string = item as? String { url = URL(string: string) }
                else { url = nil }
                if let url, BasketLink.isWeb(url) {
                    lock.lock()
                    loaded[index] = url
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            completion(BasketLink.uniqueWebURLs(loaded.keys.sorted().compactMap { loaded[$0] }))
        }
        return true
    }

}
