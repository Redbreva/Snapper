import Foundation

/// Authentic 1982 BBC Micro Snapper (Acornsoft / Jonathan Griffiths) game simulation.
/// Derived directly from AcornSoftSnapperV1.asm.
public final class SnapperGame: @unchecked Sendable {
    public static let initialSpareLives = 2 // 3 total lives; no bonus life in V1
    public static let initialEnergizerDuration = 0xAF // 175 ticks
    public static let energizerDurationStep = 0x10    // -16 per level
    public static let minEnergizerDuration = 0x64     // floor 100
    public static let maxDifficultyLevel = 16
    public static let ghostEatPauseFrames = 15
    public static let ghostHomeRouteByteIndex = 0x42  // row 9, byte group 3 (cols 12..15)
    public static let powerPelletsClearedMask: UInt8 = 0x55
    public static let playerStartX = 38
    public static let playerStartY = 17
    public static let fruitX = 39
    public static let fruitY = 17
    public static let tunnelY = 32

    public let canvas: MazeCanvas
    public let highScores: SnapperHighScoreStore

    public private(set) var mode: GameMode = .title
    public private(set) var score: Int = 0
    public private(set) var level: Int = 0 // 0-based internally; displayed as level + 1
    public private(set) var spareLives: Int = initialSpareLives
    public private(set) var pellets: [Bool]
    public private(set) var pelletsRemaining: Int = SnapperAssets.initialPelletCount
    public private(set) var powerPelletFlags: UInt8 = 0xFF
    public private(set) var energizerDurationForLevel: Int = initialEnergizerDuration
    public private(set) var energizerTimer: Int = 0
    public private(set) var ghostEatScore: Int = 100 // doubled BEFORE award -> 200, 400, 800, 1600
    public private(set) var movementPauseTimer: Int = 0
    public private(set) var animCounter: Int = 0
    public private(set) var frightenedPhase: Int = 0
    public private(set) var readyTunePlayed: Bool = false

    public private(set) var player = PlayerActor()
    public private(set) var prevPlayer = PlayerActor()
    public private(set) var ghosts: [GhostActor] = []
    public private(set) var prevGhosts: [GhostActor] = []
    public private(set) var fruit = FruitState()
    public private(set) var popups: [ScorePopup] = []

    /// Fractional progress between the previous and current simulation tick (0...1)
    /// used by the 2027 Hi-Res renderer for silky-smooth 60+ FPS interpolation.
    public var tickAlpha: Double {
        let rate = currentTickRate
        guard rate > 0 else { return 1.0 }
        return min(1.0, max(0.0, accumulator * rate))
    }

    public private(set) var deathStage: Int = 0
    public private(set) var levelFlashCounter: Int = 0
    public private(set) var pendingSounds: [SoundEvent] = []
    public private(set) var pendingHaptics: [HapticEvent] = []

    private var accumulator: Double = 0
    private var stateTimer: Double = 0
    private var pb7Toggle: Bool = false
    private var modeBeforePause: GameMode = .playing
    private var rng: SnapperRNG
    private var deathStageTimer: Double = 0
    private var levelFlashTimer: Double = 0
    private var lastFruitCooldownTicks: Int = 0

    /// Authentic VIA Timer-1 frame tick rate:
    /// `timerByte = 0x95 + 4 * (15 - min(level, 15))`, reload = `timerByte * 256 + timerByte`.
    /// Level 0: ~18.6 Hz (`0xD1D1`); level 15+: ~26.1 Hz (`0x9595`).
    public static func tickRate(forLevel level: Int) -> Double {
        let clamped = min(max(level, 0), 15)
        let tb = 0x95 + 4 * (15 - clamped)
        let periodUs = Double((tb << 8) | tb)
        return 1_000_000.0 / periodUs
    }

    public var currentTickRate: Double {
        Self.tickRate(forLevel: level)
    }

    public init(
        canvas: MazeCanvas = MazeCanvas(),
        highScores: SnapperHighScoreStore = SnapperHighScoreStore(),
        seed: UInt64 = 0x5A41_5050_4552_1982
    ) {
        self.canvas = canvas
        self.highScores = highScores
        self.rng = SnapperRNG(seed: seed)
        self.pellets = [Bool](repeating: false, count: SnapperAssets.mazeRows * SnapperAssets.mazeCols)
        resetMazePellets()
        resetActorsForLife()
    }

    public func consumeSounds() -> [SoundEvent] {
        let s = pendingSounds
        pendingSounds.removeAll(keepingCapacity: true)
        return s
    }

    public func consumeHaptics() -> [HapticEvent] {
        let h = pendingHaptics
        pendingHaptics.removeAll(keepingCapacity: true)
        return h
    }

    public func startNewGame() {
        score = 0
        level = 0
        spareLives = Self.initialSpareLives
        energizerDurationForLevel = Self.initialEnergizerDuration
        readyTunePlayed = false
        popups.removeAll()
        resetMazePellets()
        startLife()
    }

    public func returnToTitle() {
        mode = .title
        energizerTimer = 0
        pendingSounds.append(.silenceAll)
        resetMazePellets()
        resetActorsForLife()
    }

    public func showHighScores() {
        if mode == .title || mode == .gameOver || mode == .highScoreEntry || mode == .controls {
            mode = .highScores
        }
    }

    public func showControls() {
        if mode == .title || mode == .gameOver || mode == .highScores {
            mode = .controls
        }
    }

    public func togglePause() {
        if mode == .playing || mode == .ready {
            modeBeforePause = mode
            mode = .paused
            pendingSounds.append(.silenceEnergizer)
        } else if mode == .paused {
            mode = modeBeforePause
        }
    }

    public func submitHighScore(name: String) {
        guard mode == .highScoreEntry else { return }
        highScores.insert(name: name, score: score, level: level + 1)
        mode = .highScores
    }

    public func resetMazePellets() {
        var count = 0
        for r in 0..<SnapperAssets.mazeRows {
            for c in 0..<SnapperAssets.mazeCols {
                let isPellet = SnapperAssets.mazeLayout[r][c] == 0x0F
                pellets[r * SnapperAssets.mazeCols + c] = isPellet
                if isPellet { count += 1 }
            }
        }
        pelletsRemaining = count
        powerPelletFlags = 0xFF
    }

    public func startLife() {
        energizerTimer = 0
        movementPauseTimer = 0
        animCounter = 0
        frightenedPhase = 0
        fruit = FruitState()
        lastFruitCooldownTicks = 0
        resetActorsForLife()
        mode = .ready
        accumulator = 0
        if !readyTunePlayed {
            readyTunePlayed = true
            stateTimer = 3.2 // Matches 43-note READY tune duration
            pendingSounds.append(.readyTune)
        } else {
            stateTimer = 1.2
        }
    }

    private func resetActorsForLife() {
        player = PlayerActor(x: Self.playerStartX, y: Self.playerStartY, dx: -1, dy: 0, facing: 0, animPhase: 0)
        prevPlayer = player
        // Exact initial positions from initialise_central_ghosts:
        // slot 0=(45,31) Green(&FF), slot 1=(39,31) Magenta(&33), slot 2=(33,31) Cyan(&FC), slot 3=(39,38) Red(&03)
        let masks: [UInt8] = [0xFF, 0x33, 0xFC, 0x03]
        ghosts = [
            GhostActor(slot: 0, x: 45, y: 31, dx: 0, dy: 1, facing: 2, state: .normal, patrolCounter: 0, routePhase: 0, colourMask: masks[0]),
            GhostActor(slot: 1, x: 39, y: 31, dx: 0, dy: 1, facing: 2, state: .normal, patrolCounter: 0, routePhase: 0, colourMask: masks[1]),
            GhostActor(slot: 2, x: 33, y: 31, dx: 0, dy: 1, facing: 2, state: .normal, patrolCounter: 0, routePhase: 10, colourMask: masks[2]),
            GhostActor(slot: 3, x: 39, y: 38, dx: 0, dy: 1, facing: 2, state: .normal, patrolCounter: 0, routePhase: 10, colourMask: masks[3]),
        ]
        prevGhosts = ghosts
    }

    /// Advance simulation by wall-clock delta seconds.
    public func update(dt: Double, input: InputState) {
        let clampedDt = min(max(dt, 0), 0.05)

        switch mode {
        case .title, .gameOver, .highScores, .highScoreEntry, .controls, .paused:
            return
        case .ready:
            stateTimer -= clampedDt
            if stateTimer <= 0 {
                mode = .playing
            }
            return
        case .dying:
            updateDeathSequence(dt: clampedDt)
            return
        case .levelComplete:
            updateLevelCompleteSequence(dt: clampedDt)
            return
        case .playing:
            break
        }

        let stepInterval = 1.0 / currentTickRate
        accumulator += clampedDt
        while accumulator >= stepInterval && mode == .playing {
            accumulator -= stepInterval
            stepTick(input: input)
        }
    }

    /// Execute exactly one authentic VIA Timer-1 game tick.
    public func stepTick(input: InputState) {
        guard mode == .playing else { return }
        prevPlayer = player
        prevGhosts = ghosts
        pb7Toggle.toggle()
        animCounter &+= 1

        // Update score popups
        if !popups.isEmpty {
            popups = popups.compactMap { p in
                var q = p
                q.ticksRemaining -= 1
                return q.ticksRemaining > 0 ? q : nil
            }
        }

        // Refresh ghost patrol counter when passing home exit coordinate (39, 40)
        for i in 0..<ghosts.count {
            if ghosts[i].x == 39 && ghosts[i].y == 40 {
                ghosts[i].patrolCounter = max(0, 15 - level)
                ghosts[i].routePhase = (i & 2) == 0 ? 0 : 10
            }
        }

        // 1. Fruit update
        updateFruit()

        // 2. Ghost-eat pause countdown
        if movementPauseTimer > 0 {
            movementPauseTimer -= 1
        }

        // 3. Player/Ghost collisions
        if checkCollisions() {
            return
        }

        // 4. Energizer hum every 8 ticks
        if energizerTimer > 0 && (energizerTimer & 7) == 0 {
            let pitch = UInt8((~energizerTimer &- 0x40) & 0xFF)
            pendingSounds.append(.energizerHum(pitch: pitch))
        }

        // 5. Read player controls (lattice-aligned turning)
        updatePlayerDirection(input: input)

        // 6. Update ghost AI decisions
        updateGhostAI()

        // 7. Decrement energizer timer
        if energizerTimer > 0 {
            energizerTimer -= 1
            if (energizerTimer & 1) == 0 {
                frightenedPhase ^= 1
            }
            if energizerTimer == 0 {
                pendingSounds.append(.silenceEnergizer)
                for i in 0..<ghosts.count where ghosts[i].state == .frightened {
                    ghosts[i].state = .normal
                }
            }
        }

        // 8. Move actors horizontally then vertically (authentic order)
        moveObjectsHorizontally()
        moveObjectsVertically()

        // 9. Animate Snapper mouth when moving
        if player.dx != 0 || player.dy != 0 {
            player.animPhase ^= 1
        }

        // 10. Check pellet eating & level completion
        checkPelletAndPowerPellet()
        if checkCollisions() {
            return
        }
        checkLevelCompletion()
    }

    private func updateFruit() {
        if fruit.active {
            if player.x == Self.fruitX && player.y == Self.fruitY {
                let idx = max(0, min(fruit.spriteID - 0x0E, SnapperAssets.fruitScores.count - 1))
                let pts = SnapperAssets.fruitScores[idx]
                score += pts
                popups.append(ScorePopup(x: Self.fruitX, y: Self.fruitY, value: pts, ticksRemaining: 18))
                pendingSounds.append(.fruitEat)
                fruit.active = false
                fruit.timer = 0
                return
            }
            fruit.timer -= 1
            if fruit.timer <= 0 {
                fruit.active = false
            }
        } else {
            lastFruitCooldownTicks += 1
            // Faithful probabilistic spawn (~1/256 per tick, ~14s average wait)
            if lastFruitCooldownTicks > 100 && rng.nextUInt8() == 0 {
                let lvl = min(level, SnapperAssets.levelFruitSprites.count - 1)
                let dur = 1 + Int(rng.nextUInt8()) + (Int(rng.nextUInt8() & 3) << 8)
                fruit = FruitState(active: true, spriteID: SnapperAssets.levelFruitSprites[lvl], timer: dur)
                lastFruitCooldownTicks = 0
            }
        }
    }

    private func updatePlayerDirection(input: InputState) {
        let currentDir: Direction?
        if player.dx < 0 { currentDir = .left }
        else if player.dx > 0 { currentDir = .right }
        else if player.dy > 0 { currentDir = .up }
        else if player.dy < 0 { currentDir = .down }
        else { currentDir = nil }

        func isAligned(_ x: Int, _ y: Int, for dir: Direction) -> Bool {
            if dir.dx != 0 {
                return (y + 1) % 3 == 0
            } else {
                return x >= 2 && x < 76 && (x % 3 == 0)
            }
        }

        func tryTurn(_ dir: Direction, allowLateSnap: Bool) -> Bool {
            // Exact alignment check
            if isAligned(player.x, player.y, for: dir) &&
                canvas.canMove(x: player.x, y: player.y, dir: dir, blockGate: true) {
                player.dx = dir.dx
                player.dy = dir.dy
                player.facing = dir.snapperFacing
                return true
            }

            // Late-turn forgiveness: if perpendicular to current travel and 1 logical unit
            // past an intersection, snap back 1 unit onto the lattice and take the turn cleanly.
            guard allowLateSnap, let cur = currentDir, dir != cur, dir != cur.opposite else {
                return false
            }
            let snapX = player.x - player.dx
            let snapY = player.y - player.dy
            if isAligned(snapX, snapY, for: dir) &&
                canvas.canMove(x: snapX, y: snapY, dir: dir, blockGate: true) {
                player.x = snapX
                player.y = snapY
                player.dx = dir.dx
                player.dy = dir.dy
                player.facing = dir.snapperFacing
                return true
            }
            return false
        }

        // Priority 1: buffered direction (if different from current travel)
        if let buf = input.bufferedDirection, buf != currentDir {
            if tryTurn(buf, allowLateSnap: true) { return }
        }

        // Priority 2: any held direction perpendicular to current travel
        // (never let currentDir short-circuit a perpendicular turn)
        if let cur = currentDir {
            let perps: [Direction] = (cur == .left || cur == .right) ? [.up, .down] : [.left, .right]
            for dir in perps {
                if input.isHeld(dir) && tryTurn(dir, allowLateSnap: true) {
                    return
                }
            }
            // Priority 3: instant 180-degree corridor reversal
            if input.isHeld(cur.opposite) && tryTurn(cur.opposite, allowLateSnap: false) {
                return
            }
            // Priority 4: if stopped against a wall, allow any held direction
            if !canvas.canMove(x: player.x, y: player.y, dir: cur, blockGate: true) {
                for dir in Direction.allCases where input.isHeld(dir) {
                    if tryTurn(dir, allowLateSnap: true) { return }
                }
            }
        } else {
            for dir in Direction.allCases where input.isHeld(dir) {
                if tryTurn(dir, allowLateSnap: false) { return }
            }
        }
    }

    private func updateGhostAI() {
        for i in 0..<ghosts.count {
            if movementPauseTimer > 0 && ghosts[i].state != .eaten {
                continue
            }
            if ghosts[i].state == .eaten {
                updateEatenGhostDirection(index: i)
                continue
            }

            // Decision lattice check: (x + y + 1) mod 3 == 0
            let gx = ghosts[i].x
            let gy = ghosts[i].y
            if gx < 2 || gx >= 76 { continue }
            guard (gx + gy + 1) % 3 == 0 else { continue }

            // Central box exit rule: x in 29..46, y in 24..35 -> 7/8 UP, 1/8 random L/R
            if gx >= 29 && gx <= 46 && gy >= 24 && gy <= 35 {
                let r = rng.nextUInt8() & 7
                if r != 0 {
                    if canvas.canMove(x: gx, y: gy, dir: .up, blockGate: false) {
                        setGhostDirection(i, .up)
                        continue
                    }
                } else {
                    let side: Direction = (rng.nextUInt8() & 1) == 0 ? .left : .right
                    if canvas.canMove(x: gx, y: gy, dir: side, blockGate: false) {
                        setGhostDirection(i, side)
                        continue
                    }
                }
            }

            let curDir = Direction.fromGhostFacing(ghosts[i].facing)
            let isVertical = curDir.dy != 0
            let forwardOpen = canvas.canMove(x: gx, y: gy, dir: curDir, blockGate: true)
            let perp1: Direction = isVertical ? .left : .up
            let perp2: Direction = isVertical ? .right : .down
            let open1 = canvas.canMove(x: gx, y: gy, dir: perp1, blockGate: true)
            let open2 = canvas.canMove(x: gx, y: gy, dir: perp2, blockGate: true)

            if !open1 && !open2 {
                if !forwardOpen {
                    setGhostDirection(i, curDir.opposite)
                }
                continue
            }

            // Only one side open & forward blocked -> forced corner turn
            if !forwardOpen && open1 != open2 {
                setGhostDirection(i, open1 ? perp1 : perp2)
                continue
            }

            // Patrol script if patrolCounter > 0
            if ghosts[i].patrolCounter > 0 {
                ghosts[i].patrolCounter -= 1
                var phase = ghosts[i].routePhase
                let code = Int(SnapperAssets.ghostRouteScript[min(phase, SnapperAssets.ghostRouteScript.count - 1)])
                var desired = Direction.fromRouteCode(code)
                if (i & 1) != 0 && (desired == .left || desired == .right) {
                    desired = desired.opposite
                }
                phase += 1
                if (i & 2) == 0 {
                    if phase > 9 { phase = 5 }
                } else {
                    if phase > 17 { phase = 12 }
                }
                ghosts[i].routePhase = phase
                if canvas.canMove(x: gx, y: gy, dir: desired, blockGate: true) && desired != curDir.opposite {
                    setGhostDirection(i, desired)
                    continue
                }
            }

            // Frightened ghosts suppress chase turns (random valid choice instead)
            if ghosts[i].state == .frightened {
                var options: [Direction] = []
                if forwardOpen { options.append(curDir) }
                if open1 { options.append(perp1) }
                if open2 { options.append(perp2) }
                let pick = options.isEmpty ? curDir.opposite : options[Int(rng.nextUInt8()) % options.count]
                setGhostDirection(i, pick)
                continue
            }

            // Shared player-relative chase heuristic with slight entropy
            let candidates = [perp1, perp2, curDir].filter { canvas.canMove(x: gx, y: gy, dir: $0, blockGate: true) }
            guard !candidates.isEmpty else {
                setGhostDirection(i, curDir.opposite)
                continue
            }
            if (rng.nextUInt8() & 7) == 0 {
                setGhostDirection(i, candidates[Int(rng.nextUInt8()) % candidates.count])
            } else {
                let best = candidates.min { a, b in
                    let da = distSq(gx + a.dx * 3, gy + a.dy * 3, player.x, player.y)
                    let db = distSq(gx + b.dx * 3, gy + b.dy * 3, player.x, player.y)
                    return da < db
                }!
                setGhostDirection(i, best)
            }
        }
    }

    @inline(__always)
    private func distSq(_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int) -> Int {
        let dx = x1 - x2
        let dy = y1 - y2
        return dx * dx + dy * dy
    }

    private func setGhostDirection(_ index: Int, _ dir: Direction) {
        ghosts[index].dx = dir.dx
        ghosts[index].dy = dir.dy
        ghosts[index].facing = dir.ghostFacing
        ghosts[index].moveBypass = true
    }

    /// Snap an eaten ghost to the 3-unit grid and steer it home via the exact 20x28 packed route table.
    public func updateEatenGhostDirection(index: Int) {
        var gx = ghosts[index].x
        let gy = ghosts[index].y

        // Wrap tunnel edge safely before indexing route table
        if gx >= 78 {
            ghosts[index].x = 75
            gx = 75
        }
        guard gx >= 0 && gx % 3 == 0 && (gy + 1) % 3 == 0 else { return }

        let col = max(0, min(gx / 3, 27))
        let row = max(0, min((gy - 5) / 3, 19))
        let byteIdx = row * 7 + (col / 4)

        if byteIdx == Self.ghostHomeRouteByteIndex {
            // Reached home pen re-entry band: restore NORMAL moving UP out of the pen
            ghosts[index].state = .normal
            ghosts[index].dx = 0
            ghosts[index].dy = 1
            ghosts[index].facing = Direction.up.ghostFacing
            ghosts[index].moveBypass = true
            return
        }

        guard byteIdx >= 0, byteIdx < SnapperAssets.ghostReturnRouteTable.count else { return }
        let packed = SnapperAssets.ghostReturnRouteTable[byteIdx]
        let shift = ((col & 3) ^ 3) * 2
        let routeCode = Int((packed >> shift) & 3)
        let dir = Direction.fromRouteCode(routeCode)
        ghosts[index].routeDirection = routeCode
        ghosts[index].dx = dir.dx
        ghosts[index].dy = dir.dy
        ghosts[index].facing = dir.ghostFacing
    }

    private func moveObjectsHorizontally() {
        // Player
        if movementPauseTimer == 0 && player.dx != 0 {
            if canvas.canMove(x: player.x, y: player.y, dir: player.dx < 0 ? .left : .right, blockGate: true) {
                var nx = player.x + player.dx
                if nx < -4 { nx = 80 }
                else if nx > 80 { nx = -4 }
                player.x = nx
            }
        }

        // Ghosts
        for i in 0..<ghosts.count {
            let g = ghosts[i]
            if movementPauseTimer > 0 && g.state != .eaten { continue }
            guard g.dx != 0 else { continue }

            // Half-speed throttle for frightened ghosts or tunnel zone (x < 20 or x >= 60)
            let inTunnel = g.x < 20 || g.x >= 60
            let halfSpeed = (g.state == .frightened) || (g.state != .eaten && inTunnel)
            if halfSpeed && !g.moveBypass && pb7Toggle {
                continue
            }

            let dir: Direction = g.dx < 0 ? .left : .right
            if canvas.canMove(x: g.x, y: g.y, dir: dir, blockGate: g.state != .eaten) {
                var nx = g.x + g.dx
                if nx < -4 { nx = 80 }
                else if nx > 80 { nx = -4 }
                ghosts[i].x = nx
                ghosts[i].moveBypass = false
            }
        }
    }

    private func moveObjectsVertically() {
        // Player
        if movementPauseTimer == 0 && player.dy != 0 {
            let dir: Direction = player.dy > 0 ? .up : .down
            if canvas.canMove(x: player.x, y: player.y, dir: dir, blockGate: true) {
                player.y += player.dy
            }
        }

        // Ghosts
        for i in 0..<ghosts.count {
            let g = ghosts[i]
            if movementPauseTimer > 0 && g.state != .eaten { continue }
            guard g.dy != 0 else { continue }

            if g.state == .frightened && !g.moveBypass && pb7Toggle {
                continue
            }

            let dir: Direction = g.dy > 0 ? .up : .down
            if canvas.canMove(x: g.x, y: g.y, dir: dir, blockGate: g.state != .eaten) {
                ghosts[i].y += g.dy
                ghosts[i].moveBypass = false
            }
        }
    }

    private func checkPelletAndPowerPellet() {
        // Snap player's logical center to nearest maze tile (x = 3 + 3*col, y = 58 - 3*row)
        let col = (player.x - 3 + 1) / 3
        let row = (58 - player.y + 1) / 3
        guard row >= 0, row < SnapperAssets.mazeRows, col >= 0, col < SnapperAssets.mazeCols else { return }

        let idx = row * SnapperAssets.mazeCols + col
        let tileX = 3 + 3 * col
        let tileY = 58 - 3 * row
        guard abs(player.x - tileX) <= 1 && abs(player.y - tileY) <= 1 else { return }

        if pellets[idx] {
            pellets[idx] = false
            pelletsRemaining -= 1
            score += 10
            pendingSounds.append(.pellet)
        } else if SnapperAssets.mazeLayout[row][col] == 0x07 {
            // Power pellet quadrant bitmasks: TL=&02, TR=&08, BR=&20, BL=&80
            let mask: UInt8
            if row < 9 {
                mask = col < 12 ? 0x02 : 0x08
            } else {
                mask = col < 12 ? 0x80 : 0x20
            }
            if (powerPelletFlags & mask) != 0 {
                powerPelletFlags &= ~mask
                score += 50
                energizerTimer = energizerDurationForLevel
                ghostEatScore = 100 // doubled before each award -> 200, 400, 800, 1600
                for i in 0..<ghosts.count where ghosts[i].state == .normal {
                    ghosts[i].state = .frightened
                }
                pendingHaptics.append(.powerPellet)
                pendingSounds.append(.energizerHum(pitch: UInt8((~energizerTimer &- 0x40) & 0xFF)))
            }
        }
    }

    /// Returns true if player died on this collision check.
    @discardableResult
    private func checkCollisions() -> Bool {
        for i in 0..<ghosts.count {
            let g = ghosts[i]
            if g.state == .eaten { continue }
            var dx = abs(player.x - g.x)
            if dx > 40 { dx = 84 - dx } // wrap-safe tunnel distance
            let dy = abs(player.y - g.y)
            guard dx <= 1 && dy <= 1 else { continue }

            if g.state == .normal {
                triggerPlayerDeath()
                return true
            } else {
                // Eat frightened ghost: snap to 3-unit grid, freeze others for 15 ticks, double award
                ghosts[i].state = .eaten
                ghosts[i].x = (g.x / 3) * 3
                ghosts[i].y = ((g.y - 5) / 3) * 3 + 5
                movementPauseTimer = Self.ghostEatPauseFrames
                updateEatenGhostDirection(index: i)

                ghostEatScore *= 2
                let awarded = min(ghostEatScore, 1600)
                score += awarded
                popups.append(ScorePopup(x: player.x, y: player.y, value: awarded, ticksRemaining: 18))
                if awarded == 1600 {
                    energizerTimer = 1 // 4th ghost ends energizer mode immediately
                }
                pendingSounds.append(.ghostEat)
                pendingSounds.append(.silenceEnergizer)
                pendingHaptics.append(.ghostEat)
            }
        }
        return false
    }

    public func triggerPlayerDeath() {
        mode = .dying
        deathStage = 0
        deathStageTimer = 0.25
        energizerTimer = 0
        pendingSounds.append(.silenceEnergizer)
        pendingSounds.append(.deathSweep(stage: 0))
        pendingHaptics.append(.playerDeath)
    }

    private func updateDeathSequence(dt: Double) {
        deathStageTimer -= dt
        if deathStageTimer <= 0 {
            deathStage += 1
            if deathStage >= 5 {
                spareLives -= 1
                if spareLives < 0 {
                    if highScores.qualifies(score: score) {
                        mode = .highScoreEntry
                    } else {
                        mode = .gameOver
                    }
                } else {
                    startLife()
                }
            } else {
                deathStageTimer = 0.19
                pendingSounds.append(.deathSweep(stage: deathStage))
            }
        }
    }

    private func checkLevelCompletion() {
        if pelletsRemaining == 0 && powerPelletFlags == Self.powerPelletsClearedMask {
            mode = .levelComplete
            levelFlashCounter = 16 // 8 white/blue cycles
            levelFlashTimer = 0.20 // 10 VSYNCs @ 50 Hz = 0.2 s
            energizerTimer = 0
            pendingSounds.append(.silenceEnergizer)
        }
    }

    private func updateLevelCompleteSequence(dt: Double) {
        levelFlashTimer -= dt
        if levelFlashTimer <= 0 {
            levelFlashCounter -= 1
            levelFlashTimer = 0.20
            if levelFlashCounter <= 0 {
                level = min(level + 1, Self.maxDifficultyLevel)
                energizerDurationForLevel = max(Self.minEnergizerDuration, energizerDurationForLevel - Self.energizerDurationStep)
                resetMazePellets()
                startLife()
            }
        }
    }

    // MARK: - Test & Snapshot Helpers

    /// Place an actor directly (used by unit tests and deterministic screenshot generator).
    public func _setStateForTesting(
        mode: GameMode? = nil,
        player: PlayerActor? = nil,
        ghosts: [GhostActor]? = nil,
        score: Int? = nil,
        level: Int? = nil,
        spareLives: Int? = nil,
        energizerTimer: Int? = nil,
        powerPelletFlags: UInt8? = nil,
        pelletsRemaining: Int? = nil,
        clearAllPellets: Bool = false,
        fruit: FruitState? = nil
    ) {
        if let m = mode { self.mode = m }
        if let p = player { self.player = p; self.prevPlayer = p }
        if let g = ghosts { self.ghosts = g; self.prevGhosts = g }
        if let s = score { self.score = s }
        if let l = level { self.level = l }
        if let sl = spareLives { self.spareLives = sl }
        if let e = energizerTimer { self.energizerTimer = e }
        if let pf = powerPelletFlags { self.powerPelletFlags = pf }
        if clearAllPellets {
            pellets = [Bool](repeating: false, count: pellets.count)
            self.pelletsRemaining = 0
        }
        if let pr = pelletsRemaining { self.pelletsRemaining = pr }
        if let f = fruit { self.fruit = f }
    }
}
