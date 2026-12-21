import Foundation
import simd

/// Lightweight additive particle, shockwave ring, screen shake & flash engine for 2027 Hi-Res mode.
final class VFXEngine {
    struct Particle {
        var x: Float
        var y: Float
        var vx: Float
        var vy: Float
        var size: Float
        var age: Float
        var life: Float
        var col: RGBA
    }

    struct Ring {
        var x: Float
        var y: Float
        var startR: Float
        var endR: Float
        var age: Float
        var life: Float
        var col: RGBA
    }

    var particles: [Particle] = []
    var rings: [Ring] = []
    var shakeMag: Float = 0
    var flashCol = SIMD3<Float>(1, 0.9, 0.4)
    var flashAlpha: Float = 0
    private var seed: UInt64 = 0x2027_534E

    init() {
        particles.reserveCapacity(400)
        rings.reserveCapacity(24)
    }

    private func rnd() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float((seed >> 40) & 0xFFFFFF) / Float(0xFFFFFF)
    }

    func reset() {
        particles.removeAll(keepingCapacity: true)
        rings.removeAll(keepingCapacity: true)
        shakeMag = 0
        flashAlpha = 0
    }

    func spawnPelletPop(x: Float, y: Float) {
        for _ in 0..<5 {
            let a = rnd() * .pi * 2
            let sp = 28 + rnd() * 56
            particles.append(Particle(x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp, size: 6 + rnd() * 6, age: 0, life: 0.22 + rnd() * 0.14, col: color(0.45, 1.0, 0.72, 1.0, intensity: 1.5)))
        }
    }

    func spawnPowerPellet(x: Float, y: Float) {
        rings.append(Ring(x: x, y: y, startR: 10, endR: 130, age: 0, life: 0.45, col: color(0.35, 1.0, 0.78, 1.0, intensity: 2.0)))
        for _ in 0..<20 {
            let a = rnd() * .pi * 2
            let sp = 45 + rnd() * 140
            particles.append(Particle(x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp, size: 9 + rnd() * 9, age: 0, life: 0.38 + rnd() * 0.25, col: color(0.35, 1.0, 0.85, 1.0, intensity: 1.8)))
        }
        shakeMag = max(shakeMag, 4.5)
        flashCol = SIMD3(0.15, 0.85, 0.55)
        flashAlpha = max(flashAlpha, 0.06)
    }

    func spawnGhostEat(x: Float, y: Float) {
        rings.append(Ring(x: x, y: y, startR: 14, endR: 110, age: 0, life: 0.38, col: color(0.45, 0.82, 1.0, 1.0, intensity: 2.2)))
        for _ in 0..<24 {
            let a = rnd() * .pi * 2
            let sp = 60 + rnd() * 180
            particles.append(Particle(x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp, size: 10 + rnd() * 10, age: 0, life: 0.35 + rnd() * 0.28, col: color(0.4, 0.85, 1.0, 1.0, intensity: 2.0)))
        }
        shakeMag = max(shakeMag, 6.0)
        flashCol = SIMD3(0.3, 0.7, 1.0)
        flashAlpha = max(flashAlpha, 0.18)
    }

    func spawnFruitEat(x: Float, y: Float) {
        rings.append(Ring(x: x, y: y, startR: 10, endR: 92, age: 0, life: 0.42, col: color(1.0, 0.92, 0.3, 1.0, intensity: 2.0)))
        for _ in 0..<18 {
            let a = rnd() * .pi * 2
            let sp = 42 + rnd() * 130
            particles.append(Particle(x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp, size: 8 + rnd() * 8, age: 0, life: 0.34 + rnd() * 0.24, col: color(1.0, 0.86, 0.22, 1.0, intensity: 1.9)))
        }
    }

    func spawnDeathBurst(x: Float, y: Float) {
        rings.append(Ring(x: x, y: y, startR: 12, endR: 150, age: 0, life: 0.58, col: color(1.0, 0.82, 0.22, 1.0, intensity: 2.4)))
        for _ in 0..<36 {
            let a = rnd() * .pi * 2
            let sp = 55 + rnd() * 210
            let warm = rnd() > 0.35
            let c = warm ? color(1.0, 0.85, 0.18, 1.0, intensity: 2.1) : color(1.0, 0.35, 0.15, 1.0, intensity: 1.8)
            particles.append(Particle(x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp, size: 10 + rnd() * 12, age: 0, life: 0.45 + rnd() * 0.38, col: c))
        }
        shakeMag = max(shakeMag, 9.5)
        flashCol = SIMD3(1.0, 0.45, 0.18)
        flashAlpha = max(flashAlpha, 0.28)
    }

    func update(dt: Float) {
        if !particles.isEmpty {
            particles = particles.compactMap { p in
                var q = p
                q.age += dt
                guard q.age < q.life else { return nil }
                q.x += q.vx * dt
                q.y += q.vy * dt
                q.vx *= max(0, 1 - dt * 2.8)
                q.vy *= max(0, 1 - dt * 2.8)
                return q
            }
        }
        if !rings.isEmpty {
            rings = rings.compactMap { r in
                var q = r
                q.age += dt
                return q.age < q.life ? q : nil
            }
        }
        shakeMag = max(0, shakeMag - dt * 22.0)
        flashAlpha = max(0, flashAlpha - dt * 1.4)
    }

    func draw(into additive: inout SpriteBatch) {
        for r in rings {
            let t = r.age / r.life
            let rad = r.startR + (r.endR - r.startR) * (1 - pow(1 - t, 3))
            let a = (1 - t) * (1 - t)
            additive.sprite("ring", x: r.x, y: r.y, w: rad * 2, h: rad * 2, color: glow(r.col, a))
        }
        for p in particles {
            let t = p.age / p.life
            let a = (1 - t) * (1 - t)
            let s = p.size * (1 - t * 0.45)
            additive.sprite("dot", x: p.x, y: p.y, w: s, h: s, color: glow(p.col, a))
        }
    }

    func currentShakeUV(picW: Float, picH: Float) -> SIMD2<Float> {
        guard shakeMag > 0.05 else { return .zero }
        let dx = (rnd() * 2 - 1) * shakeMag / picW
        let dy = (rnd() * 2 - 1) * shakeMag / picH
        return SIMD2(dx, dy)
    }
}
