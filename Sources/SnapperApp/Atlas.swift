import AppKit
import BBCFrame
import CoreGraphics
import CoreText
import Foundation
import Metal
import simd

struct AtlasRect {
    let uv: SIMD4<Float>
    let w: Int
    let h: Int
}

enum FontStyle: CaseIterable {
    case mono
    case display

    var pixelSize: Int {
        switch self {
        case .mono: return 34
        case .display: return 72
        }
    }

    var ctFont: CTFont {
        CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(pixelSize), nil)
    }
}

struct GlyphInfo {
    let rect: AtlasRect
    let cell: CGSize
    let advance: CGFloat
    let pad: CGFloat
    let descentPad: CGFloat
}

final class Atlas {
    let texture: MTLTexture
    let size: Int = 2048
    private var rects: [String: AtlasRect] = [:]
    var glyphs: [FontStyle: [Character: GlyphInfo]] = [:]

    init?(device: MTLDevice) {
        let size = 2048
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        var rects: [String: AtlasRect] = [:]
        var glyphs: [FontStyle: [Character: GlyphInfo]] = [:]
        var cursorX = 4
        var cursorY = 4
        var rowH = 0

        /// Packs a CoreGraphics top-down bitmap directly WITHOUT vertical flipping
        /// (matches UV convention v0 = bottom, v1 = top).
        func packRGBA(name: String?, w: Int, h: Int, data: [UInt8]) -> AtlasRect {
            if cursorX + w + 4 >= size {
                cursorX = 4
                cursorY += rowH + 4
                rowH = 0
            }
            let x0 = cursorX
            let y0 = cursorY
            for r in 0..<h {
                let dst = ((y0 + r) * size + x0) * 4
                let src = r * w * 4
                pixels.replaceSubrange(dst..<(dst + w * 4), with: data[src..<(src + w * 4)])
            }
            cursorX += w + 4
            rowH = max(rowH, h)
            let f = Float(size)
            let rect = AtlasRect(
                uv: SIMD4(Float(x0) / f, Float(y0 + h) / f, Float(x0 + w) / f, Float(y0) / f),
                w: w, h: h
            )
            if let n = name { rects[n] = rect }
            return rect
        }

        // Solid white & VFX sprites
        _ = packRGBA(name: "white", w: 8, h: 8, data: [UInt8](repeating: 255, count: 8 * 8 * 4))
        _ = packRGBA(name: "dot", w: 64, h: 64, data: HiResArtwork.renderGlowDot())
        _ = packRGBA(name: "ring", w: 128, h: 128, data: HiResArtwork.renderRing())

        // 2027 Hi-Res Snapper chomp frames (4 smooth jaw angles, upright both right & left) & death frames (5)
        let mouthAngles: [CGFloat] = [0.02, 0.28, 0.56, 0.84]
        for (i, a) in mouthAngles.enumerated() {
            _ = packRGBA(name: "snapper_\(i)", w: 128, h: 128, data: HiResArtwork.renderSnapper(mouthAngle: a, facingLeft: false))
            _ = packRGBA(name: "snapper_left_\(i)", w: 128, h: 128, data: HiResArtwork.renderSnapper(mouthAngle: a, facingLeft: true))
        }
        for s in 0..<5 {
            _ = packRGBA(name: "snapper_death_\(s)", w: 128, h: 128, data: HiResArtwork.renderSnapperDeath(stage: s))
        }

        // 4 glossy ghosts × 2 skirt frames
        for slot in 0..<4 {
            for phase in 0..<2 {
                _ = packRGBA(name: "ghost_\(slot)_\(phase)", w: 128, h: 128, data: HiResArtwork.renderGhostBody(slot: slot, phase: phase))
            }
        }

        // Frightened ghost shells (blue + flash white)
        for phase in 0..<2 {
            _ = packRGBA(name: "ghost_fright_blue_\(phase)", w: 128, h: 128, data: HiResArtwork.renderGhostFrightened(flashWhite: false, phase: phase))
            _ = packRGBA(name: "ghost_fright_white_\(phase)", w: 128, h: 128, data: HiResArtwork.renderGhostFrightened(flashWhite: true, phase: phase))
        }
        _ = packRGBA(name: "fright_face_blue", w: 128, h: 128, data: HiResArtwork.renderGhostFrightenedFace(flashWhite: false))
        _ = packRGBA(name: "fright_face_white", w: 128, h: 128, data: HiResArtwork.renderGhostFrightenedFace(flashWhite: true))

        // Ghost eyes (facing 0=L, 1=R, 2=U, 3=D)
        for f in 0..<4 {
            _ = packRGBA(name: "eyes_\(f)", w: 128, h: 128, data: HiResArtwork.renderGhostEyes(facing: f))
        }

        // Energy pellets & pulsing power orbs
        _ = packRGBA(name: "pellet_orb", w: 64, h: 64, data: HiResArtwork.renderPelletOrb())
        _ = packRGBA(name: "power_orb", w: 128, h: 128, data: HiResArtwork.renderPowerOrb())

        // 8 sculpted bonus fruits (sprite IDs 0x0E..0x15)
        for i in 0..<8 {
            _ = packRGBA(name: "fruit_\(i)", w: 128, h: 128, data: HiResArtwork.renderFruit(index: i))
        }

        let title = TitleLogo.Style(fade: [(0, CGColor(srgbRed: 1, green: 1, blue: 0.85, alpha: 1)), (0.42, CGColor(srgbRed: 1, green: 0.9, blue: 0.2, alpha: 1)), (0.6, CGColor(srgbRed: 0.55, green: 0.92, blue: 0.22, alpha: 1)), (1, CGColor(srgbRed: 0.05, green: 0.5, blue: 0.3, alpha: 1))], glow: CGColor(srgbRed: 0.6, green: 1, blue: 0.3, alpha: 1))
        if let logo = TitleLogo.pixels("SNAPPER", width: 1200, height: 280, style: title) {
            _ = packRGBA(name: "logo", w: 1200, h: 280, data: logo)
        }

        // Crisp ASCII glyphs for both font styles
        for style in FontStyle.allCases {
            var table: [Character: GlyphInfo] = [:]
            let font = style.ctFont
            let ascent = CTFontGetAscent(font)
            let descent = CTFontGetDescent(font)
            let pad: CGFloat = 4
            for code in Array(32...126) + [0xB7] {
                guard let scalar = UnicodeScalar(code) else { continue }
                let ch = Character(scalar)
                let str = NSAttributedString(string: String(ch), attributes: [
                    .font: font,
                    .foregroundColor: NSColor.white,
                ])
                let line = CTLineCreateWithAttributedString(str)
                let adv = CTLineGetTypographicBounds(line, nil, nil, nil)
                let cw = max(8, Int(ceil(adv + pad * 2)))
                let chPx = max(8, Int(ceil(ascent + descent + pad * 2)))
                var img = [UInt8](repeating: 0, count: cw * chPx * 4)
                let cs = CGColorSpaceCreateDeviceRGB()
                if let ctx = CGContext(
                    data: &img, width: cw, height: chPx,
                    bitsPerComponent: 8, bytesPerRow: cw * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    ctx.setShouldAntialias(true)
                    ctx.textPosition = CGPoint(x: pad, y: descent + pad)
                    CTLineDraw(line, ctx)
                }
                let r = packRGBA(name: nil, w: cw, h: chPx, data: img)
                table[ch] = GlyphInfo(rect: r, cell: CGSize(width: cw, height: chPx), advance: CGFloat(adv), pad: pad, descentPad: descent + pad)
            }
            glyphs[style] = table
        }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb,
            width: size, height: size, mipmapped: false
        )
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        tex.replace(
            region: MTLRegionMake2D(0, 0, size, size),
            mipmapLevel: 0,
            withBytes: pixels,
            bytesPerRow: size * 4
        )
        self.texture = tex
        self.rects = rects
        self.glyphs = glyphs
    }

    func rect(_ name: String) -> AtlasRect {
        rects[name] ?? rects["white"]!
    }
}
