import Foundation

let defaults = MediaVisibility.decode(nil)
precondition(defaults == [MediaVisibility.portal])
for id in ["app.portal.ios.v1", "APP.PORTAL.MAC", "maccatalyst.app.portal.ios.v1", "app.portal.ios.v1.helper"] {
    precondition(MediaVisibility.isHidden(id, from: defaults))
}
for id in ["com.example.portal", "app.portals", "", "com.apple.Music"] {
    precondition(!MediaVisibility.isHidden(id, from: defaults))
}
let musicHidden = MediaVisibility.adding("com.apple.Music", name: "Music", to: defaults)
precondition(MediaVisibility.isHidden("com.apple.music.helper", from: musicHidden))
precondition(!MediaVisibility.isHidden("com.apple.music2", from: musicHidden))
precondition(MediaVisibility.decode(MediaVisibility.encode(musicHidden)) == musicHidden)
precondition(MediaVisibility.adding("app.portal.ios.v1", name: "Portal", to: musicHidden) == musicHidden)
let empty = MediaVisibility.removing("app.portal.ios.v1", from: defaults)
precondition(empty.isEmpty && MediaVisibility.decode(MediaVisibility.encode(empty)).isEmpty)
let linked = MediaVisibility.adding("link:flash", name: "Flash", to: empty)
precondition(MediaVisibility.isHidden("link:flash", from: linked))
precondition(!MediaVisibility.isHidden("link:flashbot", from: linked))
print("Media visibility rules passed")
