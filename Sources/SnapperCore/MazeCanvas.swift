import Foundation

/// Maintains the exact 160x256 BBC Micro MODE 2 playfield geometry, wall/gate collision
/// probes, and software framebuffer renderer with dynamic hardware palette entries.
public struct MazeCanvas: Sendable {
    public static let width = 160
    public static let height = 256

    public static let wallColour: UInt8 = 8
    public static let gateColour: UInt8 = 9
    public static let powerPelletColour: UInt8 = 6
    public static let pelletColour: UInt8 = 2
    public static let frightenedColour: UInt8 = 12 // logical C

    /// Logical coordinate -> top-left screen pixel coordinate (exact `screen_address_from_xy`).
    @inline(__always)
    public static func screenX(_ logicalX: Int) -> Int {
        logicalX * 2
    }

    @inline(__always)
    public static func screenY(_ logicalY: Int) -> Int {
        (257 - 4 * logicalY) & 0xFF
    }

    /// Alternate screen Y used by `draw_tile_block` and `read_playfield_colour_alt`:
    /// exactly 2 scanlines higher than `screenY`.
    @inline(__always)
    public static func screenYAlt(_ logicalY: Int) -> Int {
        (255 - 4 * logicalY) & 0xFF
    }

    /// Static wall & invisible ghost-house gate grid (`160 * 256` logical colours).
    /// Dynamic pellets and power pellets are NOT stored here so ghosts never corrupt them.
    public let staticLayer: [UInt8]

    /// Authentic 8-entry BBC physical colour RGB palette (0=Black..7=White).
    public static let bbcPhysicalRGB: [(UInt8, UInt8, UInt8)] = [
        (0, 0, 0),       // 0 Black
        (255, 0, 0),     // 1 Red
        (0, 255, 0),     // 2 Green
        (255, 255, 0),   // 3 Yellow
        (0, 0, 255),     // 4 Blue
        (255, 0, 255),   // 5 Magenta
        (0, 255, 255),   // 6 Cyan
        (255, 255, 255), // 7 White
    ]

    public init() {
        var buf = [UInt8](repeating: 0, count: Self.width * Self.height)

        func setPx(_ x: Int, _ y: Int, _ c: UInt8) {
            guard x >= 0, x < Self.width, y >= 0, y < Self.height else { return }
            buf[y * Self.width + x] = c
        }

        func drawLine(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ c: UInt8) {
            var cx = x0
            var cy = y0
            let dx = abs(x1 - x0)
            let dy = abs(y1 - y0)
            let sx = x0 < x1 ? 1 : -1
            let sy = y0 < y1 ? 1 : -1
            var err = dx - dy
            while true {
                setPx(cx, cy, c)
                if cx == x1 && cy == y1 { break }
                let e2 = err * 2
                if e2 > -dy {
                    err -= dy
                    cx += sx
                }
                if e2 < dx {
                    err += dx
                    cy += sy
                }
            }
        }

        // 1. VDU border PLOT stream from screen_setup_vdu_stream (logical colour 8 = Blue)
        var curX = 0
        var curY = 0
        for cmd in SnapperAssets.borderPlots {
            if cmd.mode == 4 {
                curX = cmd.px
                curY = cmd.py
            } else if cmd.mode == 5 {
                drawLine(curX, curY, cmd.px, cmd.py, Self.wallColour)
                curX = cmd.px
                curY = cmd.py
            }
        }

        // 2. 19x25 wall tiles (using exact `screen_address_from_xy_alt` = screenYAlt;
        //    ignore tile 0x07 power pellet & 0x0F ordinary pellet — rendered dynamically)
        for row in 0..<SnapperAssets.mazeRows {
            for col in 0..<SnapperAssets.mazeCols {
                let tid = Int(SnapperAssets.mazeLayout[row][col])
                if tid == 0 || tid == 0x07 || tid == 0x0F { continue }
                let tile = SnapperAssets.tiles[tid]
                let lx = 3 + 3 * col
                let ly = 58 - 3 * row
                let px0 = Self.screenX(lx)
                let py0 = Self.screenYAlt(ly)
                for r in 0..<SnapperAssets.tileHeight {
                    for c in 0..<SnapperAssets.tileWidth {
                        let colVal = tile[r * SnapperAssets.tileWidth + c]
                        if colVal != 0 {
                            setPx(px0 + c, py0 + r, colVal)
                        }
                    }
                }
            }
        }

        // 3. Static screen-RAM patch pixels (wall caps, top-center stem cap &3644..&364E, tunnel corner fillers)
        for p in SnapperAssets.staticPatchPixels {
            if p.y >= 18 {
                setPx(p.x, p.y, p.colour)
            }
        }

        // 4. Invisible one-way ghost-house gate at logical x=39..42, y=37 (colour 9 -> rendered Black)
        //    plus authentic visible magenta door bar (logical 13) at px=78..85, py=111..114 (`remove_ready_message`).
        let gateY = Self.screenY(37)
        for lx in 39...42 {
            let px = Self.screenX(lx)
            setPx(px, gateY, Self.gateColour)
            setPx(px + 1, gateY, Self.gateColour)
        }
        for py in 111...114 {
            for px in 78...85 {
                setPx(px, py, 13)
            }
        }

        self.staticLayer = buf
    }

    @inline(__always)
    public func pixel(px: Int, py: Int) -> UInt8 {
        // Tunnel wrap outside screen X leaves corridors open
        if py < 0 || py >= Self.height { return Self.wallColour }
        let wx = ((px % Self.width) + Self.width) % Self.width
        return staticLayer[py * Self.width + wx]
    }

    /// Exact port of `read_playfield_colour` sampling the left pixel at `(2*x, screenY)`
    /// and its companion right pixel 1 pixel LEFT at `(2*x - 1, screenY)` (via `SBC #&08`).
    public func readPlayfieldHorizontal(logicalX: Int, logicalY: Int) -> UInt8 {
        if logicalY == 32 && (logicalX < 3 || logicalX >= 77) {
            return 0
        }
        let px = Self.screenX(logicalX)
        let py = Self.screenY(logicalY)
        let c1 = pixel(px: px, py: py)
        if c1 == Self.wallColour { return Self.wallColour }
        let c2 = pixel(px: px - 1, py: py)
        return (c2 == Self.wallColour || c2 == Self.gateColour) ? c2 : c1
    }

    /// Exact port of `read_playfield_colour_alt` sampling `(2*x, screenYAlt)` and `(2*x, screenY)`.
    public func readPlayfieldVertical(logicalX: Int, logicalY: Int) -> UInt8 {
        let px = Self.screenX(logicalX)
        let c1 = pixel(px: px, py: Self.screenYAlt(logicalY))
        if c1 == Self.wallColour { return Self.wallColour }
        let c2 = pixel(px: px, py: Self.screenY(logicalY))
        return (c2 == Self.wallColour || c2 == Self.gateColour) ? c2 : c1
    }

    /// Exact probe geometry from `AcornSoftSnapperV1.asm` lines 1990–2050:
    ///   For actor at (x, y):
    ///   - Moving LEFT (`dx = -1`): test `(x, y - 2)`
    ///   - Moving RIGHT (`dx = +1`): test `(x + 4, y - 2)`
    ///   - Moving UP (`dy = +1`): test `(x + 2, y)`
    ///   - Moving DOWN (`dy = -1`): test `(x + 2, y - 4)`
    public func probeHorizontal(x: Int, y: Int, dx: Int) -> UInt8 {
        let testX = x + 2 * dx + 2
        let testY = y - 2
        return readPlayfieldHorizontal(logicalX: testX, logicalY: testY)
    }

    public func probeVertical(x: Int, y: Int, dy: Int) -> UInt8 {
        let testX = x + 2
        let testY = y + 2 * dy - 2
        return readPlayfieldVertical(logicalX: testX, logicalY: testY)
    }

    /// Convenience wall test for a single direction from actor `(x, y)`.
    /// `blockGate`: true for Snapper moving DOWN into the ghost pen.
    public func canMove(x: Int, y: Int, dir: Direction, blockGate: Bool) -> Bool {
        if dir.dx != 0 {
            let c = probeHorizontal(x: x, y: y, dx: dir.dx)
            return c != Self.wallColour && (!blockGate || c != Self.gateColour)
        } else {
            // Do not allow vertical movement in the tunnel outside the maze walls
            if x < 2 || x >= 76 { return false }
            let c = probeVertical(x: x, y: y, dy: dir.dy)
            if c == Self.wallColour { return false }
            if blockGate && dir == .down && c == Self.gateColour { return false }
            return true
        }
    }

    /// Build the live 16-entry BBC hardware palette mapping logical colour `0..15` -> physical RGB.
    public static func buildPalette(
        mazeFlashWhite: Bool,
        powerPelletVisible: Bool,
        frightenedFlashWhite: Bool
    ) -> [(UInt8, UInt8, UInt8)] {
        // Default BBC MODE 2 mapping for logical 0..7 -> physical 0..7
        var logicalToPhysical: [Int] = [0, 1, 2, 3, 4, 5, 6, 7, 4, 0, 4, 7, 4, 5, 6, 2]
        // Logical 6 = power pellet (Green / Black flash)
        logicalToPhysical[6] = powerPelletVisible ? 2 : 0
        // Logical 8 = maze walls (Blue / White flash on level complete)
        logicalToPhysical[8] = mazeFlashWhite ? 7 : 4
        // Logical 9 = invisible ghost-house gate (always Black)
        logicalToPhysical[9] = 0
        // Logical C (12) = frightened ghost body (Blue / White late warning flash)
        logicalToPhysical[12] = frightenedFlashWhite ? 7 : 4
        // Logical D/E/F from maze_palette_sequence
        logicalToPhysical[13] = 5 // Magenta
        logicalToPhysical[14] = 6 // Cyan
        logicalToPhysical[15] = 2 // Green
        return logicalToPhysical.map { bbcPhysicalRGB[$0 & 7] }
    }

    /// Decode a MODE 2 ghost body byte masked with `colourMask` and ORed with an eye overlay byte.
    @inline(__always)
    private static func mode2BytePixels(_ b: UInt8) -> (UInt8, UInt8) {
        let left = ((b & 0x80) >> 4) | ((b & 0x20) >> 3) | ((b & 0x08) >> 2) | ((b & 0x02) >> 1)
        let right = ((b & 0x40) >> 3) | ((b & 0x10) >> 2) | ((b & 0x04) >> 1) | (b & 0x01)
        return (left, right)
    }

    /// Render a full 160x256 RGBA framebuffer (4 bytes/pixel, top-to-bottom) for authentic MODE 2 display.
    public func renderRGBA(
        game: SnapperGame,
        into out: inout [UInt8],
        showHUD: Bool = true
    ) {
        let pixelCount = Self.width * Self.height
        if out.count != pixelCount * 4 {
            out = [UInt8](repeating: 0, count: pixelCount * 4)
        }

        // Dynamic BBC logical colour palette
        let mazeFlashWhite = (game.mode == .levelComplete) && ((game.levelFlashCounter & 1) == 0)
        let powerPelletOn = (game.animCounter & 2) == 0 || game.mode == .ready || game.mode == .paused
        let frightenedWhite = game.energizerTimer > 0 && game.energizerTimer < 50 && ((game.energizerTimer >> 1) & 1) == 0
        let palette = Self.buildPalette(
            mazeFlashWhite: mazeFlashWhite,
            powerPelletVisible: powerPelletOn,
            frightenedFlashWhite: frightenedWhite
        )

        // Working logical-colour frame buffer
        var fb = staticLayer

        @inline(__always)
        func putPx(_ x: Int, _ y: Int, _ c: UInt8) {
            guard x >= 0, x < Self.width, y >= 0, y < Self.height else { return }
            fb[y * Self.width + x] = c
        }

        func blitSprite(_ spriteID: Int, logicalX: Int, logicalY: Int, mask: UInt8 = 0xFF, wrapX: Bool = false) {
            guard spriteID >= 0, spriteID < SnapperAssets.sprites.count else { return }
            let sp = SnapperAssets.sprites[spriteID]
            let px0 = Self.screenX(logicalX)
            let py0 = Self.screenY(logicalY)
            for r in 0..<sp.height {
                let py = py0 + r
                guard py >= 0, py < Self.height else { continue }
                for c in 0..<sp.width {
                    let colVal = sp.pixels[r * sp.width + c]
                    guard colVal != 0 else { continue }
                    var px = px0 + c
                    if wrapX {
                        px = ((px % Self.width) + Self.width) % Self.width
                    } else if px < 0 || px >= Self.width {
                        continue
                    }
                    fb[py * Self.width + px] = colVal
                }
            }
            _ = mask
        }

        func blitGhost(slot: GhostActor, eyeSpriteID: Int, bodySpriteID: Int) {
            guard bodySpriteID >= 0, bodySpriteID < SnapperAssets.sprites.count,
                  eyeSpriteID >= 0, eyeSpriteID < SnapperAssets.sprites.count else { return }
            let body = SnapperAssets.sprites[bodySpriteID]
            let eyes = SnapperAssets.sprites[eyeSpriteID]
            let px0 = Self.screenX(slot.x)
            let py0 = Self.screenY(slot.y)
            let mask = slot.colourMask
            // MODE 2 character-cell layout: 4 byte columns x 16 rows
            for r in 0..<16 {
                let py = py0 + r
                guard py >= 0, py < Self.height else { continue }
                let strip = r / 8
                let inChar = r % 8
                for col in 0..<4 {
                    let idx = strip * 32 + col * 8 + inChar
                    let bb = idx < body.rawPayload.count ? (body.rawPayload[idx] & mask) : 0
                    let eb = idx < eyes.rawPayload.count ? eyes.rawPayload[idx] : 0
                    let combined = bb | eb
                    guard combined != 0 else { continue }
                    let (lp, rp) = Self.mode2BytePixels(combined)
                    let pxL = ((px0 + col * 2) % Self.width + Self.width) % Self.width
                    let pxR = ((px0 + col * 2 + 1) % Self.width + Self.width) % Self.width
                    if lp != 0 { fb[py * Self.width + pxL] = lp }
                    if rp != 0 { fb[py * Self.width + pxR] = rp }
                }
            }
        }

        func blitDigit(_ digit: Int, px0: Int, py0: Int) {
            guard digit >= 0, digit < 10 else { return }
            let bm = SnapperAssets.scoreDigits[digit]
            for r in 0..<8 {
                for c in 0..<8 {
                    let v = bm[r * 8 + c]
                    if v != 0 {
                        putPx(px0 + c, py0 + r, v)
                    }
                }
            }
        }

        // 1. Ordinary pellets (using exact `screenYAlt` matching `draw_tile_block`)
        let pelletTile = SnapperAssets.tiles[0x0F]
        for row in 0..<SnapperAssets.mazeRows {
            for col in 0..<SnapperAssets.mazeCols {
                if game.pellets[row * SnapperAssets.mazeCols + col] {
                    let px0 = Self.screenX(3 + 3 * col)
                    let py0 = Self.screenYAlt(58 - 3 * row)
                    for r in 0..<12 {
                        for c in 0..<6 {
                            if pelletTile[r * 6 + c] != 0 {
                                putPx(px0 + c, py0 + r, Self.pelletColour)
                            }
                        }
                    }
                }
            }
        }

        // 2. Corner power pellets (flags: TL=&02, TR=&08, BR=&20, BL=&80 cleared when eaten)
        let powerTile = SnapperAssets.tiles[0x07]
        let powerEntries: [(Int, Int, UInt8)] = [
            (2, 0, 0x02),   // top-left
            (2, 24, 0x08),  // top-right
            (14, 24, 0x20), // bottom-right
            (14, 0, 0x80),  // bottom-left
        ]
        for (row, col, mask) in powerEntries where (game.powerPelletFlags & mask) != 0 {
            let px0 = Self.screenX(3 + 3 * col)
            let py0 = Self.screenYAlt(58 - 3 * row)
            for r in 0..<12 {
                for c in 0..<6 {
                    if powerTile[r * 6 + c] != 0 {
                        putPx(px0 + c, py0 + r, Self.powerPelletColour)
                    }
                }
            }
        }

        // 3. Active fruit at (39, 17)
        if game.fruit.active {
            blitSprite(game.fruit.spriteID, logicalX: 39, logicalY: 17)
        }

        // 4. Ghosts (unless hidden during death finale)
        if game.mode != .dying || game.deathStage < 1 {
            for ghost in game.ghosts {
                switch ghost.state {
                case .eaten:
                    let eyeID = SnapperAssets.eatenGhostEyeSpriteIDs[ghost.routeDirection & 3]
                    blitSprite(eyeID, logicalX: ghost.x, logicalY: ghost.y, wrapX: true)
                case .frightened:
                    let frightID = 0x0C + (game.frightenedPhase & 1)
                    blitSprite(frightID, logicalX: ghost.x, logicalY: ghost.y, wrapX: true)
                case .normal:
                    let facing = ghost.facing & 3
                    let bodyID = facing + ((game.animCounter & 2) != 0 ? 4 : 0)
                    let eyeID = 0x08 + facing
                    blitGhost(slot: ghost, eyeSpriteID: eyeID, bodySpriteID: bodyID)
                }
            }
        }

        // 5. Player (Snapper or death animation frame)
        if game.mode == .dying {
            let stage = min(max(game.deathStage, 0), 4)
            let deathID = 0x23 + stage
            let yOff = (stage >= 1 && stage <= 3) ? -2 : 0
            blitSprite(deathID, logicalX: game.player.x, logicalY: game.player.y + yOff)
        } else {
            let phase = game.player.animPhase & 1
            let snapperID = 0x18 + (game.player.facing & 3) + phase * 4
            blitSprite(snapperID, logicalX: game.player.x, logicalY: game.player.y, wrapX: true)
        }

        // 6. Top HUD inside BBC screen (score digits, spare lives icons, fruit history)
        if showHUD {
            let scoreStr = String(format: "%06d", min(game.score, 999_999))
            var started = false
            let digits = Array(scoreStr)
            for (idx, ch) in digits.enumerated() {
                let d = Int(ch.asciiValue ?? 48) - 48
                if d != 0 || idx == digits.count - 1 || started {
                    started = true
                    blitDigit(d, px0: 40 + idx * 8, py0: 4)
                }
            }

            // Spare lives (up to 2 drawn at logical x=49, 54, y=64; matches start_life)
            let lifeDrawCount = min(game.spareLives, 4)
            if lifeDrawCount > 0 {
                for i in 0..<lifeDrawCount {
                    blitSprite(0x18, logicalX: 48 + i * 5, logicalY: 64)
                }
            }

            // Fruit history (last 4 levels, right side of HUD)
            let maxIcons = min(game.level + 1, 4)
            for i in 0..<maxIcons {
                let lvl = max(0, min(game.level - i, SnapperAssets.levelFruitSprites.count - 1))
                let fruitID = SnapperAssets.levelFruitSprites[lvl]
                blitSprite(fruitID, logicalX: 60 + i * 5, logicalY: 64)
            }
        }

        // Convert logical colour indices to RGBA8
        for i in 0..<pixelCount {
            let rgb = palette[Int(fb[i] & 15)]
            let o = i * 4
            out[o] = rgb.0
            out[o + 1] = rgb.1
            out[o + 2] = rgb.2
            out[o + 3] = 255
        }
    }
}
