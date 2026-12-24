import CoreGraphics
import Foundation

/// What the fingers on the ruler do with it. One finger moves it, two carry and turn it, and one that
/// slides up or down its compass turns it in its place; a finger on a triangle moves that end of the
/// line, and the line is shown while it is held.
nonisolated struct RulerHand {
    enum Part: Equatable { case body, compass, from, to }
    /// What the fingers asked for, beyond moving the ruler.
    enum Act: Equatable {
        /// Two quick taps: the line between the triangles goes on the page.
        case stamp
        case close
        /// The compass was held: measuring an angle begins, or is over.
        case measure
        /// The compass was tapped, and tapped twice, while an angle is measured.
        case complete, reference
        /// And while none is: the ruler is turned to there.
        case turn(CGFloat)
    }

    private struct Finger {
        let id: Int
        let part: Part
        var start: CGPoint
        var at: CGPoint
        let since: TimeInterval
    }

    /// How long a finger rests on the compass, and two on the ruler, to be a hold.
    static let hold: TimeInterval = 0.6
    /// A finger that went less than this has not moved it yet.
    static let slack: CGFloat = 8
    /// Two taps within this time and this far apart are one double tap.
    static let double: (time: TimeInterval, reach: CGFloat) = (0.35, 44)
    /// Two fingers that came this much closer than they were pinch it away.
    static let pinch: CGFloat = 0.5
    /// How far around a triangle's middle a finger takes it.
    static let triangle: CGFloat = 24
    /// What a point up the compass turns the ruler by, against the clock.
    static let slide: CGFloat = 0.5

    private var fingers: [Finger] = []
    /// The ruler as it was when the fingers now on it came down.
    private var base: Ruler?
    private var still = true
    /// The finger went up or down on the compass: it turns the ruler and does not move it.
    private var turns = false
    /// The fingers have done what they came for: nothing more until they are gone.
    private var spent = false
    /// The last tap, and how the ruler was turned before it.
    private var tapped: (part: Part, at: CGPoint, time: TimeInterval, turn: CGFloat)?

    var isOn: Bool { !fingers.isEmpty }
    /// A triangle is held: the line between them is shown.
    var showsLine: Bool { !spent && fingers.contains { $0.part == .from || $0.part == .to } }

    static func part(of ruler: Ruler, at place: CGPoint, compass: CGFloat) -> Part {
        let at = ruler.read(place)
        if hypot(at.x, at.off) <= compass { return .compass }
        // The triangles stand on the ruler's upper edge, their foot in it.
        let near = [(Part.from, abs(at.x - ruler.from)), (.to, abs(at.x - ruler.to))].filter { $0.1 <= triangle && at.off >= 0 }
        return near.min { $0.1 < $1.1 }?.0 ?? .body
    }

    mutating func down(_ id: Int, on part: Part, at place: CGPoint, time: TimeInterval, ruler: Ruler) {
        if fingers.isEmpty { (still, spent) = (true, false) }
        guard fingers.count < 2 else { return }
        turns = false
        fingers.append(Finger(id: id, part: part, start: place, at: place, since: time))
        rebase(ruler)
    }

    /// Where the ruler is now that a finger is at `place`. The turn it is held at is counted from `reference`.
    mutating func move(_ id: Int, to place: CGPoint, ruler: inout Ruler, reference: CGFloat = 0) -> (act: Act?, round: Bool) {
        guard let index = fingers.firstIndex(where: { $0.id == id }), !spent else { return (nil, false) }
        fingers[index].at = place
        if still {
            let went = CGSize(width: place.x - fingers[index].start.x, height: place.y - fingers[index].start.y)
            guard hypot(went.width, went.height) > Self.slack else { return (nil, false) }
            still = false
            turns = fingers.count == 1 && fingers[0].part == .compass && abs(went.height) > abs(went.width)
            tapped = nil
            rebase(ruler)
        }
        guard let base else { return (nil, false) }
        let ends = fingers.filter { $0.part == .from || $0.part == .to }
        if ends.count == fingers.count {
            for end in ends {
                let by = base.read(end.at).x - base.read(end.start).x
                if end.part == .from { ruler.from = min(max(base.from + by, -base.reach), ruler.to - Ruler.least) } else { ruler.to = max(min(base.to + by, base.reach), ruler.from + Ruler.least) }
            }
            return (nil, false)
        }
        if turns {
            let (turn, round) = Ruler.held(base.turn + (fingers[0].start.y - place.y) * Self.slide, from: reference)
            ruler.turn = turn
            return (nil, round)
        }
        guard fingers.count == 2 else {
            ruler.middle = CGPoint(x: base.middle.x + place.x - fingers[0].start.x, y: base.middle.y + place.y - fingers[0].start.y)
            return (nil, false)
        }
        let (a, b) = (fingers[0], fingers[1])
        let was = hypot(a.start.x - b.start.x, a.start.y - b.start.y), now = hypot(a.at.x - b.at.x, a.at.y - b.at.y)
        if was > 2 * Self.double.reach, now < was * Self.pinch {
            spent = true
            return (.close, false)
        }
        let carried = base.carried(from: (a.start, b.start), to: (a.at, b.at), reference: reference)
        (ruler.middle, ruler.turn) = (carried.ruler.middle, carried.ruler.turn)
        return (nil, carried.round)
    }

    /// `room` is what is in view: a ruler let go with its middle out of it was slid away.
    mutating func up(_ id: Int, time: TimeInterval, ruler: Ruler, room: CGRect, measures: Bool) -> Act? {
        guard let index = fingers.firstIndex(where: { $0.id == id }) else { return nil }
        let finger = fingers.remove(at: index)
        rebase(ruler)
        guard fingers.isEmpty, !spent else { return nil }
        guard still else { return room.contains(ruler.middle) ? nil : .close }
        guard time - finger.since < Self.double.time else { return nil }
        let part: Part = finger.part == .compass ? .compass : .body
        if let last = tapped, last.part == part, time - last.time < Self.double.time * 2, hypot(last.at.x - finger.at.x, last.at.y - finger.at.y) < Self.double.reach {
            tapped = nil
            guard part == .compass else { return .stamp }
            return measures ? .reference : .turn(last.turn + 90)
        }
        tapped = (part, finger.at, time, ruler.turn)
        guard part == .compass else { return nil }
        return measures ? .complete : .turn(Ruler.next(after: ruler.turn))
    }

    /// Time went by with the fingers where they are.
    mutating func rested(until time: TimeInterval) -> Act? {
        guard still, !spent, let last = fingers.last, time - last.since >= Self.hold else { return nil }
        let act: Act? = fingers.count == 2 ? .close : last.part == .compass ? .measure : nil
        if act != nil { (spent, tapped) = (true, nil) }
        return act
    }

    /// The fingers were taken away, by the system or since the pencil writes.
    mutating func stop() { (fingers, base, tapped) = ([], nil, nil) }

    private mutating func rebase(_ ruler: Ruler) {
        base = ruler
        for index in fingers.indices { fingers[index].start = fingers[index].at }
    }
}
