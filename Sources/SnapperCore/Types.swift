import Foundation

public enum GameMode: Int, Sendable {
    case title = 0
    case ready = 1
    case playing = 2
    case dying = 3
    case levelComplete = 4
    case gameOver = 5
    case highScores = 6
    case highScoreEntry = 7
    case controls = 8
    case paused = 9
}

public enum Direction: Int, CaseIterable, Sendable {
    case left = 0
    case right = 1
    case up = 2
    case down = 3

    /// Logical coordinate delta in Acornsoft Snapper space.
    /// IMPORTANT: `screen_y = (257 - 4 * y) & 0xFF`, so `dy = +1` moves UP on screen
    /// and `dy = -1` moves DOWN on screen.
    public var dx: Int {
        switch self {
        case .left: return -1
        case .right: return 1
        case .up, .down: return 0
        }
    }

    public var dy: Int {
        switch self {
        case .up: return 1
        case .down: return -1
        case .left, .right: return 0
        }
    }

    /// Snapper sprite facing order (`&18..&1B`, `&1C..&1F`): LEFT=0, UP=1, DOWN=2, RIGHT=3.
    public var snapperFacing: Int {
        switch self {
        case .left: return 0
        case .up: return 1
        case .down: return 2
        case .right: return 3
        }
    }

    /// Ghost sprite facing order (`&00..&03`, `&04..&07`, eyes `&08..&0B`): LEFT=0, RIGHT=1, UP=2, DOWN=3.
    public var ghostFacing: Int {
        switch self {
        case .left: return 0
        case .right: return 1
        case .up: return 2
        case .down: return 3
        }
    }

    public static func fromGhostFacing(_ facing: Int) -> Direction {
        switch facing & 3 {
        case 0: return .left
        case 1: return .right
        case 2: return .up
        default: return .down
        }
    }

    public static func fromRouteCode(_ code: Int) -> Direction {
        // route_dx = [0, +1, 0, -1], route_dy = [+1, 0, -1, 0]
        switch code & 3 {
        case 0: return .up
        case 1: return .right
        case 2: return .down
        default: return .left
        }
    }

    public var opposite: Direction {
        switch self {
        case .left: return .right
        case .right: return .left
        case .up: return .down
        case .down: return .up
        }
    }
}

public enum GhostState: Int, Sendable {
    case normal = 0
    case frightened = 0x80
    case eaten = 0xFF
}

public struct PlayerActor: Sendable, Equatable {
    public var x: Int
    public var y: Int
    public var dx: Int
    public var dy: Int
    public var facing: Int // Snapper facing: 0=L, 1=U, 2=D, 3=R
    public var animPhase: Int

    public init(x: Int = 38, y: Int = 17, dx: Int = -1, dy: Int = 0, facing: Int = 0, animPhase: Int = 0) {
        self.x = x
        self.y = y
        self.dx = dx
        self.dy = dy
        self.facing = facing
        self.animPhase = animPhase
    }
}

public struct GhostActor: Sendable, Equatable {
    public var slot: Int
    public var x: Int
    public var y: Int
    public var dx: Int
    public var dy: Int
    public var facing: Int // Ghost facing: 0=L, 1=R, 2=U, 3=D
    public var state: GhostState
    public var patrolCounter: Int
    public var routePhase: Int
    public var routeDirection: Int
    public var moveBypass: Bool
    public var colourMask: UInt8

    public init(
        slot: Int,
        x: Int,
        y: Int,
        dx: Int = 0,
        dy: Int = 1,
        facing: Int = 2,
        state: GhostState = .normal,
        patrolCounter: Int = 0,
        routePhase: Int = 0,
        routeDirection: Int = 0,
        moveBypass: Bool = false,
        colourMask: UInt8 = 0xFF
    ) {
        self.slot = slot
        self.x = x
        self.y = y
        self.dx = dx
        self.dy = dy
        self.facing = facing
        self.state = state
        self.patrolCounter = patrolCounter
        self.routePhase = routePhase
        self.routeDirection = routeDirection
        self.moveBypass = moveBypass
        self.colourMask = colourMask
    }
}

public struct FruitState: Sendable, Equatable {
    public var active: Bool
    public var spriteID: Int
    public var timer: Int

    public init(active: Bool = false, spriteID: Int = 0, timer: Int = 0) {
        self.active = active
        self.spriteID = spriteID
        self.timer = timer
    }
}

public struct ScorePopup: Sendable, Equatable {
    public var x: Int
    public var y: Int
    public var value: Int
    public var ticksRemaining: Int

    public init(x: Int, y: Int, value: Int, ticksRemaining: Int) {
        self.x = x
        self.y = y
        self.value = value
        self.ticksRemaining = ticksRemaining
    }
}

public enum SoundEvent: Equatable, Sendable {
    case readyTune
    case pellet
    case energizerHum(pitch: UInt8)
    case fruitEat
    case ghostEat
    case deathSweep(stage: Int)
    case silenceEnergizer
    case silenceAll
}

public enum HapticEvent: Equatable, Sendable {
    case powerPellet
    case ghostEat
    case playerDeath
}

public struct InputState: Equatable, Sendable {
    public var left: Bool
    public var right: Bool
    public var up: Bool
    public var down: Bool
    public var bufferedDirection: Direction?

    public init(
        left: Bool = false,
        right: Bool = false,
        up: Bool = false,
        down: Bool = false,
        bufferedDirection: Direction? = nil
    ) {
        self.left = left
        self.right = right
        self.up = up
        self.down = down
        self.bufferedDirection = bufferedDirection
    }

    public func isHeld(_ dir: Direction) -> Bool {
        switch dir {
        case .left: return left
        case .right: return right
        case .up: return up
        case .down: return down
        }
    }
}

/// Deterministic Xorshift PRNG for reproducible tests and authentic timing jitter.
public struct SnapperRNG: Sendable {
    private var state: UInt64

    public init(seed: UInt64 = 0x5A41_5050_4552_1982) {
        self.state = seed == 0 ? 1 : seed
    }

    public mutating func nextUInt8() -> UInt8 {
        var x = state
        x ^= x << 13
        x ^= x >> 7
        x ^= x << 17
        state = x
        return UInt8((x >> 24) & 0xFF)
    }
}
