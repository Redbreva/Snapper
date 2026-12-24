import AppKit
import BBCController
import BBCFrame
import Foundation
import simd
import SnapperCore

protocol GameSceneHost: AnyObject {
    func toggleFullScreen()
}

final class GameScene {
    static let picW: Float = 1024
    static let picH: Float = 768

    // Authentic BBC Micro / 2027 Cyber-Arcade palette
    static let bbcRed = color(1.0, 0.14, 0.14)
    static let bbcGreen = color(0.12, 0.98, 0.36)
    static let bbcYellow = color(1.0, 0.95, 0.12)
    static let bbcBlue = color(0.20, 0.50, 1.0)
    static let bbcMagenta = color(1.0, 0.18, 0.95)
    static let bbcCyan = color(0.08, 0.96, 1.0)
    static let bbcWhite = color(0.95, 0.97, 1.0)
    static let bbcMuted = color(0.60, 0.68, 0.80)
    static let bbcPanelBg = color(0.012, 0.022, 0.072, 0.90)
    static let bbcPanelEdge = color(0.22, 0.62, 1.0, 0.95)
    /// Premultiplied linear tint for translucent Hi-Res ghost bodies (~38% interior opacity / ~50% rim opacity).
    static let ghostBodyTint = RGBA(0.62, 0.62, 0.62, 0.50)

    weak var host: GameSceneHost?
    let renderer: Renderer
    let audio: AudioEngine
    let input: InputManager
    let game: SnapperGame
    let vfx = VFXEngine()
    /// A game that plays itself behind the title page. Nothing it scores is kept, and it makes no sound.
    private lazy var titleGame: SnapperGame = {
        let g = SnapperGame(highScores: game.highScores)
        g.startNewGame()
        return g
    }()
    private var titleTurn = 0.0
    private var titleSteer = InputState()
    private var showsTitleGame: Bool { game.mode == .title && !showBriefing }
    var controllerSession: BBCControllerSession { input.controllerSession }

    var displayMode: DisplayMode = .micro {
        didSet {
            audio.hiResMode = (displayMode == .modern)
            UserDefaults.standard.set(displayMode.rawValue, forKey: "displayMode")
        }
    }

    var hostViewSize: CGSize = FrameLayout.logical
    var stripRect: CGRect = FrameLayout.fit(FrameLayout.logical).strip
    var stripHover: Int?
    var animTime: Float = 0
    var entryName: String = ""
    var showBriefing = false

    private var prevPausePressed = false
    private var prevStartPressed = false
    private var prevBackPressed = false
    private var lastPelletsRemaining = SnapperAssets.initialPelletCount
    private var lastPowerFlags: UInt8 = 0xFF
    private var lastMode: GameMode = .title
    private var lastFruitActive = false
    private var lastScore = 0

    init(renderer: Renderer, audio: AudioEngine, input: InputManager, game: SnapperGame = SnapperGame()) {
        self.renderer = renderer
        self.audio = audio
        self.input = input
        self.game = game

        if let saved = UserDefaults.standard.object(forKey: "displayMode") as? Int,
           let mode = DisplayMode(rawValue: saved) {
            self.displayMode = mode
        } else {
            self.displayMode = .micro   // Classic the first time the game is run
        }
        audio.hiResMode = (self.displayMode == .modern)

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
            vfx.reset()
            game.startNewGame()
        case .highScores, .controls:
            showBriefing = false
            game.returnToTitle()
        case .gameOver:
            vfx.reset()
            game.startNewGame()
        case .highScoreEntry:
            let finalName = entryName.trimmingCharacters(in: .whitespaces)
            game.submitHighScore(name: finalName)
            entryName = ""
            input.textEntryActive = false
        case .paused:
            controllerSession.clearPauseBanner()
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
            controllerSession.clearPauseBanner()
            game.togglePause()
        case .highScores, .controls:
            showBriefing = false
            game.returnToTitle()
        case .highScoreEntry:
            game.submitHighScore(name: entryName)
            entryName = ""
            input.textEntryActive = false
        default:
            if showBriefing { showBriefing = false }
        }
    }

    func pressKey(_ f: Int) {
        switch f {
        case 1: // PLAY / RESUME
            showBriefing = false
            if game.mode == .paused {
                controllerSession.clearPauseBanner()
                game.togglePause()
            } else if game.mode == .title || game.mode == .gameOver || game.mode == .highScores || game.mode == .controls {
                vfx.reset()
                game.startNewGame()
            }
        case 2: // PAUSE
            if game.mode == .playing || game.mode == .ready || game.mode == .paused {
                game.togglePause()
                if game.mode != .paused { controllerSession.clearPauseBanner() }
            }
        case 3: // SOUND
            audio.enabled.toggle()
        case 4: // MUSIC (Hi-Res only)
            if displayMode == .modern {
                audio.musicEnabled.toggle()
            }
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
                controllerSession.clearPauseBanner()
                vfx.reset()
                game.returnToTitle()
            }
        case 12: // Live HI-RES / BBC toggle
            displayMode = (displayMode == .modern) ? .micro : .modern
        default:
            break
        }
    }

    func stripKeys() -> [StripKey] {
        let isHiRes = (displayMode == .modern)
        let isTitle = game.mode == .title
        let isPlaying = game.mode == .playing || game.mode == .ready || game.mode == .dying || game.mode == .levelComplete
        let isPaused = game.mode == .paused
        let f1Label = isPaused ? "RESUME" : "PLAY"
        let f1State: StripKey.State = isPlaying ? .on : ((isTitle || isPaused || game.mode == .gameOver) ? .normal : .dim)
        let f2State: StripKey.State = isPaused ? .on : (isPlaying ? .normal : .dim)
        let f3State: StripKey.State = audio.enabled ? .on : .normal
        let f4State: StripKey.State = isHiRes ? (audio.musicEnabled ? .on : .normal) : .dim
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
            StripKey(label: "F4", title: "MUSIC", status: audio.musicEnabled ? "ON" : "OFF", state: f4State),
            StripKey(label: "F5", title: "HI-SCORES", state: f5State),
            StripKey(label: "F6", title: "CONTROLS", state: f6State),
            StripKey(label: "F7", title: "BRIEFING", state: f7State),
            StripKey(label: "F8", title: "CONTROL", status: controllerSession.mode.title, state: f8State),
            StripKey.unused(9),
            StripKey(label: "F10", title: "FULLSCRN", state: .normal),
            StripKey.endGame(isActiveGame: isPlaying || isPaused, state: f11State),
            StripKey(label: "F12", title: "HI-RES", status: isHiRes ? "ON" : "BBC", state: isHiRes ? .on : .normal),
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

    /// Map BBC logical coordinate (sprite top-left `(lx, ly)`) to 1024×768 Hi-Res picture space (y-up, sprite center).
    private func logicalToHiResCenter(_ lx: Double, _ ly: Double) -> (Float, Float) {
        let px = Float(lx * 2.0 + 4.0)
        let pyTopDown = Float(257.0 - 4.0 * ly + 8.0)
        return (px / 160.0 * Self.picW, (256.0 - pyTopDown) / 256.0 * Self.picH)
    }

    private func tileToHiResCenter(row: Int, col: Int) -> (Float, Float) {
        let lx = 3 + 3 * col
        let ly = 58 - 3 * row
        let px = Float(lx * 2 + 3)
        let pyTopDown = Float(((255 - 4 * ly) & 0xFF) + 6)
        return (px / 160.0 * Self.picW, (256.0 - pyTopDown) / 256.0 * Self.picH)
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
        if showsTitleGame { stepTitleGame(dt: dt) }

        // Update music state
        switch game.mode {
        case .playing: audio.musicState = game.energizerTimer > 0 ? 2 : 1
        default: audio.musicState = 3
        }

        // Stereo-panned sound events (normalized -1..+1 from player X)
        let playerPan = Float(max(-1.0, min(1.0, (Double(game.player.x) - 40.0) / 38.0)))
        let sounds = game.consumeSounds()
        if !sounds.isEmpty { audio.enqueue(sounds, pan: playerPan) }
        for h in game.consumeHaptics() { input.playHaptic(h) }
        input.updateLightBar(mode: game.mode, energizerActive: game.energizerTimer > 0)

        // Trigger Hi-Res VFX on state transitions
        let (pcx, pcy) = logicalToHiResCenter(Double(game.player.x), Double(game.player.y))
        if displayMode == .modern {
            if game.pelletsRemaining < lastPelletsRemaining && game.mode == .playing {
                vfx.spawnPelletPop(x: pcx, y: pcy)
            }
            if game.powerPelletFlags != lastPowerFlags && game.mode == .playing && game.energizerTimer > 0 {
                vfx.spawnPowerPellet(x: pcx, y: pcy)
            }
            if lastFruitActive && !game.fruit.active && game.score > lastScore && game.mode == .playing {
                let (fx, fy) = logicalToHiResCenter(Double(SnapperGame.fruitX), Double(SnapperGame.fruitY))
                vfx.spawnFruitEat(x: fx, y: fy)
            }
            if sounds.contains(.ghostEat) {
                vfx.spawnGhostEat(x: pcx, y: pcy)
            }
            if lastMode != .dying && game.mode == .dying {
                vfx.spawnDeathBurst(x: pcx, y: pcy)
            }
            vfx.update(dt: Float(dt))
        }
        lastPelletsRemaining = game.pelletsRemaining
        lastPowerFlags = game.powerPelletFlags
        lastFruitActive = game.fruit.active
        lastScore = game.score
        lastMode = game.mode

        frame.reset()
        let vw = Float(max(1, hostViewSize.width))
        let vh = Float(max(1, hostViewSize.height))
        frame.overlayXform = SIMD4<Float>(0, 0, 1.0 / vw, 1.0 / vh)
        let layout = FrameLayout.fit(hostViewSize)
        let pic = layout.picture

        if displayMode == .modern {
            renderHiRes(into: frame, layout: layout, pic: pic)
        } else {
            renderBBCMicro(into: frame, layout: layout, pic: pic)
        }

        // Low-battery banner + authentic BBC F-key strip appended on top of both modes
        var overlay = SpriteBatch(atlas: renderer.atlas)
        if !frame.overlay.isEmpty {
            overlay.items.append(contentsOf: frame.overlay)
        }
        if controllerSession.showLowBatteryBanner {
            BBCOverlay.drawLowBatteryBanner(
                percent: controllerSession.lowBatteryToastPercent,
                time: Double(animTime),
                into: &overlay
            )
        }
        KeyStrip.draw(stripKeys(), into: &overlay, strip: stripRect, hover: stripHover)
        frame.overlay = overlay.items
    }

    /// Moves the game behind the title page: Snapper turns at random, and a new game starts when it is caught.
    private func stepTitleGame(dt: Double) {
        titleTurn -= dt
        if titleTurn <= 0 {
            titleTurn = 0.35
            let way = Int.random(in: 0..<4)
            titleSteer = InputState(left: way == 0, right: way == 1, up: way == 2, down: way == 3)
        }
        titleGame.update(dt: dt, input: titleSteer)
        _ = titleGame.consumeSounds()
        _ = titleGame.consumeHaptics()
        if titleGame.mode != .playing && titleGame.mode != .ready { titleGame.startNewGame() }
    }

    // MARK: - 2027 Hi-Res HDR Renderer

    private func renderHiRes(into frame: FrameData, layout: FrameLayout, pic: CGRect) {
        let onTitle = showsTitleGame
        frame.soft = onTitle
        let game = onTitle ? titleGame : self.game
        let alpha = game.tickAlpha
        func interpPos(_ prev: (Int, Int), _ cur: (Int, Int)) -> (Double, Double) {
            // Avoid interpolating across tunnel screen wrap jumps
            if abs(cur.0 - prev.0) > 10 || abs(cur.1 - prev.1) > 10 {
                return (Double(cur.0), Double(cur.1))
            }
            return (Double(prev.0) + Double(cur.0 - prev.0) * alpha,
                    Double(prev.1) + Double(cur.1 - prev.1) * alpha)
        }

        let (pxL, pyL) = (game.mode == .playing)
            ? interpPos((game.prevPlayer.x, game.prevPlayer.y), (game.player.x, game.player.y))
            : (Double(game.player.x), Double(game.player.y))
        let (sx, sy) = logicalToHiResCenter(pxL, pyL)

        // HDR backdrop & 8 balanced dynamic point lights
        var bd = BackdropUniforms()
        let energized: Float = game.energizerTimer > 0 ? 1.0 : 0.0
        bd.params = SIMD4(animTime, Float(game.level % 4), energized, game.mode == .dying ? 1.0 : 0.0)
        bd.res = SIMD4(Self.picW, Self.picH, 0, 0)

        let showActors = onTitle || (game.mode != .title && game.mode != .highScores && game.mode != .controls && !showBriefing)
        if showActors {
            // Light 0: Subtle Snapper golden floor reflection
            bd.setLight(0, pos: SIMD4(sx, sy, 52, 0.09), col: SIMD4(1.0, 0.78, 0.14, 1.0))

            // Lights 1..4: Subtle Ghost floor reflections
            let ghostColors: [SIMD4<Float>] = [
                SIMD4(0.18, 1.0, 0.42, 1.0), // Green
                SIMD4(1.0, 0.25, 0.90, 1.0), // Magenta
                SIMD4(0.12, 0.90, 1.0, 1.0), // Cyan
                SIMD4(1.0, 0.22, 0.22, 1.0), // Red
            ]
            for (i, g) in game.ghosts.enumerated() where i < 4 {
                let prev = i < game.prevGhosts.count ? game.prevGhosts[i] : g
                let (gxL, gyL) = (game.mode == .playing) ? interpPos((prev.x, prev.y), (g.x, g.y)) : (Double(g.x), Double(g.y))
                let (gx, gy) = logicalToHiResCenter(gxL, gyL)
                let col: SIMD4<Float>
                switch g.state {
                case .frightened: col = SIMD4(0.22, 0.48, 1.0, 1.0)
                case .eaten: col = SIMD4(0.65, 0.85, 1.0, 1.0)
                case .normal: col = ghostColors[i]
                }
                bd.setLight(1 + i, pos: SIMD4(gx, gy, 46, 0.07), col: col)
            }

            // Light 5: Subtle active bonus fruit reflection
            if game.fruit.active {
                let (fx, fy) = logicalToHiResCenter(Double(SnapperGame.fruitX), Double(SnapperGame.fruitY))
                bd.setLight(5, pos: SIMD4(fx, fy, 42, 0.08), col: SIMD4(1.0, 0.65, 0.20, 1.0))
            }
        }
        frame.backdrop = bd
        frame.mazeFlashWhite = (game.mode == .levelComplete) && ((game.levelFlashCounter & 1) == 0)

        var world = SpriteBatch(atlas: renderer.atlas)
        var additive = SpriteBatch(atlas: renderer.atlas)
        var hud = SpriteBatch(atlas: renderer.atlas)

        // 1. Ordinary glowing emerald-mint energy pearls
        for row in 0..<SnapperAssets.mazeRows {
            for col in 0..<SnapperAssets.mazeCols {
                if game.pellets[row * SnapperAssets.mazeCols + col] {
                    let (tx, ty) = tileToHiResCenter(row: row, col: col)
                    world.sprite("pellet_orb", x: tx, y: ty, w: 14, h: 14, color: RGBA(1.0, 1.0, 1.0, 1.0))
                }
            }
        }

        // 2. Pulsing corner power plasma orbs
        let powerEntries: [(Int, Int, UInt8)] = [
            (2, 0, 0x02), (2, 24, 0x08), (14, 24, 0x20), (14, 0, 0x80),
        ]
        let orbPulse = 1.0 + 0.16 * sinf(animTime * 6.5)
        for (row, col, mask) in powerEntries where (game.powerPelletFlags & mask) != 0 {
            let (tx, ty) = tileToHiResCenter(row: row, col: col)
            let sz = 36 * orbPulse
            additive.sprite("dot", x: tx, y: ty, w: sz * 2.1, h: sz * 2.1, color: glow(color(0.15, 1.0, 0.65), 0.35))
            world.sprite("power_orb", x: tx, y: ty, w: sz, h: sz, color: RGBA(1.15, 1.15, 1.15, 1.0))
        }

        // 3. Bonus fruit
        if game.fruit.active {
            let (fx, fy) = logicalToHiResCenter(Double(SnapperGame.fruitX), Double(SnapperGame.fruitY))
            let fIdx = max(0, min(game.fruit.spriteID - 0x0E, 7))
            let bob = sinf(animTime * 4.5) * 3.0
            world.sprite("fruit_\(fIdx)", x: fx, y: fy + bob, w: 46, h: 46)
        }

        // 4. Sculpted glossy ghosts
        let skirtPhase = (game.animCounter & 2) != 0 ? 1 : 0
        let frightenedFlash = game.energizerTimer > 0 && game.energizerTimer < 50 && ((game.energizerTimer >> 1) & 1) == 0
        if game.mode != .dying || game.deathStage < 1 {
            for (i, g) in game.ghosts.enumerated() {
                let prev = i < game.prevGhosts.count ? game.prevGhosts[i] : g
                let (gxL, gyL) = (game.mode == .playing) ? interpPos((prev.x, prev.y), (g.x, g.y)) : (Double(g.x), Double(g.y))
                let (gx, gy) = logicalToHiResCenter(gxL, gyL)
                let hover = sinf(animTime * 5.0 + Float(i) * 1.4) * 1.8

                switch g.state {
                case .eaten:
                    let eyeName = "eyes_\(g.routeDirection & 3)"
                    world.sprite(eyeName, x: gx, y: gy, w: 46, h: 46, color: RGBA(1.2, 1.2, 1.2, 1.0))
                case .frightened:
                    let bodyPrefix = frightenedFlash ? "ghost_fright_white" : "ghost_fright_blue"
                    let faceName = frightenedFlash ? "fright_face_white" : "fright_face_blue"
                    let jitter = frightenedFlash ? sinf(animTime * 48.0) * 1.8 : 0
                    world.sprite("\(bodyPrefix)_\(game.frightenedPhase & 1)", x: gx + jitter, y: gy + hover, w: 48, h: 48, color: Self.ghostBodyTint)
                    world.sprite(faceName, x: gx + jitter, y: gy + hover, w: 48, h: 48)
                case .normal:
                    world.sprite("ghost_\(min(i, 3))_\(skirtPhase)", x: gx, y: gy + hover, w: 48, h: 48, color: Self.ghostBodyTint)
                    world.sprite("eyes_\(g.facing & 3)", x: gx, y: gy + hover, w: 48, h: 48)
                }
            }
        }

        // 5. Smoothly chomping 3D sunlit-gold Snapper
        if game.mode == .dying {
            let st = min(max(game.deathStage, 0), 4)
            world.sprite("snapper_death_\(st)", x: sx, y: sy, w: 50, h: 50, color: RGBA(1.15, 1.15, 1.15, 1.0))
        } else {
            let chompIdx: Int
            if game.mode == .playing {
                chompIdx = Int(abs(sinf(animTime * 15.0)) * 3.99)
            } else {
                chompIdx = 2
            }
            // Snapper facing: 0=L (dedicated upright sprite!), 1=U, 2=D, 3=R
            let spriteName: String
            let rot: Float
            switch game.player.facing & 3 {
            case 0:
                spriteName = "snapper_left_\(chompIdx)"
                rot = 0
            case 1:
                spriteName = "snapper_\(chompIdx)"
                rot = .pi * 0.5
            case 2:
                spriteName = "snapper_\(chompIdx)"
                rot = -.pi * 0.5
            default:
                spriteName = "snapper_\(chompIdx)"
                rot = 0
            }
            world.sprite(spriteName, x: sx, y: sy, w: 48, h: 48, rotation: rot)
        }

        // 6. VFX particles & shockwave rings
        vfx.draw(into: &additive)

        // 7. Sleek top HUD bar positioned cleanly above the y=717 outer neon border
        if showActors && !onTitle {
            hud.text("SCORE", x: 30, y: 749, size: 12, align: .left, color: Self.bbcCyan)
            hud.text(String(format: "%06d", game.score), x: 30, y: 727, size: 21, align: .left, color: Self.bbcWhite)

            hud.text("HIGH", x: Self.picW * 0.36, y: 749, size: 12, align: .center, color: Self.bbcCyan)
            hud.text(String(format: "%06d", max(game.score, game.highScores.highestScore)), x: Self.picW * 0.36, y: 727, size: 19, align: .center, color: Self.bbcYellow)

            hud.text("LEVEL \(game.level + 1)", x: Self.picW * 0.56, y: 734, size: 18, align: .center, color: Self.bbcGreen)

            // Sculpted spare-life icons
            let drawLives = min(max(game.spareLives, 0), 4)
            for i in 0..<drawLives {
                hud.sprite("snapper_2", x: 706 + Float(i) * 32, y: 742, w: 28, h: 28)
            }
            // Sculpted recent fruit history (right edge)
            let maxIcons = min(game.level + 1, 4)
            for i in 0..<maxIcons {
                let lvl = max(0, min(game.level - i, SnapperAssets.levelFruitSprites.count - 1))
                let fIdx = max(0, min(SnapperAssets.levelFruitSprites[lvl] - 0x0E, 7))
                hud.sprite("fruit_\(fIdx)", x: 974 - Float(i) * 34, y: 742, w: 30, h: 30)
            }

            // Floating bonus popups (200 / 400 / 800 / 1600 / fruit)
            for p in game.popups {
                let (px, py) = logicalToHiResCenter(Double(p.x), Double(p.y))
                hud.glowText("\(p.value)", x: px, y: py, size: 20, style: .mono, align: .center, color: Self.bbcYellow, glowStrength: 0.7)
            }
        }

        // Mode-specific Hi-Res glassmorphic overlays
        drawOverlays(into: &hud, cx: Self.picW * 0.5, cy: Self.picH * 0.5, pw: Self.picW, ph: Self.picH, hiRes: true)

        frame.world = world.items
        frame.worldAdditive = additive.items
        frame.hud = hud.items
        let shake = vfx.currentShakeUV(picW: Self.picW, picH: Self.picH)
        frame.composite.shake = SIMD4(shake.x, shake.y, 1.24, 0.34)
        frame.composite.flash = SIMD4(vfx.flashCol.x, vfx.flashCol.y, vfx.flashCol.z, vfx.flashAlpha)
    }

    // MARK: - Authentic 1982 BBC Micro MODE 2 Renderer

    private func renderBBCMicro(into frame: FrameData, layout: FrameLayout, pic: CGRect) {
        frame.showPlayfield = true
        let game = showsTitleGame ? titleGame : self.game
        game.canvas.renderRGBA(
            game: game,
            into: &frame.playfieldRGBA,
            showHUD: (self.game.mode != .title && game.mode != .highScores && game.mode != .controls && !showBriefing)
        )
        var overlay = SpriteBatch(atlas: renderer.atlas)
        let px0 = Float(pic.minX), py0 = Float(pic.minY)
        let pw = Float(pic.width), ph = Float(pic.height)

        func toOverlay(_ mx: Float, _ my: Float) -> (Float, Float) {
            (px0 + (mx / 160.0) * pw, py0 + ((256.0 - my) / 256.0) * ph)
        }
        if !showsTitleGame, game.mode == .playing || game.mode == .ready || game.mode == .dying || game.mode == .levelComplete || game.mode == .paused {
            let (sx, sy) = toOverlay(4, 10)
            overlay.text("SCORE:", x: sx, y: sy, size: 16 * (ph / 768.0), align: .left, color: Self.bbcCyan)
            for p in game.popups {
                let (px, py) = toOverlay(Float(MazeCanvas.screenX(p.x) + 4), Float(MazeCanvas.screenY(p.y) + 6))
                overlay.text("\(p.value)", x: px, y: py, size: 18 * (ph / 768.0), align: .center, color: Self.bbcWhite)
            }
        }
        drawOverlays(into: &overlay, cx: px0 + pw * 0.5, cy: py0 + ph * 0.5, pw: pw, ph: ph, hiRes: false)
        // Note: BBC mode draws overlays into frame.overlay in renderer; wait — KeyStrip appends right after!
        frame.overlay = overlay.items
    }

    // MARK: - Shared Overlays

    private func drawPanel(into b: inout SpriteBatch, cx: Float, cy: Float, w: Float, h: Float) {
        let x = cx - w * 0.5, y = cy - h * 0.5
        b.rect(x: x - 3, y: y - 3, w: w + 6, h: h + 6, color: Self.bbcPanelEdge)
        b.rect(x: x, y: y, w: w, h: h, color: Self.bbcPanelBg)
    }

    private func drawOverlays(into b: inout SpriteBatch, cx: Float, cy: Float, pw: Float, ph: Float, hiRes: Bool) {
        let sc = ph / 768.0
        switch game.mode {
        case .title:
            if showBriefing || hiRes {
                b.rect(x: cx - pw * 0.5, y: cy - ph * 0.5, w: pw, h: ph, color: showBriefing ? color(0, 0, 0.03, 0.72) : RGBA(0, 0, 0, TitleBackdrop.linearFade))
            }
            if showBriefing {
                drawBriefingPanel(into: &b, cx: cx, cy: cy, pw: pw, ph: ph)
            } else {
                drawTitleOverlay(into: &b, cx: cx, cy: cy, pw: pw, ph: ph, hiRes: hiRes)
            }
        case .ready:
            b.rect(x: cx - pw * 0.14, y: cy - ph * 0.095, w: pw * 0.28, h: ph * 0.072, color: color(0, 0, 0, 0.86))
            if hiRes {
                b.glowText("READY!", x: cx, y: cy - ph * 0.072, size: 30 * sc, style: .mono, align: .center, color: Self.bbcYellow, glowStrength: 0.75)
            } else {
                b.text("READY!", x: cx, y: cy - ph * 0.072, size: 28 * sc, align: .center, color: Self.bbcYellow)
            }
        case .paused:
            b.rect(x: cx - pw * 0.5, y: cy - ph * 0.5, w: pw, h: ph, color: color(0, 0, 0, 0.55))
            drawPanel(into: &b, cx: cx, cy: cy, w: pw * 0.44, h: ph * 0.22)
            b.text("PAUSED", x: cx, y: cy + ph * 0.025, size: 32 * sc, align: .center, color: Self.bbcYellow)
            b.text("PRESS P, F2 OR A TO RESUME", x: cx, y: cy - ph * 0.045, size: 15 * sc, align: .center, color: Self.bbcWhite)
        case .gameOver:
            b.rect(x: cx - pw * 0.5, y: cy - ph * 0.5, w: pw, h: ph, color: color(0, 0, 0, 0.65))
            drawPanel(into: &b, cx: cx, cy: cy, w: pw * 0.52, h: ph * 0.30)
            b.text("GAME OVER", x: cx, y: cy + ph * 0.06, size: 34 * sc, align: .center, color: Self.bbcRed)
            b.text("FINAL SCORE: \(game.score)", x: cx, y: cy - ph * 0.005, size: 22 * sc, align: .center, color: Self.bbcYellow)
            b.text("SPACE / F1 / A TO PLAY AGAIN", x: cx, y: cy - ph * 0.075, size: 15 * sc, align: .center, color: Self.bbcCyan)
        case .highScores:
            b.rect(x: cx - pw * 0.5, y: cy - ph * 0.5, w: pw, h: ph, color: color(0, 0, 0.04, 0.84))
            drawHighScoresPanel(into: &b, cx: cx, cy: cy, pw: pw, ph: ph)
        case .highScoreEntry:
            b.rect(x: cx - pw * 0.5, y: cy - ph * 0.5, w: pw, h: ph, color: color(0, 0, 0.05, 0.84))
            drawHighScoreEntryPanel(into: &b, cx: cx, cy: cy, pw: pw, ph: ph)
        case .controls:
            b.rect(x: cx - pw * 0.5, y: cy - ph * 0.5, w: pw, h: ph, color: color(0, 0, 0.04, 0.84))
            drawControlsPanel(into: &b, cx: cx, cy: cy, pw: pw, ph: ph)
        default:
            break
        }
    }

    private func drawTitleOverlay(into b: inout SpriteBatch, cx: Float, cy: Float, pw: Float, ph: Float, hiRes: Bool) {
        let sc = ph / 768.0, base = cy - ph * 0.5
        func at(_ y: Float) -> Float { base + y * sc }
        let panel = TitlePanel.Style.standard(bbc: !hiRes)
        func backed(_ s: String, y: Float, size: Float, color c: RGBA) {
            TitlePanel.line(into: &b, cx: cx, y: at(y), width: b.textWidth(s, size: size * sc), size: size * sc, scale: sc, style: panel)
            b.text(s, x: cx, y: at(y), size: size * sc, align: .center, color: c)
        }

        if hiRes {
            let w: Float = 620 * sc, h = w * 280 / 1200
            b.sprite("dot", x: cx, y: at(560), w: w * 1.3, h: h * 1.6, color: glow(Self.bbcYellow, 0.18))
            b.sprite("logo", x: cx, y: at(560), w: w, h: h)
        } else {
            let y = BBCTitle.yellow, g = BBCTitle.green
            TitlePanel.bbcTitle("SNAPPER", into: &b, cx: cx, cy: at(560), width: 620 * sc, maxPixel: 13 * sc, scale: sc)
            BBCTitle.draw("SNAPPER", into: &b, cx: cx, cy: at(560), width: 620 * sc, maxPixel: 13 * sc, rows: [y, y, y, y, g, g, g, g])
        }
        backed("CLEAR THE MAZE.  CHASE THE GHOSTS.", y: 466, size: 17, color: Self.bbcCyan)

        let bright = Int(animTime * 2) % 2 == 0
        backed("PRESS SPACE OR F1 TO PLAY", y: 253, size: 22, color: bright ? Self.bbcYellow : Self.bbcYellow * 0.55)

        let top = game.highScores.entries.prefix(3), first: Float = 176
        if !top.isEmpty {
            TitlePanel.rows(into: &b, cx: cx, first: at(first), last: at(first - Float(top.count - 1) * 25), width: 340 * sc, scale: sc, style: panel)
        }
        for (i, e) in top.enumerated() {
            let y = at(first - Float(i) * 25)
            b.text("\(i + 1).", x: cx - 146 * sc, y: y, size: 18 * sc, color: Self.bbcCyan)
            b.text(String((e.name.isEmpty ? "---" : e.name).prefix(14)), x: cx - 106 * sc, y: y, size: 18 * sc, color: Self.bbcWhite)
            b.text("\(e.score)", x: cx + 146 * sc, y: y, size: 18 * sc, align: .right, color: Self.bbcWhite)
        }
        backed("F5 HIGH SCORES   ·   F6 CONTROLS   ·   F7 BRIEFING", y: 58, size: 13, color: Self.bbcWhite)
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
            b.text(row, x: cx - pw * 0.29, y: y, size: 16 * sc, align: .left, color: i == 0 ? Self.bbcYellow : Self.bbcWhite)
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
        b.rect(x: cx - pw * 0.22, y: cy - ph * 0.115, w: pw * 0.44, h: ph * 0.068, color: color(0.05, 0.09, 0.22, 1))
        b.text(entryName + caret, x: cx, y: cy - ph * 0.095, size: 22 * sc, align: .center, color: Self.bbcYellow)
        b.text("PRESS RETURN TO SAVE", x: cx, y: cy - ph * 0.175, size: 14 * sc, align: .center, color: Self.bbcMuted)
    }

    private func drawControlsPanel(into b: inout SpriteBatch, cx: Float, cy: Float, pw: Float, ph: Float) {
        let sc = ph / 768.0
        drawPanel(into: &b, cx: cx, cy: cy, w: pw * 0.74, h: ph * 0.76)
        b.text("CONTROLS", x: cx, y: cy + ph * 0.28, size: 32 * sc, align: .center, color: Self.bbcYellow)
        let rows: [(String, String)] = [
            ("LEFT / RIGHT", "LEFT / RIGHT  A / D  Z / X"),
            ("UP / DOWN", "UP / DOWN     W / S  : / /"),
            ("CONTROLLER", "D-PAD OR LEFT STICK"),
            ("START / RESUME", "F1  /  SPACE  /  A (CROSS)"),
            ("PAUSE", "F2  /  P  /  MENU (OPTIONS)"),
            ("SOUND / MUSIC", "F3  /  F4 (HI-RES)"),
            ("INPUT MODE", "F8  (KEYS / JOYSTICK)"),
            ("HI-RES / BBC", "F12  OR  G"),
            ("FULLSCREEN", "F10"),
        ]
        for (i, r) in rows.enumerated() {
            let y = cy + ph * (0.19 - Float(i) * 0.053)
            b.text(r.0, x: cx - pw * 0.30, y: y, size: 15 * sc, align: .left, color: Self.bbcCyan)
            b.text(r.1, x: cx + pw * 0.30, y: y, size: 15 * sc, align: .right, color: Self.bbcWhite)
        }
        b.text("F6 / ESC / B TO RETURN", x: cx, y: cy - ph * 0.32, size: 15 * sc, align: .center, color: Self.bbcMuted)
    }

    private func drawBriefingPanel(into b: inout SpriteBatch, cx: Float, cy: Float, pw: Float, ph: Float) {
        let sc = ph / 768.0
        drawPanel(into: &b, cx: cx, cy: cy, w: pw * 0.74, h: ph * 0.84)
        b.text("HOW TO PLAY", x: cx, y: cy + ph * 0.34, size: 30 * sc, align: .center, color: Self.bbcYellow)
        let lines = [
            "Clear all 206 pellets and 4 flashing corner",
            "power pellets while dodging the four ghosts.",
            "",
            "Power pellets turn ghosts blue so Snapper",
            "can chase them down. Eaten eyes race home!",
            "",
            "Side tunnels wrap across the maze. Watch",
            "for bonus fruit appearing below the pen.",
        ]
        for (i, line) in lines.enumerated() {
            b.text(line, x: cx, y: cy + ph * (0.26 - Float(i) * 0.042), size: 15 * sc, align: .center, color: Self.bbcWhite)
        }
        b.text("SCORING", x: cx, y: cy - ph * 0.105, size: 18 * sc, align: .center, color: Self.bbcGreen)
        let scoring: [(String, String, RGBA)] = [
            ("PELLET", "10", Self.bbcGreen),
            ("POWER PELLET", "50", Self.bbcCyan),
            ("GHOSTS, ONE AFTER ANOTHER", "200 / 400 / 800 / 1600", Self.bbcMagenta),
            ("BONUS FRUIT", "100 - 5000", Self.bbcYellow),
        ]
        for (i, row) in scoring.enumerated() {
            let y = cy - ph * (0.158 + Float(i) * 0.044)
            b.text(row.0, x: cx - pw * 0.30, y: y, size: 15 * sc, align: .left, color: Self.bbcWhite)
            b.text(row.1, x: cx + pw * 0.30, y: y, size: 15 * sc, align: .right, color: row.2)
        }
        b.text("F7 / ESC / B TO RETURN", x: cx, y: cy - ph * 0.365, size: 15 * sc, align: .center, color: Self.bbcCyan)
    }
}
