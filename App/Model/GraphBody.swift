import CoreGraphics
import Foundation

/// The graph of what is typed: functions of x and single points, on axes of their own.
nonisolated struct GraphBody: Codable, Hashable, Sendable {
    /// `x^2`, or `(2, 3)` for a point.
    struct Function: Codable, Hashable, Sendable {
        var source: String
        var colour: [CGFloat]
    }

    /// From one end of an axis to the other. A file holds only ends that are numbers.
    struct Span: Codable, Hashable, Sendable {
        let from: Double, to: Double
        var length: Double { to - from }

        init?(_ from: Double, _ to: Double) {
            guard from.isFinite, to.isFinite, to - from > 1e-9, Swift.max(Swift.abs(from), Swift.abs(to)) < 1e12 else { return nil }
            (self.from, self.to) = (from, to)
        }

        func contains(_ value: Double) -> Bool { value >= from - length * 1e-9 && value <= to + length * 1e-9 }
        /// Where `value` is, from 0 to 1 inside.
        func part(_ value: Double) -> Double { (value - from) / length }
    }

    static let most = 6
    static let colours: [[CGFloat]] = [[0.122, 0.361, 0.749, 1], [0.769, 0.169, 0.169, 1], [0.12, 0.47, 0.27, 1],
                                       [0.47, 0.25, 0.65, 1], [0.76, 0.4, 0.05, 1], [0.15, 0.15, 0.15, 1]]

    var functions = [Function(source: "", colour: colours[0])]
    /// Nil: as wide as what is drawn asks for.
    var x: Span?
    var y: Span?
    var grid = true
    var axes = true
    var numbers = true
    /// Along x in parts of π. Nil: when a function has a sine or the like.
    var piSteps: Bool?
    /// Marks the highest and the lowest places of one function, and where two meet.
    var special = false
    var nameX = ""
    var nameY = ""
    /// The letters in the functions that have a value of their own.
    var parameters: [String: Double] = [:]

    init(_ sources: String...) {
        if !sources.isEmpty { functions = sources.enumerated().map { Function(source: $1, colour: Self.colours[$0 % Self.colours.count]) } }
    }

    /// What a file does not say is as in a new one.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        functions = try values.decode([Function].self, forKey: .functions)
        x = (try? values.decodeIfPresent(Span.self, forKey: .x)).flatMap { $0 }.flatMap { Span($0.from, $0.to) }
        y = (try? values.decodeIfPresent(Span.self, forKey: .y)).flatMap { $0 }.flatMap { Span($0.from, $0.to) }
        grid = try values.decodeIfPresent(Bool.self, forKey: .grid) ?? true
        axes = try values.decodeIfPresent(Bool.self, forKey: .axes) ?? true
        numbers = try values.decodeIfPresent(Bool.self, forKey: .numbers) ?? true
        piSteps = try values.decodeIfPresent(Bool.self, forKey: .piSteps)
        special = try values.decodeIfPresent(Bool.self, forKey: .special) ?? false
        nameX = try values.decodeIfPresent(String.self, forKey: .nameX) ?? ""
        nameY = try values.decodeIfPresent(String.self, forKey: .nameY) ?? ""
        parameters = try values.decodeIfPresent([String: Double].self, forKey: .parameters) ?? [:]
    }

    /// The graph in letters: a line for each function.
    var string: String {
        functions.map { $0.source.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            .map { $0.contains("=") || $0.hasPrefix("(") && (try? GraphExpression.point($0)) != nil ? $0 : "y = \($0)" }.joined(separator: "\n")
    }

    // MARK: What was typed, read

    enum Item: Hashable, Sendable { case curve(GraphExpression), point(x: GraphExpression, y: GraphExpression) }

    static func read(_ source: String) throws(GraphExpression.Problem) -> Item {
        if let point = try GraphExpression.point(source) { return .point(x: point.x, y: point.y) }
        return .curve(try GraphExpression(source))
    }

    /// The letters that have a value of their own, in all that is typed.
    var letters: [String] {
        Set(functions.compactMap { try? Self.read($0.source) }.flatMap {
            switch $0 {
            case .curve(let curve): curve.parameters
            case .point(let x, let y): x.parameters + y.parameters
            }
        }).sorted()
    }

    /// A function has a sine or the like: its places are told in parts of π.
    var turns: Bool {
        functions.contains { if case .curve(let curve)? = try? Self.read($0.source) { curve.isTurning } else { false } }
    }

    /// An end of an axis as it is typed: a number, or `2pi`.
    static func end(_ typed: String) -> Double? {
        guard let read = try? GraphExpression(typed), read.parameters.isEmpty, case let value = read.value(), value.isFinite else { return nil }
        return value
    }

    /// A number as the axes and the marks say it.
    static func said(_ number: Double) -> String {
        let number = Swift.abs(number) < 1e-12 ? 0 : number
        let format = FloatingPointFormatStyle<Double>(locale: Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.significantDigits(1...5))
        return (Swift.abs(number) >= 1e6 || number != 0 && Swift.abs(number) < 1e-4 ? format.notation(.scientific) : format).format(number)
    }
}

/// What there is to draw of a graph, in its own numbers and not yet in points of a page.
nonisolated struct GraphPlot: Sendable {
    typealias Span = GraphBody.Span

    struct Series: Sendable {
        var colour: [CGFloat]
        /// Each one is drawn without lifting the pen: a function that jumps has several.
        var lines: [[CGPoint]] = []
        var point: CGPoint?
    }

    struct Tick: Hashable, Sendable { var value: Double, words: String }

    private(set) var x: Span
    private(set) var y: Span
    private(set) var series: [Series] = []
    private(set) var ticksX: [Tick] = []
    private(set) var ticksY: [Tick] = []
    private(set) var special: [CGPoint] = []

    private static let mostSpecial = 12

    /// `width` in points: how fine the lines have to be.
    init(_ graph: GraphBody, width: CGFloat) {
        let items = graph.functions.map { (try? GraphBody.read($0.source), $0.colour) }
        var curves: [(at: (Double) -> Double, series: Int)] = [], points: [CGPoint] = []
        for (item, colour) in items {
            switch item {
            case .curve(let curve):
                curves.append(({ curve.value(x: $0, graph.parameters) }, series.count))
                series.append(Series(colour: colour))
            case .point(let x, let y):
                let point = CGPoint(x: x.value(graph.parameters), y: y.value(graph.parameters))
                guard point.x.isFinite, point.y.isFinite else { continue }
                points.append(point)
                series.append(Series(colour: colour, point: point))
            case nil: break
            }
        }

        let turns = graph.turns, half = turns ? 2 * Double.pi : 10
        let across = points.map { Double($0.x) }
        // A point outside is brought in, with some room after it.
        x = graph.x ?? Span(min(-half, (across.min() ?? 0) * 1.1), max(half, (across.max() ?? 0) * 1.1)) ?? Span(-half, half)!
        let count = Int(min(1200, max(200, width * 2))), step = x.length / Double(count), from = x.from
        let xs = (0...count).map { from + Double($0) * step }
        let samples = curves.map { curve in xs.map(curve.at) }
        y = graph.y ?? Self.height(of: samples, points: points.map { Double($0.y) })

        for (curve, sample) in zip(curves, samples) { series[curve.series].lines = Self.lines(curve.at, xs: xs, ys: sample, height: y) }
        ticksX = Self.ticks(x, pi: graph.piSteps ?? turns)
        ticksY = Self.ticks(y, pi: false)
        if graph.special { special = Self.special(curves.map(\.at), xs: xs, samples: samples, height: y) }
    }

    // MARK: How high

    /// From the lowest place to the highest, with a little room. Where a function runs off to
    /// where no paper reaches (1/x, a tangent), as high as nearly all of it is.
    private static func height(of samples: [[Double]], points: [Double]) -> Span {
        var (low, high) = (points.min() ?? .infinity, points.max() ?? -.infinity)
        for values in samples.map({ $0.filter(\.isFinite).sorted() }) where !values.isEmpty {
            let (bottom, top) = (values[0], values[values.count - 1])
            let (near, far) = (values[values.count / 20], values[values.count - 1 - values.count / 20])
            let runsOff = top - bottom > 10 * (far - near) && far > near, more = (far - near) / 4
            low = min(low, runsOff ? max(bottom, near - more) : bottom)
            high = max(high, runsOff ? min(top, far + more) : top)
        }
        guard low <= high else { return Span(-10, 10)! }
        let room = high - low < 1e-9 ? 1 : (high - low) * 0.08
        return Span(low - room, high + room) ?? Span(-10, 10)!
    }

    // MARK: Lines

    private static func lines(_ value: (Double) -> Double, xs: [Double], ys: [Double], height: Span) -> [[CGPoint]] {
        var lines: [[CGPoint]] = [], line: [CGPoint] = []
        // Far outside is as good as outside, and no number a page is drawn with is endless. Measured
        // so, a value taken nearly on a pole is no jump from the ones beside it.
        func near(_ y: Double) -> Double { y.isFinite ? min(max(y, height.from - 2 * height.length), height.to + 2 * height.length) : y }
        func put(_ x: Double, _ y: Double) { line.append(CGPoint(x: x, y: near(y))) }
        func lift() {
            if !line.isEmpty { lines.append(line) }
            line = []
        }
        for i in xs.indices {
            if i > 0 {
                let (a, b) = (near(ys[i - 1]), near(ys[i]))
                if a.isFinite != b.isFinite {
                    let edge = edge(value, from: a.isFinite ? xs[i - 1] : xs[i], to: a.isFinite ? xs[i] : xs[i - 1])
                    put(edge, value(edge))
                    if a.isFinite { lift() }
                } else if a.isFinite, abs(b - a) > height.length / 60, let jump = jump({ near(value($0)) }, xs[i - 1], xs[i]) {
                    put(jump.0, value(jump.0))
                    lift()
                    put(jump.1, value(jump.1))
                }
            }
            if ys[i].isFinite { put(xs[i], ys[i]) }
        }
        lift()
        return lines
    }

    /// The last place between `here`, where the function has a value, and `there`, where it has none.
    private static func edge(_ value: (Double) -> Double, from here: Double, to there: Double) -> Double {
        var (here, there) = (here, there)
        for _ in 0..<40 {
            let middle = (here + there) / 2
            if value(middle).isFinite { here = middle } else { there = middle }
        }
        return here
    }

    /// The two sides of a place where the function jumps; nil when it is only steep there.
    private static func jump(_ value: (Double) -> Double, _ a: Double, _ b: Double) -> (Double, Double)? {
        var (a, b) = (a, b), (low, high) = (value(a), value(b))
        let whole = abs(high - low)
        for _ in 0..<40 {
            let middle = (a + b) / 2, at = value(middle)
            guard middle > a, middle < b else { break }
            guard at.isFinite else { return (edge(value, from: a, to: middle), edge(value, from: b, to: middle)) }
            if abs(at - low) >= abs(high - at) { (b, high) = (middle, at) } else { (a, low) = (middle, at) }
            if abs(high - low) < whole * 0.45 { return nil }
        }
        return (a, b)
    }

    // MARK: The places worth a mark

    /// One function's highest and lowest places, or where each two of them meet.
    private static func special(_ curves: [(Double) -> Double], xs: [Double], samples: [[Double]], height: Span) -> [CGPoint] {
        var found: [CGPoint] = []
        if curves.count == 1 {
            found = turns(of: curves[0], xs: xs, ys: samples[0], height: height).map { CGPoint(x: $0, y: curves[0]($0)) }
        } else {
            for first in curves.indices {
                for second in curves.indices where second > first {
                    let apart = { curves[first]($0) - curves[second]($0) }, ys = zip(samples[first], samples[second]).map { $0 - $1 }
                    // Where they only touch, the way between them turns.
                    let places = crossings(of: apart, xs: xs, ys: ys, height: height) + turns(of: apart, xs: xs, ys: ys, height: height).filter { abs(apart($0)) < height.length * 1e-9 }
                    found += places.map { CGPoint(x: $0, y: curves[first]($0)) }
                }
            }
        }
        let step = xs[1] - xs[0]
        var kept: [CGPoint] = []
        for point in found.sorted(by: { $0.x < $1.x }) where height.contains(point.y) && !kept.contains(where: { abs($0.x - point.x) < step / 2 && abs($0.y - point.y) < height.length / 100 }) {
            kept.append(point)
        }
        return Array(kept.prefix(mostSpecial))
    }

    /// The values close by are close as well: no jump, and no way off the paper.
    private static func isSmooth(_ value: (Double) -> Double, at x: Double, step: Double, height: Span) -> Bool {
        [-1.0, 1].allSatisfy { abs(value(x + $0 * step * 1e-5) - value(x)) < height.length * 1e-3 }
    }

    private static func turns(of value: (Double) -> Double, xs: [Double], ys: [Double], height: Span) -> [Double] {
        var places: [Double] = [], way = 0.0, since = 0
        for i in 1..<xs.count {
            guard ys[i].isFinite, ys[i - 1].isFinite else {
                way = 0
                continue
            }
            let next = ys[i] - ys[i - 1]
            guard next != 0 else { continue } // two like each other: the top may be between them
            if way * next < 0, i - since <= 3 {
                var (a, b) = (xs[since - 1], xs[i])
                for _ in 0..<80 {
                    let (left, right) = (a + (b - a) / 3, b - (b - a) / 3)
                    if (value(left) - value(right)) * way > 0 { b = right } else { a = left }
                }
                let place = neat((a + b) / 2, step: xs[1] - xs[0], where: { abs(value($0) - value((a + b) / 2)) < height.length * 1e-9 })
                if isSmooth(value, at: place, step: xs[1] - xs[0], height: height) { places.append(place) }
            }
            (way, since) = (next, i)
        }
        return places
    }

    private static func crossings(of value: (Double) -> Double, xs: [Double], ys: [Double], height: Span) -> [Double] {
        var places: [Double] = []
        for i in xs.indices {
            if ys[i] == 0 {
                // Two functions that are one over a stretch do not meet in every place of it.
                if (i == 0 || ys[i - 1] != 0) && (i == xs.count - 1 || ys[i + 1] != 0) { places.append(neat(xs[i], step: xs[1] - xs[0], where: { abs(value($0)) < height.length * 1e-9 })) }
                continue
            }
            guard i > 0, ys[i] * ys[i - 1] < 0 else { continue }
            var (a, b) = (xs[i - 1], xs[i])
            for _ in 0..<60 {
                let middle = (a + b) / 2
                if value(middle) * ys[i] > 0 { b = middle } else { a = middle }
            }
            let place = neat(a, step: xs[1] - xs[0], where: { abs(value($0)) < height.length * 1e-9 })
            if isSmooth(value, at: place, step: xs[1] - xs[0], height: height) { places.append(place) }
        }
        return places
    }

    /// 2 and not 1.9999999: the round number beside `place`, when it is as good.
    private static func neat(_ place: Double, step: Double, where good: (Double) -> Bool) -> Double {
        let parts = pow(10, (3 - log10(step)).rounded(.up)), round = (place * parts).rounded() / parts
        return good(round) ? round : place
    }

    // MARK: Steps along an axis

    static func ticks(_ span: Span, pi: Bool, about count: Double = 8) -> [Tick] {
        let raw = span.length / count
        if pi, let step = [1.0 / 12, 1.0 / 6, 0.25, 0.5, 1, 2, 4, 5, 10, 20, 50, 100].first(where: { $0 * .pi >= raw * 0.99 }), step * .pi < raw * 4 {
            return places(span, step: step * .pi).map { Tick(value: Double($0) * step * .pi, words: inPi(twelfths: Int((Double($0) * step * 12).rounded()))) }
        }
        let size = pow(10, log10(raw).rounded(.down)), step = [1.0, 2, 5, 10].first { $0 * size >= raw * 0.99 }! * size
        return places(span, step: step).map { Tick(value: Double($0) * step, words: GraphBody.said(Double($0) * step)) }
    }

    private static func places(_ span: Span, step: Double) -> [Int] {
        let (first, last) = ((span.from / step - 1e-9).rounded(.up), (span.to / step + 1e-9).rounded(.down))
        return first <= last && last - first < 100 ? Array(Int(first)...Int(last)) : []
    }

    /// `-3π/2`.
    private static func inPi(twelfths: Int) -> String {
        guard twelfths != 0 else { return "0" }
        var (over, under) = (abs(twelfths), 12)
        for divisor in [2, 2, 3] where over % divisor == 0 && under % divisor == 0 { (over, under) = (over / divisor, under / divisor) }
        return (twelfths < 0 ? "-" : "") + (over == 1 ? "" : "\(over)") + "π" + (under == 1 ? "" : "/\(under)")
    }
}
