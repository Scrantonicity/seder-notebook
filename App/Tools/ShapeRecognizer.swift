import CoreGraphics
import Foundation
import PencilKit

/// A figure that one stroke was meant as.
nonisolated enum RecognizedShape: Equatable, Sendable {
    case line(CGPoint, CGPoint)
    /// From its tail to its head.
    case arrow(CGPoint, CGPoint)
    /// The rectangle as it stands upright, then turned by `rotation` radians about its centre
    /// (clockwise on the page, where y runs down). Between -45° and 45°.
    case rectangle(CGRect, rotation: CGFloat)
    /// The ellipse within the rectangle, turned the same way. Between -90° and 90°.
    case ellipse(CGRect, rotation: CGFloat)
    case triangle(CGPoint, CGPoint, CGPoint)
    /// Straight sides between four corners or more, in order around: a diamond, a hexagon, a
    /// star, the plan of a room.
    case polygon([CGPoint])
    /// A smooth bend from one end to the other, pulled towards the point between them.
    case curve(CGPoint, CGPoint, CGPoint)

    /// The same figure, `factor` times as large, measured from the origin.
    func scaled(by factor: CGFloat) -> RecognizedShape {
        func scaled(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * factor, y: p.y * factor) }
        func scaled(_ r: CGRect) -> CGRect { CGRect(x: r.minX * factor, y: r.minY * factor, width: r.width * factor, height: r.height * factor) }
        return switch self {
        case .line(let a, let b): .line(scaled(a), scaled(b))
        case .arrow(let a, let b): .arrow(scaled(a), scaled(b))
        case .rectangle(let rect, let rotation): .rectangle(scaled(rect), rotation: rotation)
        case .ellipse(let rect, let rotation): .ellipse(scaled(rect), rotation: rotation)
        case .triangle(let a, let b, let c): .triangle(scaled(a), scaled(b), scaled(c))
        case .polygon(let corners): .polygon(corners.map(scaled))
        case .curve(let a, let pull, let b): .curve(scaled(a), scaled(pull), scaled(b))
        }
    }
}

/// Tells whether a stroke is a figure drawn by hand, and gives the clean figure. It looks at
/// the stroke's points alone and knows nothing of the canvas.
///
/// Writing must never be "corrected", so it answers only when it is sure: a stroke that is
/// clearly straight or one even bend, or clearly one closed turn that fills its frame as a
/// rectangle, an ellipse or a triangle does, or that runs straight from corner to corner. A short stroke is writing, and so is a small closed one: the letters and
/// digits that are one closed stroke (ס, ם, 0) are told from a drawn circle by their size alone.
/// Everything else is left as it was drawn.
///
/// Size is the size under the hand: every length below is in the screen's points. The same
/// movement of the hand covers more of the page when the page is shown small and less when it
/// is shown large, so the caller says how large the page is shown (`zoom`).
nonisolated enum ShapeRecognizer {
    // The numbers below were set on drawn examples, not on a device.
    // ponytail: one set for every hand; tune them with a real Pencil, or learn them per
    // student, if figures are missed or writing is taken for a figure.

    /// A stroke shorter than this is never a figure.
    static let shortest: CGFloat = 40
    /// A closed stroke shorter than this around is a letter or a digit: on ruled paper (32
    /// points to the line) a round letter up to 40 points high is about 125 around.
    static let shortestClosed: CGFloat = 150
    /// A stroke is closed when its ends are no further apart than this part of its length.
    static let closingGap: CGFloat = 0.15
    /// A line may be longer than the straight way between its ends by this much, and stray
    /// from it by `lineStray` of that way, and by no more than `lineStrayMost` points. No
    /// least: the small hook that begins a letter is a large part of a short stroke.
    static let lineSlack: CGFloat = 1.08
    static let lineStray: CGFloat = 0.05
    static let lineStrayMost: CGFloat = 10
    /// A bend shorter than this is part of a letter: a tall letter written large is 81 long.
    static let shortestCurve: CGFloat = 100
    /// How far a bend may lie from the even one, on average and at the most, as a part of its length.
    static let curveStray: CGFloat = 0.012
    static let curveStrayMost: CGFloat = 0.035
    /// How much of its frame a closed figure fills: a triangle half, an ellipse π/4, a
    /// rectangle all of it. Between the ranges nothing is recognised.
    static let triangleFill: ClosedRange<CGFloat> = 0.44...0.60
    static let ellipseFill: ClosedRange<CGFloat> = 0.70...0.84
    static let rectangleFill: ClosedRange<CGFloat> = 0.86...1.01
    /// How far, on average, the stroke may lie from the figure it is taken for, as a part of
    /// the figure's size.
    static let stray: CGFloat = 0.06
    /// The same for a figure told by its corners. Tighter: a round drawn by an unsteady hand has
    /// eight corners too when one looks for them, and lies further than this from its sides.
    static let cornersStray: CGFloat = 0.0145
    /// Two corners nearer to each other than this part of the figure's size are one.
    static let oneCorner: CGFloat = 0.12
    /// A figure turned less than this from upright is upright.
    static let upright: CGFloat = 8 * .pi / 180
    /// An ellipse whose sides differ by less than this part is a circle.
    static let round: CGFloat = 0.1

    /// The figure the points draw, or nil when they are not clearly one. The points and the
    /// figure are in the page's points; `zoom` is how many points of the screen one of them takes.
    static func recognize(_ points: [CGPoint], zoom: CGFloat = 1) -> RecognizedShape? {
        guard zoom > 0, zoom.isFinite else { return nil }
        guard zoom == 1 else {
            return recognize(points.map { CGPoint(x: $0.x * zoom, y: $0.y * zoom) })?.scaled(by: 1 / zoom)
        }
        var path: [CGPoint] = []
        for point in points where point.x.isFinite && point.y.isFinite && point != path.last { path.append(point) }
        guard let first = path.first, let last = path.last, path.count >= 2 else { return nil }
        let length = Self.length(path)
        guard length >= shortest else { return nil }
        if distance(first, last) > closingGap * length {
            return line(path, length) ?? arrow(path, length) ?? curve(path, length)
        }
        return closed(path, length)
    }

    // MARK: Open strokes

    private static func line(_ path: [CGPoint], _ length: CGFloat) -> RecognizedShape? {
        let (a, b) = (path[0], path[path.count - 1])
        let chord = distance(a, b)
        guard length <= lineSlack * chord else { return nil }
        let allowed = min(lineStray * chord, lineStrayMost)
        guard path.allSatisfy({ distance($0, toSegment: a, b) <= allowed }) else { return nil }
        return .line(a, b)
    }

    /// A straight shaft and then, in the same stroke, a head at its end: a barb to each side.
    private static func arrow(_ path: [CGPoint], _ length: CGFloat) -> RecognizedShape? {
        let frame = bounds(path)
        let corners = simplified(path, tolerance: max(4, 0.04 * hypot(frame.width, frame.height)))
        guard (4...6).contains(corners.count) else { return nil }
        let (tail, tip) = (corners[0], corners[1])
        let shaft = distance(tail, tip)
        guard shaft >= shortest * 0.75, shaft >= 0.4 * length else { return nil }
        let back = CGVector(dx: (tail.x - tip.x) / shaft, dy: (tail.y - tip.y) / shaft)
        var sides: Set<Bool> = []
        for corner in corners.dropFirst(2) {
            let reach = distance(corner, tip)
            if reach <= max(4, 0.04 * shaft) { continue } // back at the tip between the two barbs
            guard reach <= 0.5 * shaft else { return nil }
            let along = ((corner.x - tip.x) * back.dx + (corner.y - tip.y) * back.dy) / reach
            let across = ((corner.x - tip.x) * back.dy - (corner.y - tip.y) * back.dx) / reach
            // A barb leans back along the shaft, between 12° and 65° from it.
            guard along >= cos(65 * CGFloat.pi / 180), abs(across) >= sin(12 * CGFloat.pi / 180) else { return nil }
            sides.insert(across > 0)
        }
        return sides.count == 2 ? .arrow(tail, tip) : nil
    }

    /// One even bend, the kind three points say: the pull that brings it nearest to the stroke.
    private static func curve(_ path: [CGPoint], _ length: CGFloat) -> RecognizedShape? {
        guard length >= shortestCurve else { return nil }
        let points = resampled(path, count: 48)
        let (a, b) = (points[0], points[points.count - 1])
        var (x, y, weight) = (CGFloat(0), CGFloat(0), CGFloat(0))
        for (i, p) in points.enumerated() {
            let t = CGFloat(i) / CGFloat(points.count - 1)
            let (from, pull, to) = ((1 - t) * (1 - t), 2 * t * (1 - t), t * t)
            x += pull * (p.x - from * a.x - to * b.x)
            y += pull * (p.y - from * a.y - to * b.y)
            weight += pull * pull
        }
        guard weight > 0 else { return nil }
        let shape = RecognizedShape.curve(a, CGPoint(x: x / weight, y: y / weight), b)
        let bend = outline(of: shape)
        let off = points.map { distance($0, toPath: bend) }
        return mean(off) <= curveStray * length && (off.max() ?? 0) <= curveStrayMost * length ? shape : nil
    }

    // MARK: Closed strokes

    private static func closed(_ path: [CGPoint], _ length: CGFloat) -> RecognizedShape? {
        guard length >= shortestClosed else { return nil }
        let points = resampled(path, count: 96)
        let hull = convexHull(points)
        guard hull.count >= 3 else { return nil }
        let (hullArea, around) = (abs(area(hull)), Self.length(hull + [hull[0]]))
        let frame = smallestFrame(hull)
        guard hullArea > 0, frame.size.width > 0, frame.size.height > 0 else { return nil }
        // One turn, bulging everywhere: no loop drawn twice, no dent, no figure of eight.
        // Without that it can only be a figure told by its corners.
        guard length <= 1.3 * around, abs(area(points)) >= 0.85 * hullArea else { return polygon(points, length, frame.size) }
        let fill = hullArea / (frame.size.width * frame.size.height)
        // The points as the frame sees them: its centre at zero, its sides along the axes.
        let (c, s) = (cos(-frame.angle), sin(-frame.angle))
        let local = points.map { p -> CGPoint in
            let (x, y) = (p.x - frame.centre.x, p.y - frame.centre.y)
            return CGPoint(x: x * c - y * s, y: x * s + y * c)
        }
        let (halfWidth, halfHeight) = (frame.size.width / 2, frame.size.height / 2)
        let small = min(frame.size.width, frame.size.height)

        if rectangleFill.contains(fill) {
            guard small >= 0.12 * max(frame.size.width, frame.size.height) else { return nil } // a sliver is a line gone over twice
            let off = local.map { p in
                let (dx, dy) = (abs(p.x) - halfWidth, abs(p.y) - halfHeight)
                return dx > 0 || dy > 0 ? hypot(max(dx, 0), max(dy, 0)) : min(-dx, -dy)
            }
            guard mean(off) <= stray * small else { return nil }
            let (size, angle) = turnedUpright(frame.size, frame.angle, quarter: true)
            return .rectangle(rect(frame.centre, size), rotation: angle)
        }
        if triangleFill.contains(fill), let (a, b, c) = largestTriangle(hull) {
            let triangle = abs(area([a, b, c]))
            let off = points.map { distance($0, toPath: [a, b, c, a]) }
            if triangle >= 0.85 * hullArea, mean(off) <= stray * triangle.squareRoot() { return .triangle(a, b, c) }
        }
        // Before the ellipse: a hexagon fills its frame as much as a round does.
        if let polygon = polygon(points, length, frame.size) { return polygon }
        if ellipseFill.contains(fill) {
            // The smallest frame of something round turns with every wobble. An ellipse lies
            // along the direction its points spread most in.
            // Taken once for each direction from the middle, so that an end drawn on past the
            // start does not count twice.
            let centre = frame.centre
            var spokes = [[CGPoint]](repeating: [], count: 36)
            for p in points { spokes[min(35, Int((atan2(p.y - centre.y, p.x - centre.x) + .pi) / (2 * .pi) * 36))].append(p) }
            let around = spokes.filter { !$0.isEmpty }.map { CGPoint(x: mean($0.map(\.x)) - centre.x, y: mean($0.map(\.y)) - centre.y) }
            let (xx, yy, xy) = (mean(around.map { $0.x * $0.x }), mean(around.map { $0.y * $0.y }), mean(around.map { $0.x * $0.y }))
            var angle = atan2(2 * xy, xx - yy) / 2
            let along = points.map { turned($0, about: centre, by: -angle) }
            let (xs, ys) = (along.map(\.x), along.map(\.y))
            guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max(), right > left, bottom > top else { return nil }
            let middlePoint = turned(CGPoint(x: (left + right) / 2, y: (top + bottom) / 2), about: centre, by: angle)
            let (a, b) = ((right - left) / 2, (bottom - top) / 2)
            // That frame holds the stroke's furthest points; the ellipse runs through its middle.
            let radii = along.map { hypot(($0.x - (left + right) / 2) / a, ($0.y - (top + bottom) / 2) / b) }
            let middle = mean(radii)
            guard middle > 0, mean(radii.map { abs($0 / middle - 1) }) <= stray else { return nil }
            var size = CGSize(width: 2 * a * middle, height: 2 * b * middle)
            if abs(size.width - size.height) <= round * max(size.width, size.height) {
                let side = (size.width + size.height) / 2
                (size, angle) = (CGSize(width: side, height: side), 0)
            } else {
                (size, angle) = turnedUpright(size, angle, quarter: false)
            }
            return .ellipse(rect(middlePoint, size), rotation: angle)
        }
        return nil
    }

    /// A closed stroke that runs straight from corner to corner: four to eight of them, or a
    /// star, drawn around its outline or in five strokes that cross.
    private static func polygon(_ points: [CGPoint], _ length: CGFloat, _ frame: CGSize) -> RecognizedShape? {
        guard min(frame.width, frame.height) >= 0.2 * max(frame.width, frame.height) else { return nil } // a sliver
        let size = hypot(frame.width, frame.height) / 2.0.squareRoot()
        let corners = corners(of: points, size: size)
        guard (4...8).contains(corners.count) || corners.count == 10 else { return nil }
        // A corner passed twice is a way there and back, no side of a figure.
        guard corners.indices.allSatisfy({ i in corners[(i + 1)...].allSatisfy { distance($0, corners[i]) >= oneCorner * size } }) else { return nil }
        let sides = corners + [corners[0]]
        guard (0.85...1.25).contains(length / Self.length(sides)),
              mean(points.map { distance($0, toPath: sides) }) <= cornersStray * size else { return nil }
        if let evened = evened(corners) { return .polygon(evened) }
        return corners.count == 10 ? nil : .polygon(corners) // ten corners that are no star are a round
    }

    /// Where a closed path turns, in order around.
    private static func corners(of points: [CGPoint], size: CGFloat) -> [CGPoint] {
        // From the point furthest from the middle, which is a corner for sure.
        let centre = middle(points)
        guard let first = points.indices.max(by: { distance(points[$0], centre) < distance(points[$1], centre) }) else { return [] }
        var corners = Array(simplified(Array(points[first...]) + Array(points[...first]), tolerance: 0.05 * size).dropLast())
        var i = 0
        while i < corners.count, corners.count > 3 {
            let before = (i + corners.count - 1) % corners.count
            let (a, b, c) = (corners[before], corners[i], corners[(i + 1) % corners.count])
            if distance(a, b) < oneCorner * size { // the two ends of one corner cut round
                corners[i] = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                corners.remove(at: before)
                i = 0
            } else if abs(turn(a, b, c)) < 20 * .pi / 180 { // the side goes on
                corners.remove(at: i)
                i = 0
            } else {
                i += 1
            }
        }
        return corners
    }

    /// The figure its corners nearly are, made exact: a diamond, a star, or five to eight even
    /// sides, and upright when it nearly is. Nil when it is none of them.
    private static func evened(_ corners: [CGPoint]) -> [CGPoint]? {
        let (count, centre) = (corners.count, middle(corners))
        let radii = corners.map { distance($0, centre) }
        let sides = corners.indices.map { distance(corners[$0], corners[($0 + 1) % count]) }
        guard let shortestSide = sides.min(), let longestSide = sides.max(), let nearest = radii.min(), let furthest = radii.max() else { return nil }
        // Once round is a full turn; a figure that crosses itself makes another.
        let turning = corners.indices.reduce(CGFloat(0)) { $0 + turn(corners[$1], corners[($1 + 1) % count], corners[($1 + 2) % count]) }

        let once = abs(abs(turning) - 2 * .pi) < 1

        /// `radii.count` corners a full turn apart in all, the first where the drawn ones say it
        /// is on average. Standing on a corner or on a side when it nearly does.
        func ring(_ radii: [CGFloat], _ drawn: [CGPoint]) -> [CGPoint] {
            let step = (turning < 0 ? -2 : 2) * CGFloat.pi / CGFloat(radii.count)
            let apart = step * CGFloat(radii.count / drawn.count)
            let starts = drawn.enumerated().map { atan2($1.y - centre.y, $1.x - centre.x) - CGFloat($0) * apart }
            var start = atan2(mean(starts.map { sin($0) }), mean(starts.map { cos($0) }))
            let notch = abs(step) / (radii.count == drawn.count ? 2 : 1)
            let still = ((start + .pi / 2) / notch).rounded() * notch - .pi / 2
            // Many sides look alike at many angles: only what is near one of them, and not between two, was meant to stand.
            if abs(start - still) <= min(upright, notch / 5) { start = still }
            return radii.enumerated().map { CGPoint(x: centre.x + $1 * cos(start + CGFloat($0) * step), y: centre.y + $1 * sin(start + CGFloat($0) * step)) }
        }

        switch count {
        case 4:
            guard once, longestSide <= 1.2 * shortestSide else { return nil }
            // The two ways across, square to each other.
            let (one, other) = (CGPoint(x: (corners[0].x - corners[2].x) / 2, y: (corners[0].y - corners[2].y) / 2),
                                CGPoint(x: (corners[1].x - corners[3].x) / 2, y: (corners[1].y - corners[3].y) / 2))
            let side: CGFloat = one.x * other.y - one.y * other.x < 0 ? -1 : 1
            var angle = atan2(one.y, one.x)
            angle += (atan2(other.y, other.x) - side * .pi / 2 - angle).remainder(dividingBy: 2 * .pi) / 2
            let quarter = (angle / (.pi / 2)).rounded() * .pi / 2
            if abs(angle - quarter) <= upright { angle = quarter }
            let (a, b) = (hypot(one.x, one.y), hypot(other.x, other.y))
            let (dx, dy) = (CGPoint(x: a * cos(angle), y: a * sin(angle)), CGPoint(x: -side * b * sin(angle), y: side * b * cos(angle)))
            return [CGPoint(x: centre.x + dx.x, y: centre.y + dx.y), CGPoint(x: centre.x + dy.x, y: centre.y + dy.y),
                    CGPoint(x: centre.x - dx.x, y: centre.y - dx.y), CGPoint(x: centre.x - dy.x, y: centre.y - dy.y)]
        case 5 where abs(turning) > 3 * .pi:
            // Twice round in five sides: the star that is drawn without lifting. Its corners in
            // order around are every second one.
            guard furthest <= 1.35 * nearest else { return nil }
            let radius = mean(radii)
            return ring((0..<10).map { $0 % 2 == 0 ? radius : 0.382 * radius }, [0, 3, 1, 4, 2].map { corners[$0] })
        case 5...8:
            guard once, furthest <= 1.25 * nearest, longestSide <= 1.45 * shortestSide else { return nil }
            return ring(Array(repeating: mean(radii), count: count), corners)
        case 10:
            let (even, odd) = (stride(from: 0, to: 10, by: 2).map { corners[$0] }, stride(from: 1, to: 10, by: 2).map { corners[$0] })
            let evenOut = mean(even.map { distance($0, centre) }) > mean(odd.map { distance($0, centre) })
            let (out, within) = evenOut ? (even, odd) : (odd, even)
            let (far, near) = (out.map { distance($0, centre) }, within.map { distance($0, centre) })
            guard let least = far.min(), let most = near.max(), least >= 1.2 * most, let furthest = far.max(), furthest <= 1.35 * least else { return nil }
            return ring((0..<10).map { $0 % 2 == 0 ? mean(far) : mean(near) }, out)
        default:
            return nil
        }
    }

    /// The size and the angle of a frame, said so that the angle is the least: a frame is the
    /// same frame turned by half a turn, and, with its sides swapped, by a quarter. `quarter`
    /// brings the angle within 45° of upright (a rectangle), else within 90° (an ellipse). An
    /// angle within `upright` of none is none.
    private static func turnedUpright(_ size: CGSize, _ angle: CGFloat, quarter: Bool) -> (CGSize, CGFloat) {
        var (size, angle) = (size, angle.remainder(dividingBy: .pi)) // within ±90°
        if quarter, abs(angle) > .pi / 4 {
            size = CGSize(width: size.height, height: size.width)
            angle -= angle > 0 ? .pi / 2 : -.pi / 2
        }
        if abs(abs(angle) - .pi / 2) <= upright {
            (size, angle) = (CGSize(width: size.height, height: size.width), 0)
        }
        return (size, abs(angle) <= upright ? 0 : angle)
    }

    // MARK: The clean stroke

    /// The points a stroke shows, in the canvas' space, two points apart.
    static func points(of stroke: PKStroke) -> [CGPoint] {
        stroke.path.interpolatedPoints(by: .distance(2)).map { $0.location.applying(stroke.transform) }
    }

    /// The figure a stroke draws, in the canvas' space. `zoom` is the canvas' own (`zoomScale`):
    /// the points of the screen to one of the page. A stroke the eraser has cut is no longer
    /// one figure.
    static func recognize(_ stroke: PKStroke, zoom: CGFloat) -> RecognizedShape? {
        stroke.mask == nil ? recognize(points(of: stroke), zoom: zoom) : nil
    }

    /// The stroke that draws `shape` cleanly, in the ink of `stroke` and as wide as it is at
    /// its middle.
    static func stroke(for shape: RecognizedShape, like stroke: PKStroke) -> PKStroke {
        let path = stroke.path
        let model = path.isEmpty ? nil : path[path.count / 2]
        // The width a point of the hand-drawn stroke had on the canvas, whatever the stroke was scaled by.
        let scale = hypot(stroke.transform.a, stroke.transform.b)
        let size = model.map { CGSize(width: $0.size.width * scale, height: $0.size.height * scale) } ?? CGSize(width: 3, height: 3)
        var travelled: CGFloat = 0
        var before: CGPoint?
        let places = controlPoints(of: shape), square = square(to: places, in: stroke.ink.inkType)
        let points = places.enumerated().map { at, location -> PKStrokePoint in
            travelled += before.map { distance($0, location) } ?? 0
            before = location
            return PKStrokePoint(location: location, timeOffset: TimeInterval(travelled / 1000), size: size, opacity: model?.opacity ?? 1,
                                 force: model?.force ?? 1, azimuth: square?[at] ?? model?.azimuth ?? 0, altitude: model?.altitude ?? .pi / 2)
        }
        return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: path.creationDate))
    }

    /// PencilKit holds the marker and the pencil square to the line at each of its points, however the hand
    /// does. Nil for the other inks.
    static func square(to places: [CGPoint], in ink: PKInk.InkType) -> [CGFloat]? {
        guard ink == .marker || ink == .pencil else { return nil }
        func way(_ a: CGPoint, _ b: CGPoint) -> CGFloat? { a == b ? nil : atan2(b.y - a.y, b.x - a.x) + .pi / 2 }
        // Where a corner's points lie on one another it is as it was before them.
        var last = zip(places, places.dropFirst()).lazy.compactMap { way($0, $1) }.first ?? .pi / 2
        return places.indices.map { at in
            last = way(places[max(0, at - 1)], places[min(places.count - 1, at + 1)]) ?? last
            return last
        }
    }

    /// The corners of a figure's outline, in the order a pen draws them. An ellipse and a bend
    /// have none and give points along themselves.
    static func outline(of shape: RecognizedShape) -> [CGPoint] {
        switch shape {
        case .line(let a, let b):
            return [a, b]
        case .arrow(let tail, let tip):
            let shaft = distance(tail, tip)
            guard shaft > 0 else { return [tail, tip] }
            // Each barb a fifth of the shaft, between 10 and 28 points, 28° off it.
            let barb = min(max(shaft * 0.2, 10), 28)
            let back = atan2(tail.y - tip.y, tail.x - tip.x)
            let barbs = [-1.0, 1.0].map { side in
                CGPoint(x: tip.x + barb * cos(back + side * 28 * .pi / 180), y: tip.y + barb * sin(back + side * 28 * .pi / 180))
            }
            return [tail, tip, barbs[0], tip, barbs[1]]
        case .rectangle(let rect, let rotation):
            let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                           CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
            return (corners + [corners[0]]).map { turned($0, about: CGPoint(x: rect.midX, y: rect.midY), by: rotation) }
        case .ellipse(let rect, let rotation):
            let count = 72
            return (0...count).map { i in
                let angle = 2 * CGFloat.pi * CGFloat(i % count) / CGFloat(count)
                let point = CGPoint(x: rect.midX + rect.width / 2 * cos(angle), y: rect.midY + rect.height / 2 * sin(angle))
                return turned(point, about: CGPoint(x: rect.midX, y: rect.midY), by: rotation)
            }
        case .triangle(let a, let b, let c):
            return [a, b, c, a]
        case .polygon(let corners):
            return corners + corners.prefix(1)
        case .curve(let a, let pull, let b):
            let count = 32
            return (0...count).map { i in
                let t = CGFloat(i) / CGFloat(count)
                let (from, middle, to) = ((1 - t) * (1 - t), 2 * t * (1 - t), t * t)
                return CGPoint(x: from * a.x + middle * pull.x + to * b.x, y: from * a.y + middle * pull.y + to * b.y)
            }
        }
    }

    /// The points PencilKit is given. It draws a smooth curve near them, which runs straight
    /// between two corners and turns sharply at one only when the corner is given three times.
    private static func controlPoints(of shape: RecognizedShape) -> [CGPoint] {
        let outline = outline(of: shape)
        if case .ellipse = shape {
            // A smooth turn all the way round: on past the start, so the two ends meet in the curve.
            return outline + outline[1...2]
        }
        if case .curve(let a, _, let b) = shape {
            return [a, a] + outline + [b, b] // smooth, and all the way to its ends
        }
        return outline.flatMap { [$0, $0, $0] }
    }

    // MARK: Geometry

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    private static func mean(_ values: [CGFloat]) -> CGFloat { values.isEmpty ? 0 : values.reduce(0, +) / CGFloat(values.count) }
    private static func rect(_ centre: CGPoint, _ size: CGSize) -> CGRect {
        CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
    }

    private static func middle(_ points: [CGPoint]) -> CGPoint { CGPoint(x: mean(points.map(\.x)), y: mean(points.map(\.y))) }

    /// How far a pen going from `a` to `b` turns there to go on to `c`: within half a turn, with its sign.
    private static func turn(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
        (atan2(c.y - b.y, c.x - b.x) - atan2(b.y - a.y, b.x - a.x)).remainder(dividingBy: 2 * .pi)
    }

    private static func turned(_ point: CGPoint, about centre: CGPoint, by angle: CGFloat) -> CGPoint {
        let (x, y) = (point.x - centre.x, point.y - centre.y)
        return CGPoint(x: centre.x + x * cos(angle) - y * sin(angle), y: centre.y + x * sin(angle) + y * cos(angle))
    }

    private static func length(_ path: [CGPoint]) -> CGFloat {
        zip(path, path.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }

    private static func bounds(_ points: [CGPoint]) -> CGRect {
        points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    private static func distance(_ p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let (dx, dy) = (b.x - a.x, b.y - a.y)
        let squared = dx * dx + dy * dy
        guard squared > 0 else { return distance(p, a) }
        let t = min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / squared))
        return distance(p, CGPoint(x: a.x + t * dx, y: a.y + t * dy))
    }

    private static func distance(_ p: CGPoint, toPath path: [CGPoint]) -> CGFloat {
        zip(path, path.dropFirst()).reduce(.infinity) { min($0, distance(p, toSegment: $1.0, $1.1)) }
    }

    /// The area a closed path goes around, with its sign.
    private static func area(_ points: [CGPoint]) -> CGFloat {
        guard points.count >= 3 else { return 0 }
        var sum: CGFloat = 0
        for i in points.indices {
            let (a, b) = (points[i], points[(i + 1) % points.count])
            sum += a.x * b.y - b.x * a.y
        }
        return sum / 2
    }

    /// `count` points evenly spaced along the path.
    private static func resampled(_ path: [CGPoint], count: Int) -> [CGPoint] {
        let step = length(path) / CGFloat(count - 1)
        guard step > 0 else { return path }
        var out = [path[0]]
        var (left, previous) = (step, path[0])
        for point in path.dropFirst() {
            var segment = distance(previous, point)
            while segment >= left, out.count < count {
                let t = left / segment
                previous = CGPoint(x: previous.x + t * (point.x - previous.x), y: previous.y + t * (point.y - previous.y))
                out.append(previous)
                segment -= left
                left = step
            }
            left -= segment
            previous = point
        }
        if out.count < count { out.append(path[path.count - 1]) }
        return out
    }

    /// The path with only the points where it turns: no point of the path is further than
    /// `tolerance` from the result (Ramer, Douglas and Peucker).
    private static func simplified(_ path: [CGPoint], tolerance: CGFloat) -> [CGPoint] {
        guard path.count > 2 else { return path }
        var keep = [Bool](repeating: false, count: path.count)
        (keep[0], keep[path.count - 1]) = (true, true)
        var spans = [(0, path.count - 1)]
        while let (from, to) = spans.popLast() {
            var (furthest, at) = (CGFloat(0), from)
            for i in (from + 1)..<max(from + 1, to) {
                let d = distance(path[i], toSegment: path[from], path[to])
                if d > furthest { (furthest, at) = (d, i) }
            }
            guard furthest > tolerance else { continue }
            keep[at] = true
            spans += [(from, at), (at, to)]
        }
        return path.indices.filter { keep[$0] }.map { path[$0] }
    }

    /// The points that a band stretched around all of them touches, in order around (Andrew's chain).
    private static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        guard sorted.count >= 3 else { return sorted }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        func chain(_ points: [CGPoint]) -> [CGPoint] {
            var hull: [CGPoint] = []
            for point in points {
                while hull.count >= 2, cross(hull[hull.count - 2], hull[hull.count - 1], point) <= 0 { hull.removeLast() }
                hull.append(point)
            }
            return Array(hull.dropLast())
        }
        return chain(sorted) + chain(sorted.reversed())
    }

    /// The smallest rectangle, at any angle, that holds the hull: one of its sides lies along
    /// one of the hull's.
    private static func smallestFrame(_ hull: [CGPoint]) -> (centre: CGPoint, size: CGSize, angle: CGFloat) {
        var best = (centre: CGPoint.zero, size: CGSize.zero, angle: CGFloat(0))
        var least = CGFloat.infinity
        for i in hull.indices {
            let (a, b) = (hull[i], hull[(i + 1) % hull.count])
            let side = distance(a, b)
            guard side > 0 else { continue }
            let (ux, uy) = ((b.x - a.x) / side, (b.y - a.y) / side)
            var (minU, maxU, minV, maxV) = (CGFloat.infinity, -CGFloat.infinity, CGFloat.infinity, -CGFloat.infinity)
            for p in hull {
                let (u, v) = (p.x * ux + p.y * uy, -p.x * uy + p.y * ux)
                (minU, maxU, minV, maxV) = (min(minU, u), max(maxU, u), min(minV, v), max(maxV, v))
            }
            let area = (maxU - minU) * (maxV - minV)
            guard area < least else { continue }
            least = area
            let (u, v) = ((minU + maxU) / 2, (minV + maxV) / 2)
            best = (CGPoint(x: u * ux - v * uy, y: u * uy + v * ux), CGSize(width: maxU - minU, height: maxV - minV), atan2(uy, ux))
        }
        return best
    }

    /// The three points of the hull that span the most.
    private static func largestTriangle(_ hull: [CGPoint]) -> (CGPoint, CGPoint, CGPoint)? {
        var best: (CGPoint, CGPoint, CGPoint)?
        var most: CGFloat = 0
        for i in hull.indices {
            for j in hull.indices where j > i {
                for k in hull.indices where k > j {
                    let spanned = abs(area([hull[i], hull[j], hull[k]]))
                    if spanned > most { (most, best) = (spanned, (hull[i], hull[j], hull[k])) }
                }
            }
        }
        return best
    }
}
