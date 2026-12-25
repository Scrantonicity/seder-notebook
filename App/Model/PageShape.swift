import CoreGraphics
import Foundation

/// A drawn figure on a page: an outline, a line or an arrow, or a line that holds on to two
/// other things. Kept as what it is and not as ink, so it can be sized, turned and recoloured
/// for ever and a line can follow what it holds.
nonisolated struct ShapeBody: Codable, Hashable, Sendable {
    enum Form: String, Codable, CaseIterable, Sendable { case line, rectangle, ellipse, triangle, star, diamond, polygon }
    /// What a line ends with.
    enum Head: String, Codable, CaseIterable, Sendable { case none, arrow, triangle, circle, diamond }
    /// The way a line takes between its ends.
    enum Route: String, Codable, CaseIterable, Sendable { case straight, elbow, curved }
    /// A side of a thing, as it lies before it is turned; or a way on the page.
    enum Side: String, Codable, CaseIterable, Sendable {
        case top, right, bottom, left

        var way: CGPoint {
            switch self {
            case .top: CGPoint(x: 0, y: -1)
            case .right: CGPoint(x: 1, y: 0)
            case .bottom: CGPoint(x: 0, y: 1)
            case .left: CGPoint(x: -1, y: 0)
            }
        }

        /// The side a vector points to most.
        init(towards way: CGPoint) {
            self = abs(way.x) >= abs(way.y) ? (way.x < 0 ? .left : .right) : (way.y < 0 ? .top : .bottom)
        }
    }

    /// What an end of a line holds on to.
    struct Hold: Codable, Hashable, Sendable {
        var id: UUID
        var side: Side
        /// The way the line leaves it, on the page: the side as the thing is turned.
        var way: Side
    }

    struct End: Codable, Hashable, Sendable {
        /// Its place as parts of the element's frame.
        var x: CGFloat
        var y: CGFloat
        var head = Head.none
        var hold: Hold?
    }

    var form: Form
    /// Of a polygon.
    var sides = 6
    var colour: [CGFloat] = TextBody.black
    var width: CGFloat = 2
    var line = LineStyle.solid
    /// Whether its outline is drawn. A line always is.
    var outlined = true
    var fill: [CGFloat]?
    /// Of a line: where it starts and where it ends.
    var start = End(x: 0, y: 0)
    var end = End(x: 1, y: 1)
    var route = Route.straight
    /// What is written inside it, or on the middle of a line.
    var text: TextBody?
    /// Of a closed figure with corners of its own: where they are, as parts of its box, in
    /// order around. `form` is then the one nearest to it.
    var points: [CGPoint]?
    /// Of a curved line: where it is pulled to, along the way between its ends and aside from
    /// it, as parts of that way. Nil when its ends alone bend it.
    var bend: CGPoint?
    /// Where an eraser of parts went over it. The figure stays one thing, with these places open.
    var cuts: [Cut]?
    /// A line that tells its true length, or a figure that tells its true area. The number stands
    /// in place of `text`.
    var measure: Measure?

    /// The way of an eraser as parts of the frame, and its width as a part of the longer side.
    struct Cut: Codable, Hashable, Sendable {
        var way: [CGPoint]
        var width: CGFloat
    }

    static let polygonSides = 5...8
    static let mostPoints = 200

    init(form: Form, sides: Int = 6, colour: [CGFloat] = TextBody.black, width: CGFloat = 2, line: LineStyle = .solid,
         outlined: Bool = true, fill: [CGFloat]? = nil) {
        (self.form, self.sides, self.colour, self.width) = (form, sides, colour, width)
        (self.line, self.outlined, self.fill) = (line, outlined, fill)
    }

    private enum CodingKeys: String, CodingKey { case form, sides, colour, width, line, outlined, fill, start, end, route, text, points, bend, cuts, measure }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        form = try values.decode(Form.self, forKey: .form)
        colour = try values.decode([CGFloat].self, forKey: .colour)
        width = try values.decode(CGFloat.self, forKey: .width)
        sides = min(max(try values.decodeIfPresent(Int.self, forKey: .sides) ?? sides, Self.polygonSides.lowerBound), Self.polygonSides.upperBound)
        line = try values.decodeIfPresent(LineStyle.self, forKey: .line) ?? line
        outlined = try values.decodeIfPresent(Bool.self, forKey: .outlined) ?? outlined
        fill = try values.decodeIfPresent([CGFloat].self, forKey: .fill)
        start = try values.decodeIfPresent(End.self, forKey: .start) ?? start
        end = try values.decodeIfPresent(End.self, forKey: .end) ?? end
        route = try values.decodeIfPresent(Route.self, forKey: .route) ?? route
        text = try values.decodeIfPresent(TextBody.self, forKey: .text)
        // A corner that is no place is no corner: the form is drawn without them.
        if let kept = try? values.decodeIfPresent([CGPoint].self, forKey: .points), !isLine, (3...Self.mostPoints).contains(kept.count),
           kept.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) { points = kept }
        if let kept = try? values.decodeIfPresent(CGPoint.self, forKey: .bend), isLine, kept.x.isFinite, kept.y.isFinite { bend = kept }
        if let kept = try? values.decodeIfPresent([Cut].self, forKey: .cuts), kept.allSatisfy({ cut in
            cut.width.isFinite && cut.width > 0 && cut.way.allSatisfy { $0.x.isFinite && $0.y.isFinite }
        }) { cuts = kept }
        if let kept = try? values.decodeIfPresent(Measure.self, forKey: .measure), kept.isGood { measure = kept }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(form, forKey: .form)
        try values.encode(colour, forKey: .colour)
        try values.encode(width, forKey: .width)
        if form == .polygon { try values.encode(sides, forKey: .sides) }
        if line != .solid { try values.encode(line, forKey: .line) }
        if !outlined { try values.encode(outlined, forKey: .outlined) }
        try values.encodeIfPresent(fill, forKey: .fill)
        try values.encodeIfPresent(text, forKey: .text)
        try values.encodeIfPresent(cuts, forKey: .cuts)
        try values.encodeIfPresent(measure, forKey: .measure)
        if !isLine { try values.encodeIfPresent(points, forKey: .points) }
        guard isLine else { return }
        try values.encodeIfPresent(bend, forKey: .bend)
        try values.encode(start, forKey: .start)
        try values.encode(end, forKey: .end)
        if route != .straight { try values.encode(route, forKey: .route) }
    }

    var isLine: Bool { form == .line }

    // MARK: The outline

    static let starInner: CGFloat = 0.42

    /// The corners of an even figure of `count` sides, or of a star, about their middle and one away from it.
    static func around(_ count: Int, inner: CGFloat? = nil, of form: Form) -> [CGPoint] {
        // An even one stands on a side, an odd one points up.
        let start = form == .polygon && count.isMultiple(of: 2) ? -.pi / 2 + .pi / CGFloat(count) : -CGFloat.pi / 2
        let steps = inner == nil ? count : 2 * count
        return (0..<steps).map { i in
            let (angle, reach) = (start + 2 * .pi * CGFloat(i) / CGFloat(steps), i % 2 == 1 ? inner ?? 1 : 1)
            return CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
        }
    }

    /// The corners of a figure with straight sides, as parts of its box, all the box filled.
    var corners: [CGPoint] {
        func filled(_ points: [CGPoint]) -> [CGPoint] {
            let (xs, ys) = (points.map(\.x), points.map(\.y))
            let (left, top) = (xs.min()!, ys.min()!), (wide, high) = (xs.max()! - left, ys.max()! - top)
            return points.map { CGPoint(x: ($0.x - left) / wide, y: ($0.y - top) / high) }
        }
        if let points, !isLine, form != .ellipse { return points }
        switch form {
        case .line, .ellipse: return []
        case .rectangle: return [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        case .triangle: return [CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        case .diamond: return [CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 0.5), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 0.5)]
        case .star: return filled(Self.around(5, inner: Self.starInner, of: .star))
        case .polygon: return filled(Self.around(sides, of: .polygon))
        }
    }

    /// The box its outline runs along: half a line's width inside its frame, so all of it lies in the frame.
    private func box(in frame: CGRect) -> CGRect {
        guard outlined else { return frame }
        let inset = min(width / 2, min(frame.width, frame.height) / 2 - 0.5)
        return inset > 0 ? frame.insetBy(dx: inset, dy: inset) : frame
    }

    /// Its corners on the page, before it is turned.
    func placed(in frame: CGRect) -> [CGPoint] {
        let box = box(in: frame)
        return corners.map { CGPoint(x: box.minX + $0.x * box.width, y: box.minY + $0.y * box.height) }
    }

    /// Between its frame and the way its outline runs.
    func edge(in frame: CGRect) -> CGFloat { box(in: frame).minX - frame.minX }

    /// Where its letters are set: an upright box in its middle that its outline does not cross,
    /// or around the middle of a line.
    func room(in frame: CGRect) -> CGRect {
        if isLine || measure != nil {
            // A number may be wider than what it measures.
            let at = isLine ? middle(in: frame) : CGPoint(x: frame.midX, y: frame.midY)
            return CGRect(x: at.x, y: at.y, width: 0, height: 0).insetBy(dx: -Self.labelSize.width / 2, dy: -Self.labelSize.height / 2)
        }
        let part: CGRect = if points != nil { CGRect(x: 0.2, y: 0.25, width: 0.6, height: 0.5) } else { switch form {
        case .line, .rectangle: CGRect(x: 0, y: 0, width: 1, height: 1)
        case .ellipse: CGRect(x: 0.15, y: 0.15, width: 0.7, height: 0.7)
        case .triangle: CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.5)
        case .diamond: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        case .star: CGRect(x: 0.32, y: 0.38, width: 0.36, height: 0.34)
        // One with odd sides points up, so its middle is lower.
        case .polygon: CGRect(x: 0.2, y: sides.isMultiple(of: 2) ? 0.2 : 0.25, width: 0.6, height: 0.6)
        } }
        let wide = part.width * frame.width, side = min(Self.letterMargin + (outlined ? width : 0), wide / 4)
        return CGRect(x: frame.minX + part.minX * frame.width + side, y: frame.minY + part.minY * frame.height,
                      width: max(1, wide - 2 * side), height: max(1, part.height * frame.height))
    }

    /// The room of the letters on a line. More of them go on in lines, up and down from it.
    static let labelSize = CGSize(width: 160, height: 24)

    /// Half the way along a line.
    func middle(in frame: CGRect) -> CGPoint {
        let way = way(in: frame)
        if route == .curved, way.count == 4 {
            return CGPoint(x: (way[0].x + 3 * way[1].x + 3 * way[2].x + way[3].x) / 8, y: (way[0].y + 3 * way[1].y + 3 * way[2].y + way[3].y) / 8)
        }
        let parts = zip(way, way.dropFirst()).map { (from: $0, to: $1, long: hypot($1.x - $0.x, $1.y - $0.y)) }
        var left = parts.reduce(0) { $0 + $1.long } / 2
        for part in parts {
            if left <= part.long, part.long > 0 {
                let t = left / part.long
                return CGPoint(x: part.from.x + (part.to.x - part.from.x) * t, y: part.from.y + (part.to.y - part.from.y) * t)
            }
            left -= part.long
        }
        return way[0]
    }

    /// Between a figure's side and the letters in it.
    private static let letterMargin: CGFloat = 6

    /// What is drawn, in the page's points, before it is turned.
    func path(in frame: CGRect) -> CGPath {
        let path = CGMutablePath()
        if isLine {
            let way = way(in: frame)
            path.move(to: way[0])
            if route == .curved { path.addCurve(to: way[3], control1: way[1], control2: way[2]) } else { path.addLines(between: way) }
            return path
        }
        let box = box(in: frame)
        if form == .ellipse {
            path.addEllipse(in: box)
        } else {
            path.addLines(between: placed(in: frame))
            path.closeSubpath()
        }
        return path
    }

    /// Where the middle of a side lies on the outline, as parts of the frame: a line holds there.
    func point(on side: Side) -> CGPoint {
        let way = side.way
        let corners = corners
        guard !corners.isEmpty else { return CGPoint(x: 0.5 + way.x / 2, y: 0.5 + way.y / 2) }
        // The furthest place where a ray from the middle leaves the figure.
        var reach: CGFloat = 0
        for (a, b) in zip(corners, corners.dropFirst() + corners.prefix(1)) {
            let (along, from) = (CGPoint(x: b.x - a.x, y: b.y - a.y), CGPoint(x: a.x - 0.5, y: a.y - 0.5))
            let cross = way.x * along.y - way.y * along.x
            guard abs(cross) > 1e-9 else { continue }
            let (t, u) = ((from.x * along.y - from.y * along.x) / cross, (from.x * way.y - from.y * way.x) / cross)
            if u >= -1e-6, u <= 1 + 1e-6 { reach = max(reach, t) }
        }
        return CGPoint(x: 0.5 + way.x * reach, y: 0.5 + way.y * reach)
    }

    // MARK: A line

    func ends(in frame: CGRect) -> (start: CGPoint, end: CGPoint) {
        (CGPoint(x: frame.minX + start.x * frame.width, y: frame.minY + start.y * frame.height),
         CGPoint(x: frame.minX + end.x * frame.width, y: frame.minY + end.y * frame.height))
    }

    /// The points a line goes through; for a curve, its two ends and the two points that bend it.
    func way(in frame: CGRect) -> [CGPoint] {
        let (a, b) = ends(in: frame)
        return Self.way(from: a, to: b, route: route, bend: bend, leaving: start.hold?.way, reaching: end.hold?.way)
    }

    /// How far a line goes straight out of what it holds before it turns.
    static let stub: CGFloat = 24

    static func way(from a: CGPoint, to b: CGPoint, route: Route, bend: CGPoint? = nil, leaving: Side?, reaching: Side?) -> [CGPoint] {
        let across = CGPoint(x: b.x - a.x, y: b.y - a.y)
        // An end that holds nothing leaves towards the other one.
        let (out, back) = ((leaving ?? Side(towards: across)).way, (reaching ?? Side(towards: CGPoint(x: -across.x, y: -across.y))).way)
        switch route {
        case .straight: return [a, b]
        case .curved:
            if let bend {
                let to = CGPoint(x: a.x + across.x * bend.x - across.y * bend.y, y: a.y + across.y * bend.x + across.x * bend.y)
                return [a, CGPoint(x: a.x + (to.x - a.x) * 2 / 3, y: a.y + (to.y - a.y) * 2 / 3), CGPoint(x: b.x + (to.x - b.x) * 2 / 3, y: b.y + (to.y - b.y) * 2 / 3), b]
            }
            let pull = max(stub, hypot(across.x, across.y) / 2)
            return [a, CGPoint(x: a.x + out.x * pull, y: a.y + out.y * pull), CGPoint(x: b.x + back.x * pull, y: b.y + back.y * pull), b]
        case .elbow: return elbow(a, out, b, back)
        }
    }

    /// The place a curve is pulled to, said by the way between its ends, so that it goes with them.
    static func bend(of pull: CGPoint, from a: CGPoint, to b: CGPoint) -> CGPoint? {
        let (across, aside) = (CGPoint(x: b.x - a.x, y: b.y - a.y), CGPoint(x: pull.x - a.x, y: pull.y - a.y))
        let long = across.x * across.x + across.y * across.y
        guard long > 0 else { return nil }
        return CGPoint(x: (aside.x * across.x + aside.y * across.y) / long, y: (aside.y * across.x - aside.x * across.y) / long)
    }

    /// Level and upright pieces only, leaving each end the way it faces.
    private static func elbow(_ a: CGPoint, _ out: CGPoint, _ b: CGPoint, _ back: CGPoint) -> [CGPoint] {
        // Turned on its side when the first piece is upright, so only one of the two cases is written.
        if out.x == 0 {
            func turned(_ p: CGPoint) -> CGPoint { CGPoint(x: p.y, y: p.x) }
            return elbow(turned(a), turned(out), turned(b), turned(back)).map(turned)
        }
        let (s, e) = (CGPoint(x: a.x + out.x * stub, y: a.y), CGPoint(x: b.x + back.x * stub, y: b.y + back.y * stub))
        var points: [CGPoint]
        if back.x == 0 { // One corner is enough when it lies ahead of both ends.
            points = (b.x - a.x) * out.x > 0 && (a.y - b.y) * back.y > 0
                ? [a, CGPoint(x: b.x, y: a.y), b] : [a, s, CGPoint(x: s.x, y: e.y), e, b]
        } else if out.x == back.x {
            let x = out.x > 0 ? max(s.x, e.x) : min(s.x, e.x)
            points = [a, CGPoint(x: x, y: a.y), CGPoint(x: x, y: b.y), b]
        } else if (b.x - a.x) * out.x > 0 {
            let x = (a.x + b.x) / 2
            points = [a, CGPoint(x: x, y: a.y), CGPoint(x: x, y: b.y), b]
        } else {
            let y = (a.y + b.y) / 2
            points = [a, s, CGPoint(x: s.x, y: y), CGPoint(x: e.x, y: y), e, b]
        }
        // A piece of no length, or two in one direction, is no corner.
        points = points.reduce(into: []) { kept, p in if kept.last.map({ hypot($0.x - p.x, $0.y - p.y) > 0.01 }) ?? true { kept.append(p) } }
        return points.count > 1 ? points : [a, b]
    }

    /// The size of a line's head, by the line's width.
    var headSize: CGFloat { max(9, width * 3.5) }

    /// The line laid between two places of the page: the frame that holds all of it, and itself
    /// with its ends where they are in that frame.
    func laid(from a: CGPoint, to b: CGPoint) -> (frame: CGRect, body: ShapeBody) {
        let points = Self.way(from: a, to: b, route: route, bend: bend, leaving: start.hold?.way, reaching: end.hold?.way)
        let (xs, ys) = (points.map(\.x), points.map(\.y))
        let pad = max(start.head == .none && end.head == .none ? 0 : headSize, width) / 2 + 1
        let frame = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -pad, dy: -pad)
        var body = self
        (body.start.x, body.start.y) = ((a.x - frame.minX) / frame.width, (a.y - frame.minY) / frame.height)
        (body.end.x, body.end.y) = ((b.x - frame.minX) / frame.width, (b.y - frame.minY) / frame.height)
        return (frame, body)
    }

    /// The points of the outline, close enough together to measure a distance by.
    func traced(in frame: CGRect) -> [CGPoint] {
        if isLine {
            let way = way(in: frame)
            guard route == .curved else { return way }
            return (0...24).map { i in
                let t = CGFloat(i) / 24, s = 1 - t
                let (a, b, c, d) = (s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t)
                return CGPoint(x: a * way[0].x + b * way[1].x + c * way[2].x + d * way[3].x, y: a * way[0].y + b * way[1].y + c * way[2].y + d * way[3].y)
            }
        }
        let box = box(in: frame)
        let round = form == .ellipse
            ? (0..<48).map { i in CGPoint(x: 0.5 + cos(CGFloat(i) / 24 * .pi) / 2, y: 0.5 + sin(CGFloat(i) / 24 * .pi) / 2) } : corners
        let points = round.map { CGPoint(x: box.minX + $0.x * box.width, y: box.minY + $0.y * box.height) }
        return points + points.prefix(1)
    }

    /// Whether a place in the frame's own space touches what is drawn: the line within `slack`
    /// of it, or the colour inside. `inside` takes the empty middle of a closed figure as well.
    func touches(_ point: CGPoint, in frame: CGRect, slack: CGFloat, inside: Bool = false) -> Bool {
        if !inside, isCut(at: point, in: frame) { return false }
        if !isLine, inside || fill != nil, path(in: frame).contains(point) { return true }
        if isLine, inside, text != nil, room(in: frame).contains(point) { return true }
        guard outlined || isLine else { return false }
        return Track.distance(from: point, to: traced(in: frame)) <= width / 2 + slack
    }

    // MARK: Erasing a part

    /// The ways the eraser took over it, where they lie now, and how wide each is.
    private func erased(in frame: CGRect) -> [(way: [CGPoint], width: CGFloat)] {
        (cuts ?? []).map { cut in
            (cut.way.map { CGPoint(x: frame.minX + $0.x * max(frame.width, 1), y: frame.minY + $0.y * max(frame.height, 1)) }, cut.width * max(frame.width, frame.height, 1))
        }
    }

    func isCut(at point: CGPoint, in frame: CGRect) -> Bool {
        erased(in: frame).contains { Track.distance(from: point, to: $0.way) <= $0.width / 2 }
    }

    /// The figure after an eraser `width` wide went along `way`, in the frame's own space: as it is
    /// when it was not touched, nil when nothing of it is left.
    func erased(along way: [CGPoint], width: CGFloat, in frame: CGRect) -> ShapeBody? {
        let way = Track.simplified(way, slack: 0.5)
        guard Track.dense(way, spacing: max(width / 4, 1)).contains(where: { touches($0, in: frame, slack: width / 2) }) else { return self }
        var new = self
        new.cuts = (cuts ?? []) + [Cut(way: way.map { CGPoint(x: ($0.x - frame.minX) / max(frame.width, 1), y: ($0.y - frame.minY) / max(frame.height, 1)) },
                                       width: width / max(frame.width, frame.height, 1))]
        let there = fill == nil || isLine ? Track.dense(traced(in: frame), spacing: 1) : new.inner(in: frame)
        return there.allSatisfy { new.isCut(at: $0, in: frame) } ? nil : new
    }

    /// Places all over a filled figure.
    private func inner(in frame: CGRect) -> [CGPoint] {
        let path = path(in: frame)
        return (0...400).map { CGPoint(x: frame.minX + frame.width * (CGFloat($0 % 21)) / 20, y: frame.minY + frame.height * CGFloat($0 / 21) / 19) }.filter { path.contains($0) }
    }

    // MARK: Drawing

    /// Draws it in the page's points. `ink` gives each colour as it is on this paper.
    func draw(in frame: CGRect, ink: ([CGFloat]) -> CGColor, on ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let path = path(in: frame)
        if cuts != nil {
            let all = CGPath(rect: frame.insetBy(dx: -headSize - width, dy: -headSize - width), transform: nil)
            ctx.addPath(erased(in: frame).reduce(all) { $0.subtracting(Track.swath($1.way, width: $1.width), using: .winding) })
            ctx.clip()
        }
        if !isLine, let fill {
            ctx.addPath(path)
            ctx.setFillColor(ink(fill))
            ctx.fillPath()
        }
        guard outlined || isLine else { return }
        ctx.setStrokeColor(ink(colour))
        ctx.setFillColor(ink(colour))
        // One layer: a colour that is seen through is not darker where the head lies on the line.
        ctx.beginTransparencyLayer(in: frame.insetBy(dx: -headSize, dy: -headSize), auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        ctx.setLineWidth(width)
        ctx.setLineJoin(form == .line ? .round : .miter)
        ctx.setLineCap(line == .dashed ? .butt : .round)
        switch line {
        case .solid: break
        case .dashed: ctx.setLineDash(phase: 0, lengths: [width * 3, width * 3])
        case .dotted: ctx.setLineDash(phase: 0, lengths: [0.01, width * 2.5])
        }
        ctx.addPath(path)
        ctx.strokePath()
        guard isLine else { return }
        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setLineCap(.round)
        let way = way(in: frame)
        draw(start.head, at: way[0], from: way[1], on: ctx)
        draw(end.head, at: way[way.count - 1], from: way[way.count - 2], on: ctx)
    }

    private func draw(_ head: Head, at tip: CGPoint, from before: CGPoint, on ctx: CGContext) {
        let length = hypot(tip.x - before.x, tip.y - before.y)
        guard head != .none, length > 0.01 else { return }
        let size = headSize
        let (dx, dy) = ((tip.x - before.x) / length, (tip.y - before.y) / length)
        /// A place `back` from the tip and `aside` from the line.
        func at(_ back: CGFloat, _ aside: CGFloat) -> CGPoint { CGPoint(x: tip.x - dx * back - dy * aside, y: tip.y - dy * back + dx * aside) }
        switch head {
        case .none: break
        case .arrow:
            ctx.addLines(between: [at(size, size * 0.6), tip, at(size, -size * 0.6)])
            ctx.strokePath()
        case .triangle:
            ctx.addLines(between: [tip, at(size, size * 0.55), at(size, -size * 0.55)])
            ctx.closePath()
            ctx.fillPath()
        case .circle:
            ctx.fillEllipse(in: CGRect(x: tip.x - size / 2.6, y: tip.y - size / 2.6, width: size / 1.3, height: size / 1.3))
        case .diamond:
            ctx.addLines(between: [at(-size / 2, 0), at(0, size / 2), at(size / 2, 0), at(0, -size / 2)])
            ctx.closePath()
            ctx.fillPath()
        }
    }
}

/// Measuring along points joined by straight pieces.
nonisolated enum Track {
    static func distance(from p: CGPoint, to a: CGPoint, _ b: CGPoint) -> CGFloat {
        let (dx, dy) = (b.x - a.x, b.y - a.y), long = dx * dx + dy * dy
        let t = long == 0 ? 0 : min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / long, 0), 1)
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    static func distance(from p: CGPoint, to points: [CGPoint]) -> CGFloat {
        guard points.count > 1 else { return points.first.map { hypot($0.x - p.x, $0.y - p.y) } ?? .infinity }
        return zip(points, points.dropFirst()).map { distance(from: p, to: $0, $1) }.min()!
    }

    /// The same way with fewer points: none left out lies further than `slack` from it.
    static func simplified(_ points: [CGPoint], slack: CGFloat) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var keep = Set([0, points.count - 1]), waiting = [(0, points.count - 1)]
        while let (from, to) = waiting.popLast() {
            guard to - from > 1, let far = (from + 1..<to).max(by: { distance(from: points[$0], to: points[from], points[to]) < distance(from: points[$1], to: points[from], points[to]) }),
                  distance(from: points[far], to: points[from], points[to]) > slack else { continue }
            keep.insert(far)
            waiting += [(from, far), (far, to)]
        }
        return keep.sorted().map { points[$0] }
    }
}

nonisolated extension PageElements {
    /// How near a dragged end must come to a thing's side to hold it.
    static let holdReach: CGFloat = 28

    /// Where a line holds a side of an element, on the page.
    static func holdPoint(_ side: ShapeBody.Side, of element: PageElement) -> CGPoint {
        let part = element.shape?.point(on: side) ?? CGPoint(x: 0.5 + side.way.x / 2, y: 0.5 + side.way.y / 2)
        return ElementGeometry.place(x: 2 * part.x - 1, y: 2 * part.y - 1, of: element)
    }

    static func hold(_ side: ShapeBody.Side, of element: PageElement) -> ShapeBody.Hold {
        ShapeBody.Hold(id: element.id, side: side, way: .init(towards: ElementGeometry.turned(side.way, by: element.angle)))
    }

    /// What an end dropped at `point` holds: the nearest side of the thing under it or beside it.
    static func hold(at point: CGPoint, in elements: [PageElement], but own: UUID? = nil, reach: CGFloat = holdReach) -> (hold: ShapeBody.Hold, at: CGPoint)? {
        var best: (hold: ShapeBody.Hold, at: CGPoint, far: CGFloat)?
        for element in pile(elements) where element.id != own && element.canBeHeld {
            let inside = element.frame.contains(ElementGeometry.local(point, in: element))
            for side in ShapeBody.Side.allCases {
                let at = holdPoint(side, of: element)
                let far = hypot(at.x - point.x, at.y - point.y)
                // Dropped anywhere on a thing it holds that thing, by the nearest side.
                if inside || far <= reach, far <= best?.far ?? .infinity { best = (hold(side, of: element), at, far) }
            }
        }
        return best.map { ($0.hold, $0.at) }
    }

    /// How far a copy put beside a thing stands from it, and the least when the page ends there.
    static let copyGap: CGFloat = 96
    static let leastGap: CGFloat = 32

    /// A copy of a thing on the side `hold` is on, after the line that joins the two; nothing when
    /// the page has no room for it there.
    static func joined(_ thing: PageElement, by hold: ShapeBody.Hold, line: ShapeBody, page: CGSize) -> [PageElement] {
        let box = ElementGeometry.bounds(of: thing), way = hold.way.way
        let own = way.x == 0 ? box.height : box.width
        let there = box.offsetBy(dx: way.x * (own + copyGap), dy: way.y * (own + copyGap))
        let kept = ElementGeometry.onPage(there, page: page)
        let far = (kept.midX - box.midX) * way.x + (kept.midY - box.midY) * way.y
        guard far >= own + leastGap else { return [] }
        let copy = PageElement(frame: thing.frame.offsetBy(dx: kept.minX - box.minX, dy: kept.minY - box.minY), kind: thing.kind, angle: thing.angle)
        let facing: ShapeBody.Side = switch hold.side { case .top: .bottom; case .bottom: .top; case .left: .right; case .right: .left }
        var line = line
        (line.start.hold, line.end.hold) = (hold, self.hold(facing, of: copy))
        let laid = line.laid(from: holdPoint(hold.side, of: thing), to: holdPoint(facing, of: copy))
        return [PageElement(frame: laid.frame, kind: .shape(laid.body)), copy]
    }

    /// The elements with every line that holds something drawn to where that now is. An end whose
    /// thing is gone stays where it was and holds nothing.
    static func followed(_ elements: [PageElement]) -> [PageElement] {
        guard elements.contains(where: { $0.shape.map { $0.start.hold != nil || $0.end.hold != nil } ?? false }) else { return elements }
        let known = Dictionary(elements.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return elements.map { element in
            guard var body = element.shape, body.isLine, body.start.hold != nil || body.end.hold != nil else { return element }
            var (a, b) = body.ends(in: element.frame)
            func follow(_ end: inout ShapeBody.End, _ at: inout CGPoint) {
                guard let held = end.hold else { return }
                guard let thing = known[held.id], thing.canBeHeld else { return end.hold = nil }
                (end.hold, at) = (hold(held.side, of: thing), holdPoint(held.side, of: thing))
            }
            follow(&body.start, &a)
            follow(&body.end, &b)
            let laid = body.laid(from: a, to: b)
            // Numbers that only round differently are not a change of the page.
            if let was = element.shape, was.start.hold == body.start.hold, was.end.hold == body.end.hold {
                let old = was.ends(in: element.frame)
                if hypot(old.start.x - a.x, old.start.y - a.y) < 0.01, hypot(old.end.x - b.x, old.end.y - b.y) < 0.01 { return element }
            }
            var new = element
            (new.frame, new.kind) = (laid.frame, .shape(laid.body))
            return new
        }
    }
}
