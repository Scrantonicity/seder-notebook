import CoreGraphics
import Foundation

/// The tools in the arc around the pencil's tip: between the key that takes back and the two that
/// change the width and the kind of line. The student puts another tool in a place, moves one, or
/// leaves a place empty; or the arc shows the tools as they stand in the bar.
struct PencilArc: Equatable {
    static let own: [ToolKind?] = [.ballPen, .pencil, .highlighter, .eraser, .lasso]

    private(set) var slots = own
    var followsBar = false

    init() {}

    /// Reads what an earlier or a later build kept: a tool this one does not know leaves its place
    /// empty, and one that stands twice stands once.
    init(kept: Any?) {
        guard let kept = kept as? [String: Any] else { return }
        followsBar = kept["followsBar"] as? Bool ?? false
        guard let names = kept["tools"] as? [String] else { return }
        slots = Array(repeating: nil, count: Self.own.count)
        for (index, name) in names.prefix(slots.count).enumerated() {
            if let kind = ToolKind(rawValue: name), !slots.contains(kind) { slots[index] = kind }
        }
    }

    var kept: [String: Any] { ["tools": slots.map { $0?.rawValue ?? "" }, "followsBar": followsBar] }

    /// What it shows, with the bar's tools in the bar's order.
    func shown(bar: [ToolKind]) -> [ToolKind?] {
        followsBar ? (0..<slots.count).map { bar.indices.contains($0) ? bar[$0] : nil } : slots
    }

    /// Another tool stands at `index`, or none. One that stood elsewhere changes places with it.
    mutating func put(_ kind: ToolKind?, at index: Int) {
        guard slots.indices.contains(index) else { return }
        if let kind, let other = slots.firstIndex(of: kind) { return slots.swapAt(other, index) }
        slots[index] = kind
    }

    mutating func move(_ from: Int, to: Int) {
        guard slots.indices.contains(from), slots.indices.contains(to) else { return }
        slots.swapAt(from, to)
    }
}

/// Where the keys of the arc stand around the pencil's tip: over it, or to the side where there is
/// room for them, read from right to left.
nonisolated struct ArcPlan: Equatable {
    static let radius: CGFloat = 92
    /// How wide the band is that the keys stand on.
    static let band: CGFloat = 48
    /// Between the middles of two keys, and how much more on each side of a line.
    static let step: CGFloat = 46
    static let gap: CGFloat = 12
    static let margin: CGFloat = 26

    /// The keys, the first at the right end.
    let keys: [CGPoint]
    /// The lines between the groups: a middle, and the angle it lies at.
    let lines: [Line]
    /// The middle of the arc: where what a key opens is laid.
    let middle: CGPoint
    /// What the band runs around, at the pencil's tip or as near to it as the screen's edges let
    /// it, and the angles of its two ends.
    let centre: CGPoint
    let ends: (from: CGFloat, to: CGFloat)

    static func == (one: ArcPlan, other: ArcPlan) -> Bool { one.keys == other.keys && one.lines == other.lines && one.middle == other.middle }

    struct Line: Equatable { let at: CGPoint, angle: CGFloat }

    /// `count` keys around `tip`, within `room`. `after`: the keys a line follows.
    init(count: Int, linesAfter after: Set<Int>, around tip: CGPoint, in room: CGRect) {
        let one = 2 * asin(Self.step / 2 / Self.radius), wide = 2 * asin(Self.gap / 2 / Self.radius)
        var angles: [CGFloat] = [], breaks: [CGFloat] = [], at: CGFloat = 0
        for index in 0..<count {
            angles.append(at)
            if after.contains(index), index < count - 1 { breaks.append(at + (one + wide) / 2) }
            at += one + (after.contains(index) ? wide : 0)
        }
        let whole = angles.last ?? 0
        let within = room.insetBy(dx: Self.margin, dy: Self.margin)
        func place(_ angle: CGFloat, _ way: CGFloat) -> (CGPoint, CGFloat) {
            // To the right and below, the way around is the other: the first is still the right one, or the top one.
            let turned = cos(way) > 0.9 || sin(way) > 0.9 ? way - whole / 2 + angle : way + whole / 2 - angle
            return (CGPoint(x: tip.x + Self.radius * cos(turned), y: tip.y + Self.radius * sin(turned)), turned)
        }
        let ways: [CGFloat] = [-.pi / 2, -.pi * 3 / 4, -.pi / 4, .pi, 0, .pi / 2]
        let way = ways.first { way in angles.allSatisfy { within.contains(place($0, way).0) } } ?? -.pi / 2
        let places = angles.map { place($0, way).0 }
        // In a corner with no room to any side the whole arc moves in.
        let (xs, ys) = (places.map(\.x), places.map(\.y))
        let x = Self.moved(xs.min() ?? 0, xs.max() ?? 0, into: within.minX, within.maxX), y = Self.moved(ys.min() ?? 0, ys.max() ?? 0, into: within.minY, within.maxY)
        keys = places.map { CGPoint(x: $0.x + x, y: $0.y + y) }
        lines = breaks.map { place($0, way) }.map { Line(at: CGPoint(x: $0.0.x + x, y: $0.0.y + y), angle: $0.1) }
        middle = CGPoint(x: tip.x + Self.radius * cos(way) + x, y: tip.y + Self.radius * sin(way) + y)
        centre = CGPoint(x: tip.x + x, y: tip.y + y)
        ends = (place(angles.first ?? 0, way).1, place(whole, way).1)
    }

    private static func moved(_ from: CGFloat, _ to: CGFloat, into least: CGFloat, _ most: CGFloat) -> CGFloat {
        from < least ? least - from : to > most ? most - to : 0
    }

    /// Where a panel of `size` lies, over the middle of the arc and within `room`.
    func panel(_ size: CGSize, in room: CGRect) -> CGRect {
        CGRect(x: min(max(middle.x - size.width / 2, room.minX), max(room.minX, room.maxX - size.width)),
               y: min(max(middle.y - size.height / 2, room.minY), max(room.minY, room.maxY - size.height)), width: size.width, height: size.height)
    }

    /// Whether a touch at `point` is on the band. All else is the page's.
    func takes(_ point: CGPoint) -> Bool {
        abs(hypot(point.x - centre.x, point.y - centre.y) - Self.radius) <= Self.band / 2
            && keys.contains { hypot($0.x - point.x, $0.y - point.y) <= (Self.step + Self.gap) / 2 + 1 }
    }

    /// The key a tip at `point` is over: between two, the nearer.
    func key(at point: CGPoint) -> Int? {
        guard takes(point) else { return nil }
        return keys.indices.min { hypot(keys[$0].x - point.x, keys[$0].y - point.y) < hypot(keys[$1].x - point.x, keys[$1].y - point.y) }
    }
}

/// The words of the arc and of its places in the settings.
enum ArcWords {
    static let title = "התפריט סביב העט"
    static let text = "אילו כלים נפתחים סביב חוד העט."
    static let hint = "הקשה על מקום מחליפה את הכלי שבו. גרירה מחליפה בין שני מקומות. מקום יכול להישאר ריק. התפריט נפתח בלחיצה על Apple Pencil Pro, אם כך נבחר בהגדרות האייפד. בכל עט אחר מניחים אצבע על הדף ובוחרים \"כלי הכתיבה\"."
    static let followsBar = "לפי הסדר של הסרגל"
    static let empty = "ריק"
    static let look = "צבע ועובי"
    static let back = "חזרה"
    static let done = "סיום"
    static func place(_ index: Int, of count: Int) -> String { "\(index) מתוך \(count)" }
}
