import AppKit
import IOKit.hid
import SwiftUI

/// Passive HID inventory only: never seize the receiver or change Steam's mappings.
final class SteamDevices {
    private var timer: Timer?
    private var devices: [String: String] = [:]

    func start() {
        devices = names()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    static func preview() {
        let inventory = SteamDevices()
        let names = inventory.names()
        if let name = names.values.sorted().first {
            inventory.announce(name, connected: true)
        } else {
            var banner = IslandBanner(symbol: "gamecontroller.fill", tint: .cyan,
                title: "Steam Controller", subtitle: "Animation preview · No Valve controller detected")
            banner.controller = true
            banner.steamController = true
            AppState.shared.showBanner(banner, for: 6)
        }
    }

    private func names() -> [String: String] {
        // A fresh, unopened manager enumerates without claiming input or relying on cached hotplug state.
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: 0x28de] as CFDictionary)
        let all = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        var result = receivers()
        for device in all {
            guard let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String,
                  name.localizedCaseInsensitiveContains("steam controller"),
                  !name.localizedCaseInsensitiveContains("puck") else { continue }
            // All interfaces on a puck share its USB location; separate pucks do not.
            let location = IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? NSNumber
            let serial = IOHIDDeviceGetProperty(device, kIOHIDSerialNumberKey as CFString) as? String
            var registryID: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &registryID)
            let identity = location.map { "usb:\($0.uint32Value)" }
                ?? serial.flatMap { $0.isEmpty ? nil : "serial:\($0)" }
                ?? "registry:\(registryID)"
            result[identity] = name
        }
        return result
    }

    /// USB device presence is independent of the controller's dynamic HID interfaces.
    /// Turning a wireless controller off must not announce that its receiver was unplugged.
    private func receivers() -> [String: String] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var result: [String: String] = [:]
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> NSNumber? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? NSNumber
            }
            guard property("idVendor")?.intValue == 0x28de,
                  let product = property("idProduct")?.intValue,
                  [0x1304, 0x1305].contains(product) else { continue }
            let location = property("locationID")?.uint32Value
            var registryID: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(service, &registryID)
            let id = location.map { "usb:\($0)" } ?? "registry:\(registryID)"
            result[id] = "Steam Controller Puck"
        }
        return result
    }

    private func poll() {
        let current = names()
        defer { devices = current }
        guard UserDefaults.standard.bool(forKey: Prefs.liveHeadphones) else { return }
        for (id, name) in current where devices[id] == nil { announce(name, connected: true) }
        for (id, name) in devices where current[id] == nil { announce(name, connected: false) }
    }

    private func announce(_ name: String, connected: Bool) {
        let puck = name.localizedCaseInsensitiveContains("puck")
        var banner = IslandBanner(symbol: "gamecontroller.fill", tint: connected ? .cyan : .gray,
            title: name, subtitle: connected
                ? (puck ? "Receiver connected · Power on your controller" : "Connected · Ready to play")
                : (puck ? "Receiver disconnected" : "Disconnected"))
        banner.controller = true
        banner.steamController = true
        if connected {
            banner.action = BannerAction(title: "Steam", symbol: "arrow.up.forward.app") {
                NSWorkspace.shared.open(URL(string: "steam://open/main")!)
            }
        }
        AppState.shared.showBanner(banner, for: 6)
    }

    deinit { timer?.invalidate() }
}
