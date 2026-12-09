import Foundation
import IOKit.hid

/// Triton/Proteus Steam controllers expose vendor HID motors, not GameController haptics.
/// Protocol layout: SDL's steam/controller_structs.h and SDL_hidapi_steam_triton.c.
/// Opens shared, never changes mappings, lizard mode, firmware, or input ownership.
/// All callbacks and motor timers run on the main run loop.
final class SteamControllerRumble {
    private final class Endpoint {
        let device: IOHIDDevice
        var lastInput = Date.distantPast
        var batteryAt = Date.distantPast
        var chargeState: UInt8?
        var speed: UInt16 = 0
        var rightSpeed: UInt16 = 0
        var until = Date.distantPast
        var protected = true

        init(_ device: IOHIDDevice) { self.device = device }

        func eligible(skipDocked: Bool) -> Bool {
            guard Date().timeIntervalSince(lastInput) < 2 else { return false }
            // The charge report distinguishes external power from wireless puck connectivity.
            // No physical contact bit exists. Unknown/stale battery data fails closed.
            return !skipDocked || (chargeState == 1 && Date().timeIntervalSince(batteryAt) < 15)
        }
    }

    private var manager: IOHIDManager?
    private var endpoints: [UInt64: Endpoint] = [:]
    private var timer: Timer?
    private(set) var lastError: String?

    var connectedCount: Int {
        endpoints.values.filter { Date().timeIntervalSince($0.lastInput) < 2 }.count
    }

    func eligibleCount(skipDocked: Bool) -> Int {
        endpoints.values.filter { $0.eligible(skipDocked: skipDocked) }.count
    }

    var diagnostic: String {
        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted {
            return "Controller input access required · enable Isola in Privacy & Security → Input Monitoring, then quit and reopen"
        }
        if let lastError { return lastError }
        if endpoints.isEmpty { return "No compatible Steam controller HID interface" }
        if connectedCount == 0 { return "Steam puck found · waiting for a powered-on controller" }
        if endpoints.values.contains(where: {
            Date().timeIntervalSince($0.lastInput) < 2 && [2, 3, 4].contains($0.chargeState ?? 255)
        }) { return "Steam controller is charging or externally powered · lift it off the puck" }
        return "Waiting for a fresh Steam controller battery report"
    }

    func start() {
        guard manager == nil else { return }
        lastError = nil
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        let matches = [0x1302, 0x1303, 0x1304, 0x1305].map {
            [kIOHIDVendorIDKey: 0x28de, kIOHIDProductIDKey: $0]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, result, _, device in
            guard let context, result == kIOReturnSuccess else { return }
            Unmanaged<SteamControllerRumble>.fromOpaque(context).takeUnretainedValue().add(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            let owner = Unmanaged<SteamControllerRumble>.fromOpaque(context).takeUnretainedValue()
            owner.endpoints.removeValue(forKey: owner.id(device))
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, result, sender, _, reportID, report, count in
            guard let context, let sender, result == kIOReturnSuccess, count > 0 else { return }
            let owner = Unmanaged<SteamControllerRumble>.fromOpaque(context).takeUnretainedValue()
            let device = unsafeBitCast(sender, to: IOHIDDevice.self)
            owner.receive(device, reportID: reportID, bytes: UnsafeBufferPointer(start: report, count: count))
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let result = IOHIDManagerOpen(manager, 0)
        self.manager = manager
        guard result == kIOReturnSuccess else {
            lastError = "Steam HID access failed (\(result)) · enable Isola in Privacy & Security → Input Monitoring, then quit and reopen"
            return
        }
        for device in IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? [] { add(device) }
        let timer = Timer(timeInterval: 0.035, repeats: true) { [weak self] _ in self?.updateMotors() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func id(_ device: IOHIDDevice) -> UInt64 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id)
        return id
    }

    private func add(_ device: IOHIDDevice) {
        // A puck has multiple independent controller slots and a management interface.
        // Accept only interfaces whose descriptor advertises the documented rumble output.
        let elements = IOHIDDeviceCopyMatchingElements(device, nil, 0) as? [IOHIDElement] ?? []
        guard elements.contains(where: {
            IOHIDElementGetType($0) == kIOHIDElementTypeOutput && IOHIDElementGetReportID($0) == 0x80
        }), endpoints[id(device)] == nil else { return }
        endpoints[id(device)] = Endpoint(device)
    }

    private func receive(_ device: IOHIDDevice, reportID: UInt32, bytes: UnsafeBufferPointer<UInt8>) {
        guard let endpoint = endpoints[id(device)] else { return }
        // Numbered IOHID reports include their ID, as verified on the connected puck.
        guard bytes.first == UInt8(reportID) else { return }
        switch reportID {
        case 0x42, 0x45, 0x47:
            guard bytes.count >= 16 else { return }
            endpoint.lastInput = Date()
        case 0x43:
            guard bytes.count >= 15 else { return }
            endpoint.chargeState = bytes[1]
            endpoint.batteryAt = Date()
            if endpoint.protected && bytes[1] != 1 { stop(endpoint) }
        case 0x79, 0x46:
            guard bytes.count >= 2 else { return }
            if bytes[1] == 1 {
                stop(endpoint)
                endpoint.lastInput = .distantPast
                endpoint.batteryAt = .distantPast
                endpoint.chargeState = nil
            }
        default: break
        }
    }

    @discardableResult func pulse(intensity: Double, rightIntensity: Double, duration: Double, skipDocked: Bool) -> Int {
        guard intensity.isFinite, rightIntensity.isFinite, max(intensity, rightIntensity) > 0, duration.isFinite else { return 0 }
        var count = 0
        for endpoint in endpoints.values where endpoint.eligible(skipDocked: skipDocked) {
            endpoint.protected = skipDocked
            endpoint.speed = UInt16(min(1, max(0, intensity)) * Double(UInt16.max))
            endpoint.rightSpeed = UInt16(min(1, max(0, rightIntensity)) * Double(UInt16.max))
            endpoint.until = Date().addingTimeInterval(min(0.3, max(0, duration)))
            if send(endpoint, speed: endpoint.speed) { count += 1 }
            else { endpoint.speed = 0; endpoint.rightSpeed = 0 }
        }
        return count
    }

    private func updateMotors() {
        for endpoint in endpoints.values where endpoint.speed > 0 || endpoint.rightSpeed > 0 {
            if Date() >= endpoint.until || !endpoint.eligible(skipDocked: endpoint.protected) {
                stop(endpoint)
            } else if !send(endpoint, speed: endpoint.speed) {
                stop(endpoint)
            }
        }
    }

    /// Numbered report 0x80, type/intensity 0, then left/right uint16 LE speed and signed gain 0.
    static func packet(speed: UInt16, rightSpeed: UInt16? = nil) -> [UInt8] {
        let low = UInt8(truncatingIfNeeded: speed)
        let high = UInt8(truncatingIfNeeded: speed >> 8)
        let right = rightSpeed ?? speed
        return [0x80, 0, 0, 0, low, high, 0, UInt8(truncatingIfNeeded: right), UInt8(truncatingIfNeeded: right >> 8), 0]
    }

    private func send(_ endpoint: Endpoint, speed: UInt16) -> Bool {
        let packet = Self.packet(speed: speed, rightSpeed: endpoint.rightSpeed)
        let result = packet.withUnsafeBufferPointer {
            IOHIDDeviceSetReport(endpoint.device, kIOHIDReportTypeOutput, 0x80, $0.baseAddress!, $0.count)
        }
        if result != kIOReturnSuccess { lastError = "Steam rumble write failed (\(result))" }
        else { lastError = nil }
        return result == kIOReturnSuccess
    }

    private func stop(_ endpoint: Endpoint) {
        guard endpoint.speed > 0 || endpoint.rightSpeed > 0 else { return }
        endpoint.speed = 0
        endpoint.rightSpeed = 0
        _ = send(endpoint, speed: 0)
        // Triton also has a hardware watchdog that silences output after ~50 ms without a resend.
    }

    func stopMotors() {
        for endpoint in endpoints.values { stop(endpoint) }
    }

    func stop() {
        stopMotors()
        timer?.invalidate()
        timer = nil
        if let manager {
            IOHIDManagerRegisterInputReportCallback(manager, nil, nil)
            IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, 0)
        }
        manager = nil
        endpoints.removeAll()
    }

    deinit { stop() }
}
