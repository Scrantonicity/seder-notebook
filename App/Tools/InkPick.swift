import CoreGraphics
import PencilKit

/// Which strokes a loop or a touch takes hold of. Works on the canvas' own strokes, where they
/// lie, and asks each stroke only what it must: a page can hold thousands.
nonisolated enum InkPick {
    /// The strokes a loop goes around, by their places in `strokes`: every one that comes into it,
    /// also by its tip alone. Where the loop crosses itself, each of its rounds counts.
    static func touched(by loop: [CGPoint], in strokes: [PKStroke], when wanted: (PKStroke) -> Bool = { _ in true }) -> [Int] {
        let loop = Track.simplified(loop, slack: 0.5)
        guard loop.count > 2, let box = Track.bounds(loop) else { return [] }
        return strokes.indices.filter { at in
            let stroke = strokes[at]
            let bounds = stroke.renderBounds
            guard bounds.intersects(box), wanted(stroke) else { return false }
            return seen(of: stroke) { box.contains($0) && Track.contains($0, in: loop) }
        }
    }

    /// The stroke under a touch: the nearest within `reach`, and of two as near the upper one.
    static func stroke(at point: CGPoint, reach: CGFloat, in strokes: [PKStroke], when wanted: (PKStroke) -> Bool = { _ in true }) -> Int? {
        var best: (at: Int, away: CGFloat)?
        for (at, stroke) in strokes.enumerated() where stroke.renderBounds.insetBy(dx: -reach, dy: -reach).contains(point) && wanted(stroke) {
            var away = CGFloat.greatestFiniteMagnitude
            _ = seen(of: stroke) { place in
                away = min(away, hypot(place.x - point.x, place.y - point.y))
                return false
            }
            away = max(0, away - width(of: stroke) / 2)
            if away <= reach, away <= best?.away ?? reach { best = (at, away) }
        }
        return best?.at
    }

    /// How wide a stroke is, in the middle of its points.
    static func width(of stroke: PKStroke) -> CGFloat {
        guard !stroke.path.isEmpty else { return 0 }
        let size = stroke.path[stroke.path.count / 2].size
        return max(size.width, size.height) * scale(of: stroke.transform)
    }

    static func scale(of way: CGAffineTransform) -> CGFloat { abs(way.a * way.d - way.b * way.c).squareRoot() }

    /// Whether any place along what is left of the stroke is the one asked for. Places are a few
    /// points apart; the first one found ends the search.
    static func seen(of stroke: PKStroke, _ wanted: (CGPoint) -> Bool) -> Bool {
        let (path, way) = (stroke.path, stroke.transform)
        guard !path.isEmpty else { return false }
        let step = PKStrokePath.InterpolatedSlice.Stride.distance(spacing / max(scale(of: way), 0.01))
        // An eraser of parts leaves a stroke with pieces of its path.
        let parts = stroke.mask == nil ? [0...CGFloat(path.count - 1)] : stroke.maskedPathRanges
        return parts.contains { part in
            // The end of a piece is not always a place on the way.
            path.interpolatedPoints(in: part, by: step).contains { wanted($0.location.applying(way)) }
                || wanted(path.interpolatedLocation(at: part.upperBound).applying(way))
        }
    }

    static let spacing: CGFloat = 3

    /// Places along what is left of the stroke, a few points apart.
    static func places(of stroke: PKStroke) -> [CGPoint] {
        var places: [CGPoint] = []
        _ = seen(of: stroke) { places.append($0); return false }
        return places
    }
}

nonisolated extension Track {
    static func bounds(_ points: [CGPoint]) -> CGRect? {
        guard let first = points.first else { return nil }
        return points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    /// Whether a point lies inside a loop, which is closed from its last place to its first. A loop
    /// that crosses itself holds all of its rounds.
    static func contains(_ p: CGPoint, in loop: [CGPoint]) -> Bool {
        guard var a = loop.last else { return false }
        var rounds = 0
        for b in loop {
            let side = (b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y)
            if a.y <= p.y { if b.y > p.y, side > 0 { rounds += 1 } } else if b.y <= p.y, side < 0 { rounds -= 1 }
            a = b
        }
        return rounds != 0
    }

    /// The same way with a place at least every `spacing`.
    static func dense(_ points: [CGPoint], spacing: CGFloat, closed: Bool = false) -> [CGPoint] {
        guard let first = points.first else { return [] }
        return zip(points, points.dropFirst() + (closed ? [first] : [])).reduce(into: [first]) { way, piece in
            let (a, b) = piece
            let count = max(1, Int((hypot(b.x - a.x, b.y - a.y) / spacing).rounded(.up)))
            way += (1...count).map { CGPoint(x: a.x + (b.x - a.x) * CGFloat($0) / CGFloat(count), y: a.y + (b.y - a.y) * CGFloat($0) / CGFloat(count)) }
        }
    }
}
