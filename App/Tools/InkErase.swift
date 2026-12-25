#if canImport(UIKit)
import PencilKit
import UIKit

/// Rubbing ink out, for what the canvas' own eraser does not do: the marker alone or before the
/// ink under it, a line of dashes as one line, and a clean figure cut out of what is written.
nonisolated enum InkErase {
    /// What is left of a stroke when `gone`, a place on the canvas, is rubbed out of it: nil when it
    /// is not touched, no stroke when nothing is left. Each piece is a stroke of its own that keeps
    /// the moment it was drawn, and ends where the eraser passed.
    static func cut(_ stroke: PKStroke, by gone: CGPath) -> [PKStroke]? {
        let path = stroke.path, way = stroke.transform
        guard !path.isEmpty, stroke.renderBounds.intersects(gone.boundingBoxOfPath) else { return nil }
        let half = InkPick.width(of: stroke) / 2
        let near = gone.copy(strokingWithWidth: max(half * 2, 1), lineCap: .round, lineJoin: .round, miterLimit: 1)
        guard InkPick.seen(of: stroke, { gone.contains($0) || near.contains($0) }) else { return nil }
        // What is left along the middle of the stroke, a point of the page at a time.
        let step = PKStrokePath.InterpolatedSlice.Stride.distance(1 / max(InkPick.scale(of: way), 0.01))
        let all = 0...CGFloat(path.count - 1)
        var left: [ClosedRange<CGFloat>] = []
        for part in stroke.mask == nil ? [all] : stroke.maskedPathRanges {
            var (at, from, last) = (part.lowerBound, CGFloat?.none, part.lowerBound)
            while true {
                if gone.contains(path.interpolatedLocation(at: at).applying(way)) {
                    if let start = from { left.append(start...last) }
                    from = nil
                } else {
                    from = from ?? at
                    last = at
                }
                let next = min(part.upperBound, path.parametricValue(at, offsetBy: step))
                guard next > at else { break }
                at = next
            }
            if let from { left.append(from...last) }
        }
        // What has no middle left is gone: no thin edge of a wide stroke stays behind.
        guard !left.isEmpty else { return [] }
        let (back, reach) = (way.inverted(), -half - 2)
        var turn = back
        let own = stroke.mask?.cgPath ?? CGPath(rect: stroke.renderBounds.applying(back).insetBy(dx: reach, dy: reach), transform: nil)
        let mask = UIBezierPath(cgPath: own.subtracting(gone.copy(using: &turn) ?? gone, using: .winding))
        if left == [all] { return [PKStroke(ink: stroke.ink, path: path, transform: way, mask: mask, randomSeed: stroke.randomSeed)] }
        return left.compactMap { part in
            let points = Array(path.interpolatedPoints(in: part, by: step)) + [path.interpolatedPoint(at: part.upperBound)]
            guard points.count > 2 || part == all else { return nil } // a grain at the edge of the eraser
            return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: path.creationDate), transform: way, mask: mask, randomSeed: stroke.randomSeed)
        }
    }

    /// The other pieces of the lines of dashes or dots that `places` are of: a line is one line.
    /// `page`: where a stroke lies, on a canvas that holds several pages. The strokes of a page and
    /// of its copy have the same moments, and are not pieces of one line.
    static func lines(of places: some Sequence<Int>, in strokes: [PKStroke], page: (PKStroke) -> UUID?) -> Set<Int> {
        let places = Set(places)
        let lines = Dictionary(grouping: places.filter { strokes[$0].mask == nil }) { strokes[$0].path.creationDate }
        guard !lines.isEmpty else { return places }
        return places.union(strokes.indices.filter { at in
            guard strokes[at].mask == nil, let line = lines[strokes[at].path.creationDate], !places.contains(at) else { return false }
            let there = page(strokes[at])
            return line.contains { page(strokes[$0]) == there }
        })
    }

    /// What one pass of the eraser over `gone` leaves of the strokes it touches, by their places.
    /// Where a marker lies on ink the marker goes first, and the ink only with a pass of its own.
    /// `places`: the strokes that may be under it. `page`: as in `lines`. `own`: that is not what an eraser that takes everything under it would have done.
    static func pass(_ gone: CGPath, over strokes: [PKStroke], at places: some Sequence<Int>, whole: Bool,
                     page: (PKStroke) -> UUID? = { _ in nil }) -> (pieces: [Int: [PKStroke]], own: Bool) {
        var pieces: [Int: [PKStroke]] = [:], own = false
        for at in places {
            if let left = cut(strokes[at], by: gone) { pieces[at] = whole ? [] : left }
        }
        let markers = pieces.keys.filter { strokes[$0].ink.inkType == .marker }
        if !markers.isEmpty, markers.count < pieces.count {
            // Ink half under a marker's edge is under it.
            let reach = pieces.keys.filter { strokes[$0].ink.inkType != .marker }.map { InkPick.width(of: strokes[$0]) }.max() ?? 0
            let bare = markers.reduce(gone) { $0.subtracting(CGPath(rect: strokes[$1].renderBounds.insetBy(dx: -reach, dy: -reach), transform: nil), using: .winding) }
            for at in pieces.keys where strokes[at].ink.inkType != .marker {
                let left = bare.isEmpty ? nil : cut(strokes[at], by: bare)
                pieces[at] = left.map { whole ? [] : $0 }
                own = true
            }
        }
        if whole {
            for at in lines(of: pieces.keys, in: strokes, page: page) where pieces[at] == nil { (pieces[at], own) = ([], true) }
        }
        return (pieces, own)
    }

    /// Whether these are the same strokes, each with the same pieces rubbed out of it.
    static func same(_ a: [PKStroke], _ b: [PKStroke]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { InkChange.same($0, $1) && $0.mask?.cgPath == $1.mask?.cgPath }
    }
}
#endif

import CoreGraphics

nonisolated extension Track {
    /// The place on the page that something `width` wide went over.
    static func swath(_ way: [CGPoint], width: CGFloat) -> CGPath {
        let way = simplified(way, slack: 0.25)
        guard let first = way.first else { return CGMutablePath() }
        if way.allSatisfy({ $0 == first }) {
            return CGPath(ellipseIn: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width), transform: nil)
        }
        let path = CGMutablePath()
        path.addLines(between: way)
        return path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1).normalized(using: .winding)
    }
}

/// Going back and forth over what is written, as one crosses out a mistake.
nonisolated enum Scribble {
    /// The pen turned back at least this often.
    static let turns = 5

    /// Whether the way goes back and forth, close over itself, and not along as writing does.
    /// `zoom`: how many points of the screen one of the page takes.
    static func isOne(_ way: [CGPoint], zoom: CGFloat = 1) -> Bool {
        let way = Track.simplified(way, slack: 2 / max(zoom, 0.01))
        guard way.count > turns, let box = Track.bounds(way) else { return false }
        let long = zip(way, way.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        // The legs run along one line, there and back.
        guard let main = zip(zip(way, way.dropFirst()), long).max(by: { $0.1 < $1.1 }), main.1 * zoom >= 24 else { return false }
        let along = CGPoint(x: (main.0.1.x - main.0.0.x) / main.1, y: (main.0.1.y - main.0.0.y) / main.1)
        var back = 0, side: CGFloat = 0
        for ((a, b), length) in zip(zip(way, way.dropFirst()), long) {
            let part = (b.x - a.x) * along.x + (b.y - a.y) * along.y
            guard abs(part) >= main.1 * 0.35, abs(part) >= length * 0.7 else { continue }
            if side != 0, (part > 0) != (side > 0) { back += 1 }
            side = part
        }
        return back >= turns && long.reduce(0, +) > 2.5 * hypot(box.width, box.height)
    }

    /// The strokes it goes over: those of which it covers half and more.
    static func covered(by way: [CGPoint], width: CGFloat, places: [CGPoint]) -> Bool {
        guard !places.isEmpty else { return false }
        let gone = Track.swath(way, width: width)
        return 2 * places.count { gone.contains($0) } >= places.count
    }
}
