import CoreGraphics
import Foundation
import SnapperCore

/// Procedural 2027 Hi-Res artwork generator (CoreGraphics PBR-inspired glossy shading,
/// subsurface glows, specular rims, sculpted neon-bevel maze driven directly from `MazeCanvas`).
enum HiResArtwork {
    static let mazeTexW = 640
    static let mazeTexH = 1024

    // MARK: - Helpers

    private static func makeCtx(w: Int, h: Int) -> (CGContext, UnsafeMutableRawPointer)? {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = ctx.data else { return nil }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        return (ctx, data)
    }

    private static func copyOut(data: UnsafeMutableRawPointer, w: Int, h: Int) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        buf.withUnsafeMutableBytes { dst in
            dst.baseAddress!.copyMemory(from: data, byteCount: w * h * 4)
        }
        return buf
    }

    private static func cg(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: a)
    }

    // MARK: - Sculpted Neon-Bevel Maze Texture (top-down 640x1024 RGBA)

    /// Generates a crisp 4× upscaled sculpted neon-bevel maze directly from `MazeCanvas.staticLayer`.
    /// Wall pixels match the exact collision geometry pixel-for-pixel.
    static func renderMazeTexture(canvas: MazeCanvas, flashWhite: Bool) -> [UInt8] {
        let srcW = MazeCanvas.width   // 160
        let srcH = MazeCanvas.height  // 256
        let scale = 4
        let outW = mazeTexW
        let outH = mazeTexH
        var out = [UInt8](repeating: 0, count: outW * outH * 4)

        // Build binary wall & door masks at 160x256
        var wallMask = [Float](repeating: 0, count: srcW * srcH)
        var doorMask = [Float](repeating: 0, count: srcW * srcH)
        for y in 0..<srcH {
            for x in 0..<srcW {
                let c = canvas.staticLayer[y * srcW + x]
                if c == MazeCanvas.wallColour {
                    wallMask[y * srcW + x] = 1
                } else if c == 13 {
                    doorMask[y * srcW + x] = 1
                }
            }
        }

        // Compute smooth bilinear distance/density field for bevel shading
        @inline(__always)
        func sampleMask(_ m: [Float], _ fx: Float, _ fy: Float) -> Float {
            let x = max(0, min(Float(srcW - 1), fx))
            let y = max(0, min(Float(srcH - 1), fy))
            let x0 = Int(x), y0 = Int(y)
            let x1 = min(srcW - 1, x0 + 1), y1 = min(srcH - 1, y0 + 1)
            let tx = x - Float(x0), ty = y - Float(y0)
            let a = m[y0 * srcW + x0] * (1 - tx) + m[y0 * srcW + x1] * tx
            let b = m[y1 * srcW + x0] * (1 - tx) + m[y1 * srcW + x1] * tx
            return a * (1 - ty) + b * ty
        }

        // Precompute subtle glow field around walls (box blur approximation in 160x256 space)
        var glowA = [Float](repeating: 0, count: srcW * srcH)
        var glowB = [Float](repeating: 0, count: srcW * srcH)
        for y in 0..<srcH {
            for x in 0..<srcW {
                var sum: Float = 0
                for dx in -2...2 {
                    let sx = max(0, min(srcW - 1, x + dx))
                    sum += wallMask[y * srcW + sx]
                }
                glowA[y * srcW + x] = sum / 5.0
            }
        }
        for y in 0..<srcH {
            for x in 0..<srcW {
                var sum: Float = 0
                for dy in -2...2 {
                    let sy = max(0, min(srcH - 1, y + dy))
                    sum += glowA[sy * srcW + x]
                }
                glowB[y * srcW + x] = sum / 5.0
            }
        }

        // Render top-down 640x1024 RGBA (premultiplied)
        for oy in 0..<outH {
            let fy = (Float(oy) + 0.5) / Float(scale) - 0.5
            for ox in 0..<outW {
                let fx = (Float(ox) + 0.5) / Float(scale) - 0.5
                let w = sampleMask(wallMask, fx, fy)
                let g = sampleMask(glowB, fx, fy)
                let d = sampleMask(doorMask, fx, fy)

                var r: Float = 0
                var gr: Float = 0
                var b: Float = 0
                var a: Float = 0

                // Soft outer ambient glow + corridor drop shadow
                if g > 0.02 {
                    let rimGlow = pow(min(1, g * 1.4), 1.6) * 0.42
                    if flashWhite {
                        r += rimGlow * 0.85
                        gr += rimGlow * 0.92
                        b += rimGlow * 1.0
                    } else {
                        r += rimGlow * 0.12
                        gr += rimGlow * 0.44
                        b += rimGlow * 1.0
                    }
                    a = max(a, rimGlow * 0.72)
                }

                // Sculpted wall body & luminous bevel edge
                if w > 0.18 {
                    // Check neighboring density to highlight outer rims crisply
                    let nU = sampleMask(wallMask, fx, fy - 0.85)
                    let nD = sampleMask(wallMask, fx, fy + 0.85)
                    let nL = sampleMask(wallMask, fx - 0.85, fy)
                    let nR = sampleMask(wallMask, fx + 0.85, fy)
                    let edge = max(0, min(1, (1 - min(min(nU, nD), min(nL, nR))) * 1.35))
                    let topBias = max(0, min(1, (nD - nU) * 0.5 + 0.5))

                    let body = min(1, max(0, (w - 0.18) / 0.55))
                    // Interior deep metallic navy-indigo + bright neon rim
                    var wr: Float, wg: Float, wb: Float
                    if flashWhite {
                        wr = 0.58 + edge * 0.42
                        wg = 0.66 + edge * 0.34
                        wb = 0.78 + edge * 0.22
                    } else {
                        wr = 0.05 + edge * (0.20 + topBias * 0.16)
                        wg = 0.16 + edge * (0.58 + topBias * 0.20)
                        wb = 0.48 + edge * 0.52
                    }
                    // Premultiplied blend over glow
                    r = r * (1 - body) + wr * body
                    gr = gr * (1 - body) + wg * body
                    b = b * (1 - body) + wb * body
                    a = max(a, body)
                }

                // Glowing holographic magenta ghost-house barrier
                if d > 0.15 {
                    let stripe = 0.72 + 0.28 * sin(fx * 2.2)
                    let da = min(1, d * 1.4)
                    let dr: Float = 1.0 * stripe
                    let dg: Float = 0.22 * stripe
                    let db: Float = 0.92 * stripe
                    r = r * (1 - da) + dr * da
                    gr = gr * (1 - da) + dg * da
                    b = b * (1 - da) + db * da
                    a = max(a, da)
                }

                let idx = (oy * outW + ox) * 4
                out[idx] = UInt8(max(0, min(255, Int(r * 255))))
                out[idx + 1] = UInt8(max(0, min(255, Int(gr * 255))))
                out[idx + 2] = UInt8(max(0, min(255, Int(b * 255))))
                out[idx + 3] = UInt8(max(0, min(255, Int(a * 255))))
            }
        }
        return out
    }

    // MARK: - Hero Snapper (Glossy 3D Sunlit Gold Sphere, upright eyes for both left & right)

    static func drawSnapper(in ctx: CGContext, rect: CGRect, mouthAngleRad: CGFloat, facingLeft: Bool = false) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let cx = rect.midX
        let cy = rect.midY
        let r = min(rect.width, rect.height) * 0.42

        ctx.saveGState()

        // Subtle warm rim aura
        if let g = CGGradient(colorsSpace: cs, colors: [
            cg(1.0, 0.85, 0.12, 0.12),
            cg(1.0, 0.65, 0.0, 0.0),
        ] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: r * 0.65, endCenter: CGPoint(x: cx, y: cy), endRadius: r * 1.15, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        // Body wedge path (keeps dome highlight & eye upright on top when facing left!)
        let path = CGMutablePath()
        if mouthAngleRad < 0.03 {
            path.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        } else if facingLeft {
            path.move(to: CGPoint(x: cx + r * 0.08, y: cy))
            path.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: .pi + mouthAngleRad, endAngle: .pi - mouthAngleRad, clockwise: false)
            path.closeSubpath()
        } else {
            path.move(to: CGPoint(x: cx - r * 0.08, y: cy))
            path.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: mouthAngleRad, endAngle: .pi * 2 - mouthAngleRad, clockwise: false)
            path.closeSubpath()
        }

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()

        // 3D sunlit gold sphere gradient (lit consistently from upper-left)
        if let g = CGGradient(colorsSpace: cs, colors: [
            cg(1.0, 0.99, 0.72, 1.0),
            cg(1.0, 0.88, 0.12, 1.0),
            cg(0.92, 0.60, 0.04, 1.0),
            cg(0.58, 0.30, 0.02, 1.0),
        ] as CFArray, locations: [0.0, 0.32, 0.76, 1.0]) {
            ctx.drawRadialGradient(
                g,
                startCenter: CGPoint(x: cx - r * 0.28, y: cy + r * 0.38),
                startRadius: r * 0.05,
                endCenter: CGPoint(x: cx, y: cy),
                endRadius: r * 1.06,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Glossy top specular dome glint
        ctx.setFillColor(cg(1, 1, 0.96, 0.55))
        ctx.fillEllipse(in: CGRect(x: cx - r * 0.42, y: cy + r * 0.36, width: r * 0.50, height: r * 0.24))

        ctx.restoreGState()

        // Crisp subtle rim stroke
        ctx.addPath(path)
        ctx.setStrokeColor(cg(1.0, 0.96, 0.45, 0.85))
        ctx.setLineWidth(max(1.5, r * 0.05))
        ctx.strokePath()

        // Sleek dark obsidian eye (always upright on top!)
        let ex = cx + (facingLeft ? -r * 0.10 : r * 0.10)
        let ey = cy + r * 0.42
        let er = r * 0.12
        ctx.setFillColor(cg(0.08, 0.06, 0.02, 0.92))
        ctx.fillEllipse(in: CGRect(x: ex - er, y: ey - er * 1.15, width: er * 2, height: er * 2.3))
        ctx.setFillColor(cg(1, 1, 1, 0.85))
        ctx.fillEllipse(in: CGRect(x: ex - er * 0.45, y: ey + er * 0.22, width: er * 0.7, height: er * 0.7))

        ctx.restoreGState()
    }

    static func renderSnapper(mouthAngle: CGFloat, facingLeft: Bool = false) -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 128, h: 128) else { return [] }
        drawSnapper(in: ctx, rect: CGRect(x: 0, y: 0, width: 128, height: 128), mouthAngleRad: mouthAngle, facingLeft: facingLeft)
        return copyOut(data: data, w: 128, h: 128)
    }

    static func renderSnapperDeath(stage: Int) -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 128, h: 128) else { return [] }
        let cs = CGColorSpaceCreateDeviceRGB()
        let cx: CGFloat = 64, cy: CGFloat = 64
        let frac = CGFloat(stage) / 4.0
        if stage < 4 {
            let mouth = 0.35 + frac * 2.25
            drawSnapper(in: ctx, rect: CGRect(x: 8 + frac * 10, y: 8 + frac * 10, width: 112 - frac * 20, height: 112 - frac * 20), mouthAngleRad: mouth)
        } else {
            // Radiant golden starburst finale
            if let g = CGGradient(colorsSpace: cs, colors: [
                cg(1, 1, 0.95, 1),
                cg(1, 0.82, 0.1, 0.9),
                cg(1, 0.4, 0.0, 0.0),
            ] as CFArray, locations: [0, 0.35, 1]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 2, endCenter: CGPoint(x: cx, y: cy), endRadius: 56, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.setStrokeColor(cg(1, 0.96, 0.45, 0.95))
            ctx.setLineWidth(6)
            ctx.setLineCap(.round)
            for k in 0..<8 {
                let ang = CGFloat(k) * .pi / 4.0 + 0.2
                ctx.move(to: CGPoint(x: cx + cos(ang) * 16, y: cy + sin(ang) * 16))
                ctx.addLine(to: CGPoint(x: cx + cos(ang) * 52, y: cy + sin(ang) * 52))
            }
            ctx.strokePath()
        }
        return copyOut(data: data, w: 128, h: 128)
    }

    // MARK: - Glossy Sculpted Ghosts (dome on TOP in CG y-up coordinates!)

    static func drawGhostBody(
        in ctx: CGContext,
        rect: CGRect,
        topCol: CGColor,
        midCol: CGColor,
        deepCol: CGColor,
        rimCol: CGColor,
        phase: Int,
        flashWhite: Bool = false,
        bodyAlpha: CGFloat = 0.76
    ) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let cx = rect.midX
        let w = rect.width * 0.72
        let h = rect.height * 0.80
        let left = cx - w * 0.5
        let right = cx + w * 0.5
        let top = rect.midY + h * 0.48
        let bottom = rect.midY - h * 0.46
        let domeR = w * 0.5
        let domeCY = top - domeR

        ctx.saveGState()

        // Subtle outer neon halo
        if let hg = CGGradient(colorsSpace: cs, colors: [rimCol.copy(alpha: 0.12)!, cg(0, 0, 0, 0)] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(hg, startCenter: CGPoint(x: cx, y: rect.midY + h * 0.05), startRadius: w * 0.2, endCenter: CGPoint(x: cx, y: rect.midY), endRadius: w * 0.78, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        // Smooth ghost silhouette path (dome at top, scalloped wavy skirt at bottom)
        let p = CGMutablePath()
        p.addArc(center: CGPoint(x: cx, y: domeCY), radius: domeR, startAngle: 0, endAngle: .pi, clockwise: false)
        p.addLine(to: CGPoint(x: left, y: bottom + h * 0.09))

        let waves = 3
        let segW = w / CGFloat(waves)
        let amp = h * 0.11
        let shift: CGFloat = (phase & 1) == 0 ? 1 : -1
        for i in 0..<waves {
            let x0 = left + CGFloat(i) * segW
            let x1 = x0 + segW * 0.5
            let x2 = x0 + segW
            let dipY = bottom + ((i % 2 == 0) ? (shift > 0 ? 0 : amp * 1.15) : (shift > 0 ? amp * 1.15 : 0))
            let endY = bottom + ((i % 2 == 0) ? (shift > 0 ? amp * 0.95 : amp * 0.15) : (shift > 0 ? amp * 0.15 : amp * 0.95))
            p.addQuadCurve(to: CGPoint(x: x2, y: endY), control: CGPoint(x: x1, y: dipY))
        }
        p.addLine(to: CGPoint(x: right, y: domeCY))
        p.closeSubpath()

        ctx.saveGState()
        ctx.addPath(p)
        ctx.clip()

        let gradColors = [topCol, midCol, deepCol].map {
            bodyAlpha < 1.0 ? ($0.copy(alpha: $0.alpha * bodyAlpha) ?? $0) : $0
        }
        if let g = CGGradient(colorsSpace: cs, colors: gradColors as CFArray, locations: [0.0, 0.45, 1.0]) {
            ctx.drawRadialGradient(
                g,
                startCenter: CGPoint(x: cx - w * 0.20, y: top - domeR * 0.42),
                startRadius: 4,
                endCenter: CGPoint(x: cx, y: rect.midY - h * 0.1),
                endRadius: h * 0.78,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Translucent ceramic sheen on dome
        ctx.setFillColor(cg(1, 1, 1, flashWhite ? 0.55 : 0.42))
        ctx.fillEllipse(in: CGRect(x: cx - w * 0.30, y: top - domeR * 0.72, width: w * 0.38, height: w * 0.20))

        ctx.restoreGState()

        ctx.addPath(p)
        ctx.setStrokeColor(rimCol.copy(alpha: 0.98)!)
        ctx.setLineWidth(max(1.8, w * 0.038))
        ctx.strokePath()

        ctx.restoreGState()
    }

    static func drawGhostFrightenedFace(in ctx: CGContext, rect: CGRect, flashWhite: Bool) {
        let cx = rect.midX
        let w = rect.width * 0.72
        let h = rect.height * 0.80
        let top = rect.midY + h * 0.48
        let domeR = w * 0.5
        let domeCY = top - domeR

        ctx.saveGState()
        let eyeY = domeCY + domeR * 0.08
        let eyeCol = flashWhite ? cg(1.0, 0.12, 0.22, 1.0) : cg(1.0, 0.88, 0.96, 1.0)
        ctx.setFillColor(eyeCol)
        ctx.fillEllipse(in: CGRect(x: cx - w * 0.24, y: eyeY - w * 0.07, width: w * 0.14, height: w * 0.14))
        ctx.fillEllipse(in: CGRect(x: cx + w * 0.10, y: eyeY - w * 0.07, width: w * 0.14, height: w * 0.14))

        ctx.setStrokeColor(flashWhite ? cg(1.0, 0.12, 0.22, 1.0) : cg(1.0, 0.28, 0.88, 1.0))
        ctx.setLineWidth(max(2.2, w * 0.048))
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let my = domeCY - domeR * 0.44
        let mx0 = cx - w * 0.30
        ctx.move(to: CGPoint(x: mx0, y: my))
        for k in 1...6 {
            let x = mx0 + (w * 0.60) * CGFloat(k) / 6.0
            let y = my + ((k % 2 == 0) ? -w * 0.055 : w * 0.055)
            ctx.addLine(to: CGPoint(x: x, y: y))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func renderGhostFrightenedFace(flashWhite: Bool) -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 128, h: 128) else { return [] }
        drawGhostFrightenedFace(in: ctx, rect: CGRect(x: 0, y: 0, width: 128, height: 128), flashWhite: flashWhite)
        return copyOut(data: data, w: 128, h: 128)
    }

    static func renderGhostBody(slot: Int, phase: Int) -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 128, h: 128) else { return [] }
        let rect = CGRect(x: 0, y: 0, width: 128, height: 128)
        switch slot {
        case 0: // Green
            drawGhostBody(in: ctx, rect: rect, topCol: cg(0.55, 1.0, 0.65), midCol: cg(0.06, 0.88, 0.32), deepCol: cg(0.02, 0.34, 0.16), rimCol: cg(0.45, 1.0, 0.65), phase: phase)
        case 1: // Magenta
            drawGhostBody(in: ctx, rect: rect, topCol: cg(1.0, 0.58, 0.96), midCol: cg(0.95, 0.14, 0.86), deepCol: cg(0.38, 0.04, 0.38), rimCol: cg(1.0, 0.55, 0.95), phase: phase)
        case 2: // Cyan
            drawGhostBody(in: ctx, rect: rect, topCol: cg(0.65, 1.0, 1.0), midCol: cg(0.05, 0.84, 0.98), deepCol: cg(0.02, 0.32, 0.52), rimCol: cg(0.50, 0.98, 1.0), phase: phase)
        default: // Red
            drawGhostBody(in: ctx, rect: rect, topCol: cg(1.0, 0.58, 0.48), midCol: cg(0.98, 0.14, 0.16), deepCol: cg(0.42, 0.03, 0.06), rimCol: cg(1.0, 0.48, 0.42), phase: phase)
        }
        return copyOut(data: data, w: 128, h: 128)
    }

    static func renderGhostFrightened(flashWhite: Bool, phase: Int) -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 128, h: 128) else { return [] }
        let rect = CGRect(x: 0, y: 0, width: 128, height: 128)
        if flashWhite {
            drawGhostBody(in: ctx, rect: rect, topCol: cg(1, 1, 1), midCol: cg(0.84, 0.90, 1.0), deepCol: cg(0.45, 0.58, 0.82), rimCol: cg(1, 1, 1), phase: phase, flashWhite: true)
        } else {
            drawGhostBody(in: ctx, rect: rect, topCol: cg(0.42, 0.62, 1.0), midCol: cg(0.10, 0.24, 0.95), deepCol: cg(0.06, 0.18, 0.65), rimCol: cg(0.35, 0.65, 1.0), phase: phase, flashWhite: false)
        }
        return copyOut(data: data, w: 128, h: 128)
    }

    static func renderGhostEyes(facing: Int) -> [UInt8] {
        // Ghost facing: 0=LEFT, 1=RIGHT, 2=UP, 3=DOWN
        guard let (ctx, data) = makeCtx(w: 128, h: 128) else { return [] }
        let cx: CGFloat = 64, ey: CGFloat = 76
        let dx: CGFloat, dy: CGFloat
        switch facing & 3 {
        case 0: dx = -5.5; dy = 0
        case 1: dx = 5.5; dy = 0
        case 2: dx = 0; dy = 6.5
        default: dx = 0; dy = -6.5
        }
        for ex in [cx - 19, cx + 19] {
            // Soft bright white sclera
            ctx.setFillColor(cg(0.96, 0.98, 1.0, 1.0))
            ctx.fillEllipse(in: CGRect(x: ex - 12, y: ey - 14, width: 24, height: 28))
            ctx.setStrokeColor(cg(0.45, 0.72, 1.0, 0.65))
            ctx.setLineWidth(1.8)
            ctx.strokeEllipse(in: CGRect(x: ex - 12, y: ey - 14, width: 24, height: 28))
            // Glowing sapphire pupil
            let px = ex + dx, py = ey + dy
            ctx.setFillColor(cg(0.04, 0.26, 0.98, 1.0))
            ctx.fillEllipse(in: CGRect(x: px - 6.5, y: py - 7.5, width: 13, height: 15))
            ctx.setFillColor(cg(1, 1, 1, 0.92))
            ctx.fillEllipse(in: CGRect(x: px - 2.5, y: py + 1.5, width: 4.5, height: 4.5))
        }
        return copyOut(data: data, w: 128, h: 128)
    }

    // MARK: - Pellets & Power Orbs

    static func renderPelletOrb() -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 64, h: 64) else { return [] }
        let cs = CGColorSpaceCreateDeviceRGB()
        let c = CGPoint(x: 32, y: 32)
        if let g = CGGradient(colorsSpace: cs, colors: [
            cg(0.92, 1.0, 0.96, 1.0),
            cg(0.18, 1.0, 0.56, 0.96),
            cg(0.02, 0.75, 0.36, 0.35),
            cg(0.0, 0.6, 0.28, 0.0),
        ] as CFArray, locations: [0.0, 0.30, 0.58, 1.0]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 29, y: 35), startRadius: 1, endCenter: c, endRadius: 28, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        return copyOut(data: data, w: 64, h: 64)
    }

    static func renderPowerOrb() -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 128, h: 128) else { return [] }
        let cs = CGColorSpaceCreateDeviceRGB()
        let c = CGPoint(x: 64, y: 64)
        if let g = CGGradient(colorsSpace: cs, colors: [
            cg(1.0, 1.0, 1.0, 1.0),
            cg(0.45, 1.0, 0.78, 1.0),
            cg(0.05, 0.95, 0.48, 0.68),
            cg(0.02, 0.72, 0.38, 0.0),
        ] as CFArray, locations: [0.0, 0.26, 0.55, 1.0]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 58, y: 70), startRadius: 2, endCenter: c, endRadius: 58, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        ctx.setStrokeColor(cg(0.55, 1.0, 0.85, 0.72))
        ctx.setLineWidth(4)
        ctx.strokeEllipse(in: CGRect(x: 26, y: 26, width: 76, height: 76))
        return copyOut(data: data, w: 128, h: 128)
    }

    // MARK: - Bonus Fruits (spriteIDs 0x0E..0x15 -> index 0..7)

    static func drawFruit(in ctx: CGContext, rect: CGRect, index: Int) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let cx = rect.midX, cy = rect.midY
        let s = min(rect.width, rect.height) * 0.42
        ctx.saveGState()

        switch index {
        case 0: // Strawberry (&0E)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: cx, y: cy - s * 0.95))
            p.addCurve(to: CGPoint(x: cx + s * 0.85, y: cy + s * 0.25), control1: CGPoint(x: cx + s * 0.8, y: cy - s * 0.45), control2: CGPoint(x: cx + s * 0.95, y: cy + s * 0.05))
            p.addCurve(to: CGPoint(x: cx, y: cy + s * 0.65), control1: CGPoint(x: cx + s * 0.75, y: cy + s * 0.75), control2: CGPoint(x: cx + s * 0.2, y: cy + s * 0.7))
            p.addCurve(to: CGPoint(x: cx - s * 0.85, y: cy + s * 0.25), control1: CGPoint(x: cx - s * 0.2, y: cy + s * 0.7), control2: CGPoint(x: cx - s * 0.75, y: cy + s * 0.75))
            p.addCurve(to: CGPoint(x: cx, y: cy - s * 0.95), control1: CGPoint(x: cx - s * 0.95, y: cy + s * 0.05), control2: CGPoint(x: cx - s * 0.8, y: cy - s * 0.45))
            ctx.saveGState()
            ctx.addPath(p); ctx.clip()
            if let g = CGGradient(colorsSpace: cs, colors: [cg(1, 0.42, 0.48), cg(0.95, 0.08, 0.18), cg(0.48, 0.02, 0.08)] as CFArray, locations: [0, 0.5, 1]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx - s * 0.25, y: cy + s * 0.28), startRadius: 2, endCenter: CGPoint(x: cx, y: cy), endRadius: s * 1.1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.restoreGState()
            // Seeds
            ctx.setFillColor(cg(1, 0.95, 0.55, 0.95))
            for (dx, dy) in [(-0.35, 0.2), (0, 0.12), (0.35, 0.2), (-0.25, -0.2), (0.25, -0.2), (0, -0.52)] {
                ctx.fillEllipse(in: CGRect(x: cx + s * CGFloat(dx) - 3, y: cy + s * CGFloat(dy) - 4, width: 6, height: 8))
            }
            // Leaf crown
            ctx.setFillColor(cg(0.18, 0.95, 0.32, 1))
            for a in [-0.7, 0.0, 0.7] {
                ctx.fillEllipse(in: CGRect(x: cx + s * CGFloat(a) * 0.55 - s * 0.24, y: cy + s * 0.52, width: s * 0.48, height: s * 0.26))
            }

        case 1: // Cherry (&0F)
            ctx.setStrokeColor(cg(0.28, 0.96, 0.32, 1))
            ctx.setLineWidth(max(3, s * 0.12))
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: cx - s * 0.42, y: cy - s * 0.20))
            ctx.addQuadCurve(to: CGPoint(x: cx + s * 0.22, y: cy + s * 0.95), control: CGPoint(x: cx - s * 0.28, y: cy + s * 0.65))
            ctx.move(to: CGPoint(x: cx + s * 0.42, y: cy - s * 0.28))
            ctx.addQuadCurve(to: CGPoint(x: cx + s * 0.22, y: cy + s * 0.95), control: CGPoint(x: cx + s * 0.45, y: cy + s * 0.55))
            ctx.strokePath()
            for (dx, dy) in [(-0.42, -0.35), (0.42, -0.45)] {
                let cc = CGPoint(x: cx + s * CGFloat(dx), y: cy + s * CGFloat(dy))
                let cr = s * 0.46
                if let g = CGGradient(colorsSpace: cs, colors: [cg(1, 0.48, 0.52), cg(0.95, 0.06, 0.14), cg(0.42, 0.01, 0.04)] as CFArray, locations: [0, 0.52, 1]) {
                    ctx.saveGState()
                    ctx.addEllipse(in: CGRect(x: cc.x - cr, y: cc.y - cr, width: cr * 2, height: cr * 2))
                    ctx.clip()
                    ctx.drawRadialGradient(g, startCenter: CGPoint(x: cc.x - cr * 0.3, y: cc.y + cr * 0.35), startRadius: 2, endCenter: cc, endRadius: cr * 1.1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    ctx.setFillColor(cg(1, 1, 1, 0.72))
                    ctx.fillEllipse(in: CGRect(x: cc.x - cr * 0.48, y: cc.y + cr * 0.20, width: cr * 0.45, height: cr * 0.26))
                    ctx.restoreGState()
                }
            }

        case 2: // Orange (&10)
            let cr = s * 0.80
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: cx - cr, y: cy - cr - s * 0.08, width: cr * 2, height: cr * 2))
            ctx.clip()
            if let g = CGGradient(colorsSpace: cs, colors: [cg(1, 0.9, 0.45), cg(1, 0.55, 0.06), cg(0.62, 0.22, 0.02)] as CFArray, locations: [0, 0.5, 1]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx - cr * 0.3, y: cy + cr * 0.25), startRadius: 2, endCenter: CGPoint(x: cx, y: cy - s * 0.08), endRadius: cr * 1.05, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.restoreGState()
            ctx.setFillColor(cg(0.22, 0.92, 0.28, 1))
            ctx.fillEllipse(in: CGRect(x: cx - s * 0.1, y: cy + s * 0.68, width: s * 0.56, height: s * 0.28))

        case 3: // Apple (&11)
            for dx in [-0.28, 0.28] {
                let cc = CGPoint(x: cx + s * CGFloat(dx), y: cy - s * 0.08)
                let cr = s * 0.62
                ctx.saveGState()
                ctx.addEllipse(in: CGRect(x: cc.x - cr, y: cc.y - cr, width: cr * 2, height: cr * 2))
                ctx.clip()
                if let g = CGGradient(colorsSpace: cs, colors: [cg(1, 0.48, 0.48), cg(0.92, 0.08, 0.14), cg(0.45, 0.02, 0.05)] as CFArray, locations: [0, 0.5, 1]) {
                    ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx - s * 0.32, y: cy + s * 0.25), startRadius: 2, endCenter: cc, endRadius: cr * 1.15, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
                ctx.restoreGState()
            }
            ctx.setFillColor(cg(0.22, 0.94, 0.32, 1))
            ctx.fillEllipse(in: CGRect(x: cx + s * 0.06, y: cy + s * 0.58, width: s * 0.5, height: s * 0.24))

        case 4: // Melon (&12)
            let cr = s * 0.82
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: cx - cr, y: cy - cr, width: cr * 2, height: cr * 2))
            ctx.clip()
            if let g = CGGradient(colorsSpace: cs, colors: [cg(0.75, 1, 0.82), cg(0.12, 0.88, 0.52), cg(0.04, 0.36, 0.22)] as CFArray, locations: [0, 0.55, 1]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx - cr * 0.3, y: cy + cr * 0.3), startRadius: 2, endCenter: CGPoint(x: cx, y: cy), endRadius: cr * 1.1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.restoreGState()
            ctx.setStrokeColor(cg(0.85, 1, 0.92, 0.55))
            ctx.setLineWidth(3)
            for k in -2...2 {
                ctx.strokeEllipse(in: CGRect(x: cx - cr * 0.25 * CGFloat(abs(k) + 1), y: cy - cr, width: cr * 0.5 * CGFloat(abs(k) + 1), height: cr * 2))
            }

        case 5: // Key (&13)
            ctx.setStrokeColor(cg(0.25, 1.0, 0.92, 1))
            ctx.setFillColor(cg(1.0, 0.88, 0.20, 1))
            ctx.setLineWidth(max(4, s * 0.16))
            ctx.strokeEllipse(in: CGRect(x: cx - s * 0.42, y: cy + s * 0.10, width: s * 0.84, height: s * 0.72))
            ctx.fill(CGRect(x: cx - s * 0.12, y: cy - s * 0.90, width: s * 0.24, height: s * 1.04))
            ctx.fill(CGRect(x: cx + s * 0.10, y: cy - s * 0.85, width: s * 0.32, height: s * 0.18))
            ctx.fill(CGRect(x: cx + s * 0.10, y: cy - s * 0.55, width: s * 0.24, height: s * 0.16))

        case 6: // Bell (&14)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: cx - s * 0.72, y: cy - s * 0.58))
            p.addQuadCurve(to: CGPoint(x: cx - s * 0.46, y: cy + s * 0.32), control: CGPoint(x: cx - s * 0.55, y: cy - s * 0.2))
            p.addArc(center: CGPoint(x: cx, y: cy + s * 0.32), radius: s * 0.46, startAngle: .pi, endAngle: 0, clockwise: true)
            p.addQuadCurve(to: CGPoint(x: cx + s * 0.72, y: cy - s * 0.58), control: CGPoint(x: cx + s * 0.55, y: cy - s * 0.2))
            p.closeSubpath()
            ctx.saveGState()
            ctx.addPath(p); ctx.clip()
            if let g = CGGradient(colorsSpace: cs, colors: [cg(1, 0.98, 0.65), cg(1, 0.82, 0.10), cg(0.65, 0.42, 0.02)] as CFArray, locations: [0, 0.5, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: cx - s * 0.6, y: cy), end: CGPoint(x: cx + s * 0.6, y: cy), options: [])
            }
            ctx.restoreGState()
            ctx.setFillColor(cg(1, 0.95, 0.55, 1))
            ctx.fillEllipse(in: CGRect(x: cx - s * 0.18, y: cy - s * 0.86, width: s * 0.36, height: s * 0.32))

        default: // Galaxian flagship (&15)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: cx, y: cy + s * 0.88))
            p.addLine(to: CGPoint(x: cx + s * 0.82, y: cy - s * 0.52))
            p.addLine(to: CGPoint(x: cx + s * 0.25, y: cy - s * 0.22))
            p.addLine(to: CGPoint(x: cx, y: cy - s * 0.78))
            p.addLine(to: CGPoint(x: cx - s * 0.25, y: cy - s * 0.22))
            p.addLine(to: CGPoint(x: cx - s * 0.82, y: cy - s * 0.52))
            p.closeSubpath()
            ctx.setFillColor(cg(0.18, 0.52, 1.0, 1))
            ctx.addPath(p); ctx.fillPath()
            ctx.setStrokeColor(cg(1, 0.92, 0.22, 1))
            ctx.setLineWidth(4)
            ctx.addPath(p); ctx.strokePath()
            ctx.setFillColor(cg(1, 0.18, 0.22, 1))
            ctx.fillEllipse(in: CGRect(x: cx - s * 0.22, y: cy - s * 0.18, width: s * 0.44, height: s * 0.44))
        }

        ctx.restoreGState()
    }

    static func renderFruit(index: Int) -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 128, h: 128) else { return [] }
        drawFruit(in: ctx, rect: CGRect(x: 0, y: 0, width: 128, height: 128), index: index)
        return copyOut(data: data, w: 128, h: 128)
    }

    // MARK: - VFX Particles

    static func renderGlowDot() -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 64, h: 64) else { return [] }
        let cs = CGColorSpaceCreateDeviceRGB()
        if let g = CGGradient(colorsSpace: cs, colors: [
            cg(1, 1, 1, 1),
            cg(1, 1, 1, 0.35),
            cg(1, 1, 1, 0),
        ] as CFArray, locations: [0, 0.35, 1]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 32, y: 32), startRadius: 1, endCenter: CGPoint(x: 32, y: 32), endRadius: 31, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        return copyOut(data: data, w: 64, h: 64)
    }

    static func renderRing() -> [UInt8] {
        guard let (ctx, data) = makeCtx(w: 128, h: 128) else { return [] }
        ctx.setStrokeColor(cg(1, 1, 1, 1))
        ctx.setLineWidth(10)
        ctx.strokeEllipse(in: CGRect(x: 12, y: 12, width: 104, height: 104))
        return copyOut(data: data, w: 128, h: 128)
    }
}
