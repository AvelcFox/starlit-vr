import Foundation
import GameController

/// Native GameController manager supporting Xbox, DualSense/DS4, Backbone, and MFi gamepads.
final class GamepadManager: ObservableObject {
    @Published var connectedName: String? = nil

    var onPlayPause: (() -> Void)?
    var onToggleMenu: (() -> Void)?
    var onToggleHideUI: (() -> Void)?
    var onCycleEnv: (() -> Void)?
    var onToggleTrinus: (() -> Void)?
    var onToggleStereo: (() -> Void)?
    var onRecenter: (() -> Void)?
    var onSeekDelta: ((Double) -> Void)?
    var onSizeDelta: ((Double) -> Void)?
    var onLookAxis: ((Float, Float) -> Void)?

    private var stickTimer: Timer?
    private var stickX: Float = 0
    private var stickY: Float = 0

    func start() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(controllerConnected(_:)),
            name: .GCControllerDidConnect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(controllerDisconnected(_:)),
            name: .GCControllerDidDisconnect,
            object: nil
        )
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        if let first = GCController.controllers().first {
            configure(first)
        }
        stickTimer?.invalidate()
        stickTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if abs(self.stickX) > 0.08 || abs(self.stickY) > 0.08 {
                self.onLookAxis?(self.stickX, self.stickY)
            }
        }
    }

    func stop() {
        stickTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func controllerConnected(_ note: Notification) {
        if let controller = note.object as? GCController {
            configure(controller)
        }
    }

    @objc private func controllerDisconnected(_ note: Notification) {
        DispatchQueue.main.async {
            self.connectedName = GCController.controllers().first?.vendorName
        }
    }

    private func configure(_ controller: GCController) {
        DispatchQueue.main.async {
            self.connectedName = controller.vendorName ?? "Gamepad"
        }
        guard let gp = controller.extendedGamepad else { return }

        gp.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onPlayPause?() } }
        }
        gp.buttonB.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onToggleMenu?() } }
        }
        gp.buttonX.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onCycleEnv?() } }
        }
        gp.buttonY.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onToggleTrinus?() } }
        }
        gp.leftShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onToggleStereo?() } }
        }
        gp.rightShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onRecenter?() } }
        }
        gp.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onToggleHideUI?() } }
        }

        gp.dpad.left.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onSeekDelta?(-10) } }
        }
        gp.dpad.right.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onSeekDelta?(10) } }
        }
        gp.dpad.up.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onSizeDelta?(0.06) } }
        }
        gp.dpad.down.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { DispatchQueue.main.async { self?.onSizeDelta?(-0.06) } }
        }

        gp.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            self?.stickX = x
            self?.stickY = y
        }
    }
}
