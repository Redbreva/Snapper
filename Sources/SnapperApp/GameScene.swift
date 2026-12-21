import AppKit
import BBCController
import BBCFrame
import Foundation
import SnapperCore

protocol GameSceneHost: AnyObject {
    func toggleFullScreen()
}

final class GameScene {
    // Authentic BBC Micro MODE 2 palette (for UI overlays)
    static let bbcRed = color(1.0, 0.14, 0.14)
    static let bbcGreen = color(0.08, 0.96, 0.22)
    static let bbcYellow = color(1.0, 0.98, 0.08)
    static let bbcBlue = color(0.18, 0.44, 1.0)
    static let bbcMagenta = color(1.0, 0.14, 0.95)
    static let bbcCyan = color(0.0, 0.96, 1.0)
    static let bbcWhite = color(0.95, 0.97, 1.0)
    static let bbcMuted = color(0.62, 0.70, 0.82)
    static let bbcPanelBg = color(0.015, 0.025, 0.08, 0.92)
    static let bbcPanelEdge = color(0.15, 0.42, 1.0, 0.95)

    weak var host: GameSceneHost?
    let renderer: Renderer
    let audio: AudioEngine
    let input: InputManager
    let game: SnapperGame
    var controllerSession: BBCControllerSession { input.controllerSession }

    var hostViewSize: CGSize = FrameLayout.logical
    var stripRect: CGRect = FrameLayout.fit(FrameLayout.logical).strip
    var stripHover: Int?
    var animTime: Float = 0
    var entryName: String = ""
    var showBriefing = false

    private var prevPausePressed = false
    private var prevStartPressed = false
    private var prevBackPressed = false

    init(renderer: Renderer, audio: AudioEngine, input: InputManager, game: SnapperGame = SnapperGame()) {
        self.renderer = renderer
        self.audio = audio
        self.input = input
        self.game = game

        input.onFKey = { [weak self] f in self?.pressKey(f) }
        input.onStartOrConfirm = { [weak self] in self?.handleConfirm() }
        input.onEscape = { [weak self] in self?.handleEscape() }
        input.onTextCharacter = { [weak self] ch in
            guard let self, self.game.mode == .highScoreEntry, self.entryName.count < 19 else { return }
            self.entryName.append(ch)
        }
        input.onBackspace = { [weak self] in
            guard let self, self.game.mode == .highScoreEntry, !self.entryName.isEmpty else { return }
            self.entryName.removeLast()
        }
    }

    func pauseIfPlaying() {
        if game.mode == .playing || game.mode == .ready {
            game.togglePause()
        }
    }

    func handleConfirm() {
        switch game.mode {
        case .title:
            showBriefing = false
            game.startNewGame()
        case .highScores, .controls:
            showBriefing = false
            game.returnToTitle()
        case .gameOver:
            game.startNewGame()
        case .highScoreEntry:
            let finalName = entryName.trimmingCharacters(in: .whitespaces)
            game.submitHighScore(name: finalName)
            entryName = ""
            input.textEntryActive = false
        case .paused:
            game.togglePause()
        default:
            break
        }
    }

    func handleEscape() {
        switch game.mode {
        case .playing, .ready:
            game.togglePause()
        case .paused:
            game.togglePause()
        case .highScores, .controls:
            showBriefing = false
            game.returnToTitle()
        case .highScoreEntry:
            game.submitHighScore(name: entryName)
            entryName = ""
            input.textEntryActive = false
        default:
            if showBriefing {
                showBriefing = false
            }
        }
    }

    func pressKey(_ f: Int) {
        switch f {
        case 1: // PLAY / START
            showBriefing = false
            if game.mode == .paused {
                game.togglePause()
            } else if game.mode == .title || game.mode == .gameOver || game.mode == .highScores || game.mode == .controls {
                game.startNewGame()
            }
        case 2: // PAUSE
            if game.mode == .playing || game.mode == .ready || game.mode == .paused {
                game.togglePause()
            }
        case 3: // SOUND
            audio.enabled.toggle()
        case 4: // MUSIC (v0.1 BBC Micro has no continuous music)
            break
        case 5: // HI-SCORES
            if game.mode == .highScores {
                game.returnToTitle()
            } else if game.mode == .title || game.mode == .gameOver || game.mode == .controls {
                showBriefing = false
                game.showHighScores()
            }
        case 6: // CONTROLS
            if game.mode == .controls {
                game.returnToTitle()
            } else if game.mode == .title || game.mode == .gameOver || game.mode == .highScores {
                showBriefing = false
                game.showControls()
            }
        case 7: // BRIEFING
            if game.mode == .title || game.mode == .highScores || game.mode == .controls {
                showBriefing.toggle()
                if showBriefing { game.returnToTitle() }
            }
        case 8: // CONTROL MODE (Keys / Joystick)
            if game.mode == .title || game.mode == .paused {
                _ = controllerSession.cycleMode()
            }
        case 10: // FULLSCRN
            host?.toggleFullScreen()
        case 11: // END GAME
            if game.mode == .playing || game.mode == .ready || game.mode == .paused || game.mode == .gameOver {
                showBriefing = false
                game.returnToTitle()
            }
        default:
            break
        }
    }

    func stripKeys() -> [StripKey] {
        let isTitle = game.mode == .title
        let isPlaying = game.mode == .playing || game.mode == .ready || game.mode == .dying || game.mode == .levelComplete
        let isPaused = game.mode == .paused
        let f1Label = isPaused ? "RESUME" : "PLAY"
        let f1State: StripKey.State = isPlaying ? .on : ((isTitle || isPaused || game.mode == .gameOver) ? .normal : .dim)
        let f2State: StripKey.State = isPaused ? .on : (isPlaying ? .normal : .dim)
        let f3State: StripKey.State = audio.enabled ? .on : .normal
        let f5State: StripKey.State = game.mode == .highScores ? .on : ((isTitle || game.mode == .gameOver || game.mode == .controls) ? .normal : .dim)
        let f6State: StripKey.State = game.mode == .controls ? .on : ((isTitle || game.mode == .gameOver || game.mode == .highScores) ? .normal : .dim)
        let f7State: StripKey.State = showBriefing ? .on : (isTitle ? .normal : .dim)
        let f8Available = (isTitle || isPaused) && controllerSession.canToggleF8
        let f8State: StripKey.State = f8Available ? (controllerSession.f8IsHighlighted ? .on : .normal) : .dim
        let f11State: StripKey.State = (isPlaying || isPaused || game.mode == .gameOver) ? .normal : .dim

        return [
            StripKey(label: "F1", title: f1Label, state: f1State),
            StripKey(label: "F2", title: "PAUSE", status: isPaused ? "ON" : "", state: f2State),
            StripKey(label: "F3", title: "SOUND", status: audio.enabled ? "ON" : "OFF", state: f3State),
            StripKey.unused(4),
            StripKey(label: "F5", title: "HI-SCORES", state: f5State),
            StripKey(label: "F6", title: "CONTROLS", state: f6State),
            StripKey(label: "F7", title: "BRIEFING", state: f7State),
            StripKey(label: "F8", title: "CONTROL", status: controllerSession.mode.title, state: f8State),
            StripKey.unused(9),
            StripKey(label: "F10", title: "FULLSCRN", state: .normal),
            StripKey.endGame(isActiveGame: isPlaying || isPaused, state: f11State),
            StripKey.unused(12),
        ]
    }

    private func pollControllerButtons(dt: Double) {
        let isPlaying = game.mode == .playing || game.mode == .ready
        let tickRes = controllerSession.tick(
            dt: dt,
            isPlaying: isPlaying,
            isPaused: game.mode == .paused,
            allowBatteryPopup: isPlaying || game.mode == .paused
        )
        if tickRes.shouldAutoPause && isPlaying {
            pauseIfPlaying()
        }
        guard let pad = input.controllerMonitor.extendedGamepad else {
            prevPausePressed = false
            prevStartPressed = false
            prevBackPressed = false
            return
        }
        let pauseNow = pad.buttonMenu.isPressed || (pad.buttonOptions?.isPressed ?? false)
        if pauseNow && !prevPausePressed {
            if game.mode == .playing || game.mode == .ready || game.mode == .paused {
                game.togglePause()
                if game.mode != .paused { controllerSession.clearPauseBanner() }
            }
        }
        prevPausePressed = pauseNow

        let startNow = pad.buttonA.isPressed
        if startNow && !prevStartPressed {
            if game.mode == .title || game.mode == .gameOver || game.mode == .highScores || game.mode == .controls || game.mode == .paused {
                if game.mode == .paused { controllerSession.clearPauseBanner() }
                handleConfirm()
            }
        }
        prevStartPressed = startNow

        let backNow = pad.buttonB.isPressed
        if backNow && !prevBackPressed {
            if game.mode == .highScores || game.mode == .controls || showBriefing {
                handleEscape()
            }
        }
        prevBackPressed = backNow
    }

    func update(dt: Double, into frame: FrameData) {
        animTime += Float(dt)
        let currentTravel: Direction?
        if game.player.dx < 0 { currentTravel = .left }
        else if game.player.dx > 0 { currentTravel = .right }
        else if game.player.dy > 0 { currentTravel = .up }
        else if game.player.dy < 0 { currentTravel = .down }
        else { currentTravel = nil }

        input.tick(dt: dt, currentTravel: currentTravel)
        pollControllerButtons(dt: dt)

        input.textEntryActive = (game.mode == .highScoreEntry)

        let inp = input.currentInput(currentTravel: currentTravel)
        game.update(dt: dt, input: inp)

        let sounds = game.consumeSounds()
        if !sounds.isEmpty { audio.enqueue(sounds) }
        for h in game.consumeHaptics() { input.playHaptic(h) }
        input.updateLightBar(mode: game.mode, energizerActive: game.energizerTimer > 0)

        frame.reset()
        let vw = Float(max(1, hostViewSize.width))
        let vh = Float(max(1, hostViewSize.height))
        frame.overlayXform = SIMD4<Float>(0, 0, 1.0 / vw, 1.0 / vh)

        // Render authentic 160x256 BBC MODE 2 playfield texture
        frame.showPlayfield = true
        game.canvas.renderRGBA(
            game: game,
            into: &frame.playfieldRGBA,
            showHUD: (game.mode != .title && game.mode != .highScores && game.mode != .controls && !showBriefing)
        )

        var overlay = SpriteBatch(atlas: renderer.atlas)
        let layout = FrameLayout.fit(hostViewSize)
        let pic = layout.picture
        let px0 = Float(pic.minX)
        let py0 = Float(pic.minY)
        let pw = Float(pic.width)
        let ph = Float(pic.height)
        let cx = px0 + pw * 0.5
        let cy = py0 + ph * 0.5

        // Helper: map MODE 2 pixel (0..160, 0..256) to overlay view coordinates (y-up)
        func toOverlay(_ mx: Float, _ my: Float) -> (Float, Float) {
            (px0 + (mx / 160.0) * pw, py0 + ((256.0 - my) / 256.0) * ph)
        }

        // Top BBC Score caption inside top band (matches original BBC layout; leaves right side clear for fruit history)
        if game.mode == .playing || game.mode == .ready || game.mode == .dying || game.mode == .levelComplete || game.mode == .paused {
            let (sx, sy) = toOverlay(4, 10)
            overlay.text("SCORE:", x: sx, y: sy, size: 16 * (ph / 768.0), align: .left, color: Self.bbcCyan)

            // Floating score popups (200/400/800/1600 ghost eats, fruit awards)
            for p in game.popups {
                let (px, py) = toOverlay(Float(MazeCanvas.screenX(p.x) + 4), Float(MazeCanvas.screenY(p.y) + 6))
                overlay.text("\(p.value)", x: px, y: py, size: 18 * (ph / 768.0), align: .center, color: Self.bbcWhite)
            }
        }

        // Mode-specific overlays
        switch game.mode {
        case .title:
            overlay.rect(x: px0, y: py0, w: pw, h: ph, color: color(0.0, 0.0, 0.04, 0.72))
            if showBriefing {
                drawBriefingPanel(into: &overlay, cx: cx, cy: cy, pw: pw, ph: ph)
            } else {
                drawTitleOverlay(into: &overlay, cx: cx, cy: cy, pw: pw, ph: ph)
            }
        case .ready:
            let (rx, ry) = toOverlay(80, 146)
            overlay.rect(x: rx - pw * 0.14, y: ry - ph * 0.032, w: pw * 0.28, h: ph * 0.068, color: color(0, 0, 0, 0.85))
            overlay.text("READY!", x: rx, y: ry - ph * 0.015, size: 28 * (ph / 768.0), align: .center, color: Self.bbcYellow)
        case .paused:
            overlay.rect(x: px0, y: py0, w: pw, h: ph, color: color(0, 0, 0, 0.55))
            drawPanel(into: &overlay, cx: cx, cy: cy, w: pw * 0.44, h: ph * 0.22)
            overlay.text("PAUSED", x: cx, y: cy + ph * 0.025, size: 32 * (ph / 768.0), align: .center, color: Self.bbcYellow)
            overlay.text("PRESS P, F2 OR A TO RESUME", x: cx, y: cy - ph * 0.045, size: 15 * (ph / 768.0), align: .center, color: Self.bbcWhite)
        case .gameOver:
            overlay.rect(x: px0, y: py0, w: pw, h: ph, color: color(0, 0, 0, 0.65))
            drawPanel(into: &overlay, cx: cx, cy: cy, w: pw * 0.52, h: ph * 0.30)
            overlay.text("GAME OVER", x: cx, y: cy + ph * 0.06, size: 34 * (ph / 768.0), align: .center, color: Self.bbcRed)
            overlay.text("FINAL SCORE: \(game.score)", x: cx, y: cy - ph * 0.005, size: 22 * (ph / 768.0), align: .center, color: Self.bbcYellow)
            overlay.text("SPACE / F1 / A TO PLAY AGAIN", x: cx, y: cy - ph * 0.075, size: 15 * (ph / 768.0), align: .center, color: Self.bbcCyan)
        case .highScores:
            overlay.rect(x: px0, y: py0, w: pw, h: ph, color: color(0, 0, 0.04, 0.86))
            drawHighScoresPanel(into: &overlay, cx: cx, cy: cy, pw: pw, ph: ph)
        case .highScoreEntry:
            overlay.rect(x: px0, y: py0, w: pw, h: ph, color: color(0, 0, 0.05, 0.86))
            drawHighScoreEntryPanel(into: &overlay, cx: cx, cy: cy, pw: pw, ph: ph)
        case .controls:
            overlay.rect(x: px0, y: py0, w: pw, h: ph, color: color(0, 0, 0.04, 0.86))
            drawControlsPanel(into: &overlay, cx: cx, cy: cy, pw: pw, ph: ph)
        default:
            break
        }

        // Low-battery banner (BBCGameKit standard)
        if controllerSession.showLowBatteryBanner {
            BBCOverlay.drawLowBatteryBanner(
                percent: controllerSession.lowBatteryToastPercent,
                time: Double(animTime),
                into: &overlay
            )
        }

        // Authentic BBC F-key strip below screen
        KeyStrip.draw(stripKeys(), into: &overlay, strip: stripRect, hover: stripHover)
        frame.overlay = overlay.items
    }

    private func drawPanel(into b: inout SpriteBatch, cx: Float, cy: Float, w: Float, h: Float) {
        let x = cx - w * 0.5
        let y = cy - h * 0.5
        b.rect(x: x - 3, y: y - 3, w: w + 6, h: h + 6, color: Self.bbcPanelEdge)
        b.rect(x: x, y: y, w: w, h: h, color: Self.bbcPanelBg)
    }

    private func drawTitleOverlay(into b: inout SpriteBatch, cx: Float, cy: Float, pw: Float, ph: Float) {
        let sc = ph / 768.0
        drawPanel(into: &b, cx: cx, cy: cy, w: pw * 0.72, h: ph * 0.74)

        b.text("ACORNSOFT  1982", x: cx, y: cy + ph * 0.28, size: 16 * sc, align: .center, color: Self.bbcCyan)
        b.text("SNAPPER", x: cx, y: cy + ph * 0.17, size: 68 * sc, align: .center, color: Self.bbcYellow)
        b.text("BBC MICRO MODE 2  -  VERSION 0.1", x: cx, y: cy + ph * 0.10, size: 15 * sc, align: .center, color: Self.bbcWhite)

        b.text("SCORING", x: cx, y: cy + ph * 0.015, size: 18 * sc, align: .center, color: Self.bbcGreen)
        let lines: [(String, String, RGBA)] = [
            ("PELLET", "10 PTS", Self.bbcGreen),
            ("POWER PELLET", "50 PTS", Self.bbcCyan),
            ("GHOSTS (CHAIN)", "200 / 400 / 800 / 1600", Self.bbcMagenta),
            ("BONUS FRUITS", "100 - 5000 PTS", Self.bbcYellow),
        ]
        for (i, row) in lines.enumerated() {
            let y = cy - ph * (0.04 + Float(i) * 0.048)
            b.text(row.0, x: cx - pw * 0.26, y: y, size: 15 * sc, align: .left, color: Self.bbcWhite)
            b.text(row.1, x: cx + pw * 0.26, y: y, size: 15 * sc, align: .right, color: row.2)
        }

        let hi = game.highScores.highestScore
        b.text(String(format: "HIGH SCORE: %06d", hi), x: cx, y: cy - ph * 0.245, size: 18 * sc, align: .center, color: Self.bbcCyan)

        let blink = Int(animTime * 2.2) % 2 == 0
        if blink {
            b.text("PRESS SPACE, F1 OR A TO START", x: cx, y: cy - ph * 0.315, size: 18 * sc, align: .center, color: Self.bbcYellow)
        }
    }

    private func drawHighScoresPanel(into b: inout SpriteBatch, cx: Float, cy: Float, pw: Float, ph: Float) {
        let sc = ph / 768.0
        drawPanel(into: &b, cx: cx, cy: cy, w: pw * 0.72, h: ph * 0.74)
        b.text("TOP EIGHT SCORES", x: cx, y: cy + ph * 0.27, size: 32 * sc, align: .center, color: Self.bbcYellow)
        b.text("RANK   SCORE    LVL   NAME", x: cx - pw * 0.29, y: cy + ph * 0.19, size: 15 * sc, align: .left, color: Self.bbcCyan)

        for (i, e) in game.highScores.entries.enumerated() {
            let y = cy + ph * (0.12 - Float(i) * 0.056)
            let name = e.name.isEmpty ? "---" : e.name
            let row = String(format: "%2d.    %06d    %2d   %@", i + 1, e.score, e.level, name)
            let col = i == 0 ? Self.bbcYellow : Self.bbcWhite
            b.text(row, x: cx - pw * 0.29, y: y, size: 16 * sc, align: .left, color: col)
        }
        b.text("F5 / ESC / B TO RETURN", x: cx, y: cy - ph * 0.315, size: 15 * sc, align: .center, color: Self.bbcMuted)
    }

    private func drawHighScoreEntryPanel(into b: inout SpriteBatch, cx: Float, cy: Float, pw: Float, ph: Float) {
        let sc = ph / 768.0
        drawPanel(into: &b, cx: cx, cy: cy, w: pw * 0.68, h: ph * 0.44)
        b.text("CONGRATULATIONS!", x: cx, y: cy + ph * 0.12, size: 30 * sc, align: .center, color: Self.bbcYellow)
        b.text("YOUR SCORE \(game.score) IS IN THE TOP EIGHT", x: cx, y: cy + ph * 0.045, size: 16 * sc, align: .center, color: Self.bbcCyan)
        b.text("ENTER YOUR NAME:", x: cx, y: cy - ph * 0.025, size: 16 * sc, align: .center, color: Self.bbcWhite)

        let caret = (Int(animTime * 2.5) % 2 == 0) ? "_" : " "
        let shown = entryName + caret
        b.rect(x: cx - pw * 0.22, y: cy - ph * 0.115, w: pw * 0.44, h: ph * 0.068, color: color(0.05, 0.09, 0.22, 1))
        b.text(shown, x: cx, y: cy - ph * 0.095, size: 22 * sc, align: .center, color: Self.bbcYellow)
        b.text("PRESS RETURN TO SAVE", x: cx, y: cy - ph * 0.175, size: 14 * sc, align: .center, color: Self.bbcMuted)
    }

    private func drawControlsPanel(into b: inout SpriteBatch, cx: Float, cy: Float, pw: Float, ph: Float) {
        let sc = ph / 768.0
        drawPanel(into: &b, cx: cx, cy: cy, w: pw * 0.72, h: ph * 0.72)
        b.text("CONTROLS", x: cx, y: cy + ph * 0.26, size: 32 * sc, align: .center, color: Self.bbcYellow)

        let rows: [(String, String)] = [
            ("LEFT / RIGHT", "LEFT / RIGHT  A / D  Z / X"),
            ("UP / DOWN", "UP / DOWN     W / S  : / /"),
            ("CONTROLLER", "D-PAD OR LEFT STICK"),
            ("START / RESUME", "F1  /  SPACE  /  A (CROSS)"),
            ("PAUSE", "F2  /  P  /  MENU (OPTIONS)"),
            ("SOUND MUTE", "F3"),
            ("INPUT MODE", "F8  (KEYS / JOYSTICK)"),
            ("FULLSCREEN", "F10"),
        ]
        for (i, r) in rows.enumerated() {
            let y = cy + ph * (0.16 - Float(i) * 0.056)
            b.text(r.0, x: cx - pw * 0.28, y: y, size: 15 * sc, align: .left, color: Self.bbcCyan)
            b.text(r.1, x: cx + pw * 0.28, y: y, size: 15 * sc, align: .right, color: Self.bbcWhite)
        }
        b.text("F6 / ESC / B TO RETURN", x: cx, y: cy - ph * 0.30, size: 15 * sc, align: .center, color: Self.bbcMuted)
    }

    private func drawBriefingPanel(into b: inout SpriteBatch, cx: Float, cy: Float, pw: Float, ph: Float) {
        let sc = ph / 768.0
        drawPanel(into: &b, cx: cx, cy: cy, w: pw * 0.74, h: ph * 0.70)
        b.text("HOW TO PLAY", x: cx, y: cy + ph * 0.25, size: 30 * sc, align: .center, color: Self.bbcYellow)

        let lines = [
            "Clear all 206 pellets and 4 flashing corner",
            "power pellets while dodging the four ghosts.",
            "",
            "Power pellets turn ghosts blue so Snapper",
            "can chase them down for 200, 400, 800 and",
            "1600 bonus points. Eaten eyes race home!",
            "",
            "Side tunnels wrap across the maze. Watch",
            "for bonus fruit appearing below the pen.",
            "You start with 3 lives (no extra lives).",
        ]
        for (i, line) in lines.enumerated() {
            b.text(line, x: cx, y: cy + ph * (0.15 - Float(i) * 0.044), size: 15 * sc, align: .center, color: Self.bbcWhite)
        }
        b.text("F7 / ESC / B TO RETURN", x: cx, y: cy - ph * 0.29, size: 15 * sc, align: .center, color: Self.bbcCyan)
    }
}
