import CoreGraphics
import Foundation

/// The tools in the arc around the pencil's tip: between the key that takes back and the one that does
/// again. The student puts another tool in a place, moves one, or leaves a place empty; or the arc
/// shows the tools as they stand in the bar.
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

    /// What it shows, with the bar's tools in the bar's order. The place of the pen is that of the
    /// pen in use (`pen`), whichever of the pens it is.
    func shown(bar: [ToolKind], pen: ToolKind? = nil) -> [ToolKind?] {
        var row = followsBar ? (0..<slots.count).map { bar.indices.contains($0) ? bar[$0] : nil } : slots
        if let pen, !row.contains(pen), let place = row.firstIndex(where: { $0.map { ToolKind.pens.contains($0) } == true }) { row[place] = pen }
        return row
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

extension ToolKind {
    /// The pens: one place of the arc holds them all, each with a drawing of its own.
    nonisolated static let pens: [ToolKind] = [.ballPen, .fountainPen, .calligraphy]
}

/// A key of the two arcs around the pencil's tip.
enum ArcKey: Hashable {
    case undo, redo, tool(ToolKind), empty(Int)
    /// What the tool in hand has to choose: one of its three widths, a colour of its row and the way to the
    /// rest, what the eraser takes, how the lasso goes around.
    case width(Int), colour(Int), moreColours, allColours, eraser(EraserMode), boxed(Bool)
    /// Another pen, and the line it draws.
    case pen(ToolKind), line(PenLine)

    /// A line stands between keys of two kinds.
    private var group: Int {
        switch self {
        case .undo: 0
        case .tool, .empty: 1
        case .redo: 2
        case .width: 3
        case .colour, .moreColours, .allColours: 4
        case .eraser, .boxed: 5
        case .pen: 6
        case .line: 7
        }
    }

    /// The places in a row after which a line stands.
    static func lines(in row: [ArcKey]) -> Set<Int> { Set(row.indices.dropLast().filter { row[$0].group != row[$0 + 1].group }) }

    /// So many of the tool's colours stand beside its widths.
    static let firstColours = 5

    /// The widths and the colours of the tool in hand, or the two or so ways it has.
    static func choices(of kind: ToolKind, _ style: ToolStyle) -> [ArcKey] {
        switch kind {
        case .hand: []
        case .lasso: [.boxed(false), .boxed(true)]
        case .eraser: EraserMode.allCases.map { .eraser($0) } + kind.widths.indices.map { .width($0) }
        default: kind.widths.indices.map { .width($0) } + (0..<style.quickColours(of: kind, most: firstColours)).map { .colour($0) } + [.moreColours]
        }
    }

    /// The pens, for one of them, and the kinds of line. None for a tool with neither.
    static func kinds(of kind: ToolKind) -> [ArcKey] {
        let lines: [PenLine] = !kind.options.contains(.line) ? [] : kind == .ballPen ? PenLine.allCases : [.pressed, .dashed, .dotted]
        return (ToolKind.pens.contains(kind) ? ToolKind.pens.filter(\.isHere).map { .pen($0) } : []) + lines.map { .line($0) }
    }

    /// Every colour of the tool's row, and the pages of colours.
    static func colours(of kind: ToolKind, _ style: ToolStyle) -> [ArcKey] { style.colours(of: kind).indices.map { .colour($0) } + [.allColours] }
}

extension ToolStyle {
    /// Whether the tool draws this line now. Only the ball pen's has one width where the student asks for it.
    func draws(_ line: PenLine, with kind: ToolKind) -> Bool {
        var own = self
        own.penLine = line
        return own.line == self.line && (kind != .ballPen || own.even == even)
    }
}

/// Where the keys of an arc stand around the pencil's tip: over it, or to the side where there is
/// room for them, read from right to left. The tools are on the inner one, and what the tool in hand has
/// to choose on another around it (`outer`), which has its room from the start: nothing moves when it opens.
nonisolated struct ArcPlan: Equatable {
    /// How far from the tip an arc is, how wide the band its keys stand on, how far apart the middles of
    /// two keys are, and how much more on each side of a line.
    struct Ring: Equatable { let radius: CGFloat, band: CGFloat, step: CGFloat, gap: CGFloat }

    static let tools = Ring(radius: 92, band: 48, step: 46, gap: 12)
    static let choices = Ring(radius: 146, band: 44, step: 40, gap: 10)
    /// The most keys the outer one has: its slider is as long.
    static let most = 9
    static let margin: CGFloat = 26

    let ring: Ring
    /// The keys, the first at the right end.
    let keys: [CGPoint]
    /// The lines between the groups: a middle, and the angle it lies at.
    let lines: [Line]
    /// What the band runs around, at the pencil's tip or as near to it as the screen's edges let
    /// it, the way it opens to, and the angles of its first key and its last.
    let centre: CGPoint
    let way: CGFloat
    let from: CGFloat, to: CGFloat

    struct Line: Equatable { let at: CGPoint, angle: CGFloat }

    private static let ways: [CGFloat] = [-.pi / 2, -.pi * 3 / 4, -.pi / 4, .pi, 0, .pi / 2]

    /// The tools: `count` keys around `tip`, within `room`. `after`: the keys a line follows.
    init(count: Int, linesAfter after: Set<Int>, around tip: CGPoint, in room: CGRect) {
        let within = room.insetBy(dx: Self.margin, dy: Self.margin)
        func places(_ way: CGFloat) -> [CGPoint] {
            Self(Self.tools, count, after, tip, way).keys + Self(Self.choices, Self.most, [2], tip, way).keys
        }
        let way = Self.ways.first { places($0).allSatisfy { within.contains($0) } } ?? Self.ways[0]
        // In a corner with no room to any side the whole arc moves in.
        let xs = places(way).map(\.x), ys = places(way).map(\.y)
        let x = Self.moved(xs.min() ?? 0, xs.max() ?? 0, into: within.minX, within.maxX), y = Self.moved(ys.min() ?? 0, ys.max() ?? 0, into: within.minY, within.maxY)
        self.init(Self.tools, count, after, CGPoint(x: tip.x + x, y: tip.y + y), way)
    }

    private init(_ ring: Ring, _ count: Int, _ after: Set<Int>, _ centre: CGPoint, _ way: CGFloat) {
        let one = 2 * asin(ring.step / 2 / ring.radius), wide = 2 * asin(ring.gap / 2 / ring.radius)
        var angles: [CGFloat] = [], breaks: [CGFloat] = [], at: CGFloat = 0
        for index in 0..<count {
            angles.append(at)
            if after.contains(index), index < count - 1 { breaks.append(at + (one + wide) / 2) }
            at += one + (after.contains(index) ? wide : 0)
        }
        let whole = angles.last ?? 0
        // To the right and below, the way around is the other: the first is still the right one, or the top one.
        let turns = cos(way) > 0.9 || sin(way) > 0.9
        func turned(_ angle: CGFloat) -> CGFloat { turns ? way - whole / 2 + angle : way + whole / 2 - angle }
        func place(_ angle: CGFloat) -> CGPoint { CGPoint(x: centre.x + ring.radius * cos(turned(angle)), y: centre.y + ring.radius * sin(turned(angle))) }
        (self.ring, self.centre, self.way) = (ring, centre, way)
        keys = angles.map(place)
        lines = breaks.map { Line(at: place($0), angle: turned($0)) }
        (from, to) = (turned(0), turned(whole))
    }

    /// The arc around this one, for `count` choices.
    func outer(count: Int, linesAfter after: Set<Int> = []) -> ArcPlan { ArcPlan(Self.choices, count, after, centre, way) }

    private static func moved(_ from: CGFloat, _ to: CGFloat, into least: CGFloat, _ most: CGFloat) -> CGFloat {
        from < least ? least - from : to > most ? most - to : 0
    }

    /// `distance` from the middle, the way the arc opens.
    func point(_ distance: CGFloat) -> CGPoint { CGPoint(x: centre.x + distance * cos(way), y: centre.y + distance * sin(way)) }

    /// Where a panel of `size` lies, over the middle of the arc and within `room`.
    func panel(_ size: CGSize, in room: CGRect) -> CGRect {
        let middle = point(ring.radius)
        return CGRect(x: min(max(middle.x - size.width / 2, room.minX), max(room.minX, room.maxX - size.width)),
                      y: min(max(middle.y - size.height / 2, room.minY), max(room.minY, room.maxY - size.height)), width: size.width, height: size.height)
    }

    /// The angle `point` is at, counted on from the middle of the arc.
    private func angle(_ point: CGPoint) -> CGFloat {
        let middle = (from + to) / 2
        return middle + (atan2(point.y - centre.y, point.x - centre.x) - middle).remainder(dividingBy: 2 * .pi)
    }

    /// Whether a touch at `point` is on the band. All else is the page's; but between the two arcs there is
    /// no page: a pencil that misses a key there by a hair writes nothing.
    func takes(_ point: CGPoint) -> Bool {
        let away = hypot(point.x - centre.x, point.y - centre.y)
        let inside = ring == Self.choices ? Self.tools.radius + Self.tools.band / 2 : ring.radius - ring.band / 2
        return away >= inside && away <= ring.radius + ring.band / 2 && abs(angle(point) - (from + to) / 2) <= abs(to - from) / 2 + ring.band / 2 / ring.radius
    }

    /// The key a tip at `point` is over: between two, the nearer.
    func key(at point: CGPoint) -> Int? {
        guard takes(point) else { return nil }
        return keys.indices.min { hypot(keys[$0].x - point.x, keys[$0].y - point.y) < hypot(keys[$1].x - point.x, keys[$1].y - point.y) }
    }

    /// The arc as a slider: the place that is `share` of the way along it, and the way to a point.
    func place(at share: Double) -> CGPoint {
        let angle = from + (to - from) * share
        return CGPoint(x: centre.x + ring.radius * cos(angle), y: centre.y + ring.radius * sin(angle))
    }

    func share(at point: CGPoint) -> Double { to == from ? 0 : min(max((angle(point) - from) / (to - from), 0), 1) }
}

/// The words of the arc and of its places in the settings.
enum ArcWords {
    static let title = "התפריט סביב העט"
    static let text = "אילו כלים נפתחים סביב חוד העט."
    static let hint = "בתפריט, הקשה על כלי פותחת את העוביים והצבעים שלו, והקשה נוספת על עט פותחת את סוגי העט והקו. כאן, הקשה על מקום מחליפה את הכלי שבו. גרירה מחליפה בין שני מקומות. מקום יכול להישאר ריק. התפריט נפתח בלחיצה על Apple Pencil Pro, אם כך נבחר בהגדרות האייפד. בכל עט אחר מניחים אצבע על הדף ובוחרים \"כלי הכתיבה\"."
    static let followsBar = "לפי הסדר של הסרגל"
    static let empty = "ריק"
    static let allColours = "כל הצבעים"
    static let done = "סיום"
    static func place(_ index: Int, of count: Int) -> String { "\(index) מתוך \(count)" }
}
