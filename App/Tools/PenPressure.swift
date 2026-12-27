import CoreGraphics
import PencilKit

/// How wide the pen's line is under the force of the hand.
///
/// PencilKit's own pen hardly answers it: from a light hand to a firm one its line grows by half.
/// Here it grows two and a half times. The app writes the stroke itself and gives it to PencilKit
/// finished: PencilKit's ink, with sizes of ours at its points. What is seen under the pencil and what
/// lands on the page are made of the same `spots`, so the line has one look from the first touch on.
nonisolated enum PenPressure {
    // MARK: The curve
    // ponytail: set on one letter and on forces made by rule; tune these with a real Pencil.

    /// Off: PencilKit writes the pen's strokes again, as those of every other tool. What is already
    /// written stays as it is.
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

    /// The stroke with the widths its force gives it; one that no force was told of has its pen's all
    /// along. Nil when that is how it is drawn already.
    static func shaped(_ stroke: PKStroke, pen: CGFloat) -> PKStroke? {
        let path = stroke.path
        guard !path.isEmpty else { return nil }
        let sizes = (widths(path.map { ($0.location, $0.timeOffset, $0.force) }, pen: pen) ?? path.map { _ in middle(pen) }).map(size(ofWidth:))
        guard zip(path, sizes).contains(where: { abs($0.size.width - $1) > 0.001 }) else { return nil }
        let points = zip(path, sizes).map { $0.with(location: $0.location, size: CGSize(width: $1, height: $1)) }
        return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: path.creationDate), transform: stroke.transform,
                        mask: stroke.mask, randomSeed: stroke.randomSeed)
    }

    // MARK: The end of a line
    // A pencil that goes off the glass is still seen for a few places, in which its force falls to nothing,
    // and once more where it was found to be gone. That is the hand leaving, and no writing.
    // ponytail: set on endings made by rule; tune these with a real Pencil.

    /// The part of its force that the hand still has where the line ends, and how far back that force is looked for.
    private static let letsGo: CGFloat = 0.4, lately: TimeInterval = 0.15
    /// The way off the glass is no longer than this: in points of the screen, and in seconds. What is
    /// longer is a swing of the hand, and is written.
    private static let slide: CGFloat = 6, slip: TimeInterval = 0.035

    /// How many of `marks` are writing: all but the way off the glass. `lifted`: the last of them is where the
    /// pencil was found to be gone. What is left out while the pencil is down is drawn once it goes on.
    static func written(_ marks: [Mark], lifted: Bool = false, zoom: CGFloat) -> Int {
        func gap(_ i: Int) -> CGFloat { hypot(marks[i].place.x - marks[i - 1].place.x, marks[i].place.y - marks[i - 1].place.y) * zoom }
        /// The way to the mark `i`, as far back as it matters.
        func way(to i: Int) -> CGFloat {
            var (way, i) = (CGFloat(0), i)
            while i > 0, way < 4 * slide { (way, i) = (way + gap(i), i - 1) }
            return way
        }
        var count = marks.count
        // A touch too short to have told its way, or one so fast that it went far since it was last seen, is written to there.
        if lifted, count > 4, gap(count - 1) <= max(slide, way(to: count - 2) / 4) { count -= 1 }
        guard let last = marks[..<count].last else { return count }
        let firm = marks[..<count].reversed().prefix { $0.time > last.time - lately }.map(\.force).max() ?? 0
        guard let pressed = marks[..<count].lastIndex(where: { $0.force >= letsGo * firm }), pressed < count - 1 else { return count }
        // A dot, a comma and the shortest letters are whole as they are.
        let whole = way(to: count - 1), off = (pressed + 1..<count).reduce(0) { $0 + gap($1) }
        return whole >= 2 * slide && off <= min(slide, whole / 4) && last.time - marks[pressed].time < slip ? pressed + 1 : count
    }

    /// The forces of `marks` when the pencil is gone at `end`. Those from `unknown` on were never told for
    /// certain: a pencil that is gone presses nothing, and its force fell to that from the last one known.
    static func eased(_ marks: [Mark], unknown: Int, end: TimeInterval) -> [CGFloat] {
        guard unknown > 0, unknown < marks.count, end > marks[unknown - 1].time else { return marks.map(\.force) }
        let known = marks[unknown - 1]
        return marks.enumerated().map { $0 < unknown ? $1.force : min($1.force, known.force * CGFloat(max(0, end - $1.time) / (end - known.time))) }
    }

    /// How much of the way that is expected of the hand is drawn ahead of it, from none to all: less where it
    /// slows down, turns or presses less, for there it will not go that way.
    static func trust(_ marks: [Mark]) -> CGFloat {
        guard let last = marks.last, let a = marks.lastIndex(where: { $0.time <= last.time - 0.008 }),
              let b = marks[..<a].lastIndex(where: { $0.time <= marks[a].time - 0.016 }) else { return 1 }
        func speed(_ from: Mark, _ to: Mark) -> CGVector {
            CGVector(dx: (to.place.x - from.place.x) / (to.time - from.time), dy: (to.place.y - from.place.y) / (to.time - from.time))
        }
        let (now, before) = (speed(marks[a], last), speed(marks[b], marks[a])), was = hypot(before.dx, before.dy)
        guard was > 0 else { return 1 }
        // How fast it still goes the way it went: slowing and turning in one.
        let goes = (now.dx * before.dx + now.dy * before.dy) / (was * was)
        let firm = marks.reversed().prefix { $0.time > last.time - lately }.map(\.force).max() ?? 0
        let presses = firm > 0 ? last.force / firm : 1
        return max(0, min(1, goes)) * presses * presses
    }

    // MARK: The line

    /// A place the line goes by, how wide it is there, and the mark of the hand that it comes from.
    struct Spot: Equatable {
        var place: CGPoint
        var width: CGFloat
        var mark: Int
    }

    /// How many steps back a change in the hand can still move the line: as far as smoothing reaches, and more.
    static let settled = 32

    /// What is drawn of `marks`, at a page shown `zoom` large. A mark that says nothing new, of a hand that
    /// rests or hardly moves, is left out, so a line is as light to keep as PencilKit's. Those before the
    /// last `settled` stay as they are when more marks come.
    static func spots(_ marks: [Mark], pen: CGFloat, zoom: CGFloat, smoothing: Smoothing = .off) -> [Spot] {
        let widths = widths(marks, pen: pen) ?? marks.map { _ in middle(pen) }
        let near = min(0.5, 1 / zoom), alike = 0.25 / zoom
        var spots: [Spot] = []
        for (i, mark) in marks.enumerated() {
            // The last one always counts: it is where the pencil is.
            if let last = spots.last, i < marks.count - 1, abs(widths[i] - last.width) < alike, hypot(mark.place.x - last.place.x, mark.place.y - last.place.y) < near { continue }
            spots.append(Spot(place: mark.place, width: widths[i], mark: i))
        }
        for (i, place) in StrokeProcessor.steadied(spots.map(\.place), level: smoothing, scale: zoom).enumerated() { spots[i].place = place }
        return spots
    }

    /// The outline of the line that `spots` draw, from one of them to another; of all of it when not
    /// told. It goes the way PencilKit's does: a stroke's points are those of an even cubic spline, which
    /// begins at the first and ends at the last, and its width goes evenly from one to the next.
    static func outline(_ spots: [Spot], _ part: ClosedRange<Int>? = nil, zoom: CGFloat = 1) -> CGPath {
        let way = CGMutablePath()
        guard let last = spots.indices.last else { return way }
        let part = part ?? 0...last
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
        /// Before the first and after the last the spline goes on as it came.
        func at(_ i: Int) -> CGPoint {
            func on(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: 2 * a.x - b.x, y: 2 * a.y - b.y) }
            if i < 0 { return on(spots[0].place, spots[min(1, last)].place) }
            return i > last ? on(spots[last].place, spots[max(0, last - 1)].place) : spots[i].place
        }
        func place(_ i: Int, _ t: CGFloat) -> CGPoint {
            let (p, a, b, q) = (at(i - 1), at(i), at(i + 1), at(i + 2)), s = 1 - t
            let (kp, ka, kb, kq) = (s * s * s / 6, (3 * t * t * t - 6 * t * t + 4) / 6, (3 * s * s * s - 6 * s * s + 4) / 6, t * t * t / 6)
            return CGPoint(x: kp * p.x + ka * a.x + kb * b.x + kq * q.x, y: kp * p.y + ka * a.y + kb * b.y + kq * q.y)
        }
        add(place(part.lowerBound, 0), spots[part.lowerBound].width)
        for i in part.dropLast() {
            let (a, b) = (spots[i], spots[i + 1]), long = hypot(b.place.x - a.place.x, b.place.y - a.place.y) * zoom
            let count = min(48, max(1, Int(long.rounded(.up))))
            for step in 1...count {
                let t = CGFloat(step) / CGFloat(count)
                add(place(i, t), a.width + (b.width - a.width) * t)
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
