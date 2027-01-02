import Foundation

func check(_ condition: @autoclosure () -> Bool, _ failure: String) {
    guard condition() else { fatalError(failure) }
}

var logic = BluetoothArrivalLogic()
let a = "a", b = "b"
check(logic.observe([a: true, b: false], now: 0).isEmpty, "Initial connected devices are silent")
for t in stride(from: 3, through: 3600, by: 3) {
    check(logic.observe([a: true, b: false], now: Double(t)).isEmpty, "Unchanged connection never repeats")
}
check(logic.observe([a: true, b: true], now: 3603).isEmpty, "Arrival must settle")
check(logic.observe([a: true, b: true], now: 3606) == [b], "Real newly connected device announces once")
check(logic.observe([a: true, b: false], now: 3609).isEmpty, "Disconnect is silent")
check(logic.observe([a: true, b: true], now: 3612).isEmpty, "Brief profile renegotiation is silent")
check(logic.observe([a: true], now: 3615).isEmpty, "Missing entry is not a disconnect")
check(logic.observe([a: true, b: true], now: 3618).isEmpty, "Returning entry remains latched")
for t in stride(from: 3621, through: 3660, by: 3) {
    check(logic.observe([a: true, b: false], now: Double(t)).isEmpty, "Sustained disconnection rearms without a banner")
}
check(logic.observe([a: true, b: true], now: 3663).isEmpty, "Reconnect must settle")
check(logic.observe([a: true, b: true], now: 3666) == [b], "Real reconnect after sustained disconnect announces")
check(logic.observe([a: true, b: true], now: 3669).isEmpty, "No duplicate")
check(logic.observe(nil, now: 3672).isEmpty, "Unavailable Bluetooth is not disconnect")
check(logic.observe([a: true, b: true], now: 3675).isEmpty, "Recovery quietly seeds")
check(logic.observe([a: false, b: true], now: 7200).isEmpty, "Sleep/wake seeds silently")
check(logic.observe([a: true, b: true], now: 7203).isEmpty, "Wake connection must settle")
check(logic.observe([a: true, b: true], now: 7206).isEmpty, "Wake renegotiation remains silent")
check(logic.observe([a: true, b: true], now: 7209).isEmpty, "Wake grace seeds without banners")
check(logic.observe([a: true, b: true], now: 7212).isEmpty, "No late wake announcement")
var newPair = BluetoothArrivalLogic()
check(newPair.observe([:], now: 0).isEmpty, "No devices")
for t in [3.0, 6.0, 9.0] {
    check(newPair.observe([:], now: t).isEmpty, "Startup grace")
}
check(newPair.observe([a: true], now: 12).isEmpty, "Newly paired arrival settling")
check(newPair.observe([a: true], now: 15) == [a], "New paired device announces")
for t in stride(from: 18, through: 30, by: 3) {
    check(newPair.observe([a: false], now: Double(t)).isEmpty, "Rearm after absence")
}
check(newPair.observe([a: true], now: 33).isEmpty, "Settling")
check(newPair.observe([a: true], now: 36).isEmpty, "Cooldown prevents repetitive churn")
check(newPair.observe([a: true], now: 39).isEmpty, "No deferred banner once cooldown ends")
check(!BluetoothArrivalLogic.isUserFacing(name: "Bluetooth device", major: 4, knownAccessory: false), "Unnamed Bluetooth link")
check(!BluetoothArrivalLogic.isUserFacing(name: "Unknown Accessory", major: 0, knownAccessory: false), "Unclassified background link")
check(!BluetoothArrivalLogic.isUserFacing(name: "Nathan's Watch", major: 7, knownAccessory: true), "Continuity watch")
check(!BluetoothArrivalLogic.isUserFacing(name: "Phone", major: 2, knownAccessory: false), "Phone")
check(BluetoothArrivalLogic.isUserFacing(name: "Nathan's AirPods", major: 4, knownAccessory: false), "Audio accessory")
check(BluetoothArrivalLogic.isUserFacing(name: "Magic Keyboard", major: 5, knownAccessory: false), "Input accessory")
check(BluetoothArrivalLogic.isUserFacing(name: "My custom buds", major: 0, knownAccessory: true), "Identified BLE accessory")
print("Bluetooth arrival state tests passed")
