import Foundation

func check(_ condition: @autoclosure () -> Bool, _ failure: String) {
    guard condition() else { fatalError(failure) }
}

let name = "Nathan's AirPods"
let addr = "AA-BB-CC-DD-EE-01"
let now = Date(timeIntervalSince1970: 10_000)
func reading(_ levels: [AirPodsPart: Int], address: String? = "aabbccddee01") -> AirPodsReading {
    AirPodsReading(name: name, address: address, levels: levels)
}

for (input, expected) in [("0%", 0), ("15%", 15), ("80%", 80), (" 100% ", 100)] {
    check(AirPodsReading.percentage(input) == expected, "Explicit valid percentage")
}
for invalid in ["-1%", "101%", "65535%", "", "Unknown", "Not connected", "15", "5% bad", "0x10%", "+10%"] {
    check(AirPodsReading.percentage(invalid) == nil, "Invalid / missing values must be unknown: \(invalid)")
}
check(AirPodsReading.percentage(nil) == nil, "Missing stays missing")
check(AirPodsReading.address(addr) == "aabbccddee01", "Normalize official address formatting")
check(AirPodsReading.address("not-a-mac") == nil, "Reject invalid address")
check(AirPodsReading.address("00:00:00:00:00:00") == nil, "Anonymous address is unknown")

check(AirPodsReading.preferredName("AirPods 5 (wireless charging)", "Nathan's AirPods") == "Nathan's AirPods", "Actual observed name wins over model")
check(AirPodsReading.preferredName("Studio buds", "AirPods 5 (wireless charging)") == "Studio buds", "Nickname need not contain product name")
check(AirPodsReading.preferredName("AirPods 5 (wireless charging)") == "AirPods", "Generic fallback omits model suffix")
check(AirPodsReading.preferredName(nil, " ", "AA-BB-CC-DD-EE-01") == "AirPods", "Never display address as name")
check(AirPodsReading.preferredName("Name\nHere") == "NameHere", "Strip control characters")
check(AirPodsReading.fromProfile(name: "AirPods 5 (wireless charging)", info: ["device_address": addr], bluetoothName: "Nathan's AirPods")?.name == "Nathan's AirPods", "Same-address Bluetooth alias wins")
check(AirPodsReading.fromProfile(name: "Nathan's AirPods", info: ["device_address": addr], bluetoothName: "AirPods 5 (wireless charging)")?.name == "Nathan's AirPods", "System profile alias wins over hardware label")

let partial = AirPodsReading.fromProfile(name: name, info: [
    "device_address": addr, "device_batteryLevelLeft": "93%", "device_batteryLevelMain": "100%",
    "device_batteryLevelRight": "Unknown", "device_batteryLevelCase": "7%"
])!
check(partial.levels == [.left: 93, .chargingCase: 7], "Do not fill missing bud from the aggregate")
check(partial.summary == "Left 93% · Case 7%", "Only reported components, with labels")
check(partial.id == "aabbccddee01", "Use normalized address identity")
let box = AirPodsReading.fromProfile(name: name, info: ["device_batteryLevelCase":"10%"])!
check(box.levels == [.chargingCase: 10], "Case-only is still valuable data")
let aggregate = AirPodsReading.fromProfile(name: name, info: ["device_batteryLevelMain":"60%"])!
check(aggregate.levels == [.earbuds: 60], "Aggregate may be shown, never invented per bud")
check(AirPodsReading.fromProfile(name: name, info: [:])?.levels.isEmpty == true, "Unknown case and buds")
check(AirPodsReading.fromProfile(name: "Keyboard", info: ["device_batteryLevelMain":"90%"]) == nil, "Leave unrelated devices alone")
check(AirPodsReading.fromProfile(name: "AirPods Max", info: ["device_batteryLevelMain":"90%"]) == nil, "Do not show in-ear/case UI for over-ear model")

var low = AirPodsChargeLogic()
check(low.observe(reading([:]), now: now).isEmpty, "Unknown is not a warning")
check(low.observe(reading([.left: 12, .right: 94, .chargingCase: 9]), now: now) == [.low([.left, .chargingCase])], "Warn for each truly low component")
check(low.observe(reading([.left: 15, .right: 94, .chargingCase: 7]), now: now).isEmpty, "Deduplicate repeated lows")
check(low.observe(reading([.right: 14]), now: now) == [.low([.right])], "A separately low bud is news")
check(low.observe(reading([.left: 14, .chargingCase: 7]), now: now).isEmpty, "Missing data did not reset warnings")
check(low.observe(reading([.left: 18, .chargingCase: 30]), now: now).isEmpty, "Hysteresis recovery does not notify")
check(low.observe(reading([.left: 10, .chargingCase: 15]), now: now) == [.low([.chargingCase])], "Rearm case only after measured recovery")
check(low.observe(reading([.left: 29]), now: now).isEmpty, "Below rearm threshold")
check(low.observe(reading([.left: 15]), now: now).isEmpty, "Avoid bounce around threshold")
check(low.observe(reading([.left: 30]), now: now).isEmpty, "At recovery threshold")
check(low.observe(reading([.left: 15]), now: now) == [.low([.left])], "Repeat after genuine recovery")
check(low.observe(reading([.left: 10], address: "aabbccddee02"), now: now) == [.low([.left])], "Independent hardware identity")
check(low.observe(reading([.left: 0], address: "aabbccddee03"), now: now) == [.low([.left])], "Explicit reported zero is low")

var ready = AirPodsChargeLogic()
check(ready.observe(reading([.left: 98, .right: 100]), now: now).isEmpty, "No ready startup spam")
check(ready.observe(reading([.left: 60, .right: 77]), now: now).isEmpty, "A genuinely lower measurement arms readiness")
check(ready.observe(reading([.left: 90]), now: now).isEmpty, "One bud alone cannot be reported ready")
check(ready.observe(reading([.left: 95, .right: 79]), now: now).isEmpty, "Both buds must be >=80")
check(ready.observe(reading([.left: 95, .right: 80]), now: now) == [.ready], "Both now ready")
check(ready.observe(reading([.left: 96, .right: 79]), now: now).isEmpty, "No rapid readiness rearm")
check(ready.observe(reading([.left: 98, .right: 81]), now: now).isEmpty, "Deduplicate readiness")
check(ready.observe(reading([.left: 69, .right: 100]), now: now).isEmpty, "Rearm after real lower measurement")
check(ready.observe(reading([.left: 91, .right: 100]), now: now) == [.ready], "Ready after another cycle")
var incomplete = AirPodsChargeLogic()
check(incomplete.observe(reading([.earbuds: 50]), now: now).isEmpty, "Aggregate cannot arm both buds")
check(incomplete.observe(reading([.left: 100, .right: 100]), now: now).isEmpty, "First full pair with unknown history")
check(incomplete.observe(reading([.left: 60, .right: 80]), now: now).isEmpty, "Arm")
check(incomplete.observe(reading([.left: 100, .right: 100]), now: now.addingTimeInterval(49 * 3600)).isEmpty, "Old charge data expires")

var routes = AirPodsRouteLogic()
let speakers = AirPodsAudioRoute(name: "Mac Speakers", isBluetooth: false)
let pods = AirPodsAudioRoute(name: name, isBluetooth: true)
let duo = AirPodsAudioRoute(name: "Other AirPods", isBluetooth: true)
check(routes.observe(speakers) == nil, "No initial route event")
check(routes.observe(pods) == nil, "Connection banner handles joining")
check(routes.observe(nil) == nil, "Failed queries are not handoff")
check(routes.observe(pods) == nil, "Profile/route unchanged")
let handoff = routes.observe(speakers)
check(handoff?.from == name && handoff?.to == "Mac Speakers", "Only the current local route is known")
check(routes.observe(speakers) == nil, "No duplicate")
check(routes.observe(pods) == nil, "Rejoin")
check(routes.observe(duo)?.to == duo.name, "Known changed local route to another AirPods")
check(!AirPodsAudioRoute(name: "AirPods", isBluetooth: false).isAirPods, "Name alone is not Bluetooth route proof")
print("AirPods parsing, charge hysteresis, readiness, identity and local-route tests passed")

check(AirPodsAudioRoute(name: "Studio buds", isBluetooth: true, identifiedAirPods: true).isAirPods, "An observed AirPods alias is recognized as such")
