import BBCIconMask
import CoreGraphics
import Foundation
import SnapperCore

enum IconRenderer {
    static func render(to outURL: URL) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let bg = CGColor(red: 0.01, green: 0.02, blue: 0.09, alpha: 1.0)
        BBCIconMask.render(to: outURL, backgroundColor: bg) { ctx, rect in
            let w = rect.width
            let h = rect.height

            // Subtle deep cobalt radial glow filling the full squircle
            if let g = CGGradient(
                colorsSpace: cs,
                colors: [
                    CGColor(red: 0.07, green: 0.18, blue: 0.48, alpha: 1.0),
                    CGColor(red: 0.015, green: 0.04, blue: 0.14, alpha: 1.0),
                    CGColor(red: 0.005, green: 0.012, blue: 0.05, alpha: 1.0),
                ] as CFArray,
                locations: [0.0, 0.58, 1.0]
            ) {
                ctx.drawRadialGradient(
                    g,
                    startCenter: CGPoint(x: rect.midX, y: rect.midY),
                    startRadius: 20,
                    endCenter: CGPoint(x: rect.midX, y: rect.midY),
                    endRadius: w * 0.80,
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }

            // Full-bleed edge-to-edge BBC Blue double-line maze corridor rails
            let outerBlue = CGColor(red: 0.12, green: 0.42, blue: 1.0, alpha: 1.0)
            let innerBlue = CGColor(red: 0.28, green: 0.65, blue: 1.0, alpha: 0.72)

            func drawHWall(yFrac: CGFloat, x0: CGFloat, x1: CGFloat) {
                let y = rect.minY + h * yFrac
                let lx = rect.minX + w * x0
                let rx = rect.minX + w * x1
                ctx.setStrokeColor(outerBlue)
                ctx.setLineWidth(18)
                ctx.move(to: CGPoint(x: lx, y: y - 14))
                ctx.addLine(to: CGPoint(x: rx, y: y - 14))
                ctx.move(to: CGPoint(x: lx, y: y + 14))
                ctx.addLine(to: CGPoint(x: rx, y: y + 14))
                ctx.strokePath()
                ctx.setStrokeColor(innerBlue)
                ctx.setLineWidth(5)
                ctx.move(to: CGPoint(x: lx, y: y - 14))
                ctx.addLine(to: CGPoint(x: rx, y: y - 14))
                ctx.move(to: CGPoint(x: lx, y: y + 14))
                ctx.addLine(to: CGPoint(x: rx, y: y + 14))
                ctx.strokePath()
            }

            // Top, middle corridor divider, and bottom full-bleed rails
            drawHWall(yFrac: 0.86, x0: 0.0, x1: 1.0)
            drawHWall(yFrac: 0.42, x0: 0.0, x1: 0.34)
            drawHWall(yFrac: 0.42, x0: 0.66, x1: 1.0)
            drawHWall(yFrac: 0.08, x0: 0.0, x1: 1.0)

            // Crisp green MODE 2 pellets leading straight into Snapper's jaws
            let pelletColor = CGColor(red: 0.10, green: 1.0, blue: 0.28, alpha: 1.0)
            ctx.setFillColor(pelletColor)
            let rowY = rect.minY + h * 0.62
            for px in [0.64, 0.75, 0.86] {
                let cx = rect.minX + w * px
                ctx.fill(CGRect(x: cx - 15, y: rowY - 15, width: 30, height: 30))
            }

            // Glowing corner power pellet in lower-right corridor
            let pp = CGPoint(x: rect.minX + w * 0.81, y: rect.minY + h * 0.25)
            ctx.setFillColor(CGColor(red: 0.18, green: 1.0, blue: 0.38, alpha: 0.36))
            ctx.fillEllipse(in: CGRect(x: pp.x - 48, y: pp.y - 48, width: 96, height: 96))
            ctx.setFillColor(pelletColor)
            ctx.fillEllipse(in: CGRect(x: pp.x - 28, y: pp.y - 28, width: 56, height: 56))

            // Helper to render decoded BBC MODE 2 sprites crisp & unblurred
            func drawSpritePixels(_ id: Int, cx: CGFloat, cy: CGFloat, scale: CGFloat, tint: CGColor? = nil, mask: UInt8 = 0xFF, eyeID: Int? = nil) {
                let sp = SnapperAssets.sprites[id]
                let wPx = CGFloat(sp.width)
                let hPx = CGFloat(sp.height)
                let x0 = cx - (wPx * scale) * 0.5
                let yTop = cy + (hPx * scale) * 0.5

                func physicalColor(_ idx: UInt8) -> CGColor {
                    let rgb = MazeCanvas.bbcPhysicalRGB[Int(idx & 7)]
                    return CGColor(red: CGFloat(rgb.0) / 255.0, green: CGFloat(rgb.1) / 255.0, blue: CGFloat(rgb.2) / 255.0, alpha: 1.0)
                }

                if let eyeID = eyeID {
                    let eye = SnapperAssets.sprites[eyeID]
                    for r in 0..<16 {
                        let strip = r / 8
                        let inChar = r % 8
                        for col in 0..<4 {
                            let idx = strip * 32 + col * 8 + inChar
                            let bb = idx < sp.rawPayload.count ? (sp.rawPayload[idx] & mask) : 0
                            let eb = idx < eye.rawPayload.count ? eye.rawPayload[idx] : 0
                            let b = bb | eb
                            guard b != 0 else { continue }
                            let lp = ((b & 0x80) >> 4) | ((b & 0x20) >> 3) | ((b & 0x08) >> 2) | ((b & 0x02) >> 1)
                            let rp = ((b & 0x40) >> 3) | ((b & 0x10) >> 2) | ((b & 0x04) >> 1) | (b & 0x01)
                            let py = yTop - CGFloat(r + 1) * scale
                            if lp != 0 {
                                ctx.setFillColor(physicalColor(lp))
                                ctx.fill(CGRect(x: x0 + CGFloat(col * 2) * scale, y: py, width: scale * 1.03, height: scale * 1.03))
                            }
                            if rp != 0 {
                                ctx.setFillColor(physicalColor(rp))
                                ctx.fill(CGRect(x: x0 + CGFloat(col * 2 + 1) * scale, y: py, width: scale * 1.03, height: scale * 1.03))
                            }
                        }
                    }
                } else {
                    for r in 0..<sp.height {
                        for c in 0..<sp.width {
                            let v = sp.pixels[r * sp.width + c]
                            guard v != 0 else { continue }
                            ctx.setFillColor(tint ?? physicalColor(v))
                            let py = yTop - CGFloat(r + 1) * scale
                            ctx.fill(CGRect(x: x0 + CGFloat(c) * scale, y: py, width: scale * 1.03, height: scale * 1.03))
                        }
                    }
                }
            }

            // Classic Cherry fruit bonus upper-left (no overlap)
            drawSpritePixels(0x0F, cx: rect.minX + w * 0.18, cy: rect.minY + h * 0.72, scale: 14)

            // Hero yellow Snapper (chasing right along upper corridor)
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 26, color: CGColor(red: 1.0, green: 0.92, blue: 0.1, alpha: 0.62))
            drawSpritePixels(0x1B, cx: rect.minX + w * 0.44, cy: rect.minY + h * 0.62, scale: 28)
            ctx.restoreGState()

            // Iconic Ghosts neatly separated in lower corridor (zero overlap with Snapper)
            drawSpritePixels(0x01, cx: rect.minX + w * 0.24, cy: rect.minY + h * 0.25, scale: 17, mask: 0x03, eyeID: 0x09)
            drawSpritePixels(0x00, cx: rect.minX + w * 0.52, cy: rect.minY + h * 0.25, scale: 17, mask: 0xFC, eyeID: 0x08)
        }
    }
}
