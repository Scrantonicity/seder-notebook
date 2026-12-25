import Foundation
import PencilKit

extension UndoManager {
    /// Everything `body` registers is one step back, and a step of its own, also within one turn of
    /// the run loop, where the manager would make one of several.
    func asOneStep(_ body: () -> Void) {
        let byEvent = groupsByEvent
        if groupingLevel == 0 { groupsByEvent = false }
        beginUndoGrouping()
        body()
        endUndoGrouping()
        if groupingLevel == 0 { groupsByEvent = byEvent }
    }
}

/// Strokes that leave a drawing and strokes that come into it, each with its place. A step back
/// is the same change the other way round.
nonisolated struct InkChange {
    /// Places in the drawing as it was.
    var out: [(at: Int, stroke: PKStroke)] = []
    /// Places in the drawing as it will be, the first first.
    var put: [(at: Int, stroke: PKStroke)] = []

    var isEmpty: Bool { out.isEmpty && put.isEmpty }

    /// These strokes in the place of the ones at `places`.
    static func swap(_ places: [Int], of strokes: [PKStroke], for new: [PKStroke]) -> InkChange {
        InkChange(out: places.map { ($0, strokes[$0]) }, put: Array(zip(places, new)))
    }

    /// Each of these strokes made into others, which lie where it lay. The pieces of one line of
    /// dashes are made anew together, where the first of them lay; a stroke that the eraser cut
    /// keeps its parts apart.
    static func remake(_ places: [Int], of strokes: [PKStroke], as new: ([PKStroke]) -> [PKStroke]) -> InkChange {
        var (firsts, lines) = ([Date: Int](), [Int: [PKStroke]]())
        for at in places {
            let stroke = strokes[at], whole = stroke.mask == nil
            let first = whole ? firsts[stroke.path.creationDate] ?? at : at
            if whole { firsts[stroke.path.creationDate] = first }
            lines[first, default: []].append(stroke)
        }
        return recut(places.reduce(into: [:]) { $0[$1] = lines[$1].map(new) ?? [] }, of: strokes)
    }

    /// Puts pieces where the strokes they are left of were, each at the stroke's own place.
    static func recut(_ pieces: [Int: [PKStroke]], of strokes: [PKStroke]) -> InkChange {
        var change = InkChange(), next = 0
        for (at, stroke) in strokes.enumerated() {
            guard let new = pieces[at] else { next += 1; continue }
            change.out.append((at, stroke))
            for piece in new {
                change.put.append((next, piece))
                next += 1
            }
        }
        return change
    }

    /// What makes the strokes `b` of the strokes `a`, which hold most of the same in the same order.
    static func between(_ a: [PKStroke], _ b: [PKStroke]) -> InkChange {
        let steps = b.difference(from: a) { same($0, $1) && $0.renderBounds == $1.renderBounds && $0.mask?.cgPath == $1.mask?.cgPath }
        func places(_ steps: [CollectionDifference<PKStroke>.Change]) -> [(at: Int, stroke: PKStroke)] {
            steps.map { switch $0 { case .insert(let at, let stroke, _), .remove(let at, let stroke, _): (at, stroke) } }
        }
        return InkChange(out: places(steps.removals), put: places(steps.insertions))
    }

    static func same(_ a: PKStroke, _ b: PKStroke) -> Bool {
        a.path.creationDate == b.path.creationDate && a.path.count == b.path.count
    }

    /// The strokes after the change, and the way back. A stroke that moved in the pile since is
    /// found where it is now; nil when one that has to go is not there at all.
    func made(on strokes: [PKStroke]) -> (strokes: [PKStroke], back: InkChange)? {
        var gone: Set<Int> = [], back = InkChange()
        for (at, stroke) in out {
            let there = strokes.indices.contains(at) && !gone.contains(at) && Self.same(strokes[at], stroke) ? at
                : strokes.indices.first { !gone.contains($0) && Self.same(strokes[$0], stroke) }
            guard let there else { return nil }
            gone.insert(there)
            back.put.append((there, strokes[there]))
        }
        back.put.sort { $0.at < $1.at }
        let left = gone.isEmpty ? strokes : strokes.indices.filter { !gone.contains($0) }.map { strokes[$0] }
        // Laid one after the other from the lowest place up, in one pass over a page of thousands.
        var (new, rest) = ([PKStroke](), left[...])
        new.reserveCapacity(left.count + put.count)
        for (at, stroke) in put.sorted(by: { $0.at < $1.at }) {
            let before = max(0, min(at - new.count, rest.count))
            new += rest.prefix(before)
            rest = rest.dropFirst(before)
            back.out.append((new.count, stroke))
            new.append(stroke)
        }
        return (new + rest, back)
    }
}

