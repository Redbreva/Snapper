import AppKit
import BBCController
import Foundation
import simd
import SnapperCore

final class InputManager {
    private var heldKeyCodes = Set<UInt16>()
    private var bufferedDir: Direction?
    private var bufferTimer: Double = 0

    let controllerMonitor = BBCControllerMonitor(startDiscovery: true)
    let controllerSession: BBCControllerSession

    var onFKey: ((Int) -> Void)?
    var onStartOrConfirm: (() -> Void)?
    var onEscape: (() -> Void)?
    var onTextCharacter: ((Character) -> Void)?
    var onBackspace: (() -> Void)?
    var textEntryActive = false

    init() {
        controllerSession = BBCControllerSession(
            monitor: controllerMonitor,
            allowedModes: [.keys, .joystick],
            defaults: .standard,
            defaultsKey: "controlMode"
        )
    }

    func clearAll() {
        heldKeyCodes.removeAll()
        bufferedDir = nil
        bufferTimer = 0
    }

    private func setBuffered(_ dir: Direction, currentTravel: Direction? = nil) {
        // Never let holding currentTravel overwrite an active perpendicular pre-turn buffer
        if let cur = currentTravel, dir == cur, let existing = bufferedDir, existing != cur {
            return
        }
        bufferedDir = dir
        bufferTimer = 0.35
    }

    /// Single-axis dominant direction from the analog thumbstick with hysteresis against current travel.
    /// Prevents diagonal drift from firing both axes or triggering accidental side-turns.
    func stickCardinalDirection(lx: Float, ly: Float, currentTravel: Direction?) -> Direction? {
        if hypot(lx, ly) < 0.30 {
            return nil
        }
        let ax = abs(lx)
        let ay = abs(ly)
        if let cur = currentTravel {
            if cur == .left || cur == .right {
                if ay > ax * 1.15 {
                    return ly > 0 ? .up : .down
                } else {
                    return lx < 0 ? .left : .right
                }
            } else {
                if ax > ay * 1.15 {
                    return lx < 0 ? .left : .right
                } else {
                    return ly > 0 ? .up : .down
                }
            }
        }
        if ax >= ay {
            return lx < 0 ? .left : .right
        } else {
            return ly > 0 ? .up : .down
        }
    }

    private func controllerDirection(currentTravel: Direction?) -> Direction? {
        guard controllerSession.isJoystickActive, let pad = controllerMonitor.extendedGamepad else {
            return nil
        }
        // D-pad takes priority if any direction is pressed; if two overlap, prefer perpendicular to currentTravel
        var dpadDirs: [Direction] = []
        if pad.dpad.left.isPressed { dpadDirs.append(.left) }
        if pad.dpad.right.isPressed { dpadDirs.append(.right) }
        if pad.dpad.up.isPressed { dpadDirs.append(.up) }
        if pad.dpad.down.isPressed { dpadDirs.append(.down) }
        if !dpadDirs.isEmpty {
            if let cur = currentTravel, let perp = dpadDirs.first(where: { $0 != cur && $0 != cur.opposite }) {
                return perp
            }
            return dpadDirs[0]
        }
        return stickCardinalDirection(
            lx: pad.leftThumbstick.xAxis.value,
            ly: pad.leftThumbstick.yAxis.value,
            currentTravel: currentTravel
        )
    }

    func tick(dt: Double, currentTravel: Direction? = nil) {
        if let cur = currentTravel, bufferedDir == cur {
            bufferedDir = nil
            bufferTimer = 0
        }
        if bufferTimer > 0 {
            bufferTimer -= dt
            if bufferTimer <= 0 {
                bufferedDir = nil
            }
        }
        if let dir = controllerDirection(currentTravel: currentTravel) {
            if dir != currentTravel {
                setBuffered(dir, currentTravel: currentTravel)
            }
        }
    }

    func keyDown(_ code: UInt16, characters: String?) {
        if textEntryActive {
            if code == 51 { // backspace
                onBackspace?()
                return
            }
            if code == 36 || code == 76 { // return / enter
                onStartOrConfirm?()
                return
            }
            if code == 53 { // escape
                onEscape?()
                return
            }
            if let s = characters {
                for ch in s where ch.isASCII && ch >= " " && ch <= "~" {
                    onTextCharacter?(ch)
                }
            }
            return
        }

        // Function keys F1-F12 (matches BBCFrame KeyStrip.fKeyCodes)
        let fMap: [UInt16: Int] = [
            122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6,
            98: 7, 100: 8, 101: 9, 109: 10, 103: 11, 111: 12,
        ]
        if let f = fMap[code] {
            onFKey?(f)
            return
        }

        if code == 53 { // Esc
            onEscape?()
            return
        }
        if code == 35 { // P
            onFKey?(2)
            return
        }
        if code == 5 { // G — live toggle Hi-Res / BBC Micro
            onFKey?(12)
            return
        }
        if code == 36 || code == 76 || code == 49 { // Return / Enter / Space
            onStartOrConfirm?()
        }

        // Capture buffered direction on key press for ultra-crisp cornering
        if code == 123 || code == 0 || code == 6 { setBuffered(.left) }
        else if code == 124 || code == 2 || code == 7 { setBuffered(.right) }
        else if code == 126 || code == 13 || code == 41 || characters == ":" || characters == "*" { setBuffered(.up) }
        else if code == 125 || code == 1 || code == 44 || characters == "/" || characters == "?" { setBuffered(.down) }

        heldKeyCodes.insert(code)
    }

    func keyUp(_ code: UInt16) {
        heldKeyCodes.remove(code)
    }

    func currentInput(currentTravel: Direction? = nil) -> InputState {
        // Keyboard always works as a safety fallback:
        // Left: ←(123), A(0), Z(6) | Right: →(124), D(2), X(7)
        // Up: ↑(126), W(13), ;(41) | Down: ↓(125), S(1), /(44)
        var left = heldKeyCodes.contains(123) || heldKeyCodes.contains(0) || heldKeyCodes.contains(6)
        var right = heldKeyCodes.contains(124) || heldKeyCodes.contains(2) || heldKeyCodes.contains(7)
        var up = heldKeyCodes.contains(126) || heldKeyCodes.contains(13) || heldKeyCodes.contains(41)
        var down = heldKeyCodes.contains(125) || heldKeyCodes.contains(1) || heldKeyCodes.contains(44)

        if let dir = controllerDirection(currentTravel: currentTravel) {
            switch dir {
            case .left: left = true
            case .right: right = true
            case .up: up = true
            case .down: down = true
            }
        }

        return InputState(left: left, right: right, up: up, down: down, bufferedDirection: bufferedDir)
    }

    func playHaptic(_ event: HapticEvent) {
        guard controllerSession.isJoystickActive else { return }
        switch event {
        case .powerPellet:
            controllerMonitor.playKick(intensity: 0.55, sharpness: 0.8)
        case .ghostEat:
            controllerMonitor.playRumble(impactIntensity: 0.72, impactSharpness: 0.9, continuousIntensity: 0.35, continuousSharpness: 0.5, duration: 0.18)
        case .playerDeath:
            controllerMonitor.playRumble(impactIntensity: 1.0, impactSharpness: 0.45, continuousIntensity: 0.8, continuousSharpness: 0.2, duration: 0.55, decayTail: true)
        }
    }

    func updateLightBar(mode: GameMode, energizerActive: Bool) {
        guard controllerMonitor.hasController else { return }
        let rgb: SIMD3<Float>
        switch mode {
        case .title, .gameOver, .highScores, .highScoreEntry, .controls:
            rgb = SIMD3(0.0, 0.45, 1.0) // BBC Maze Blue
        case .paused:
            rgb = SIMD3(0.95, 0.75, 0.05) // Amber
        case .ready, .playing, .levelComplete:
            rgb = energizerActive ? SIMD3(0.2, 0.95, 0.4) : SIMD3(1.0, 0.95, 0.05) // Green energized / Yellow Snapper
        case .dying:
            rgb = SIMD3(1.0, 0.1, 0.1) // Red
        }
        controllerMonitor.setLightColor(rgb)
    }
}
