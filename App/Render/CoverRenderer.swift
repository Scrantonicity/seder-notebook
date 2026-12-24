import UIKit

/// Draws the design of a cover over its colour, in shades of that colour.
nonisolated enum CoverRenderer {
    static func draw(_ cover: Cover, page: Page, in ctx: CGContext) {
        guard cover != .picture else { return } // the page's own background is drawn over it
        let (w, h) = (page.size.width, page.size.height)
        let rgb = PaperTint.rgb(of: page.tint) ?? 0x2F5D8C
        /// The colour towards white, or towards black below zero.
        func shade(_ by: CGFloat) -> UIColor {
            let part = { (shift: UInt32) -> CGFloat in
                let value = CGFloat((rgb >> shift) & 0xFF) / 255
                return by > 0 ? value + (1 - value) * by : value * (1 + by)
            }
            return UIColor(red: part(16), green: part(8), blue: part(0), alpha: 1)
        }
        func fill(_ color: UIColor, _ path: UIBezierPath) {
            ctx.setFillColor(color.cgColor)
            ctx.addPath(path.cgPath)
            ctx.fillPath()
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> UIBezierPath {
            UIBezierPath(ovalIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: CGRect(origin: .zero, size: page.size))

        switch cover {
        case .plain, .label, .picture: break
        case .band:
            fill(shade(0.72), UIBezierPath(rect: CGRect(x: 0, y: h * 0.62, width: w, height: h * 0.16)))
            fill(shade(-0.22), UIBezierPath(rect: CGRect(x: 0, y: h * 0.795, width: w, height: h * 0.012)))
        case .stripes:
            ctx.setStrokeColor(shade(0.16).cgColor)
            ctx.setLineWidth(46)
            for x in stride(from: -h, to: w, by: 130) {
                ctx.move(to: CGPoint(x: x, y: h))
                ctx.addLine(to: CGPoint(x: x + h, y: 0))
            }
            ctx.strokePath()
        case .dots:
            for (row, y) in stride(from: CGFloat(48), to: h + 40, by: 88).enumerated() {
                for x in stride(from: row.isMultiple(of: 2) ? 48 : 100, to: w + 40, by: CGFloat(104)) { fill(shade(0.3), circle(x, y, 20)) }
            }
        case .waves:
            for i in 0..<4 {
                let top = h * (0.56 + 0.11 * CGFloat(i)), rise = h * 0.05
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: top))
                path.addCurve(to: CGPoint(x: w, y: top - rise * 0.4), controlPoint1: CGPoint(x: w * 0.3, y: top - rise * (i.isMultiple(of: 2) ? 2.2 : -1.6)),
                              controlPoint2: CGPoint(x: w * 0.68, y: top + rise * (i.isMultiple(of: 2) ? 1.8 : -2)))
                path.addLine(to: CGPoint(x: w, y: h))
                path.addLine(to: CGPoint(x: 0, y: h))
                path.close()
                fill(shade(0.5 - 0.2 * CGFloat(i)), path)
            }
        case .blocks:
            let boxes: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (0, 0.52, 0.38, 0.28, 0.5), (0.38, 0.52, 0.62, 0.16, -0.2), (0.38, 0.68, 0.3, 0.32, 0.25), (0, 0.8, 0.38, 0.2, -0.35), (0.68, 0.68, 0.32, 0.32, 0.7),
            ]
            for box in boxes { fill(shade(box.4), UIBezierPath(rect: CGRect(x: box.0 * w, y: box.1 * h, width: box.2 * w, height: box.3 * h))) }
        case .arcs:
            for i in 0..<6 { fill(shade(i.isMultiple(of: 2) ? 0.24 : 0), circle(0, h, w * (0.98 - 0.16 * CGFloat(i)))) }
        case .hills:
            let peaks: [(x: CGFloat, y: CGFloat, half: CGFloat, by: CGFloat)] = [(0.7, 0.5, 0.5, 0.42), (0.24, 0.58, 0.46, 0.2), (0.62, 0.7, 0.6, -0.2), (0.08, 0.78, 0.5, -0.4)]
            for peak in peaks {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: peak.x * w, y: peak.y * h))
                path.addLine(to: CGPoint(x: (peak.x + peak.half * 1.4) * w, y: h))
                path.addLine(to: CGPoint(x: (peak.x - peak.half * 1.4) * w, y: h))
                path.close()
                fill(shade(peak.by), path)
            }
        case .grid:
            ctx.setStrokeColor(shade(0.22).cgColor)
            ctx.setLineWidth(1.5)
            PaperRenderer.squares(every: 32, in: ctx, size: page.size)
        case .speckled:
            // The same flecks each time: the page is drawn again and again.
            var seed: UInt64 = 7
            func next(_ below: CGFloat) -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat(seed >> 40) / CGFloat(1 << 24) * below
            }
            for _ in 0..<700 {
                let spot = CGRect(x: next(w), y: next(h), width: 6 + next(26), height: 5 + next(16))
                fill(shade(0.78), UIBezierPath(roundedRect: spot, cornerRadius: 5))
            }
        case .sun:
            fill(shade(0.6), circle(w * 0.5, h * 0.7, w * 0.26))
            ctx.setFillColor(shade(0).cgColor)
            for i in 0..<5 { ctx.fill(CGRect(x: 0, y: h * (0.7 + 0.035 * CGFloat(i)), width: w, height: 5 + 5 * CGFloat(i))) }
        }

        // The spine is where a right-to-left notebook is bound.
        fill(shade(-0.28), UIBezierPath(rect: CGRect(x: w - 44, y: 0, width: 44, height: h)))
        guard cover != .plain else { return }
        // A label to write the name on.
        let label = CGRect(x: w * 0.17, y: h * 0.16, width: w * 0.6, height: h * 0.17)
        fill(UIColor(white: 1, alpha: 0.94), UIBezierPath(roundedRect: label, cornerRadius: 10))
        ctx.setStrokeColor(shade(-0.28).cgColor)
        ctx.setLineWidth(2)
        for y in [CGFloat(0.52), 0.8] {
            FormRenderer.line(ctx, CGPoint(x: label.minX + 30, y: label.minY + label.height * y), CGPoint(x: label.maxX - 30, y: label.minY + label.height * y))
        }
    }
}
