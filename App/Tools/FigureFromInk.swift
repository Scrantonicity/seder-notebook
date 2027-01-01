import CoreGraphics
import Foundation

/// A figure a stroke was meant as, as a thing on the page: the same one the figures' own tool
/// draws, so it is held, filled, written in and joined as any of them.
nonisolated extension RecognizedShape {
    /// In the points the shape is given in, drawn as `kind` draws with `style`, as thick as its ink. Nil when it has no size.
    func element(style: ToolStyle, of kind: ToolKind) -> PageElement? {
        let ink = ShapeBody(form: .line, colour: style.ink(of: kind), width: style.drawn(of: kind), line: style.line)
        switch self {
        case .line(let a, let b): return Self.line(ink, from: a, to: b)
        case .arrow(let tail, let tip):
            var body = ink
            body.end.head = .arrow
            return Self.line(body, from: tail, to: tip)
        case .curve(let a, let pull, let b):
            var body = ink
            (body.route, body.bend) = (.curved, ShapeBody.bend(of: pull, from: a, to: b))
            return Self.line(body, from: a, to: b)
        case .rectangle(let box, let rotation): return Self.closed(ink, .rectangle, in: box, angle: rotation)
        case .ellipse(let box, let rotation): return Self.closed(ink, .ellipse, in: box, angle: rotation)
        case .triangle(let a, let b, let c): return Self.sided(ink, [a, b, c])
        case .polygon(let corners): return Self.sided(ink, corners)
        }
    }

    private static func line(_ body: ShapeBody, from a: CGPoint, to b: CGPoint) -> PageElement? {
        guard hypot(b.x - a.x, b.y - a.y) > 0 else { return nil }
        let laid = body.laid(from: a, to: b)
        return PageElement(frame: laid.frame, kind: .shape(laid.body))
    }

    /// `box` is where the middle of its outline runs; `angle` is in radians.
    private static func closed(_ ink: ShapeBody, _ form: ShapeBody.Form, sides: Int = 6, in box: CGRect, angle: CGFloat, points: [CGPoint]? = nil) -> PageElement? {
        guard box.width > 0, box.height > 0 else { return nil }
        var body = ink
        (body.form, body.sides, body.points) = (form, sides, points)
        return PageElement(frame: box.insetBy(dx: -ink.width / 2, dy: -ink.width / 2), kind: .shape(body),
                           angle: (angle * 180 / .pi).remainder(dividingBy: 360))
    }

    /// A figure with straight sides: the form that has just these corners, or its own corners.
    private static func sided(_ ink: ShapeBody, _ corners: [CGPoint]) -> PageElement? {
        // The number of sides is kept in a file for a polygon alone, so only a polygon says it.
        if let known = known(corners) { return closed(ink, known.form, sides: known.form == .polygon ? known.sides : ink.sides, in: known.box, angle: known.angle) }
        return freeForm(ink, corners)
    }

    /// The figure with exactly these corners.
    static func freeForm(_ ink: ShapeBody, _ corners: [CGPoint]) -> PageElement? {
        let (xs, ys) = (corners.map(\.x), corners.map(\.y))
        guard corners.count > 2, let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max(), right > left, bottom > top else { return nil }
        let box = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        // A version that knows nothing of corners shows the form nearest to it.
        let form: ShapeBody.Form = corners.count == 3 ? .triangle : corners.count == 4 ? .rectangle : .polygon
        let sides = form == .polygon ? min(corners.count, ShapeBody.polygonSides.upperBound) : ink.sides
        return closed(ink, form, sides: sides, in: box, angle: 0, points: corners.map { CGPoint(x: ($0.x - left) / box.width, y: ($0.y - top) / box.height) })
    }

    /// The form of the figures' tool that has these corners, the box it fills before it is
    /// turned, and its angle: of the ways to say it, the one that is turned least.
    private static func known(_ corners: [CGPoint]) -> (form: ShapeBody.Form, sides: Int, box: CGRect, angle: CGFloat)? {
        func far(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        func between(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        func box(_ at: CGPoint, _ wide: CGFloat, _ high: CGFloat) -> CGRect { CGRect(x: at.x - wide / 2, y: at.y - high / 2, width: wide, height: high) }
        /// The turn that brings "up" to point from `a` to `b`.
        func up(_ a: CGPoint, _ b: CGPoint) -> CGFloat { (atan2(b.y - a.y, b.x - a.x) + .pi / 2).remainder(dividingBy: 2 * .pi) }
        switch corners.count {
        case 3:
            return (0..<3).compactMap { i -> (ShapeBody.Form, Int, CGRect, CGFloat)? in
                let (tip, p, q) = (corners[i], corners[(i + 1) % 3], corners[(i + 2) % 3])
                guard abs(far(tip, p) - far(tip, q)) <= 0.01 * far(tip, p) else { return nil }
                let foot = between(p, q)
                return (.triangle, 6, box(between(tip, foot), far(p, q), far(tip, foot)), up(foot, tip))
            }.min { abs($0.3) < abs($1.3) }
        case 4:
            let (one, other) = (far(corners[0], corners[2]), far(corners[1], corners[3]))
            let centre = between(corners[0], corners[2])
            guard far(centre, between(corners[1], corners[3])) <= 0.01 * max(one, other) else { return nil }
            let (a, b) = (up(centre, corners[0]), up(centre, corners[1]))
            guard abs(cos(a - b)) <= 0.02 else { return nil }
            // Each of the four corners may be its top.
            let ways = [(a, other, one), (a + .pi, other, one), (b, one, other), (b + .pi, one, other)].map { ($0.0.remainder(dividingBy: 2 * .pi), $0.1, $0.2) }
            return ways.min { abs($0.0) < abs($1.0) }.map { (.diamond, 6, box(centre, $0.1, $0.2), $0.0) }
        default:
            let star = corners.count == 10
            guard star || ShapeBody.polygonSides.contains(corners.count) else { return nil }
            let form: ShapeBody.Form = star ? .star : .polygon, sides = star ? 5 : corners.count
            let model = ShapeBody.around(sides, inner: star ? ShapeBody.starInner : nil, of: form)
            let centre = CGPoint(x: corners.map(\.x).reduce(0, +) / CGFloat(corners.count), y: corners.map(\.y).reduce(0, +) / CGFloat(corners.count))
            let radii = corners.map { far($0, centre) }
            let size = star ? radii.enumerated().filter { $0.offset % 2 == (radii[0] >= radii[1] ? 0 : 1) }.map(\.element).reduce(0, +) / 5 : radii.reduce(0, +) / CGFloat(radii.count)
            let turns = (star ? corners.enumerated().filter { $0.offset % 2 == (radii[0] >= radii[1] ? 0 : 1) }.map(\.element) : corners).map {
                (atan2($0.y - centre.y, $0.x - centre.x) - atan2(model[0].y, model[0].x)).remainder(dividingBy: 2 * .pi)
            }
            guard size > 0, let angle = turns.min(by: { abs($0) < abs($1) }) else { return nil }
            func placed(_ p: CGPoint) -> CGPoint {
                CGPoint(x: centre.x + size * (p.x * cos(angle) - p.y * sin(angle)), y: centre.y + size * (p.x * sin(angle) + p.y * cos(angle)))
            }
            // Every corner of the one lies on a corner of the other.
            guard model.allSatisfy({ m in corners.contains { far($0, placed(m)) <= 0.06 * size } }) else { return nil }
            let (xs, ys) = (model.map(\.x), model.map(\.y))
            let (left, right, top, bottom) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
            return (form, sides, box(placed(CGPoint(x: (left + right) / 2, y: (top + bottom) / 2)), size * (right - left), size * (bottom - top)), angle)
        }
    }
}
