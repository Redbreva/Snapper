import AppKit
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
        switch self {
        case .mono:
            return CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(pixelSize), nil)
        case .display:
            return CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(pixelSize), nil)
        }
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
    let size: Int = 1024
    private var rects: [String: AtlasRect] = [:]
    var glyphs: [FontStyle: [Character: GlyphInfo]] = [:]

    private var cursorX = 2
    private var cursorY = 2
    private var rowH = 0
    private var pixels: [UInt8]

    init?(device: MTLDevice) {
        let size = 1024
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        var rects: [String: AtlasRect] = [:]
        var glyphs: [FontStyle: [Character: GlyphInfo]] = [:]
        var cursorX = 2
        var cursorY = 2
        var rowH = 0

        func packRGBA(name: String?, w: Int, h: Int, data: [UInt8]) -> AtlasRect {
            if cursorX + w + 2 >= size {
                cursorX = 2
                cursorY += rowH + 2
                rowH = 0
            }
            let x0 = cursorX
            let y0 = cursorY
            for r in 0..<h {
                let dst = ((y0 + r) * size + x0) * 4
                let src = r * w * 4
                pixels.replaceSubrange(dst..<(dst + w * 4), with: data[src..<(src + w * 4)])
            }
            cursorX += w + 2
            rowH = max(rowH, h)
            let f = Float(size)
            // CoreGraphics drew text upright with y-up in bitmap memory.
            let rect = AtlasRect(
                uv: SIMD4(Float(x0) / f, Float(y0 + h) / f, Float(x0 + w) / f, Float(y0) / f),
                w: w, h: h
            )
            if let n = name { rects[n] = rect }
            return rect
        }

        // Solid white texel for rects
        _ = packRGBA(name: "white", w: 8, h: 8, data: [UInt8](repeating: 255, count: 8 * 8 * 4))

        // Pack crisp ASCII glyphs for both styles
        for style in FontStyle.allCases {
            var table: [Character: GlyphInfo] = [:]
            let font = style.ctFont
            let ascent = CTFontGetAscent(font)
            let descent = CTFontGetDescent(font)
            let pad: CGFloat = 4
            for code in 32...126 {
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
        self.pixels = []
    }

    func rect(_ name: String) -> AtlasRect {
        rects[name] ?? rects["white"]!
    }

    private func packRGBA(name: String?, w: Int, h: Int, data: [UInt8]) -> AtlasRect {
        if cursorX + w + 2 >= size {
            cursorX = 2
            cursorY += rowH + 2
            rowH = 0
        }
        let x0 = cursorX
        let y0 = cursorY
        for r in 0..<h {
            let dst = ((y0 + r) * size + x0) * 4
            let src = r * w * 4
            pixels.replaceSubrange(dst..<(dst + w * 4), with: data[src..<(src + w * 4)])
        }
        cursorX += w + 2
        rowH = max(rowH, h)
        let f = Float(size)
        // NOTE: y=0 at top in PNG/CoreGraphics bitmap memory; CoreGraphics drew text upright with y-up.
        let rect = AtlasRect(
            uv: SIMD4(Float(x0) / f, Float(y0 + h) / f, Float(x0 + w) / f, Float(y0) / f),
            w: w, h: h
        )
        if let n = name { rects[n] = rect }
        return rect
    }
}
