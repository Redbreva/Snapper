import BBCIconMask
import CoreGraphics
import Foundation

enum IconRenderer {
    static func render(to outURL: URL) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let bg = CGColor(red: 0.008, green: 0.014, blue: 0.055, alpha: 1.0)
        BBCIconMask.render(to: outURL, backgroundColor: bg) { ctx, rect in
            let w = rect.width
            let h = rect.height

            // Deep cyber-arcade cobalt radial glow filling the full squircle
            if let g = CGGradient(
                colorsSpace: cs,
                colors: [
                    CGColor(red: 0.06, green: 0.16, blue: 0.44, alpha: 1.0),
                    CGColor(red: 0.012, green: 0.028, blue: 0.11, alpha: 1.0),
                    CGColor(red: 0.004, green: 0.008, blue: 0.032, alpha: 1.0),
                ] as CFArray,
                locations: [0.0, 0.56, 1.0]
            ) {
                ctx.drawRadialGradient(
                    g,
                    startCenter: CGPoint(x: rect.midX, y: rect.midY + h * 0.04),
                    startRadius: 20,
                    endCenter: CGPoint(x: rect.midX, y: rect.midY),
                    endRadius: w * 0.82,
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }

            // Full-bleed edge-to-edge 2027 sculpted neon-bevel cobalt maze rails
            func drawNeonRail(yFrac: CGFloat, x0: CGFloat, x1: CGFloat) {
                let y = rect.minY + h * yFrac
                let lx = rect.minX + w * x0
                let rx = rect.minX + w * x1
                // Soft outer neon halo
                ctx.setStrokeColor(CGColor(red: 0.10, green: 0.48, blue: 1.0, alpha: 0.36))
                ctx.setLineWidth(44)
                ctx.move(to: CGPoint(x: lx, y: y)); ctx.addLine(to: CGPoint(x: rx, y: y)); ctx.strokePath()
                // Deep sapphire rail body
                ctx.setStrokeColor(CGColor(red: 0.06, green: 0.22, blue: 0.68, alpha: 1.0))
                ctx.setLineWidth(28)
                ctx.move(to: CGPoint(x: lx, y: y)); ctx.addLine(to: CGPoint(x: rx, y: y)); ctx.strokePath()
                // Crisp luminous cyan upper & lower bevel rims
                ctx.setStrokeColor(CGColor(red: 0.32, green: 0.78, blue: 1.0, alpha: 0.95))
                ctx.setLineWidth(5)
                ctx.move(to: CGPoint(x: lx, y: y + 13)); ctx.addLine(to: CGPoint(x: rx, y: y + 13))
                ctx.move(to: CGPoint(x: lx, y: y - 13)); ctx.addLine(to: CGPoint(x: rx, y: y - 13))
                ctx.strokePath()
            }

            drawNeonRail(yFrac: 0.87, x0: 0.0, x1: 1.0)
            drawNeonRail(yFrac: 0.42, x0: 0.0, x1: 0.34)
            drawNeonRail(yFrac: 0.42, x0: 0.66, x1: 1.0)
            drawNeonRail(yFrac: 0.08, x0: 0.0, x1: 1.0)

            // Glowing emerald-mint energy pearls leading straight into Snapper's jaws
            let rowY = rect.minY + h * 0.64
            for px in [0.64, 0.76, 0.88] {
                let cx = rect.minX + w * px
                if let pg = CGGradient(colorsSpace: cs, colors: [
                    CGColor(red: 0.92, green: 1.0, blue: 0.96, alpha: 1.0),
                    CGColor(red: 0.16, green: 1.0, blue: 0.56, alpha: 0.98),
                    CGColor(red: 0.02, green: 0.72, blue: 0.35, alpha: 0.0),
                ] as CFArray, locations: [0.0, 0.32, 1.0]) {
                    ctx.drawRadialGradient(pg, startCenter: CGPoint(x: cx - 3, y: rowY + 3), startRadius: 1, endCenter: CGPoint(x: cx, y: rowY), endRadius: 34, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
            }

            // Pulsing corner power plasma orb (lower right)
            let pp = CGPoint(x: rect.minX + w * 0.80, y: rect.minY + h * 0.25)
            if let og = CGGradient(colorsSpace: cs, colors: [
                CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
                CGColor(red: 0.38, green: 1.0, blue: 0.78, alpha: 0.95),
                CGColor(red: 0.04, green: 0.88, blue: 0.45, alpha: 0.0),
            ] as CFArray, locations: [0.0, 0.32, 1.0]) {
                ctx.drawRadialGradient(og, startCenter: CGPoint(x: pp.x - 5, y: pp.y + 6), startRadius: 2, endCenter: pp, endRadius: 68, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.setStrokeColor(CGColor(red: 0.55, green: 1.0, blue: 0.86, alpha: 0.78))
            ctx.setLineWidth(5)
            ctx.strokeEllipse(in: CGRect(x: pp.x - 40, y: pp.y - 40, width: 80, height: 80))

            // Sculpted glossy Cherry (upper left)
            HiResArtwork.drawFruit(in: ctx, rect: CGRect(x: rect.minX + w * 0.06, y: rect.minY + h * 0.62, width: w * 0.20, height: h * 0.20), index: 1)

            // Hero sculpted 3D sunlit-gold Snapper (upper corridor, chomping right)
            HiResArtwork.drawSnapper(
                in: ctx,
                rect: CGRect(x: rect.minX + w * 0.22, y: rect.minY + h * 0.46, width: w * 0.40, height: h * 0.40),
                mouthAngleRad: 0.58
            )

            // Sculpted glossy Red & Cyan ghosts cleanly separated in lower corridor
            func drawGhostWithEyes(slot: Int, rect r: CGRect, eyeDX: CGFloat) {
                if slot == 3 {
                    HiResArtwork.drawGhostBody(
                        in: ctx, rect: r,
                        topCol: CGColor(red: 1.0, green: 0.58, blue: 0.48, alpha: 1),
                        midCol: CGColor(red: 0.98, green: 0.14, blue: 0.16, alpha: 1),
                        deepCol: CGColor(red: 0.42, green: 0.03, blue: 0.06, alpha: 1),
                        rimCol: CGColor(red: 1.0, green: 0.48, blue: 0.42, alpha: 1),
                        phase: 0,
                        bodyAlpha: 0.52
                    )
                } else {
                    HiResArtwork.drawGhostBody(
                        in: ctx, rect: r,
                        topCol: CGColor(red: 0.65, green: 1.0, blue: 1.0, alpha: 1),
                        midCol: CGColor(red: 0.05, green: 0.84, blue: 0.98, alpha: 1),
                        deepCol: CGColor(red: 0.02, green: 0.32, blue: 0.52, alpha: 1),
                        rimCol: CGColor(red: 0.50, green: 0.98, blue: 1.0, alpha: 1),
                        phase: 1,
                        bodyAlpha: 0.52
                    )
                }
                let cx = r.midX, ey = r.midY + r.height * 0.11
                let ew = r.width * 0.18, eh = r.height * 0.22
                for ex in [cx - r.width * 0.15, cx + r.width * 0.15] {
                    ctx.setFillColor(CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 1))
                    ctx.fillEllipse(in: CGRect(x: ex - ew * 0.5, y: ey - eh * 0.5, width: ew, height: eh))
                    let px = ex + eyeDX * ew * 0.26
                    ctx.setFillColor(CGColor(red: 0.04, green: 0.26, blue: 0.98, alpha: 1))
                    ctx.fillEllipse(in: CGRect(x: px - ew * 0.28, y: ey - eh * 0.28, width: ew * 0.56, height: eh * 0.56))
                }
            }

            drawGhostWithEyes(slot: 3, rect: CGRect(x: rect.minX + w * 0.10, y: rect.minY + h * 0.11, width: w * 0.28, height: h * 0.28), eyeDX: 1)
            drawGhostWithEyes(slot: 2, rect: CGRect(x: rect.minX + w * 0.38, y: rect.minY + h * 0.11, width: w * 0.28, height: h * 0.28), eyeDX: -1)
        }
    }
}
