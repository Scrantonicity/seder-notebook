import CoreGraphics
import PencilKit

/// How wide the pen's line is under the force of the hand.
///
/// PencilKit's own pen hardly answers it: from a light hand to a firm one its line grows by half.
/// Here it grows two and a half times. The line stays PencilKit's ink, with other sizes at its
/// points; each point keeps the force it was drawn with, so the sizes can be told from the stroke alone.
nonisolated enum PenPressure {
    // MARK: The curve
    // ponytail: set on one letter and on forces made by rule; tune these with a real Pencil.

    /// Off: the pen's line is PencilKit's again. What is already written stays as it is.
    static let isOn = true
    /// The force at which the line is as wide as PencilKit's.
    private static let even: CGFloat = 1.1
    /// What one more of force adds, in widths of the middle.
    private static let growth: CGFloat = 0.625
    /// The least of the middle's width a line has, and the force above which it grows no more.
    private static let least: CGFloat = 0.5, firmest: CGFloat = 3
    /// How long the line takes to follow the hand, in seconds: a tremble makes no beads.
    private static let follow: TimeInterval = 0.03

    /// How wide PencilKit draws a line with a pen of this width, in the middle of what a hand presses.
    static func middle(_ pen: CGFloat) -> CGFloat { 0.24 + 0.7 * pen }

    static func width(force: CGFloat, pen: CGFloat) -> CGFloat { middle(pen) * max(least, 1 + growth * (min(force, firmest) - even)) }

    /// The size of a point that PencilKit draws `width` wide in the pen's inks. One of 2 or less is not seen.
    static func size(ofWidth width: CGFloat) -> CGFloat { width / 2 + 2 }
    static func width(ofSize size: CGFloat) -> CGFloat { 2 * (size - 2) }

    /// The pen the canvas draws with under the live line, never too fine to be seen. PencilKit's line
    /// is wider where the hand is slow: with half the pen it stays under ours. Only the finest pens,
    /// for which PencilKit has none that fine, look a little wider until they lift where a slow hand hardly presses.
    static func thin(_ pen: CGFloat) -> CGFloat { min(pen, max(PKInk.InkType.pen.validWidthRange.lowerBound, 0.5 * pen)) }

    typealias Mark = (place: CGPoint, time: TimeInterval, force: CGFloat)

    /// The width at each mark of a stroke. Nil when its force never changes: a finger's, or a pencil's that tells none.
    static func widths(_ marks: [Mark], pen: CGFloat) -> [CGFloat]? {
        guard let first = marks.first, marks.contains(where: { abs($0.force - first.force) > 0.005 }) else { return nil }
        let own = middle(pen)
        // The dot of a letter is a touch: too short to press, and no finer than the pen.
        let isDot = marks.allSatisfy { hypot($0.place.x - first.place.x, $0.place.y - first.place.y) < own }
        var (force, time) = (first.force, first.time)
        return marks.map { mark in
            force += (mark.force - force) * (1 - exp(-max(0, mark.time - time) / follow))
            time = mark.time
            return max(width(force: force, pen: pen), isDot ? own : 0)
        }
    }

    /// The stroke with the widths its force gives it. Nil when it is to stay as it is. `thin`: it
    /// was drawn with the thinner pen, so one with no force in it gets the pen's own width.
    static func shaped(_ stroke: PKStroke, pen: CGFloat, thin: Bool = false) -> PKStroke? {
        let path = stroke.path
        guard !path.isEmpty, let widths = widths(path.map { ($0.location, $0.timeOffset, $0.force) }, pen: pen) ?? (thin ? path.map { _ in middle(pen) } : nil) else { return nil }
        let sizes = widths.map(size(ofWidth:))
        guard zip(path, sizes).contains(where: { abs($0.size.width - $1) > 0.001 }) else { return nil }
        let points = zip(path, sizes).map { $0.with(location: $0.location, size: CGSize(width: $1, height: $1)) }
        return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: path.creationDate), transform: stroke.transform,
                        mask: stroke.mask, randomSeed: stroke.randomSeed)
    }

    // MARK: The strokes PencilKit put in the drawing

    /// A stroke that lifted, and is to get the widths its force gives it: when it was begun and
    /// lifted, and the pen it was drawn with. `thin` as in `shaped`.
    struct Owed: Sendable {
        var begun: Date
        var lifted: Date
        var pen: CGFloat
        var thin: Bool
    }

    /// `drawing` with the widths of the strokes in `owed`, nil when nothing in it changes; and
    /// those of `owed` that are still to come. One that began before another that is here is not:
    /// it was given up, or taken back for good.
    static func settle(_ owed: [Owed], in drawing: PKDrawing) -> (drawing: PKDrawing?, left: [Owed]) {
        var strokes = drawing.strokes, changed = false, last = Date.distantPast
        // What was just written lies at the end.
        for i in strokes.indices.suffix(owed.count + 100) {
            let date = strokes[i].path.creationDate
            guard let one = owed.last(where: { $0.begun < date && date <= $0.lifted }) else { continue }
            last = max(last, date)
            guard let new = shaped(strokes[i], pen: one.pen, thin: one.thin) else { continue }
            (strokes[i], changed) = (new, true)
        }
        return (changed ? PKDrawing(strokes: strokes) : nil, owed.filter { $0.begun >= last })
    }

    @concurrent static func settling(_ owed: [Owed], in drawing: PKDrawing) async -> (drawing: PKDrawing?, left: [Owed]) { settle(owed, in: drawing) }

    // MARK: The live line

    /// The outline of a line through `marks`, as wide as each of them says, and round between
    /// them as PencilKit's is.
    static func outline(_ marks: [(place: CGPoint, width: CGFloat)]) -> CGPath {
        let way = CGMutablePath()
        var before: (place: CGPoint, width: CGFloat)?
        func add(_ place: CGPoint, _ width: CGFloat) {
            defer { before = (place, width) }
            way.addEllipse(in: CGRect(x: place.x - width / 2, y: place.y - width / 2, width: width, height: width))
            guard let before else { return }
            let (dx, dy) = (place.x - before.place.x, place.y - before.place.y), long = hypot(dx, dy)
            guard long > 0 else { return }
            // Always turning the way the circles do: where they lie on each other nothing is let through.
            let (nx, ny) = (dy / long / 2, -dx / long / 2)
            way.addLines(between: [CGPoint(x: before.place.x + nx * before.width, y: before.place.y + ny * before.width),
                                   CGPoint(x: place.x + nx * width, y: place.y + ny * width),
                                   CGPoint(x: place.x - nx * width, y: place.y - ny * width),
                                   CGPoint(x: before.place.x - nx * before.width, y: before.place.y - ny * before.width)])
            way.closeSubpath()
        }
        guard let first = marks.first else { return way }
        add(first.place, first.width)
        for i in marks.indices.dropLast() {
            let (a, b) = (marks[i], marks[i + 1]), (p, q) = (marks[max(i - 1, 0)].place, marks[min(i + 2, marks.count - 1)].place)
            let count = min(24, max(1, Int(hypot(b.place.x - a.place.x, b.place.y - a.place.y))))
            for step in 1...count {
                let t = CGFloat(step) / CGFloat(count)
                func between(_ p: CGFloat, _ a: CGFloat, _ b: CGFloat, _ q: CGFloat) -> CGFloat {
                    a + t / 2 * (b - p + t * (2 * p - 5 * a + 4 * b - q + t * (3 * (a - b) + q - p)))
                }
                add(CGPoint(x: between(p.x, a.place.x, b.place.x, q.x), y: between(p.y, a.place.y, b.place.y, q.y)), a.width + (b.width - a.width) * t)
            }
        }
        return way
    }
}

nonisolated extension PKStrokePoint {
    /// The same point of the hand, elsewhere or as another size.
    func with(location: CGPoint, size: CGSize) -> PKStrokePoint {
        if #available(iOS 26, macOS 26, *) {
            return PKStrokePoint(location: location, timeOffset: timeOffset, size: size, opacity: opacity, force: force, azimuth: azimuth, altitude: altitude,
                                 secondaryScale: secondaryScale, threshold: threshold)
        }
        return PKStrokePoint(location: location, timeOffset: timeOffset, size: size, opacity: opacity, force: force, azimuth: azimuth, altitude: altitude,
                             secondaryScale: secondaryScale)
    }
}
