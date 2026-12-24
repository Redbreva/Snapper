import Foundation
import XCTest
@testable import SnapperCore

final class SnapperCoreTests: XCTestCase {
    private func tempScoreStore() -> SnapperHighScoreStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("snapper-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return SnapperHighScoreStore(fileURL: dir.appendingPathComponent("highscores.json"))
    }

    func testAssetIntegrity() {
        XCTAssertEqual(SnapperAssets.tiles.count, 16)
        XCTAssertEqual(SnapperAssets.mazeLayout.count, 19)
        XCTAssertEqual(SnapperAssets.mazeLayout[0].count, 25)
        XCTAssertEqual(SnapperAssets.sprites.count, 40)
        XCTAssertEqual(SnapperAssets.scoreDigits.count, 10)
        XCTAssertEqual(SnapperAssets.readyTuneNotes.count, 43)
        XCTAssertEqual(SnapperAssets.ghostReturnRouteTable.count, 140)
        XCTAssertEqual(SnapperAssets.ghostRouteScript.count, 18)
        XCTAssertEqual(SnapperAssets.levelFruitSprites.count, 17)
        XCTAssertEqual(SnapperAssets.fruitScores, [300, 100, 500, 700, 1000, 5000, 3000, 2000])

        var pelletCount = 0
        var powerCoords: [(Int, Int)] = []
        for r in 0..<19 {
            for c in 0..<25 {
                let tid = SnapperAssets.mazeLayout[r][c]
                if tid == 0x0F { pelletCount += 1 }
                if tid == 0x07 { powerCoords.append((r, c)) }
            }
        }
        XCTAssertEqual(pelletCount, 206)
        XCTAssertEqual(powerCoords.count, 4)
        XCTAssertEqual(powerCoords[0].0, 2); XCTCTupleEqual(powerCoords[0], (2, 0))
        XCTCTupleEqual(powerCoords[1], (2, 24))
        XCTCTupleEqual(powerCoords[2], (14, 0))
        XCTCTupleEqual(powerCoords[3], (14, 24))
    }

    private func XCTCTupleEqual(_ a: (Int, Int), _ b: (Int, Int), file: StaticString = #file, line: UInt = #line) {
        XCTAssertEqual(a.0, b.0, file: file, line: line)
        XCTAssertEqual(a.1, b.1, file: file, line: line)
    }

    func testCoordinateOrientationAndGhostGate() {
        XCTAssertEqual(MazeCanvas.screenY(58), 25, "Maze row 0 must sit at top of screen")
        XCTAssertEqual(MazeCanvas.screenY(4), 241, "Maze row 18 must sit at bottom of screen")
        XCTAssertEqual(MazeCanvas.screenY(64), 1, "HUD must sit at top of screen")

        // dy = +1 moves UP on screen (smaller screenY)
        XCTAssertLessThan(MazeCanvas.screenY(38 + Direction.up.dy), MazeCanvas.screenY(38))
        XCTAssertGreaterThan(MazeCanvas.screenY(38 + Direction.down.dy), MazeCanvas.screenY(38))

        let canvas = MazeCanvas()
        // Snapper starts on a walkable horizontal corridor at (38, 17)
        XCTAssertTrue(canvas.canMove(x: 38, y: 17, dir: .left, blockGate: true))
        XCTAssertTrue(canvas.canMove(x: 38, y: 17, dir: .right, blockGate: true))

        // Ghost gate colour 9 at x=39..42, y=37 must block Snapper moving DOWN into the pen
        let gatePy = MazeCanvas.screenY(37)
        XCTAssertEqual(canvas.pixel(px: MazeCanvas.screenX(40), py: gatePy), MazeCanvas.gateColour)
        XCTAssertFalse(canvas.canMove(x: 39, y: 41, dir: .down, blockGate: true))
        // Ghosts moving UP out of the pen are allowed through
        XCTAssertTrue(canvas.canMove(x: 39, y: 31, dir: .up, blockGate: false))
    }

    func testPelletEatingAndPowerPelletGhostChain() {
        let game = SnapperGame(highScores: tempScoreStore())
        game.startNewGame()
        game._setStateForTesting(mode: .playing)

        let initialPellets = game.pelletsRemaining
        XCTAssertEqual(initialPellets, 206)

        // Move left along row 14 (y=17) and verify pellets are eaten (+10 each)
        let inputLeft = InputState(left: true)
        for _ in 0..<15 {
            game.stepTick(input: inputLeft)
        }
        XCTAssertLessThan(game.pelletsRemaining, initialPellets)
        XCTAssertGreaterThan(game.score, 0)

        // Place Snapper on bottom-left power pellet (row 14, col 0 -> x=3, y=16) and step
        let scoreBefore = game.score
        game._setStateForTesting(
            player: PlayerActor(x: 3, y: 16, dx: 0, dy: 0, facing: 0, animPhase: 0),
            ghosts: [
                GhostActor(slot: 0, x: 45, y: 31, state: .normal, colourMask: 0xFF),
                GhostActor(slot: 1, x: 39, y: 31, state: .normal, colourMask: 0x33),
                GhostActor(slot: 2, x: 33, y: 31, state: .normal, colourMask: 0xFC),
                GhostActor(slot: 3, x: 39, y: 38, state: .normal, colourMask: 0x03),
            ],
            powerPelletFlags: 0xFF
        )
        game.stepTick(input: InputState())
        XCTAssertEqual(game.score, scoreBefore + 50)
        XCTAssertEqual(game.energizerTimer, SnapperGame.initialEnergizerDuration)
        XCTAssertTrue(game.ghosts.allSatisfy { $0.state == .frightened })

        // Eat all 4 frightened ghosts in sequence -> 200, 400, 800, 1600 (= 3000 total)
        let s0 = game.score
        for idx in 0..<4 {
            var gs = game.ghosts
            gs[idx].x = game.player.x
            gs[idx].y = game.player.y
            game._setStateForTesting(ghosts: gs)
            game.stepTick(input: InputState())
        }
        XCTAssertEqual(game.score, s0 + 200 + 400 + 800 + 1600)
        // After 4th ghost eaten, energizerTimer snaps to 1 then expires
        XCTAssertLessThanOrEqual(game.energizerTimer, 1)
    }

    func testEatenGhostRoutesHome() {
        let game = SnapperGame(highScores: tempScoreStore())
        game.startNewGame()
        game._setStateForTesting(
            mode: .playing,
            player: PlayerActor(x: 3, y: 58, dx: 0, dy: 0, facing: 0),
            ghosts: [
                GhostActor(slot: 0, x: 3, y: 58 - 3 * 0, dx: 1, dy: 0, facing: 1, state: .eaten, colourMask: 0xFF),
                GhostActor(slot: 1, x: 3 + 3 * 24, y: 58, dx: -1, dy: 0, facing: 0, state: .eaten, colourMask: 0x33),
                GhostActor(slot: 2, x: 3, y: 58 - 3 * 18, dx: 1, dy: 0, facing: 1, state: .eaten, colourMask: 0xFC),
                GhostActor(slot: 3, x: 3 + 3 * 24, y: 58 - 3 * 18, dx: -1, dy: 0, facing: 0, state: .eaten, colourMask: 0x03),
            ]
        )

        // Snap eaten ghosts onto the exact 3-unit grid `(x%3==0, (y+1)%3==0)`
        var snapped = game.ghosts
        for i in 0..<snapped.count {
            snapped[i].x = (snapped[i].x / 3) * 3
            snapped[i].y = ((snapped[i].y - 5) / 3) * 3 + 5
        }
        game._setStateForTesting(ghosts: snapped)

        // Confirm updateEatenGhostDirection yields a valid cardinal velocity for every corner
        for i in 0..<4 {
            game.updateEatenGhostDirection(index: i)
            let g = game.ghosts[i]
            XCTAssertTrue(abs(g.dx) + abs(g.dy) == 1, "Eaten ghost \(i) must have unit velocity")
        }
    }

    func testTunnelWrapHorizontal() {
        let game = SnapperGame(highScores: tempScoreStore())
        game.startNewGame()
        // Tunnel row is y=32; moving left from x=-3 must wrap cleanly to right edge
        game._setStateForTesting(
            mode: .playing,
            player: PlayerActor(x: -3, y: SnapperGame.tunnelY, dx: -1, dy: 0, facing: 0),
            ghosts: []
        )
        for _ in 0..<5 {
            game.stepTick(input: InputState(left: true))
        }
        XCTAssertGreaterThan(game.player.x, 70, "Moving left past tunnel edge should wrap to right side")
    }

    func testLevelCompletionAndPacing() {
        XCTAssertEqual(SnapperGame.tickRate(forLevel: 0), 18.63, accuracy: 0.05)
        XCTAssertEqual(SnapperGame.tickRate(forLevel: 15), 26.11, accuracy: 0.05)

        let game = SnapperGame(highScores: tempScoreStore())
        game.startNewGame()
        game._setStateForTesting(
            mode: .playing,
            ghosts: [],
            powerPelletFlags: SnapperGame.powerPelletsClearedMask,
            clearAllPellets: true
        )
        game.stepTick(input: InputState())
        XCTAssertEqual(game.mode, .levelComplete)

        // Advance through the 16-phase (3.2s) maze flash
        for _ in 0..<100 {
            game.update(dt: 0.04, input: InputState())
        }
        XCTAssertEqual(game.level, 1)
        XCTAssertEqual(game.energizerDurationForLevel, SnapperGame.initialEnergizerDuration - SnapperGame.energizerDurationStep)
        XCTAssertEqual(game.pelletsRemaining, 206)
        XCTAssertEqual(game.powerPelletFlags, 0xFF)
    }

    func testDeathAndGameOverNoBonusLife() {
        let store = tempScoreStore()
        let game = SnapperGame(highScores: store)
        game.startNewGame()
        XCTAssertEqual(game.spareLives, 2)

        for expectedLivesAfter in [1, 0, -1] {
            game._setStateForTesting(
                mode: .playing,
                player: PlayerActor(x: 38, y: 17, dx: 0, dy: 0),
                ghosts: [GhostActor(slot: 0, x: 38, y: 17, state: .normal, colourMask: 0xFF)],
                score: 500
            )
            game.stepTick(input: InputState())
            XCTAssertEqual(game.mode, .dying)
            for _ in 0..<40 {
                game.update(dt: 0.04, input: InputState())
            }
            XCTAssertEqual(game.spareLives, expectedLivesAfter)
        }
        // Score 500 < 1000 default table -> straight to gameOver
        XCTAssertEqual(game.mode, .gameOver)
    }

    func testHighScoreEntryAndPersistence() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("snapper-hs-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("highscores.json")
        let store = SnapperHighScoreStore(fileURL: url)
        let game = SnapperGame(highScores: store)
        game.startNewGame()
        game._setStateForTesting(mode: .highScoreEntry, score: 4250, level: 2)
        game.submitHighScore(name: "Mark")
        XCTAssertEqual(game.mode, .highScores)
        XCTAssertEqual(store.entries[0].name, "Mark")
        XCTAssertEqual(store.entries[0].score, 4250)

        let reloaded = SnapperHighScoreStore(fileURL: url)
        XCTAssertEqual(reloaded.entries[0].name, "Mark")
        XCTAssertEqual(reloaded.entries[0].score, 4250)
    }

    func testZeroOffLatticeWallStopsAcrossEntireMaze() {
        let canvas = MazeCanvas()
        struct Node: Hashable { let x: Int; let y: Int }
        var visited = Set<Node>()
        var queue: [Node] = [Node(x: 39, y: 17)]
        visited.insert(queue[0])
        var badStops: [(Int, Int, Direction, Int, Int, Int)] = []

        while !queue.isEmpty {
            let cur = queue.removeFirst()
            for dir in Direction.allCases {
                var cx = cur.x
                var cy = cur.y
                var steps = 0
                while steps < 3 && canvas.canMove(x: cx, y: cy, dir: dir, blockGate: true) {
                    cx += dir.dx
                    cy += dir.dy
                    if cx < -4 { cx = 80 }
                    else if cx > 80 { cx = -4 }
                    steps += 1
                }
                if steps == 0 {
                    continue
                } else if steps == 3 {
                    let next = Node(x: cx, y: cy)
                    if cx >= 0 && cx <= 78 && cy >= 0 && cy <= 62 && !visited.contains(next) {
                        visited.insert(next)
                        queue.append(next)
                    }
                } else {
                    badStops.append((cur.x, cur.y, dir, steps, cx, cy))
                }
            }
        }

        XCTAssertEqual(visited.count, 248, "Expected all 248 maze lattice nodes to be reachable")
        XCTAssertTrue(badStops.isEmpty, "Found off-lattice wall stops: \(badStops)")

        // Snapper blocked at colour-9 gate going DOWN, ghosts exit UP freely
        XCTAssertFalse(canvas.canMove(x: 39, y: 41, dir: .down, blockGate: true))
        XCTAssertTrue((0..<7).allSatisfy { canvas.canMove(x: 39, y: 31 + $0, dir: .up, blockGate: false) })
        XCTAssertTrue((0..<3).allSatisfy { canvas.canMove(x: 39, y: 38 + $0, dir: .up, blockGate: false) })
    }

    func testGhostsNeverStallInAnyCorner() {
        let game = SnapperGame(highScores: tempScoreStore())
        game.startNewGame()

        // 1. Place ghosts in all 4 outer corners + right-hand mid corner facing directly into walls
        let corners: [(Int, Int, Direction)] = [
            (3, 59, .left),
            (75, 59, .right),
            (3, 5, .left),
            (75, 5, .right),
            (75, 23, .right),
        ]
        for (x, y, dir) in corners {
            game._setStateForTesting(
                mode: .playing,
                player: PlayerActor(x: 39, y: 17, dx: 0, dy: 0, facing: 0),
                ghosts: [
                    GhostActor(slot: 0, x: x, y: y, dx: dir.dx, dy: dir.dy, facing: dir.ghostFacing, state: .normal, colourMask: 0xFF),
                ]
            )
            for _ in 0..<6 {
                game.stepTick(input: InputState())
            }
            let g = game.ghosts[0]
            XCTAssertTrue(g.x != x || g.y != y, "Ghost stalled in corner (\(x), \(y)) facing \(dir)")
        }

        // 2. Run 400 live gameplay ticks with ghosts roaming freely (park player outside maze to avoid death)
        game.startNewGame()
        game._setStateForTesting(
            mode: .playing,
            player: PlayerActor(x: 3, y: 65, dx: 0, dy: 0, facing: 0)
        )
        var lastPos = game.ghosts.map { ($0.x, $0.y) }
        var stallTicks = [Int](repeating: 0, count: game.ghosts.count)

        for tick in 0..<400 {
            game.stepTick(input: InputState())
            XCTAssertEqual(game.mode, .playing, "Game unexpectedly left playing mode at tick \(tick)")
            for i in 0..<game.ghosts.count {
                let cur = (game.ghosts[i].x, game.ghosts[i].y)
                if cur == lastPos[i] {
                    stallTicks[i] += 1
                    XCTAssertLessThanOrEqual(stallTicks[i], 4, "Ghost \(i) stalled at \(cur) on tick \(tick)")
                } else {
                    lastPos[i] = cur
                    stallTicks[i] = 0
                }
            }
        }
    }

    func testCornerTurningBufferLateSnapAndNoShortCircuit() {
        let canvas = MazeCanvas()
        let game = SnapperGame(canvas: canvas, highScores: tempScoreStore())

        // Find a lattice intersection where moving RIGHT continues straight AND UP is also open
        var junction: (Int, Int)?
        for y in stride(from: 5, through: 59, by: 3) {
            for x in stride(from: 6, through: 72, by: 3) {
                if canvas.canMove(x: x, y: y, dir: .right, blockGate: true) &&
                    canvas.canMove(x: x, y: y, dir: .up, blockGate: true) &&
                    canvas.canMove(x: x - 2, y: y, dir: .right, blockGate: true) {
                    junction = (x, y)
                    break
                }
            }
            if junction != nil { break }
        }
        guard let (jx, jy) = junction else {
            return XCTFail("Expected a T/cross junction with right and up open")
        }

        // 1. Holding BOTH right + up while moving right turns UP (no short-circuit)
        game.startNewGame()
        game._setStateForTesting(
            mode: .playing,
            player: PlayerActor(x: jx, y: jy, dx: 1, dy: 0, facing: Direction.right.snapperFacing),
            ghosts: []
        )
        game.stepTick(input: InputState(right: true, up: true))
        XCTAssertEqual(game.player.dy, 1, "Holding right+up at a junction must turn UP")
        XCTAssertEqual(game.player.dx, 0)

        // 2. Pre-turn buffer set 2 units before junction turns UP automatically on arrival
        game._setStateForTesting(
            mode: .playing,
            player: PlayerActor(x: jx - 2, y: jy, dx: 1, dy: 0, facing: Direction.right.snapperFacing),
            ghosts: []
        )
        let bufInput = InputState(right: true, bufferedDirection: .up)
        for _ in 0..<3 {
            game.stepTick(input: bufInput)
        }
        XCTAssertEqual(game.player.x, jx, "Buffered turn should align onto junction column")
        XCTAssertGreaterThan(game.player.y, jy, "Buffered turn should climb into UP corridor")

        // 3. Late-turn forgiveness: 1 unit PAST the junction snaps 1 unit back and enters UP corridor
        game._setStateForTesting(
            mode: .playing,
            player: PlayerActor(x: jx + 1, y: jy, dx: 1, dy: 0, facing: Direction.right.snapperFacing),
            ghosts: []
        )
        game.stepTick(input: InputState(up: true, bufferedDirection: .up))
        XCTAssertEqual(game.player.x, jx, "Late turn should snap 1 unit back onto junction column")
        XCTAssertEqual(game.player.y, jy + 1, "Late turn should immediately advance into UP corridor")
        XCTAssertEqual(game.player.dy, 1)

        // 4. Holding straight carries straight past the junction without taking the side route
        game._setStateForTesting(
            mode: .playing,
            player: PlayerActor(x: jx, y: jy, dx: 1, dy: 0, facing: Direction.right.snapperFacing),
            ghosts: []
        )
        game.stepTick(input: InputState(right: true))
        XCTAssertEqual(game.player.x, jx + 1)
        XCTAssertEqual(game.player.y, jy)

        // 5. Instant 180-degree reversal mid-corridor works immediately
        game.stepTick(input: InputState(left: true))
        XCTAssertEqual(game.player.dx, -1)
        XCTAssertEqual(game.player.dy, 0)
    }

    /// Play waits for the whole fanfare, whose notes last as long as the BBC's.
    func testReadyLastsAsLongAsTheTune() {
        XCTAssertEqual(SnapperAssets.readyTuneLength, 3.4, accuracy: 0.001)
        let game = SnapperGame(highScores: tempScoreStore())
        game.startNewGame()
        XCTAssertEqual(game.mode, .ready)
        for _ in 0..<Int(3.4 * 60) { game.update(dt: 1.0 / 60, input: InputState()) }
        XCTAssertEqual(game.mode, .ready)
        for _ in 0..<12 { game.update(dt: 1.0 / 60, input: InputState()) }
        XCTAssertEqual(game.mode, .playing)
    }
}
