import Foundation

func expect(_ value: @autoclosure () -> Bool, _ description: String) {
    if !value() { fatalError(description) }
}

for address in ["https://www.youtube.com/shorts/abc123_4567", "https://youtube.com/shorts/abc123?feature=share",
                "https://m.youtube.com/shorts/a", "https://www.youtube.com:443/shorts/a"] {
    expect(ShortsAddress.isShort(address), "Valid Short: \(address)")
}
for address in ["https://youtube.com/watch?v=x", "https://youtube.com/shorts", "https://music.youtube.com/shorts/x",
                "https://youtube.com.evil.test/shorts/x", "https://evil.test/shorts/x",
                "http://www.youtube.com/shorts/x", "https://a@youtube.com/shorts/x",
                "https://youtube.com:8080/shorts/x", "https://youtube.com/shorts/x/y",
                "https://youtube.com/shorts/%3F", "https://youtube.com/shorts/.."] {
    expect(!ShortsAddress.isShort(address), "Reject: \(address)")
}
expect(ShortsAddress.shortcut(URL(string: "isola://shorts/next")!) == .next, "Next shortcut")
expect(ShortsAddress.shortcut(URL(string: "isola://shorts/previous")!) == .previous, "Previous shortcut")
for address in ["isola://shorts/delete", "isola://shorts/next?foo=bar", "isola://shorts/next#x",
                "https://shorts/next", "isola://user@shorts/next"] {
    expect(ShortsAddress.shortcut(URL(string: address)!) == nil, "Reject shortcut: \(address)")
}
var nod = ShortsNod()
func move(_ pitch: Double, _ time: Double, roll: Double = 0, yaw: Double = 0) -> ShortsDirection? {
    nod.sample(pitch: pitch, roll: roll, yaw: yaw, time: time)
}
expect(move(0, 1) == nil, "Neutral")
expect(move(-20, 1.1) == nil, "Down alone does nothing")
expect(move(-19, 1.2) == nil, "Still down does nothing")
expect(move(0, 1.35) == .next, "Down then back next")
expect(move(20, 1.45) == nil, "Cooldown")
expect(move(0, 2.2) == nil, "Rearm")
expect(move(22, 2.3) == nil, "Up alone does nothing")
expect(move(0, 2.5) == .previous, "Up then back previous")
nod.reset()
expect(move(0, 4) == nil, "Neutral")
expect(move(-22, 4.1, yaw: 40) == nil, "Reject shake")
expect(move(0, 4.2) == nil, "Reject shake return")
expect(move(-22, 4.3, roll: 30) == nil, "Reject side tilt")
expect(move(0, 4.45) == nil, "Reject tilt return")
expect(move(-24, 4.58) == nil, "Start hold")
for time in stride(from: 4.7, through: 5.65, by: 0.15) {
    expect(move(-24, time) == nil, "Hold never repeats")
}
expect(move(0, 5.8) == nil, "Slow return rejected")
expect(move(-23, 5.9) == nil, "Candidate")
expect(move(0, 6.4) == nil, "Gap rejected")
expect(move(-23, 6.5) == nil, "Candidate after gap")
expect(move(.nan, 6.6) == nil, "Invalid sensor sample")
expect(move(0, 6.7) == nil, "Invalid sample clears")
expect(ShortsVolumeGesture.direction(from: 0.5, to: 0.56) == .next, "Swipe up")
expect(ShortsVolumeGesture.direction(from: 0.5, to: 0.44) == .previous, "Swipe down")
expect(ShortsVolumeGesture.direction(from: 0.5, to: 0.505) == nil, "Ignore noise")
expect(ShortsVolumeGesture.direction(from: 1, to: 1) == nil, "No movement")
expect(ShortsVolumeGesture.direction(from: 0.5, to: .infinity) == nil, "Reject invalid value")
print("Shorts logic tests passed")
