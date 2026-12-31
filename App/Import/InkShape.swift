import CoreGraphics
import Foundation

/// One stroke of ink found in a page: its shape, and what it is taken from.
nonisolated struct InkShape {
    /// What is seen of it, in the page's space, each place covered once: any rule of filling draws it the same.
    var mask: CGPath
    /// What its middle line is looked for in: the shape itself, or the whole line that a dashed one is cut from.
    var body: CGPath
    var colour: CGColor
    var alpha: CGFloat
    /// A highlighter lets what is under it be seen, or lies under it.
    var isMarker: Bool
    /// It darkens what it lies on, or was drawn before it: the ink of the page goes over it.
    var isUnder: Bool
    /// Its turn among all that the page draws.
    var number: Int
    /// The orders it is made of: the paint, and the contours in it.
    var paint: Int
    var contours: [Int]
    var width: CGFloat = 0, length: CGFloat = 0
    /// Lines and curves in its edge, and the corners among them that are sharper than a round nib can make.
    var pieces = 0, corners = 0
    /// Another shape near it is this one, moved.
    var isRepeated = false
    var isStraight = false, isDot = false
    /// Made with a ruler or by a program, whatever its edge says.
    var isRuled = false
    /// Drawn along by the page, and not filled.
    var isLine = false

    fileprivate init(_ mask: CGPath, body: CGPath, of paint: PDFInk.Paint, colour: CGColor, at: Int, contours: [Int]) {
        (self.mask, self.body, self.colour, alpha, number, self.paint, self.contours) = (mask, body, colour, paint.alpha, paint.number, at, contours)
        isUnder = ["Multiply", "Darken"].contains(paint.blend)
        isMarker = isUnder || paint.alpha < 0.95
        isLine = paint.line != nil
    }

    /// Its width, its length and whether it is straight, from its edge and the edges of its holes.
    fileprivate mutating func measure(_ edges: [[CGPoint]], pieces: Int) {
        self.pieces = pieces
        guard let edge = edges.first else { return }
        let around = edges.reduce(0) { $0 + InkRules.length($1) }
        // Holes go around the other way than the shape, and its other pieces the same way.
        let area = abs(edges.reduce(0) { $0 + InkRules.area($1) })
        // A line of length l and width w with round ends: around = 2l + πw, area = lw + πw²/4.
        let half = around / 2, root = max(0, half * half - .pi * area)
        width = (half - root.squareRoot()) * 2 / .pi
        length = max(half - width * .pi / 2, 0) + width
        isDot = length < 2.2 * width
        // Straight: nothing of it is far from the line between its two farthest places.
        guard edge.count > 3, pieces < 10, let (a, b) = InkRules.ends(of: edge) else { return }
        let long = a.distance(to: b)
        isStraight = long > 3 * width && edge.allSatisfy { abs(($0.x - b.x) * (a.y - b.y) - ($0.y - b.y) * (a.x - b.x)) / long <= width * 1.05 + 0.2 }
    }
}

/// Which of a page's paints are writing. In doubt a thing is not: it stays in the page as it was.
nonisolated enum InkRules {
    /// Strokes that only a hand draws, on a page that is taken to be written on.
    static let fewest = 12
    private static let mostShapes = 20_000
    /// The broadest pen and the broadest highlighter, in points.
    private static let pen: CGFloat = 14, highlighter: CGFloat = 45

    /// The ink of a page.
    static func ink(in read: PDFInk, page: CGRect, _ limit: InkLimit) throws -> [InkShape] {
        var shapes = try shapes(in: read, page: page, limit).shapes
        let runs = runs(of: shapes, read), typed = try typed(&shapes, runs, read, limit)
        func isFree(_ s: InkShape) -> Bool {
            guard !s.isRepeated, !s.isStraight, !s.isRuled, !s.isDot, !s.isMarker, s.width > 0.2, s.width < pen, s.length > 2.2 * s.width else { return false }
            return s.isLine ? isWritten(s, read) : s.pieces >= 10 && s.corners * 8 <= s.pieces
        }
        var free = shapes.indices.filter { !typed.contains($0) && isFree(shapes[$0]) }
        // Lines that a program works out have the same number of places, one after another; a hand's never do.
        for lines in Dictionary(grouping: free.filter { shapes[$0].isLine }, by: { runs[$0] }).values {
            let same = Dictionary(grouping: lines, by: { shapes[$0].pieces }).values.map(\.count).max() ?? 0
            if 2 * same > lines.count { free.removeAll { lines.contains($0) } }
        }
        guard free.count >= fewest else { return try highlights(shapes, typed, read, limit) }

        // Drawn in one go with writing, by the same order: writing too, sharp as it may be (the head of an arrow).
        // Lines are easier to take for writing, so there must be as many of them as on a page of it.
        let along = Dictionary(grouping: free, by: { runs[$0] }).filter { $0.value.count >= (shapes[$0.value[0]].isLine ? fewest : 3) }
        // A slide is drawn first and written on after: what is there before the first run of writing is the slide's.
        let begins = along.values.compactMap { $0.first.map { shapes[$0].number } }.min() ?? 0
        let slideEnds = read.others.last { $0.number < begins }?.number ?? -1
        // Between the slide's last text or picture and the writing it could be either's: writing when the pens after it have its colour.
        let pens = Set(shapes.filter { $0.number >= begins && !$0.isMarker }.map(\.colour))
        let lead = Dictionary(grouping: shapes.filter { $0.number >= begins && $0.isLine }, by: \.colour).mapValues { Set($0.map(\.width)) }
        var markers = Set(shapes.filter { $0.number >= begins && $0.isMarker }.map(\.colour)), under: [Int] = []

        var kept = Set<Int>()
        for (i, s) in shapes.enumerated() where !typed.contains(i) {
            if i.isMultiple(of: 64) { try limit.check() }
            guard !isHidden(s, by: read.others) else { continue }
            if s.number < (s.isMarker ? slideEnds : begins), s.isMarker || s.width >= 6 && isLight(s.colour) {
                under.append(i) // a highlighter can be drawn under the writing, and under the slide's text too
                continue
            }
            guard s.width <= (s.isMarker ? highlighter : pen), !(s.isStraight && s.corners >= 3) else { continue }
            if s.isMarker {
                // Before the writing a chart's faint lines and a program's bar can lie too.
                if s.number >= begins || s.width >= 3 && !(s.isLine && s.isStraight && !read.paints[s.paint].isRound) { kept.insert(i) }
                continue
            }
            if s.number < slideEnds || s.number < begins && !(s.isLine ? lead[s.colour]?.contains(s.width) == true && isSmall(s, read) : pens.contains(s.colour)) { continue }
            if s.corners >= 3, s.corners * 5 > s.pieces * 2, along[runs[i]] == nil { continue }
            kept.insert(i)
        }
        // A bar behind the text is how a program marks a line: a highlighter is what a hand drew, and what has its colour.
        for i in under where try isDrawn(shapes[i], limit) { markers.insert(shapes[i].colour); kept.insert(i) }
        for i in under where shapes[i].width <= highlighter && markers.contains(shapes[i].colour) && !shapes[i].isRuled && !(shapes[i].isStraight && shapes[i].corners >= 3) { kept.insert(i) }
        for i in kept.intersection(under) { (shapes[i].isMarker, shapes[i].isUnder) = (true, true) }
        return kept.sorted().map { shapes[$0] }
    }

    /// Everything seen of a drawing that says of itself that it is ink. Nil when some of it cannot be read.
    static func all(of read: PDFInk, page: CGRect, _ limit: InkLimit) throws -> [InkShape]? {
        let (shapes, isWhole) = try shapes(in: read, page: page, limit)
        return isWhole && read.others.isEmpty ? shapes : nil
    }

    /// A page with no writing can still be marked: at its end, after all else in it, two highlighters or more, each led by a hand.
    /// A chart has such bands too, and then has its numbers or its frame drawn after them.
    private static func highlights(_ shapes: [InkShape], _ typed: Set<Int>, _ read: PDFInk, _ limit: InkLimit) throws -> [InkShape] {
        var drawn: [InkShape] = []
        for (i, s) in shapes.enumerated().reversed() {
            guard s.number > read.others.last?.number ?? -1, s.isMarker, !typed.contains(i), try isDrawn(s, limit) else { break }
            drawn.append(s)
        }
        let isLast = read.paints.last?.number == drawn.first?.number
        return drawn.count >= 2 && isLast ? drawn.reversed() : []
    }

    /// Whether a broad band was led by a hand: neither straight nor with a corner more than its two ends have, and as wide all along.
    private static func isDrawn(_ s: InkShape, _ limit: InkLimit) throws -> Bool {
        guard !s.isRuled, !s.isRepeated, !s.isStraight, !s.isDot, s.pieces >= 10, s.corners <= 2, s.width >= 3, s.width <= highlighter, s.length > 2.2 * s.width else { return false }
        // Straight as a ruler however many pieces it has: a program made it.
        let edge = flat(s.body)
        guard let (a, b) = ends(of: edge) else { return false }
        if s.isLine { return !isRuler(edge, a, b, s.width / 2) }
        let widths = try InkCentre.line(of: s.body, width: s.width, from: a, limit).map(\.width).dropFirst(2).dropLast(2).sorted()
        guard widths.count > 4 else { return false }
        return widths[widths.count / 10] >= 0.6 * widths[widths.count * 9 / 10]
    }

    private static func isRuler(_ edge: [CGPoint], _ a: CGPoint, _ b: CGPoint, _ half: CGFloat) -> Bool {
        let long = max(a.distance(to: b), 0.01)
        return edge.allSatisfy { abs(($0.x - b.x) * (a.y - b.y) - ($0.y - b.y) * (a.x - b.x)) / long <= half + 0.1 }
    }

    /// Whether a line that the page draws along is a letter or a part of one: small, open, and turning back both ways.
    /// The curve of a chart goes one way, a border on a map is closed, a program's lines end flat.
    private static func isWritten(_ s: InkShape, _ read: PDFInk) -> Bool {
        let contour = read.paints[s.paint].contours[s.contours[0]]
        guard s.pieces >= 6, isSmall(s, read), contour.pieces.last != UInt8(ascii: "h"),
              let first = contour.edge.first, let last = contour.edge.last, first.distance(to: last) > 0.01 else { return false }
        func turnsBack(_ way: (CGPoint) -> CGFloat) -> Bool {
            var (up, down, low, high) = (CGFloat(0), CGFloat(0), way(first), way(first))
            for p in contour.edge { let at = way(p); (low, high) = (min(low, at), max(high, at)); (up, down) = (max(up, at - low), max(down, high - at)) }
            return min(up, down) > max(1, s.width / 2)
        }
        return turnsBack(\.x) && turnsBack(\.y)
    }

    private static func isSmall(_ s: InkShape, _ read: PDFInk) -> Bool {
        let box = s.mask.boundingBoxOfPath
        return read.paints[s.paint].isRound && max(box.width, box.height) < 120
    }

    private static func isLight(_ colour: CGColor) -> Bool {
        guard let c = colour.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil)?.components, c.count >= 3 else { return false }
        return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2] > 0.6
    }

    /// Whether a picture lies on it.
    private static func isHidden(_ s: InkShape, by others: [(number: Int, box: CGRect?)]) -> Bool {
        let box = s.mask.boundingBoxOfPath
        return others.contains { $0.number > s.number && $0.box?.intersects(box) == true }
    }

    // MARK: Shapes

    /// The shapes that the paints draw; whether that is all that is seen of them.
    private static func shapes(in read: PDFInk, page: CGRect, _ limit: InkLimit) throws -> (shapes: [InkShape], isWhole: Bool) {
        var shapes: [InkShape] = [], isWhole = true
        // Far out of the page nothing is looked for.
        let near = page.insetBy(dx: -page.width, dy: -page.height)
        for (at, paint) in read.paints.enumerated() {
            try limit.check()
            try InkLimit.hold(shapes.count <= mostShapes)
            let pieces = paint.contours.reduce(0) { $0 + $1.pieces.count }
            guard paint.isPlain, let colour = paint.colour, paint.clips.isEmpty || paint.clips.count == 1 && paint.line == nil && pieces <= PDFInk.mostJoined else { isWhole = false; continue }
            func add(_ mask: CGPath, _ body: CGPath, _ contours: [Int], _ edges: [[CGPoint]], pieces: Int, _ change: (inout InkShape) -> Void = { _ in }) {
                guard !mask.isEmpty, mask.boundingBoxOfPath.intersects(page) else { return }
                guard near.contains(body.boundingBoxOfPath) else { isWhole = false; return }
                var shape = InkShape(mask, body: body, of: paint, colour: colour, at: at, contours: contours)
                shape.measure(edges, pieces: pieces)
                change(&shape)
                shapes.append(shape)
            }
            let clip = CGPath(rect: paint.clip, transform: nil)
            if let line = paint.line {
                for (i, contour) in paint.contours.enumerated() where !contour.pieces.isEmpty {
                    guard line > 0.05, line < 200, contour.pieces.count <= PDFInk.mostJoined else { isWhole = false; continue }
                    var path: CGPath = contour.path
                    if contour.edge.allSatisfy({ $0.distance(to: contour.edge[0]) < 0.01 }) { // a dot
                        path = CGPath(rect: CGRect(origin: contour.edge[0], size: CGSize(width: 0.02, height: 0)), transform: nil)
                    }
                    var body = path.copy(strokingWithWidth: line, lineCap: .round, lineJoin: .round, miterLimit: 2).normalized(using: .winding)
                    try limit.check()
                    if !paint.clip.contains(body.boundingBoxOfPath) { body = body.intersection(clip) }
                    add(body, body, [i], [contour.edge], pieces: contour.pieces.count) { shape in
                        let long = length(contour.edge) - (contour.edge.last?.distance(to: contour.edge[0]) ?? 0)
                        (shape.width, shape.length, shape.isDot) = (line, long + line, long < 1.2 * line)
                        if let (a, b) = ends(of: contour.edge) { shape.isStraight = isRuler(contour.edge, a, b, 0) }
                    }
                }
            } else if let through = paint.clips.first { // a line of dashes: marks seen through the line they are of
                let all = CGMutablePath()
                for contour in paint.contours { all.addPath(contour.path) }
                let mask = all.normalized(using: paint.evenOdd ? .evenOdd : .winding).intersection(through).intersection(clip)
                add(mask, through, Array(paint.contours.indices), [flat(through)], pieces: 6) { $0.isRuled = true }
            } else {
                for (outer, holes) in try joined(groups(paint, limit), paint, limit) {
                    try limit.check()
                    let contour = paint.contours[outer], all = CGMutablePath(), box = contour.path.boundingBoxOfPath
                    guard box.width > 0.05 || box.height > 0.05 else { continue }
                    for i in [outer] + holes { all.addPath(paint.contours[i].path) }
                    let isCut = !paint.clip.contains(box)
                    guard !(isCut || paint.evenOdd) || contour.pieces.count <= PDFInk.mostJoined else { isWhole = false; continue }
                    var mask: CGPath = all
                    // PencilKit fills a mask by winding, as `f` does. Only the other rule needs the shape made again, and that moves its edge a little.
                    if paint.evenOdd { mask = mask.normalized(using: .evenOdd) }
                    if isCut { mask = mask.intersection(clip) }
                    let way = area(contour.edge) > 0, edges = [contour.edge] + holes.map { i in
                        let edge = paint.contours[i].edge
                        return paint.evenOdd && (area(edge) > 0) == way ? edge.reversed() : edge
                    }
                    add(mask, mask, [outer] + holes, edges, pieces: contour.pieces.count) { $0.corners = corners(contour) }
                }
            }
        }
        return (shapes, isWhole)
    }

    /// The shapes of one paint: a contour with the holes in it.
    private static func groups(_ paint: PDFInk.Paint, _ limit: InkLimit) throws -> [(outer: Int, holes: [Int])] {
        let all = paint.contours, areas = all.map { area($0.edge) }, boxes = all.map { $0.path.boundingBoxOfPath }
        var holes: [Int: [Int]] = [:], isHole = Set<Int>()
        for i in all.indices where all.count > 1 && all[i].edge.count > 2 {
            try limit.check()
            // By some of its places: a hole that touches the edge of its shape has one or another on the line.
            let some = stride(from: 0, to: all[i].edge.count, by: max(1, all[i].edge.count / 5)).map { all[i].edge[$0] }
            var home: Int?
            for j in all.indices where j != i && abs(areas[j]) > abs(areas[i]) && boxes[j].contains(boxes[i]) && (paint.evenOdd || (areas[i] > 0) != (areas[j] > 0)) {
                if let home, abs(areas[home]) <= abs(areas[j]) { continue }
                if 2 * some.count(where: { all[j].path.contains($0) }) > some.count { home = j }
            }
            if let home { holes[home, default: []].append(i); isHole.insert(i) }
        }
        return all.indices.filter { !isHole.contains($0) && !all[$0].pieces.isEmpty }.map { ($0, holes[$0] ?? []) }
    }

    /// A stroke with sharp turns can be written as pieces that lie on each other, one order for the stroke: then it is one.
    /// Many strokes in one order are not: theirs do not follow each other so.
    private static func joined(_ groups: [(outer: Int, holes: [Int])], _ paint: PDFInk.Paint, _ limit: InkLimit) throws -> [(outer: Int, holes: [Int])] {
        guard groups.count > 1, !paint.evenOdd else { return groups }
        for (a, b) in zip(groups, groups.dropFirst()) {
            try limit.check()
            let (p, q) = (paint.contours[a.outer], paint.contours[b.outer])
            guard p.path.boundingBoxOfPath.intersects(q.path.boundingBoxOfPath), p.edge.count * q.edge.count < 4_000_000,
                  q.edge.contains(where: { p.path.contains($0) }) || p.edge.contains(where: { q.path.contains($0) }) else { return groups }
        }
        return [(groups[0].outer, groups[0].holes + groups.dropFirst().flatMap { [$0.outer] + $0.holes })]
    }

    // MARK: Runs and typed letters

    /// The run each shape is in, with nothing else drawn between: fillings of one colour, or lines of one pen in any colour.
    private static func runs(of shapes: [InkShape], _ read: PDFInk) -> [Int] {
        var runs: [Int] = [], run = 0, next = 0
        for (i, shape) in shapes.enumerated() {
            let from = next
            while next < read.others.count, read.others[next].number < shape.number { next += 1 }
            if i > 0 {
                let last = shapes[i - 1]
                let isSame = last.isLine == shape.isLine && last.alpha == shape.alpha && (shape.isLine
                    ? last.width == shape.width && read.paints[last.paint].isRound == read.paints[shape.paint].isRound : last.colour == shape.colour)
                if next > from || !isSame { run += 1 }
            }
            runs.append(run)
        }
        return runs
    }

    /// The shapes that are letters of a font: in a run of theirs the same ones come again and again.
    private static func typed(_ shapes: inout [InkShape], _ runs: [Int], _ read: PDFInk, _ limit: InkLimit) throws -> Set<Int> {
        func contour(_ i: Int) -> PDFInk.Contour { read.paints[shapes[i].paint].contours[shapes[i].contours[0]] }
        var typed = Set<Int>()
        for members in Dictionary(grouping: shapes.indices, by: { runs[$0] }).values {
            let big = members.filter { shapes[$0].pieces >= (shapes[$0].isLine ? 4 : 7) }
            var steps = Set<SIMD2<Double>>()
            for same in Dictionary(grouping: big, by: { contour($0).pieces }).values where same.count > 1 {
                var last: CGPoint?
                for i in same {
                    try limit.check()
                    let a = contour(i).places
                    shapes[i].isRepeated = same.contains { j in
                        guard j != i else { return false }
                        let b = contour(j).places
                        return zip(a, b).allSatisfy { abs(($0.x - a[0].x) - ($1.x - b[0].x)) < 0.06 && abs(($0.y - a[0].y) - ($1.y - b[0].y)) < 0.06 }
                    }
                    guard shapes[i].isRepeated else { continue }
                    if let last { steps.insert([((a[0].x - last.x) * 4).rounded(), ((a[0].y - last.y) * 4).rounded()]) }
                    last = a[0]
                }
            }
            let again = big.count { shapes[$0].isRepeated }
            // A drawing that was copied and put down again comes back whole, by one step; letters come back by as many steps as there are places.
            if again >= 4, steps.count >= 4, again * 5 >= big.count { typed.formUnion(members) }
            // A font's letters and a chart's bars have corners all along; a nib leaves some where it is put down and lifted.
            if big.reduce(0, { $0 + shapes[$1].corners }) * 100 > big.reduce(0, { $0 + shapes[$1].pieces }) * 12 { typed.formUnion(members) }
        }
        return typed
    }

    // MARK: Measures

    static func area(_ p: [CGPoint]) -> CGFloat {
        guard var last = p.last else { return 0 }
        var sum: CGFloat = 0
        for q in p { sum += last.x * q.y - q.x * last.y; last = q }
        return sum / 2
    }

    /// All the way around, back to the first place.
    static func length(_ p: [CGPoint]) -> CGFloat {
        guard var last = p.last else { return 0 }
        var sum: CGFloat = 0
        for q in p { sum += q.distance(to: last); last = q }
        return sum
    }

    /// The two places of it that are farthest from each other.
    static func ends(of edge: [CGPoint]) -> (CGPoint, CGPoint)? {
        guard let first = edge.first, let a = edge.max(by: { $0.distance(to: first) < $1.distance(to: first) }),
              let b = edge.max(by: { $0.distance(to: a) < $1.distance(to: a) }) else { return nil }
        return (a, b)
    }

    /// A path in straight pieces, all its lines one after another.
    static func flat(_ path: CGPath) -> [CGPoint] {
        var out: [CGPoint] = []
        path.applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: out.append(p[0])
            case .addCurveToPoint: out += curve(out.last ?? p[0], p[0], p[1], p[2], parts: 8)
            case .addQuadCurveToPoint: out.append(p[1])
            default: break
            }
        }
        return out
    }

    /// Places where the edge turns outward at once, by half a right angle and more: a pen's round nib leaves none.
    private static func corners(_ contour: PDFInk.Contour) -> Int {
        // For each piece of the edge that goes anywhere, the way out of its first place and into its last, from the handles.
        var ways: [(out: CGVector, into: CGVector)] = [], here = contour.places[0], k = 1
        func way(_ p: CGPoint, _ q: CGPoint) -> CGVector { CGVector(dx: q.x - p.x, dy: q.y - p.y) }
        for piece in contour.pieces + [UInt8(ascii: "h")] {
            switch piece {
            case UInt8(ascii: "l"):
                let to = contour.places[k]
                if to != here { ways.append((way(here, to), way(here, to))) }
                (here, k) = (to, k + 1)
            case UInt8(ascii: "c"):
                let (p, q, to) = (contour.places[k], contour.places[k + 1], contour.places[k + 2])
                if to != here { ways.append((way(here, p != here ? p : q), way(q != to ? q : p, to))) }
                (here, k) = (to, k + 3)
            default:
                if contour.places[0] != here { ways.append((way(here, contour.places[0]), way(here, contour.places[0]))) }
                here = contour.places[0]
            }
        }
        guard ways.count > 2 else { return 0 }
        let sign: CGFloat = area(contour.edge) > 0 ? 1 : -1
        return ways.indices.count { i in
            let into = ways[i].into, out = ways[(i + 1) % ways.count].out
            guard hypot(into.dx, into.dy) > 0.02, hypot(out.dx, out.dy) > 0.02 else { return false }
            return (0.9..<2.9).contains(atan2(into.dx * out.dy - into.dy * out.dx, into.dx * out.dx + into.dy * out.dy) * sign)
        }
    }
}
