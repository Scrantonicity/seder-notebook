import CoreGraphics
import Foundation

/// A ruler as it lies: where its middle is, how far it is turned and how long it is. The same value
/// tells of it on the page and on the screen, whichever its points are of.
nonisolated struct Ruler: Equatable {
    var middle: CGPoint
    /// In degrees, against the clock, as angles are read from paper. The ruler has two like sides,
    /// so `degrees` of it is what is shown.
    var turn: CGFloat = 0
    /// From its middle to each of its ends.
    var reach: CGFloat
    /// From its middle to each of its long edges.
    var half: CGFloat
    /// Where its two triangles stand, from the middle on: from where to where a line is stamped.
    var from: CGFloat
    var to: CGFloat

    /// Along the ruler, and out of it on the side of the triangles.
    private var along: CGVector { CGVector(dx: cos(turn * .pi / 180), dy: -sin(turn * .pi / 180)) }
    private var out: CGVector { CGVector(dx: along.dy, dy: -along.dx) }

    func place(_ x: CGFloat, off y: CGFloat = 0) -> CGPoint {
        CGPoint(x: middle.x + along.dx * x + out.dx * y, y: middle.y + along.dy * x + out.dy * y)
    }

    /// How far along the ruler a place is from its middle, and how far out of it.
    func read(_ place: CGPoint) -> (x: CGFloat, off: CGFloat) {
        let (dx, dy) = (place.x - middle.x, place.y - middle.y)
        return (dx * along.dx + dy * along.dy, dx * out.dx + dy * out.dy)
    }

    func holds(_ place: CGPoint, slack: CGFloat = 0) -> Bool {
        let at = read(place)
        return abs(at.x) <= reach + slack && abs(at.off) <= half + slack
    }

    /// Whole degrees from 0 up to 180: turned by half a circle it lies as it did.
    var degrees: Int { Self.whole(turn) }

    static func whole(_ turn: CGFloat) -> Int { (Int(turn.rounded()) % 180 + 180) % 180 }

    /// The next half of a right angle against the clock.
    static func next(after turn: CGFloat) -> CGFloat { ((turn / 45 + 0.01).rounded(.down) + 1) * 45 }

    /// The same ruler with its points made larger and moved: from the page to the screen, and back.
    func shown(zoom: CGFloat, offset: CGPoint) -> Ruler {
        Ruler(middle: CGPoint(x: middle.x * zoom - offset.x, y: middle.y * zoom - offset.y), turn: turn,
              reach: reach * zoom, half: half * zoom, from: from * zoom, to: to * zoom)
    }

    func onPage(zoom: CGFloat, offset: CGPoint) -> Ruler {
        Ruler(middle: CGPoint(x: (middle.x + offset.x) / zoom, y: (middle.y + offset.y) / zoom), turn: turn,
              reach: reach / zoom, half: half / zoom, from: from / zoom, to: to / zoom)
    }

    /// Whether any of it lies over `rect`.
    func crosses(_ rect: CGRect) -> Bool {
        // The part of its middle line that is inside the rect grown by its breadth.
        let room = rect.insetBy(dx: -half, dy: -half)
        var (low, high) = (-reach, reach)
        for (from, step, least, most) in [(middle.x, along.dx, room.minX, room.maxX), (middle.y, along.dy, room.minY, room.maxY)] {
            if abs(step) < 0.0001 {
                if from < least || from > most { return false }
            } else {
                let ends = [(least - from) / step, (most - from) / step].sorted()
                (low, high) = (max(low, ends[0]), min(high, ends[1]))
            }
        }
        return low <= high
    }

    // MARK: Turning

    /// The ruler rests lightly at every angle of this many degrees, from this near.
    static let round: CGFloat = 15
    static let hold: CGFloat = 1.5

    /// The turn a hand means that turned it to `raw`: the round angle beside it, counted from
    /// `reference`, when one is near.
    static func held(_ raw: CGFloat, from reference: CGFloat = 0) -> (turn: CGFloat, round: Bool) {
        let near = ((raw - reference) / round).rounded() * round + reference
        return abs(raw - near) <= hold ? (near, true) : (raw, false)
    }

    /// Carried by two fingers: from where they were to where they are, turned with them around the
    /// place between them.
    func carried(from old: (CGPoint, CGPoint), to new: (CGPoint, CGPoint), reference: CGFloat = 0) -> (ruler: Ruler, round: Bool) {
        let was = atan2(old.1.y - old.0.y, old.1.x - old.0.x), now = atan2(new.1.y - new.0.y, new.1.x - new.0.x)
        var by = -(now - was) * 180 / .pi
        by -= (by / 360).rounded() * 360
        let (turn, round) = Self.held(self.turn + by, from: reference)
        let angle = -(turn - self.turn) * .pi / 180
        let from = CGPoint(x: (old.0.x + old.1.x) / 2, y: (old.0.y + old.1.y) / 2), to = CGPoint(x: (new.0.x + new.1.x) / 2, y: (new.0.y + new.1.y) / 2)
        let (dx, dy) = (middle.x - from.x, middle.y - from.y)
        var next = self
        next.turn = turn
        next.middle = CGPoint(x: to.x + dx * cos(angle) - dy * sin(angle), y: to.y + dx * sin(angle) + dy * cos(angle))
        return (next, round)
    }

    // MARK: Lines along it

    /// A line begun on the ruler, or as near to it as `near`, belongs to the edge beside it: 1 is
    /// the one with the triangles, -1 the other.
    func side(of start: CGPoint, near: CGFloat) -> CGFloat? {
        guard holds(start, slack: near) else { return nil }
        return read(start).off < 0 ? -1 : 1
    }

    /// The line a pen as wide as `width` leaves along an edge, from `a` to `b` along the ruler. It
    /// touches the edge and does not lie under it.
    func line(_ a: CGFloat, _ b: CGFloat, side: CGFloat, width: CGFloat) -> (CGPoint, CGPoint) {
        let off = side * (half + width / 2)
        func within(_ x: CGFloat) -> CGFloat { min(max(x, -reach), reach) }
        return (place(within(a), off: off), place(within(b), off: off))
    }

    /// A line out of the ruler's way by no more than this many degrees was meant to be along it.
    static let alike: CGFloat = 15

    /// Where a line that was drawn and held lies on the edge, however far from the ruler it began:
    /// when it goes much as the ruler does, and somewhere comes as near to it as `near`.
    func takes(_ a: CGPoint, _ b: CGPoint, near: CGFloat, width: CGFloat) -> (CGPoint, CGPoint)? {
        let (from, to) = (read(a), read(b))
        guard atan2(abs(to.off - from.off), abs(to.x - from.x)) * 180 / .pi <= Self.alike,
              from.off * to.off < 0 || min(abs(from.off), abs(to.off)) <= half + near,
              max(from.x, to.x) > -reach, min(from.x, to.x) < reach else { return nil }
        return line(from.x, to.x, side: from.off + to.off < 0 ? -1 : 1, width: width)
    }

    /// The line between the triangles.
    func stamp(width: CGFloat) -> (CGPoint, CGPoint) { line(from, to, side: 1, width: width) }

    /// The least a stamped line is long, on the screen.
    static let least: CGFloat = 12
}

/// An angle that is measured by turning the ruler: from `reference` to where it is now.
nonisolated struct RulerAngle: Equatable {
    var reference: CGFloat
    /// It is counted the other way around: what is left of the whole circle.
    var completes = false

    /// From 0 up to 360, against the clock from the reference.
    func degrees(at turn: CGFloat) -> Int {
        let by = Int((turn - reference).rounded()) % 360
        return ((completes ? -by : by) + 360) % 360
    }
}

/// What a ruler's marks count. By itself it goes by the units the iPad is set to.
nonisolated enum RulerUnits: String, CaseIterable {
    case auto, metric, imperial

    static let key = "tools.rulerUnits"
    static func chosen(in settings: UserDefaults) -> RulerUnits { settings.string(forKey: key).flatMap(Self.init) ?? .auto }

    func isMetric(_ locale: Locale = .current) -> Bool {
        switch self {
        case .auto: locale.measurementSystem != .us
        case .metric: true
        case .imperial: false
        }
    }
}

/// The marks along an edge of the ruler.
nonisolated struct RulerMarks: Equatable {
    enum Rank: Equatable { case small, middle, whole }
    struct Mark: Equatable {
        /// From the ruler's beginning, in the points it is drawn in.
        var at: CGFloat
        var rank: Rank
        var number: String?
    }
    var marks: [Mark] = []
    /// What the numbers count.
    var unit = MeasureUnit.centimetre

    /// Marks closer than this run into one another, and numbers closer than this too, on the screen.
    static let apart: CGFloat = 3.5
    static let numbersApart: CGFloat = 30

    /// The marks of a ruler `length` points long, when a point of it is `metres` of what is measured.
    /// It is never marked finer than a millimetre of the paper (`paper`: how many metres a point is there).
    init(length: CGFloat, metres: Double, paper: Double, metric: Bool) {
        guard length > 0, metres > 0, paper > 0, metres.isFinite, paper.isFinite else { return }
        // The first step whose marks stand apart. In metres: a small one, a middle one and a whole one.
        let ladder: [(small: Double, middle: Double, whole: Double)]
        if metric {
            ladder = (-4...9).flatMap { power in
                let ten = pow(10, Double(power))
                return [(ten, 5 * ten, 10 * ten), (5 * ten, 10 * ten, 10 * ten)]
            }
        } else {
            let inch = MeasureUnit.inch.metres, foot = MeasureUnit.foot.metres
            ladder = [16.0, 8, 4, 2].map { (inch / $0, inch / 2, inch) } + [(inch, 6 * inch, foot)]
                + (0...8).map { power in (foot * pow(10, Double(power)), 5 * foot * pow(10, Double(power)), 10 * foot * pow(10, Double(power))) }
        }
        let finest = 0.0009 * metres / paper
        guard let step = ladder.first(where: { $0.small / metres >= Self.apart && $0.small >= finest }) else { return }
        unit = metric ? (step.whole >= 1000 ? .kilometre : step.whole >= 1 ? .metre : step.whole >= 0.0099 ? .centimetre : .millimetre)
            : (step.whole >= MeasureUnit.foot.metres * 0.99 ? .foot : .inch)
        // A number stands at every whole mark, or at every second, fifth or tenth when they are close.
        let every = [1, 2, 5, 10, 20, 50, 100].first { Double($0) * step.whole / metres >= Self.numbersApart } ?? 100
        let (middle, whole) = (Int((step.middle / step.small).rounded()), Int((step.whole / step.small).rounded()))
        let count = Int((length * metres / step.small + 0.001).rounded(.down)) // 210 may come out as 209.9999
        marks = (0...max(0, min(count, 4000))).map { index in
            let rank: Rank = index % whole == 0 ? .whole : index % middle == 0 ? .middle : .small
            let number = index % (whole * every) == 0 ? "\(Int((Double(index) * step.small / unit.metres).rounded()))" : nil
            return Mark(at: CGFloat(Double(index) * step.small / metres), rank: rank, number: number)
        }
    }
}

/// How many times larger the thing is than what is drawn of it on paper: 1:50 is 50.
nonisolated enum RulerScale {
    static let key = "tools.rulerScale"
    static let offered: [Double] = [1, 2, 5, 10, 20, 50, 100]
    static let range = 0.01...100_000.0

    static func chosen(in settings: UserDefaults) -> Double {
        let kept = settings.double(forKey: key)
        return range.contains(kept) ? kept : 1
    }

    static func name(_ scale: Double) -> String {
        scale >= 1 ? "1:\(MeasureUnit.number(scale))" : "\(MeasureUnit.number(1 / scale)):1"
    }

    /// What a student typed: "50" and "1:50" are the same, and "2:1" is twice as large as the thing.
    static func read(_ typed: String) -> Double? {
        let parts = typed.split(separator: ":", omittingEmptySubsequences: false).map { MeasureUnit.read(String($0)) }
        guard let first = parts.first ?? nil, first > 0 else { return nil }
        let scale: Double? = parts.count == 1 ? first : parts.count == 2 ? (parts[1] ?? nil).map { $0 / first } : nil
        return scale.flatMap { range.contains($0) ? $0 : nil }
    }
}
