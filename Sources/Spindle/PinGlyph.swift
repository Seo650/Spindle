import CoreGraphics

/// The push pin used for both the menu bar and the app icon, drawn in code so both stay the same shape.
enum PinGlyph {
    struct Style {
        var needleWidth: CGFloat
        var needleLength: CGFloat
        var gap: CGFloat

        /// Proportions for large sizes.
        static let icon = Style(needleWidth: 12, needleLength: 72, gap: 9)
        /// Thicker needle and wider gap: at 18 pt the large proportions would blur into one blob.
        static let menuBar = Style(needleWidth: 17, needleLength: 58, gap: 14)
    }

    struct Parts {
        var needle: CGPath
        var base: CGPath
        var neck: CGPath
        var cap: CGPath
        /// Base, neck and cap merged into one outline.
        var body: CGPath { base.union(neck).union(cap) }
    }

    /// Lean to the right, clockwise from upright.
    static let lean: CGFloat = 31 * .pi / 180

    /// Upright pin, tip at the origin, y up.
    static func upright(_ style: Style) -> Parts {
        let needle = CGMutablePath()
        let r = style.needleWidth / 2
        needle.move(to: CGPoint(x: -r, y: style.needleLength))
        needle.addLine(to: CGPoint(x: -r, y: r))
        needle.addArc(center: CGPoint(x: 0, y: r), radius: r, startAngle: .pi, endAngle: 0, clockwise: false)
        needle.addLine(to: CGPoint(x: r, y: style.needleLength))
        needle.closeSubpath()

        let bottom = style.needleLength + style.gap
        let base = slab(halfWidth: 57, bottom: bottom, top: bottom + 41, bottomRadius: 11, topRadius: 26)
        let capBottom = bottom + 93
        let cap = slab(halfWidth: 44, bottom: capBottom, top: capBottom + 35, bottomRadius: 17, topRadius: 12)

        // Edges curve outwards where the neck meets the base and the cap.
        let neck = CGMutablePath()
        let low = bottom + 36, high = capBottom + 6
        neck.move(to: CGPoint(x: -36, y: low))
        neck.addCurve(to: CGPoint(x: -22, y: high), control1: CGPoint(x: -26, y: low + 12), control2: CGPoint(x: -25, y: high - 24))
        neck.addLine(to: CGPoint(x: 22, y: high))
        neck.addCurve(to: CGPoint(x: 36, y: low), control1: CGPoint(x: 25, y: high - 24), control2: CGPoint(x: 26, y: low + 12))
        neck.closeSubpath()
        return Parts(needle: needle, base: base, neck: neck, cap: cap)
    }

    /// Leaning pin scaled to fit and centred in `rect`.
    static func parts(_ style: Style, fitting rect: CGRect) -> Parts {
        let pin = upright(style)
        var turn = CGAffineTransform(rotationAngle: -lean)
        let all = CGMutablePath()
        all.addPath(pin.needle, transform: turn)
        all.addPath(pin.body, transform: turn)
        let box = all.boundingBoxOfPath
        let scale = min(rect.width / box.width, rect.height / box.height)
        turn = turn
            .concatenating(CGAffineTransform(translationX: -box.midX, y: -box.midY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: rect.midX, y: rect.midY))
        func moved(_ path: CGPath) -> CGPath { path.copy(using: &turn) ?? path }
        return Parts(needle: moved(pin.needle), base: moved(pin.base), neck: moved(pin.neck), cap: moved(pin.cap))
    }

    private static func slab(halfWidth w: CGFloat, bottom: CGFloat, top: CGFloat, bottomRadius: CGFloat, topRadius: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: bottom))
        p.addArc(tangent1End: CGPoint(x: w, y: bottom), tangent2End: CGPoint(x: w, y: top), radius: bottomRadius)
        p.addArc(tangent1End: CGPoint(x: w, y: top), tangent2End: CGPoint(x: 0, y: top), radius: topRadius)
        p.addArc(tangent1End: CGPoint(x: -w, y: top), tangent2End: CGPoint(x: -w, y: bottom), radius: topRadius)
        p.addArc(tangent1End: CGPoint(x: -w, y: bottom), tangent2End: CGPoint(x: 0, y: bottom), radius: bottomRadius)
        p.closeSubpath()
        return p
    }
}
