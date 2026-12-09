import GameController
import CoreHaptics
import IOKit.hid
import AppKit
import SwiftUI

/// Observes controllers exposed by macOS (including Steam Input virtual gamepads).
/// Never claims input or enables background input, so games keep their controls.
final class ControllerMonitor {
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var low: Set<ObjectIdentifier> = []
    private var ready = Date.distantFuture
    private let steamDevices = SteamDevices()

    func start() {
        guard observers.isEmpty else { return }
        ready = Date().addingTimeInterval(3)
        steamDevices.start()
        for name in [NSNotification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] note in
                guard let self, let controller = note.object as? GCController else { return }
                let connected = note.name == .GCControllerDidConnect
                if !connected { self.low.remove(ObjectIdentifier(controller)) }
                guard Date() > self.ready else { return }
                self.show(controller, connected ? "Connected · Ready to play" : "Disconnected",
                          tint: connected ? .cyan : .gray)
            })
        }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.checkBatteries() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func checkBatteries() {
        guard UserDefaults.standard.bool(forKey: Prefs.liveHeadphones) else { return }
        for controller in GCController.controllers() {
            guard let battery = controller.battery else { continue }
            let key = ObjectIdentifier(controller)
            let level = battery.batteryLevel
            guard level >= 0 else { continue } // -1 means unknown.
            if level > 0.2 || battery.batteryState == .charging || battery.batteryState == .full {
                low.remove(key)
            } else if level <= 0.15 && !low.contains(key) {
                low.insert(key)
                show(controller, "Battery low · \(Int(level * 100))%", tint: .orange)
            }
        }
    }

    private func show(_ controller: GCController, _ subtitle: String, tint: Color) {
        guard UserDefaults.standard.bool(forKey: Prefs.liveHeadphones) else { return }
        let name = controller.vendorName ?? "Game controller"
        // Native virtual gamepads can inherit the receiver name even though this event is controller power.
        let title = name.localizedCaseInsensitiveContains("steam") && name.localizedCaseInsensitiveContains("puck")
            ? "Steam Controller" : name
        var banner = IslandBanner(symbol: "gamecontroller.fill", tint: tint,
                                  title: title, subtitle: subtitle)
        banner.controller = true
        banner.steamController = (controller.vendorName ?? "").localizedCaseInsensitiveContains("steam")
        if banner.steamController, controller.haptics != nil, subtitle != "Disconnected" {
            banner.action = BannerAction(title: "Test haptics", symbol: "waveform") { [weak self, weak controller] in
                guard let controller else { return }
                ControllerRumble.shared.test()
            }
        }
        AppState.shared.showBanner(banner, for: 5)
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        timer?.invalidate()
    }
}
