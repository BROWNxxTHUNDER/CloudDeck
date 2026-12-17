import GameController
import CoreHaptics
import Combine
import UIKit

enum NavEvent {
    case up, down, left, right
    case select      // A
    case back        // B
    case x, y
    case tabLeft, tabRight   // LB / RB
    case menu        // Menu / Start
}

/// Reads physical controllers via GameController, turns them into UI navigation
/// events, detects the View+Menu overlay combo, and plays rumble.
final class ControllerManager: ObservableObject {
    @Published var controllerName: String?
    @Published var batteryLevel: Float?

    let nav = PassthroughSubject<NavEvent, Never>()
    let combo = PassthroughSubject<Void, Never>()

    private var pressed: [String: Bool] = [:]
    private var repeatTimer: Timer?
    private var comboTimer: Timer?
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?
    private var lastPhoneBuzz = Date.distantPast
    private var phoneGen = UIImpactFeedbackGenerator(style: .medium)

    init() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] n in
            if let c = n.object as? GCController { self?.attach(c) }
        }
        nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        GCController.controllers().forEach { attach($0) }
        refresh()
    }

    private func refresh() {
        let c = GCController.controllers().first
        controllerName = c?.vendorName ?? c?.productCategory
        batteryLevel = c?.battery?.batteryLevel
        if c == nil { engine = nil; player = nil }
    }

    private func attach(_ c: GCController) {
        refresh()
        c.extendedGamepad?.valueChangedHandler = { [weak self] pad, _ in
            self?.process(pad)
        }
    }

    // MARK: Input -> nav events

    private func process(_ pad: GCExtendedGamepad) {
        let stickX = Double(pad.leftThumbstick.xAxis.value)
        let stickY = Double(pad.leftThumbstick.yAxis.value)

        let states: [(String, Bool, NavEvent?)] = [
            ("up", pad.dpad.up.isPressed || stickY > 0.6, .up),
            ("down", pad.dpad.down.isPressed || stickY < -0.6, .down),
            ("left", pad.dpad.left.isPressed || stickX < -0.6, .left),
            ("right", pad.dpad.right.isPressed || stickX > 0.6, .right),
            ("a", pad.buttonA.isPressed, .select),
            ("b", pad.buttonB.isPressed, .back),
            ("x", pad.buttonX.isPressed, .x),
            ("y", pad.buttonY.isPressed, .y),
            ("lb", pad.leftShoulder.isPressed, .tabLeft),
            ("rb", pad.rightShoulder.isPressed, .tabRight),
            ("menu", pad.buttonMenu.isPressed, .menu),
            ("view", (pad.buttonOptions?.isPressed ?? false), nil),
        ]

        var heldDirection: NavEvent?
        for (key, now, event) in states {
            let was = pressed[key] ?? false
            pressed[key] = now
            if now && !was, let e = event { nav.send(e) }
            if now, let e = event, [.up, .down, .left, .right].contains(where: { $0 == e }) {
                heldDirection = e
            }
        }
        updateRepeat(heldDirection)
        updateCombo(menu: pressed["menu"] ?? false, view: pressed["view"] ?? false)
    }

    private var repeating: NavEvent?
    private func updateRepeat(_ dir: NavEvent?) {
        guard dir != repeating else { return }
        repeating = dir
        repeatTimer?.invalidate()
        guard let dir = dir else { return }
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                self?.nav.send(dir)
            }
        }
    }

    private func updateCombo(menu: Bool, view: Bool) {
        if menu && view {
            guard comboTimer == nil else { return }
            comboTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
                self?.combo.send()
                self?.comboTimer = nil
            }
        } else {
            comboTimer?.invalidate()
            comboTimer = nil
        }
    }

    // MARK: Haptics

    /// Small tick used for menu navigation.
    func tick() {
        rumble(strong: 0.35, weak: 0.35, duration: 0.04, toPhone: true)
    }

    func rumble(strong: Float, weak: Float, duration: TimeInterval, toPhone: Bool) {
        let intensity = max(strong, weak)
        if intensity <= 0.01 || duration <= 0 {
            try? player?.stop(atTime: CHHapticTimeImmediate)
            return
        }
        let capped = min(max(duration, 0.02), 4.0)

        if let c = GCController.controllers().first, let haptics = c.haptics {
            if engine == nil {
                engine = haptics.createEngine(withLocality: .default)
                try? engine?.start()
            }
            if let engine = engine {
                do {
                    let event = CHHapticEvent(
                        eventType: .hapticContinuous,
                        parameters: [
                            CHHapticEventParameter(parameterID: .hapticIntensity, value: min(intensity, 1)),
                            CHHapticEventParameter(parameterID: .hapticSharpness, value: weak > strong ? 0.8 : 0.3),
                        ],
                        relativeTime: 0,
                        duration: capped)
                    let pattern = try CHHapticPattern(events: [event], parameters: [])
                    try? player?.stop(atTime: CHHapticTimeImmediate)
                    player = try engine.makePlayer(with: pattern)
                    try player?.start(atTime: CHHapticTimeImmediate)
                    return
                } catch {
                    self.engine = nil
                }
            }
        }

        if toPhone, intensity > 0.3, Date().timeIntervalSince(lastPhoneBuzz) > 0.08 {
            lastPhoneBuzz = Date()
            phoneGen.impactOccurred(intensity: CGFloat(min(intensity, 1)))
        }
    }
}
