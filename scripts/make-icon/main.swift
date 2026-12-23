// Draws the app icon and menu bar previews. Usage: scripts/make-icon.sh
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, alpha
    ])!
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}

func render(_ size: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    draw(ctx)
    return ctx.makeImage()!
}

func write(_ image: CGImage, _ name: String) {
    let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    try! data.write(to: outDir.appendingPathComponent(name))
}

/// 1024-unit canvas, 824-unit tile, as in Apple's macOS icon grid.
/// Shadows ignore the context's scale, so `k` (pixels per unit) is applied to them by hand.
func drawIcon(_ ctx: CGContext, k: CGFloat, small: Bool) {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: color(0x000000, 0.28))
    ctx.addPath(shape); ctx.setFillColor(color(0xF6F1E7)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    ctx.drawLinearGradient(gradient([(0, color(0xFFFDF8)), (1, color(0xEFE7D8))]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    // Ruled lines make it read as paper; at small sizes they would only be noise.
    if !small {
        ctx.setFillColor(color(0xCDBFA6, 0.55))
        for i in 0..<5 { ctx.fill(CGRect(x: 100, y: 236 + CGFloat(i) * 132, width: 824, height: 7)) }
    }

    let pin = PinGlyph.parts(small ? .menuBar : .icon, fitting: small ? CGRect(x: 180, y: 170, width: 664, height: 684) : CGRect(x: 232, y: 212, width: 580, height: 610))
    let whole = CGMutablePath(); whole.addPath(pin.needle); whole.addPath(pin.body)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 26 * k, height: -34 * k), blur: 40 * k, color: color(0x5A2A12, 0.38))
    ctx.addPath(whole); ctx.setFillColor(color(0xD93A22)); ctx.fillPath()
    ctx.restoreGState()

    // Shade across the pin's width so the round body looks round.
    let across = CGPoint(x: cos(PinGlyph.lean), y: -sin(PinGlyph.lean))
    func fill(_ path: CGPath, _ g: CGGradient) {
        let b = path.boundingBoxOfPath, half = max(b.width, b.height) * 0.5
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.drawLinearGradient(g, start: CGPoint(x: b.midX - across.x * half, y: b.midY - across.y * half),
                               end: CGPoint(x: b.midX + across.x * half, y: b.midY + across.y * half),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }
    let red = gradient([(0, color(0xF0563A)), (0.32, color(0xFF7A5C)), (0.62, color(0xE8432A)), (1, color(0xB92A17))])
    let neckRed = gradient([(0, color(0xD93D25)), (0.34, color(0xF5684A)), (0.62, color(0xD2361F)), (1, color(0x9E2212))])
    fill(pin.needle, gradient([(0, color(0x8D9299)), (0.4, color(0xD5D9DE)), (1, color(0x5C6168))]))
    fill(pin.neck, neckRed)
    fill(pin.base, red)
    fill(pin.cap, red)
    ctx.restoreGState()

    ctx.addPath(shape); ctx.setStrokeColor(color(0x000000, 0.10)); ctx.setLineWidth(3); ctx.strokePath()
}

func icon(_ px: Int) -> CGImage {
    render(px) { ctx in
        ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        drawIcon(ctx, k: CGFloat(px) / 1024, small: px <= 32)
    }
}

for base in [16, 32, 128, 256, 512] {
    write(icon(base), "AppIcon.iconset/icon_\(base)x\(base).png")
    write(icon(base * 2), "AppIcon.iconset/icon_\(base)x\(base)@2x.png")
}
write(icon(1024), "app-icon.png")

// Preview: menu bar icon at 1x/2x and enlarged, on light and dark, next to the app icon.
write(render(1200) { ctx in
    ctx.setFillColor(color(0xECECEC)); ctx.fill(CGRect(x: 0, y: 600, width: 1200, height: 600))
    ctx.setFillColor(color(0x1E1E1E)); ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
    ctx.interpolationQuality = .none
    for (row, fg) in [(600, color(0x000000)), (0, color(0xFFFFFF))] {
        for (i, px) in [18, 36].enumerated() {
            let glyph = render(px) { c in
                let p = PinGlyph.parts(.menuBar, fitting: CGRect(x: 0, y: 0, width: px, height: px).insetBy(dx: CGFloat(px) / 18, dy: CGFloat(px) / 18))
                c.setFillColor(fg); c.addPath(p.needle); c.addPath(p.body); c.fillPath()
            }
            ctx.draw(glyph, in: CGRect(x: 40 + i * 300, y: row + 160, width: 280, height: 280))
            ctx.draw(glyph, in: CGRect(x: 40 + i * 300, y: row + 60, width: px, height: px))
        }
    }
    ctx.interpolationQuality = .high
    ctx.draw(icon(1024), in: CGRect(x: 660, y: 660, width: 480, height: 480))
    ctx.draw(icon(128), in: CGRect(x: 660, y: 300, width: 128, height: 128))
    ctx.draw(icon(64), in: CGRect(x: 820, y: 300, width: 64, height: 64))
    ctx.draw(icon(32), in: CGRect(x: 920, y: 300, width: 32, height: 32))
    ctx.draw(icon(16), in: CGRect(x: 980, y: 300, width: 16, height: 16))
}, "preview.png")
