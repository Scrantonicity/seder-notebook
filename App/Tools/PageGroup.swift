import Foundation
import PencilKit

/// Ink and things of one page that are chosen, moved and copied as one. It is kept among the
/// page's elements, as one that shows nothing: a build that does not know it carries it as it is.
nonisolated struct PageGroup: Codable, Equatable, Sendable {
    var things: [UUID] = []
    /// Its strokes, by the moment each was drawn, which a stroke keeps through all that is done to it.
    var ink: [TimeInterval] = []

    private static let key = "group"

    /// A page's file keeps a moment to well under this, and no two strokes are begun so close.
    private static let slack: TimeInterval = 0.0005

    static func moment(of stroke: PKStroke) -> TimeInterval { stroke.path.creationDate.timeIntervalSinceReferenceDate }

    init(things: [UUID] = [], ink: [TimeInterval] = []) { (self.things, self.ink) = (things, ink) }

    /// The group an element of a page is, when it is one.
    init?(_ element: PageElement) {
        guard case .unknown(let whole) = element.kind, let group = whole[Self.key], let data = try? JSONEncoder().encode(group),
              let read = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = read
    }

    /// Itself as an element, for the page's file.
    func element(id: UUID = UUID()) -> PageElement? {
        guard let data = try? JSONEncoder().encode(self), let group = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        let zero = JSONValue.list([.list([.number(0), .number(0)]), .list([.number(0), .number(0)])])
        return PageElement(id: id, frame: .zero, kind: .unknown(["id": .text(id.uuidString), "frame": zero, "z": .number(0), Self.key: group]))
    }

    func holds(_ moment: TimeInterval) -> Bool { ink.contains { abs($0 - moment) < Self.slack } }

    /// All that comes with these strokes and things: whoever takes one of a group takes all of it,
    /// and a line of dashes is one line.
    static func whole(ink: [Int], things: Set<UUID>, among strokes: [PKStroke], on elements: [PageElement]) -> (ink: [Int], things: Set<UUID>) {
        var (ink, things) = (Set(ink), things)
        let lines = Set(ink.filter { strokes[$0].mask == nil }.map { strokes[$0].path.creationDate })
        // A stroke that the eraser cut keeps its parts apart: each is taken by itself.
        if !lines.isEmpty { ink.formUnion(strokes.indices.filter { lines.contains(strokes[$0].path.creationDate) && strokes[$0].mask == nil }) }
        for group in elements.compactMap(PageGroup.init) {
            let taken = !things.isDisjoint(with: group.things) || ink.contains { group.holds(moment(of: strokes[$0])) }
            guard taken else { continue }
            things.formUnion(group.things)
            ink.formUnion(strokes.indices.filter { group.holds(moment(of: strokes[$0])) })
        }
        let there = Set(elements.filter { $0.isKnown && !$0.locked }.map(\.id))
        return (ink.sorted(), things.intersection(there))
    }

    /// Copies of strokes and things that belong to nothing they were copied from: things with names
    /// of their own, strokes with moments of their own from `now` on, and what joined them to each
    /// other joins the copies.
    static func copies(ink: [PKStroke], things: [PageElement], groups: [PageGroup], now: Date) -> (ink: [PKStroke], things: [PageElement]) {
        var moments: [Date: Date] = [:]
        let new = ink.map { stroke in
            let old = stroke.path.creationDate
            // Two thousandths apart: enough to tell them from each other, also when read back.
            let moment = moments[old] ?? now.addingTimeInterval(Double(moments.count) * 0.002)
            moments[old] = moment
            return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: Array(stroke.path), creationDate: moment), transform: stroke.transform,
                            mask: stroke.mask, randomSeed: stroke.randomSeed)
        }
        let names = Dictionary(things.map { ($0.id, UUID()) }, uniquingKeysWith: { a, _ in a })
        var copied = things.map { thing in
            var kind = thing.kind
            if case .shape(var shape) = kind {
                func rejoin(_ end: inout ShapeBody.End) { if let hold = end.hold { if let name = names[hold.id] { end.hold?.id = name } else { end.hold = nil } } }
                rejoin(&shape.start)
                rejoin(&shape.end)
                kind = .shape(shape)
            }
            return PageElement(id: names[thing.id]!, frame: thing.frame, kind: kind, z: thing.z, angle: thing.angle)
        }
        for group in groups {
            let own = PageGroup(things: group.things.compactMap { names[$0] }, ink: moments.filter { group.holds($0.key.timeIntervalSinceReferenceDate) }.map(\.value.timeIntervalSinceReferenceDate).sorted())
            if own.things.count + own.ink.count > 1, let element = own.element() { copied.append(element) }
        }
        return (new, copied)
    }
}

/// How chosen ink is made to look otherwise.
nonisolated enum InkRestyle {
    /// Another colour; a highlighter stays as clear as it is.
    static func coloured(_ stroke: PKStroke, _ colour: [CGFloat]) -> PKStroke {
        guard colour.count >= 3 else { return stroke }
        let seen = CGColor(srgbRed: colour[0], green: colour[1], blue: colour[2], alpha: stroke.ink.color.cgColor.alpha)
        var stroke = stroke
        #if canImport(UIKit)
        stroke.ink = PKInk(stroke.ink.inkType, color: UIColor(cgColor: seen))
        #else
        if let seen = NSColor(cgColor: seen) { stroke.ink = PKInk(stroke.ink.inkType, color: seen) }
        #endif
        return stroke
    }

    /// `width` wide in the middle of it; where the hand pressed more or less it stays so.
    static func wide(_ stroke: PKStroke, _ width: CGFloat) -> PKStroke {
        let now = InkPick.width(of: stroke)
        guard now > 0, width > 0 else { return stroke }
        let by = width / now
        let points = stroke.path.map {
            PKStrokePoint(location: $0.location, timeOffset: $0.timeOffset, size: CGSize(width: $0.size.width * by, height: $0.size.height * by), opacity: $0.opacity,
                          force: $0.force, azimuth: $0.azimuth, altitude: $0.altitude, secondaryScale: $0.secondaryScale)
        }
        return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate), transform: stroke.transform,
                        mask: stroke.mask, randomSeed: stroke.randomSeed)
    }

    /// The pieces of one line, or a whole stroke, as a line of another kind. A stroke that an eraser
    /// cut stays as it is.
    static func lined(_ pieces: [PKStroke], _ line: LineStyle) -> [PKStroke] {
        guard let first = pieces.first, pieces.allSatisfy({ $0.mask == nil }) else { return pieces }
        let whole = pieces.count == 1 ? first
            : PKStroke(ink: first.ink, path: PKStrokePath(controlPoints: pieces.flatMap { Array($0.path) }, creationDate: first.path.creationDate),
                       transform: first.transform, mask: nil, randomSeed: first.randomSeed)
        return line == .solid ? [whole] : StrokeProcessor.dashed(whole, line: line) ?? [whole]
    }

    /// The strokes, line by line: the pieces of a line of dashes together, in the order they lie.
    static func lines(_ strokes: [PKStroke]) -> [[PKStroke]] {
        var (order, lines) = ([Date](), [Date: [PKStroke]]())
        var cut: [[PKStroke]] = []
        for stroke in strokes {
            guard stroke.mask == nil else { cut.append([stroke]); continue }
            if lines[stroke.path.creationDate] == nil { order.append(stroke.path.creationDate) }
            lines[stroke.path.creationDate, default: []].append(stroke)
        }
        return order.map { lines[$0]! } + cut
    }
}
