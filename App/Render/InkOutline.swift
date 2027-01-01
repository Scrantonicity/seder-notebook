import CoreGraphics
import Foundation
import PencilKit

/// A stroke as the shape PencilKit draws of it: one closed path that is sharp however near it is seen.
///
/// How wide a point is drawn was measured from PencilKit's own pictures: twice what its size is above 2
/// in the pens, and in the others a part of the size. The nib of the pens that write thick and thin is an
/// ellipse that lies along the pencil's direction. `InkOutlineTests` holds each against such a picture.
nonisolated struct InkOutline {
    /// Half the length and half the breadth of a nib, and how it is turned. It takes a circle of 1 to itself.
    private struct Nib {
        let across: CGAffineTransform
        let long: CGFloat
        /// How deep a marker's colour lies where its nib is at its broadest.
        let depth: CGFloat

        init?(_ ink: PKInk.InkType, _ point: PKStrokePoint) {
            let size = point.size.width
            let (long, short): (CGFloat, CGFloat) = switch ink {
            case .pen, .monoline: (size - 2, size - 2)
            case .fountainPen: (size - 2, (size - 2) / 4)
            case .marker: (size * 0.63 * (1 + 0.00008 * size * size), size * 0.235 * (1 + 0.00008 * size * size))
            default: (0, 0)
            }
            guard long > 0.02, long.isFinite else { return nil }
            self.long = long
            depth = 1.17 + 0.0017 * size * size
            across = CGAffineTransform(rotationAngle: point.azimuth).scaledBy(x: long, y: short)
        }

        /// The place on its edge that a line in the direction `way` touches on its left, in the circle.
        func side(_ way: CGVector) -> CGVector {
            let (x, y) = (-way.dy * across.a + way.dx * across.b, -way.dy * across.c + way.dx * across.d), length = hypot(x, y)
            return length > 0 ? CGVector(dx: x / length, dy: y / length) : CGVector(dx: 0, dy: 1)
        }

        func edge(_ side: CGVector) -> CGVector {
            CGVector(dx: across.a * side.dx + across.c * side.dy, dy: across.b * side.dx + across.d * side.dy)
        }
    }

    private struct Knot {
        var at: CGPoint
        let nib: Nib
        let opacity: CGFloat
    }

    /// The shape, in the page's space, without what an eraser took of it.
    let path: CGPath
    /// How much of the ink's colour is seen: a marker's nib is soft, and its line lighter the broader it is.
    let strength: CGFloat

    /// Nil for a stroke with nothing to see, and for an ink that is a texture and no shape.
    init?(_ stroke: PKStroke) {
        let ink = stroke.ink.inkType
        guard Self.isShape(ink) else { return nil }
        // As near as the writing is small: a hand that writes zoomed in makes letters of a few points.
        let grown = max(sqrt(abs(stroke.transform.a * stroke.transform.d - stroke.transform.b * stroke.transform.c)), 0.001)
        let box = stroke.renderBounds, step = min(max(max(box.width, box.height) / 12, 0.25), 1.5) / grown
        guard step.isFinite else { return nil }
        let knots = Self.knots(stroke.path, ink, step: step)
        guard !knots.isEmpty else { return nil }
        let path = CGMutablePath()
        var start = 0
        while start < knots.count {
            var end = start
            while end + 1 < knots.count, end == start || Self.goesOn(knots[end - 1], knots[end], knots[end + 1]) { end += 1 }
            Self.add(knots[start...end], to: path)
            start = end + 1 < knots.count ? end : knots.count // a sharp turn belongs to both its sides
        }
        var transform = stroke.transform
        guard var placed = path.copy(using: &transform) else { return nil }
        if let mask = stroke.mask?.cgPath.copy(using: &transform) {
            // Cut, not hidden: what was erased has no business in a file that goes out.
            placed = placed.intersection(mask)
        }
        guard !placed.isEmpty else { return nil }
        self.path = placed.rounded
        strength = ink == .marker ? Self.strength(knots) : 1
    }

    static func isShape(_ ink: PKInk.InkType) -> Bool { [.pen, .monoline, .fountainPen, .marker].contains(ink) }

    /// The places the shape is made from: near each other where the line turns, and far on a straight one.
    private static func knots(_ path: PKStrokePath, _ ink: PKInk.InkType, step: CGFloat) -> [Knot] {
        var knots: [Knot] = [], way: CGVector?
        var last: Knot?
        for point in path.interpolatedPoints(by: .distance(step)) {
            guard let nib = Nib(ink, point), point.location.x.isFinite, point.location.y.isFinite else { continue }
            let knot = Knot(at: point.location, nib: nib, opacity: point.opacity)
            defer { last = knot }
            guard let kept = knots.last, let before = last else { knots.append(knot); continue }
            let far = hypot(knot.at.x - kept.at.x, knot.at.y - kept.at.y)
            guard far > step / 15, let now = direction(before.at, knot.at) else { continue }
            let from = way ?? now
            if far > 8 * step || turn(from, now) > 0.2 || abs(knot.nib.long - kept.nib.long) > 0.05 * kept.nib.long {
                if hypot(before.at.x - kept.at.x, before.at.y - kept.at.y) > step / 15 { knots.append(before) }
                way = now
            } else if way == nil { way = now }
        }
        if let last, let kept = knots.last, hypot(last.at.x - kept.at.x, last.at.y - kept.at.y) > step / 15 { knots.append(last) }
        return knots
    }

    private static func direction(_ from: CGPoint, _ to: CGPoint) -> CGVector? {
        let (x, y) = (to.x - from.x, to.y - from.y), length = hypot(x, y)
        return length > 0.0001 ? CGVector(dx: x / length, dy: y / length) : nil
    }

    private static func turn(_ a: CGVector, _ b: CGVector) -> CGFloat { abs(atan2(a.dx * b.dy - a.dy * b.dx, a.dx * b.dx + a.dy * b.dy)) }

    /// False where the line turns more sharply than its nib can follow in one shape without a fold in it.
    private static func goesOn(_ a: Knot, _ b: Knot, _ c: Knot) -> Bool {
        guard let before = direction(a.at, b.at), let after = direction(b.at, c.at) else { return false }
        let turn = turn(before, after)
        return turn < 0.8 && b.nib.long * tan(turn / 2) < 0.45 * min(hypot(b.at.x - a.at.x, b.at.y - a.at.y), hypot(c.at.x - b.at.x, c.at.y - b.at.y))
    }

    /// One closed shape around `knots`: along their left, around the end, back along the right.
    private static func add(_ knots: ArraySlice<Knot>, to path: CGMutablePath) {
        let first = knots[knots.startIndex], last = knots[knots.endIndex - 1]
        guard knots.count > 1 else { return path.addEllipse(in: CGRect(x: -1, y: -1, width: 2, height: 2), transform: first.nib.across.concatenating(CGAffineTransform(translationX: first.at.x, y: first.at.y))) }
        var sides: [CGVector] = []
        for i in knots.indices {
            let way = direction(knots[max(i - 1, knots.startIndex)].at, knots[min(i + 1, knots.endIndex - 1)].at) ?? CGVector(dx: 1, dy: 0)
            sides.append(knots[i].nib.side(way))
        }
        func along(_ sign: CGFloat) -> [CGPoint] {
            zip(knots, sides).map { knot, side in
                let edge = knot.nib.edge(side)
                return CGPoint(x: knot.at.x + sign * edge.dx, y: knot.at.y + sign * edge.dy)
            }
        }
        let left = along(1), right = Array(along(-1).reversed())
        path.move(to: left[0])
        curve(left, on: path)
        cap(last, from: sides[sides.count - 1], on: path)
        curve(right, on: path)
        cap(first, from: CGVector(dx: -sides[0].dx, dy: -sides[0].dy), on: path)
        path.closeSubpath()
    }

    /// A smooth line through all the places, from the first, where the path is.
    private static func curve(_ places: [CGPoint], on path: CGMutablePath) {
        for i in 1..<places.count {
            let (a, b) = (places[i - 1], places[i]), before = i > 1 ? places[i - 2] : a, after = i + 1 < places.count ? places[i + 1] : b
            let step = hypot(b.x - a.x, b.y - a.y)
            func lean(_ from: CGPoint, _ to: CGPoint) -> CGVector { // as long as a third of the way between the two
                let length = max(hypot(to.x - from.x, to.y - from.y), 0.0001)
                return CGVector(dx: (to.x - from.x) / length * step / 3, dy: (to.y - from.y) / length * step / 3)
            }
            let (out, into) = (lean(before, b), lean(a, after))
            path.addCurve(to: b, control1: CGPoint(x: a.x + out.dx, y: a.y + out.dy), control2: CGPoint(x: b.x - into.dx, y: b.y - into.dy))
        }
    }

    /// Half the nib's edge, from its left side around to the right.
    private static func cap(_ knot: Knot, from side: CGVector, on path: CGMutablePath) {
        func place(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            // x along the way the line goes, y to its left.
            let edge = knot.nib.edge(CGVector(dx: side.dx * y + side.dy * x, dy: side.dy * y - side.dx * x))
            return CGPoint(x: knot.at.x + edge.dx, y: knot.at.y + edge.dy)
        }
        let round: CGFloat = 0.5523
        path.addCurve(to: place(1, 0), control1: place(round, 1), control2: place(1, round))
        path.addCurve(to: place(0, -1), control1: place(1, -round), control2: place(round, -1))
    }

    /// A marker's colour is laid down by its nib again and again as it goes, so it is the deeper the
    /// longer the nib is along the way it goes. The pencil's lightness takes from that.
    private static func strength(_ knots: [Knot]) -> CGFloat {
        func broad(_ knot: Knot, _ way: CGVector) -> CGFloat {
            let edge = knot.nib.edge(knot.nib.side(way))
            return abs(edge.dx * -way.dy + edge.dy * way.dx)
        }
        func strength(_ knot: Knot, _ broad: CGFloat) -> CGFloat {
            1 - exp(-knot.nib.depth * knot.nib.long / max(broad, 0.001) * min(max(knot.opacity, 0), 1))
        }
        // One colour for all of it: each part counts by how much of the paper it covers.
        var (sum, covered): (CGFloat, CGFloat) = (0, 0)
        for (a, b) in zip(knots, knots.dropFirst()) {
            guard let way = direction(a.at, b.at) else { continue }
            let broad = broad(b, way), part = hypot(b.at.x - a.at.x, b.at.y - a.at.y) * broad
            sum += part * strength(b, broad)
            covered += part
        }
        return covered > 0 ? sum / covered : strength(knots[0], broad(knots[0], CGVector(dx: 1, dy: 0)))
    }
}

nonisolated private extension CGPath {
    /// Its places to a hundredth of a point: a finer one is not seen, and a file holds every digit.
    var rounded: CGPath {
        let path = CGMutablePath()
        func near(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x * 100).rounded() / 100, y: (p.y * 100).rounded() / 100) }
        applyWithBlock { element in
            let places = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: path.move(to: near(places[0]))
            case .addLineToPoint: path.addLine(to: near(places[0]))
            case .addQuadCurveToPoint: path.addQuadCurve(to: near(places[1]), control: near(places[0]))
            case .addCurveToPoint: path.addCurve(to: near(places[2]), control1: near(places[0]), control2: near(places[1]))
            case .closeSubpath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
    }
}
