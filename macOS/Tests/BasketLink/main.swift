import AppKit
import UniformTypeIdentifiers

func expect(_ value: @autoclosure () -> Bool, _ description: String) {
    if !value() { fatalError(description) }
}

expect(BasketDragKind.detect(hasFreshDrag: false, hasFiles: true, hasURLs: true) == nil, "Ignore stale drag")
expect(BasketDragKind.detect(hasFreshDrag: true, hasFiles: false, hasURLs: true) == .links, "Link opens Basket")
expect(BasketDragKind.detect(hasFreshDrag: true, hasFiles: true, hasURLs: true) == .files, "Keep file actions")
expect(BasketDragKind.detect(hasFreshDrag: true, hasFiles: false, hasURLs: false) == nil, "Ignore non-URLs")

let link = URL(string: "https://example.com/path?a=1#section")!
let other = URL(string: "http://example.org/")!
let file = URL(fileURLWithPath: "/tmp/file")
let bad = URL(string: "isola://shorts/next")!
expect(BasketLink.uniqueWebURLs([link, file, other, link, bad]) == [link, other], "Only distinct web links")
expect(!BasketLink.isWeb(URL(string: "https:missing-host")!), "Reject missing host")
expect(!BasketLink.isWeb(URL(string: "javascript:alert(1)")!), "Reject scripts")

let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
board.clearContents()
expect(board.writeObjects([link as NSURL]), "Write web URL")
expect(BasketDragKind.detect(board, hasFreshDrag: true) == .links, "Recognize linked drag pasteboard")
expect(BasketDragKind.detect(board, hasFreshDrag: false) == nil, "Old drag cannot reopen")
board.clearContents()
expect(board.writeObjects([file as NSURL]), "Write file URL")
expect(BasketDragKind.detect(board, hasFreshDrag: true) == .files, "Recognize file drag pasteboard")
board.clearContents()
board.setString("ordinary text", forType: .string)
expect(BasketDragKind.detect(board, hasFreshDrag: true) == nil, "Text does not open menu")

let provider = NSItemProvider()
provider.registerDataRepresentation(forTypeIdentifier: UTType.url.identifier, visibility: .all) { completion in
    completion(link.dataRepresentation, nil)
    return nil
}
var loaded: [URL]?
expect(BasketLink.load([provider]) { loaded = $0 }, "Accept URL provider")
let deadline = Date().addingTimeInterval(5)
while loaded == nil && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
}
expect(loaded == [link], "Load the dragged link exactly")
expect(!BasketLink.load([]) { _ in fatalError("Unexpected completion") }, "Reject empty provider list")
print("Basket link tests passed")
