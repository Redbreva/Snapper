import BBCFrame
import CoreGraphics
import simd

typealias RGBA = SIMD4<Float>

func color(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1, intensity: Float = 1) -> RGBA {
    func lin(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
    return RGBA(lin(r) * intensity * a, lin(g) * intensity * a, lin(b) * intensity * a, a)
}

func glow(_ c: RGBA, _ k: Float = 1) -> RGBA { RGBA(c.x * k, c.y * k, c.z * k, 0) }

enum TextAlign { case left, center, right }

struct SpriteInstance {
    var posSize: SIMD4<Float> // x, y (center), w, h
    var uv: SIMD4<Float>      // u0, v0, u1, v1
    var color: SIMD4<Float>   // premultiplied linear RGBA
    var extra: SIMD4<Float>   // x: rotation rad
}

struct SpriteBatch {
    var items: [SpriteInstance] = []
    let atlas: Atlas

    init(atlas: Atlas) {
        self.atlas = atlas
        items.reserveCapacity(4000)
    }

    mutating func sprite(_ name: String, x: Float, y: Float, w: Float, h: Float, rotation: Float = 0, color c: RGBA = RGBA(1, 1, 1, 1)) {
        let r = atlas.rect(name)
        items.append(SpriteInstance(posSize: SIMD4(x, y, w, h), uv: r.uv, color: c, extra: SIMD4(rotation, 0, 0, 0)))
    }

    mutating func rect(x: Float, y: Float, w: Float, h: Float, color c: RGBA) {
        let uv = atlas.rect("white").uv
        let mid = SIMD2((uv.x + uv.z) * 0.5, (uv.y + uv.w) * 0.5)
        items.append(SpriteInstance(posSize: SIMD4(x + w * 0.5, y + h * 0.5, w, h), uv: SIMD4(mid.x, mid.y, mid.x, mid.y), color: c, extra: .zero))
    }

    func textWidth(_ s: String, size: Float, style: FontStyle = .mono, tracking: Float = 0) -> Float {
        guard let table = atlas.glyphs[style] else { return 0 }
        let scale = size / Float(style.pixelSize)
        var w: Float = 0
        for ch in s {
            if let g = table[ch] { w += Float(g.advance) * scale + tracking }
        }
        return max(0, w - tracking)
    }

    mutating func text(_ s: String, x: Float, y: Float, size: Float, style: FontStyle = .mono, align: TextAlign = .left,
                       color c: RGBA, tracking: Float = 0) {
        guard let table = atlas.glyphs[style] else { return }
        let scale = size / Float(style.pixelSize)
        var pen = x
        switch align {
        case .left: break
        case .center: pen -= textWidth(s, size: size, style: style, tracking: tracking) * 0.5
        case .right: pen -= textWidth(s, size: size, style: style, tracking: tracking)
        }
        for ch in s {
            guard let g = table[ch] else { continue }
            if ch != " " {
                let w = Float(g.cell.width) * scale
                let h = Float(g.cell.height) * scale
                let left = pen - Float(g.pad) * scale
                let bottom = y - Float(g.descentPad) * scale
                items.append(SpriteInstance(posSize: SIMD4(left + w * 0.5, bottom + h * 0.5, w, h), uv: g.rect.uv, color: c, extra: .zero))
            }
            pen += Float(g.advance) * scale + tracking
        }
    }

    mutating func glowText(_ s: String, x: Float, y: Float, size: Float, style: FontStyle = .display, align: TextAlign = .center,
                           color c: RGBA, glowStrength: Float = 0.65, tracking: Float = 0) {
        let w = textWidth(s, size: size, style: style, tracking: tracking)
        var cx = x
        switch align {
        case .left: cx = x + w * 0.5
        case .center: break
        case .right: cx = x - w * 0.5
        }
        if glowStrength > 0 {
            sprite("dot", x: cx, y: y + size * 0.34, w: w * 1.18 + size * 1.8, h: size * 2.1, color: glow(c, glowStrength * 0.28))
        }
        text(s, x: x, y: y, size: size, style: style, align: align, color: c, tracking: tracking)
    }
}

extension SpriteBatch: BBCFrameDrawer {
    mutating func bbcRect(x: Float, y: Float, w: Float, h: Float, color: BBCRGBA) {
        rect(x: x, y: y, w: w, h: h, color: color)
    }

    mutating func bbcCenteredText(_ text: String, x: Float, y: Float, size: Float, color: BBCRGBA) {
        self.text(text, x: x, y: y, size: size, style: .mono, align: .center, color: color)
    }
}
