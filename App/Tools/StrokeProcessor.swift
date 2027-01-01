import CoreGraphics
import Foundation
import PencilKit

extension ToolStyle {
    /// Whether the choices change every stroke of the tool, also one the pencil lifted from at once.
    nonisolated var changesStrokes: Bool { smoothing != .off || line != .solid || alwaysStraight }
}

/// What becomes of a stroke once the pencil has lifted from it: it is steadied, straightened,
/// made a clean figure, or cut into dashes or dots, as its tool is set. Every function here
/// takes the finished stroke and gives the strokes to put in its place, or nil for "leave it
/// as it was drawn". None of them touches the canvas or what is stored.
///
/// Writing is never corrected. A stroke becomes a line or a figure only when the student held
/// the pencil still at its end, and only when the stroke is clearly one (`ShapeRecognizer`); a
/// highlighter stroke becomes a line only while its "always straight" is on. Without either,
/// the most that happens to a stroke is that its points move by less than the eye sees
/// (`limit`), and with smoothing off and a whole line, nothing at all.
///
/// Lengths that are about the hand (how far a point may move, how small a figure may be) are in
/// the screen's points, so the caller says how large the page is shown: `zoom`, the points of
/// the screen to one of the page, which is the canvas' `zoomScale`.
nonisolated enum StrokeProcessor {
    // ponytail: every number here was set on strokes made by rule, not under a hand; tune them
    // with a real Pencil.

    /// The inks a held stroke is straightened in: every one the tools write with. The clean stroke
    /// has one width and one pressure all along, also in the pencil and the fountain pen.
    static func straightens(_ ink: PKInk.InkType) -> Bool { [.pen, .monoline, .marker, .pencil, .fountainPen].contains(ink) }
    /// A highlighter line this close to level is made level.
    static let level: CGFloat = 5 * .pi / 180
    /// A point moved by less than this, on the screen, is not moved at all: the stroke stays
    /// as it was drawn.
    static let unseen: CGFloat = 0.25
    /// A dash and the gap after it, in widths of the stroke, measured along its middle. The
    /// round ends of a dash add one width to it and take one from the gap.
    static let dash: CGFloat = 3
    static let gap: CGFloat = 3
    /// From one dot to the next, in widths of the stroke.
    static let dotGap: CGFloat = 2.5

    /// How far smoothing may move any point of a stroke, in the screen's points. At `low` it
    /// is half a point, less than half the width of the thinnest pen.
    static func limit(_ level: Smoothing) -> CGFloat {
        switch level {
        case .off: 0
        case .low: 0.5
        case .medium: 1.5
        case .high: 4
        }
    }

    /// How many times the points are averaged with their neighbours.
    private static func passes(_ level: Smoothing) -> Int {
        switch level {
        case .off: 0
        case .low: 1
        case .medium: 3
        case .high: 8
        }
    }

    // MARK: A finished stroke

    /// The strokes to put in the place of `stroke`, which the pencil has just lifted from, or
    /// nil to leave it as drawn.
    ///
    /// - `style`: the choices of the tool that drew it.
    /// - `rested`: how long the pencil stayed still at the end of the stroke before it lifted (`Rest`).
    /// - `hold`: how long that must be for the stroke to be straightened; nil when the student turned it off.
    /// - `zoom`: the canvas' `zoomScale`.
    /// - `pages`: the frames of the notebook's pages in the canvas' space. A stroke becomes a
    ///   line or a figure only when it, and the figure, lie on one page.
    static func process(_ stroke: PKStroke, style: ToolStyle, rested: TimeInterval, hold: TimeInterval?, zoom: CGFloat, pages: [CGRect]) -> [PKStroke]? {
        finish(stroke, style: style, rested: rested, hold: hold, zoom: zoom, pages: pages)?.strokes
    }

    /// As `process`, and whether the stroke was made a line or a figure because it was `held`.
    static func finish(_ stroke: PKStroke, style: ToolStyle, rested: TimeInterval, hold: TimeInterval?, zoom: CGFloat,
                       pages: [CGRect]) -> (strokes: [PKStroke], held: Bool)? {
        guard stroke.mask == nil, zoom > 0, zoom.isFinite else { return nil }
        var clean: PKStroke?
        if let hold, rested >= hold { clean = snapped(stroke, zoom: zoom, pages: pages) }
        let held = clean != nil
        if clean == nil, style.alwaysStraight { clean = straightened(stroke, pages: pages) }
        if clean == nil { clean = smoothed(stroke, level: style.smoothing, zoom: zoom) }
        return (dashed(clean ?? stroke, line: style.line) ?? clean.map { [$0] }).map { ($0, held) }
    }

    // MARK: Hold to straighten

    /// The clean line or figure that `stroke` clearly draws, in its ink, colour and width. Nil
    /// when it is not clearly one, when it is too small under the hand to be one, when its ink
    /// is not straightened, and when it or the figure crosses the edge of a page.
    static func snapped(_ stroke: PKStroke, zoom: CGFloat, pages: [CGRect]) -> PKStroke? {
        guard straightens(stroke.ink.inkType), let shape = ShapeRecognizer.recognize(stroke, zoom: zoom) else { return nil }
        let drawn = ShapeRecognizer.points(of: stroke)
        guard onOnePage(drawn + ShapeRecognizer.outline(of: shape), pages) else { return nil }
        return ShapeRecognizer.stroke(for: shape, like: stroke)
    }

    // MARK: The highlighter's straight line

    /// The straight line between the ends of a highlighter stroke, level when the stroke was
    /// nearly level. Nil for another ink, for a stroke that turns back on itself (it colours an
    /// area in, and is left to), and when its ends are not on one page.
    static func straightened(_ stroke: PKStroke, pages: [CGRect]) -> PKStroke? {
        guard stroke.ink.inkType == .marker, stroke.mask == nil else { return nil }
        let points = ShapeRecognizer.points(of: stroke)
        guard var a = points.first, var b = points.last else { return nil }
        let chord = hypot(b.x - a.x, b.y - a.y)
        guard chord > 0, chord >= 0.5 * length(points), onOnePage([a, b], pages) else { return nil }
        if abs(asin(abs(b.y - a.y) / chord)) <= level {
            (a.y, b.y) = ((a.y + b.y) / 2, (a.y + b.y) / 2)
        }
        return ShapeRecognizer.stroke(for: .line(a, b), like: stroke)
    }

    // MARK: Smoothing

    /// The stroke with the tremor taken out of its path: every point drawn towards its
    /// neighbours, and none moved further than `limit(level)` on the screen. Its ends stay
    /// where they are, and every point keeps its pressure, its tilt and its time. Nil when
    /// smoothing is off and when it would move nothing that can be seen.
    static func smoothed(_ stroke: PKStroke, level: Smoothing, zoom: CGFloat) -> PKStroke? {
        let path = stroke.path
        // The points of the screen to one of the path's own measure.
        let scale = hypot(stroke.transform.a, stroke.transform.b) * zoom
        guard level != .off, stroke.mask == nil, path.count >= 3, scale > 0, scale.isFinite else { return nil }
        let drawn = path.map(\.location), points = steadied(drawn, level: level, scale: scale)
        let furthest = zip(drawn, points).map { hypot($1.x - $0.x, $1.y - $0.y) }.max() ?? 0
        guard furthest * scale >= unseen else { return nil }
        let steadied = zip(path, points).map { point, location in point.with(location: location, size: point.size) }
        return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: steadied, creationDate: path.creationDate),
                        transform: stroke.transform, mask: nil, randomSeed: stroke.randomSeed)
    }

    /// The places of a line, drawn towards each other: as `smoothed` does. The app's own pen does it while
    /// it writes, and a place it moved lies still once a few more came after it.
    static func steadied(_ drawn: [CGPoint], level: Smoothing, scale: CGFloat) -> [CGPoint] {
        guard level != .off, drawn.count >= 3, scale > 0, scale.isFinite else { return drawn }
        var points = drawn
        // ponytail: averaged by the order of the points, not by the distance between them, so
        // it steadies more where they lie further apart. Weigh by distance if fast strokes come out too round.
        for _ in 0..<passes(level) {
            let before = points
            for i in 1..<(points.count - 1) {
                points[i] = CGPoint(x: (before[i - 1].x + 2 * before[i].x + before[i + 1].x) / 4, y: (before[i - 1].y + 2 * before[i].y + before[i + 1].y) / 4)
            }
        }
        let most = limit(level) / scale
        for i in points.indices {
            let (dx, dy) = (points[i].x - drawn[i].x, points[i].y - drawn[i].y), moved = hypot(dx, dy)
            if moved > most { points[i] = CGPoint(x: drawn[i].x + dx * most / moved, y: drawn[i].y + dy * most / moved) }
        }
        return points
    }

    // MARK: Onto the dots

    #if canImport(UIKit)
    /// The stroke with its ends on the dots of a board nearest to them, and all between them moved
    /// along, so that its shape stays. The dots lie around `origin`. Nil for a stroke whose ends are
    /// closer than two dots, as most letters are: it would no longer be what was written.
    static func onDots(_ stroke: PKStroke, from origin: CGPoint) -> PKStroke? {
        guard stroke.mask == nil, stroke.path.count > 1 else { return nil }
        let points = Array(stroke.path), places = points.map { $0.location.applying(stroke.transform) }, every = PaperRenderer.gridSpacing
        let (a, b) = (places[0], places[places.count - 1]), whole = length(places)
        guard whole > 0, hypot(b.x - a.x, b.y - a.y) >= 2 * every else { return nil }
        func way(_ place: CGPoint) -> CGPoint {
            CGPoint(x: ((place.x - origin.x) / every).rounded() * every + origin.x - place.x, y: ((place.y - origin.y) / every).rounded() * every + origin.y - place.y)
        }
        let (first, last) = (way(a), way(b))
        guard first != .zero || last != .zero else { return nil }
        let back = stroke.transform.inverted()
        var gone: CGFloat = 0
        let new = points.indices.map { i in
            if i > 0 { gone += hypot(places[i].x - places[i - 1].x, places[i].y - places[i - 1].y) }
            let part = gone / whole
            let place = CGPoint(x: places[i].x + first.x + (last.x - first.x) * part, y: places[i].y + first.y + (last.y - first.y) * part)
            return points[i].with(location: place.applying(back), size: points[i].size)
        }
        return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: new, creationDate: stroke.path.creationDate), transform: stroke.transform)
    }
    #endif

    // MARK: Dashes and dots

    /// The stroke as dashes or as dots of the same ink along its path, each a stroke of its
    /// own. A dash and a gap are as long as the stroke is wide, times `dash` and `gap`, and
    /// then stretched or squeezed a little, all alike, so that the stroke begins with a whole
    /// dash and ends with one. Nil for a whole line, and for a stroke too short to hold two
    /// dashes or two dots: that one stays as it was drawn.
    ///
    /// `steady`: how wide the pen is, for a line that is cut while it is being written. Its dashes go
    /// from its start, each where it is however the line goes on, and the last ends where the line does.
    /// `known`: how many of them, from the first on, are not asked for again.
    static func dashed(_ stroke: PKStroke, line: LineStyle, steady: CGFloat? = nil, known: Int = 0) -> [PKStroke]? {
        let path = stroke.path
        guard line != .solid, stroke.mask == nil, !path.isEmpty else { return nil }
        let middle = path[path.count / 2].size
        let width = steady ?? max(middle.width, middle.height)
        guard width > 0, width.isFinite else { return nil }
        // Points close enough together that the dashes follow every turn of the stroke.
        let samples = Array(path.interpolatedPoints(by: .distance(min(2, max(0.5, width / 4)))))
        guard samples.count >= 2 else { return nil }
        var along: [CGFloat] = [0]
        for (a, b) in zip(samples, samples.dropFirst()) {
            along.append(along[along.count - 1] + hypot(b.location.x - a.location.x, b.location.y - a.location.y))
        }
        let length = along[along.count - 1]

        // Where each dash begins and ends, along the stroke. A dot begins and ends at one place.
        var spans: [(from: CGFloat, to: CGFloat)] = []
        if steady != nil {
            let (dash, every) = line == .dashed ? (dash * width, (dash + gap) * width) : (0, dotGap * width)
            spans = stride(from: 0, through: length, by: every).map { ($0, min(length, $0 + dash)) }
        } else if line == .dashed {
            let (dash, gap) = (dash * width, gap * width)
            let count = Int(((length + gap) / (dash + gap)).rounded())
            guard count >= 2 else { return nil }
            let fit = length / (CGFloat(count) * dash + CGFloat(count - 1) * gap)
            spans = (0..<count).map { i in
                let from = CGFloat(i) * (dash + gap) * fit
                return (from, min(length, from + dash * fit))
            }
        } else {
            let count = Int((length / (dotGap * width)).rounded()) + 1
            guard count >= 2 else { return nil }
            spans = (0..<count).map { i in
                let at = length * CGFloat(i) / CGFloat(count - 1)
                return (at, at)
            }
        }

        // The samples before and after the place last asked for. Places are asked for in order.
        var before = 0
        /// The point of the stroke at a place along it: exactly there, with the pressure, the
        /// tilt and the time of the sample nearest to it.
        func point(at place: CGFloat) -> PKStrokePoint {
            while before + 2 < along.count, along[before + 1] < place { before += 1 }
            let (a, b) = (samples[before], samples[before + 1])
            let between = along[before + 1] - along[before]
            let part = between > 0 ? min(1, max(0, (place - along[before]) / between)) : 0
            let location = CGPoint(x: a.location.x + part * (b.location.x - a.location.x), y: a.location.y + part * (b.location.y - a.location.y))
            let near = part < 0.5 ? a : b
            return near.with(location: location, size: near.size)
        }
        return spans.dropFirst(known).map { span in
            var points = [point(at: span.from)]
            if span.to > span.from {
                let first = before + 1
                let end = point(at: span.to)
                // `before` is now the last sample ahead of the dash's end.
                if first <= before { points += (first...before).filter { along[$0] > span.from && along[$0] < span.to }.map { samples[$0] } }
                points.append(end)
            }
            return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: path.creationDate),
                            transform: stroke.transform, mask: nil, randomSeed: stroke.randomSeed)
        }
    }

    // MARK: Geometry

    private static func length(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    /// Whether one of the pages holds all of the points.
    static func onOnePage(_ points: [CGPoint], _ pages: [CGRect]) -> Bool {
        pages.contains { page in points.allSatisfy { page.contains($0) } }
    }
}

/// How long the pencil has stayed where it is. The canvas tells it where the pencil is, in the
/// screen's points, each time it hears; when the pencil lifts, `rested(until:)` is how long it
/// had been still. Still is within `slack` of where it came to rest: a hand is never quite still.
nonisolated struct Rest: Sendable {
    /// How far the pencil may stray from where it came to rest and still be resting.
    static let slack: CGFloat = 2

    private var place: CGPoint?
    private var since: TimeInterval = 0

    /// The pencil is at `point` at `time` (a touch's `timestamp`). Also the first touch of a stroke.
    mutating func moved(to point: CGPoint, at time: TimeInterval) {
        if let place, hypot(point.x - place.x, point.y - place.y) <= Self.slack { return }
        (place, since) = (point, time)
    }

    /// The pencil lifted at `time`: how long it had rested. Then the next stroke starts anew.
    mutating func rested(until time: TimeInterval) -> TimeInterval {
        defer { place = nil }
        return place == nil ? 0 : max(0, time - since)
    }
}
