import CoreGraphics
import Foundation

/// A strip that covers part of a page, over the ink. A tap opens it, and what is under it is
/// seen inside its outline; another tap covers it again.
nonisolated struct TapeBody: Codable, Hashable, Sendable {
    enum Pattern: String, Codable, CaseIterable, Sendable { case stripes, grid, dots, plain, stars, flowers, hearts, waves, chess }

    /// The way it was drawn, as parts of the element's frame.
    var points: [CGPoint]
    var width: CGFloat
    var colour: [CGFloat]
    var pattern = Pattern.plain
    var open = false

    private enum CodingKeys: String, CodingKey { case points, width, colour, pattern, open }

    init(points: [CGPoint], width: CGFloat, colour: [CGFloat], pattern: Pattern = .plain, open: Bool = false) {
        (self.points, self.width, self.colour, self.pattern, self.open) = (points, width, colour, pattern, open)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        points = try values.decode([CGPoint].self, forKey: .points)
        width = try values.decode(CGFloat.self, forKey: .width)
        colour = try values.decode([CGFloat].self, forKey: .colour)
        // A pattern of a later build is a plain strip here, and covers all the same.
        pattern = (try? values.decode(Pattern.self, forKey: .pattern)) ?? .plain
        open = try values.decodeIfPresent(Bool.self, forKey: .open) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(points, forKey: .points)
        try values.encode(width, forKey: .width)
        try values.encode(colour, forKey: .colour)
        try values.encode(pattern, forKey: .pattern)
        if open { try values.encode(open, forKey: .open) }
    }

    /// Written by hand: a point is Hashable only from iPadOS 18.
    func hash(into hasher: inout Hasher) {
        for point in points { hasher.combine(point.x); hasher.combine(point.y) }
        hasher.combine(width)
        hasher.combine(colour)
        hasher.combine(pattern)
        hasher.combine(open)
    }

    /// A strip along these places of the page, or nil when they are one place.
    static func laid(along track: [CGPoint], width: CGFloat, colour: [CGFloat], pattern: Pattern) -> PageElement? {
        let track = Track.simplified(track, slack: 0.5)
        guard track.count > 1, zip(track, track.dropFirst()).contains(where: { hypot($0.x - $1.x, $0.y - $1.y) > 1 }) else { return nil }
        let (xs, ys) = (track.map(\.x), track.map(\.y))
        let frame = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
            .insetBy(dx: -width / 2 - 1, dy: -width / 2 - 1)
        let parts = track.map { CGPoint(x: ($0.x - frame.minX) / frame.width, y: ($0.y - frame.minY) / frame.height) }
        return PageElement(frame: frame, kind: .tape(TapeBody(points: parts, width: width, colour: colour, pattern: pattern)))
    }

    func track(in frame: CGRect) -> [CGPoint] {
        points.map { CGPoint(x: frame.minX + $0.x * frame.width, y: frame.minY + $0.y * frame.height) }
    }

    func touches(_ point: CGPoint, in frame: CGRect, slack: CGFloat = 0) -> Bool {
        Track.distance(from: point, to: track(in: frame)) <= width / 2 + slack
    }

    // MARK: Drawing

    func draw(in frame: CGRect, on ctx: CGContext) {
        let line = CGMutablePath()
        line.addLines(between: track(in: frame))
        let shape = line.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 10)
        let tint = CGColor(srgbRed: colour.first ?? 1, green: colour.dropFirst().first ?? 1, blue: colour.dropFirst(2).first ?? 1, alpha: 1)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        guard !open else {
            // One line around it, also where a bent strip lies over itself.
            let inner = line.copy(strokingWithWidth: max(width - 3, 0.5), lineCap: .butt, lineJoin: .round, miterLimit: 10)
            ctx.addPath(shape.subtracting(inner))
            ctx.setFillColor(tint)
            ctx.fillPath()
            return
        }
        ctx.addPath(shape)
        ctx.setFillColor(tint)
        ctx.fillPath()
        guard pattern != .plain else { return }
        ctx.addPath(shape)
        ctx.clip()
        let mark = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.55)
        ctx.setFillColor(mark)
        ctx.setStrokeColor(mark)
        ctx.setLineWidth(2)
        Self.fill(frame, with: pattern, step: min(max(width / 2, 6), 16), on: ctx)
    }

    /// The pattern over a box. It lies on the page and not on the strip, so two strips meet well.
    private static func fill(_ frame: CGRect, with pattern: Pattern, step: CGFloat, on ctx: CGContext) {
        let first = (x: (frame.minX / step).rounded(.down) * step, y: (frame.minY / step).rounded(.down) * step)
        let xs = Array(stride(from: first.x, through: frame.maxX + step, by: step)), ys = Array(stride(from: first.y, through: frame.maxY + step, by: step))
        func odd(_ x: CGFloat, _ y: CGFloat) -> Bool { !(Int((x / step).rounded()) + Int((y / step).rounded())).isMultiple(of: 2) }
        switch pattern {
        case .plain: break
        case .stripes:
            for x in stride(from: ((frame.minX - frame.height) / step).rounded(.down) * step, through: frame.maxX, by: step) {
                ctx.move(to: CGPoint(x: x, y: frame.maxY))
                ctx.addLine(to: CGPoint(x: x + frame.height, y: frame.minY))
            }
            ctx.strokePath()
        case .grid:
            for x in xs { ctx.move(to: CGPoint(x: x, y: frame.minY)); ctx.addLine(to: CGPoint(x: x, y: frame.maxY)) }
            for y in ys { ctx.move(to: CGPoint(x: frame.minX, y: y)); ctx.addLine(to: CGPoint(x: frame.maxX, y: y)) }
            ctx.setLineWidth(1)
            ctx.strokePath()
        case .chess:
            for x in xs { for y in ys where odd(x, y) { ctx.fill(CGRect(x: x, y: y, width: step, height: step)) } }
        case .waves:
            for y in ys {
                ctx.move(to: CGPoint(x: first.x - step, y: y))
                for x in [first.x - step] + xs {
                    ctx.addCurve(to: CGPoint(x: x + step, y: y), control1: CGPoint(x: x + step / 2, y: y - step / 2), control2: CGPoint(x: x + step / 2, y: y + step / 2))
                }
            }
            ctx.strokePath()
        case .dots, .stars, .flowers, .hearts:
            let r = step * 0.38
            for x in xs { for y in ys where !odd(x, y) || step < 8 && pattern == .dots { Self.mark(pattern, at: CGPoint(x: x, y: y), r, on: ctx) } }
        }
    }

    private static func mark(_ pattern: Pattern, at c: CGPoint, _ r: CGFloat, on ctx: CGContext) {
        let around = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        switch pattern {
        case .stars:
            ctx.addPath(ShapeBody(form: .star, outlined: false).path(in: around))
        case .flowers:
            for i in 0..<5 {
                let angle = CGFloat(i) / 5 * 2 * .pi - .pi / 2
                let petal = CGPoint(x: c.x + cos(angle) * r * 0.6, y: c.y + sin(angle) * r * 0.6)
                ctx.fillEllipse(in: CGRect(x: petal.x - r * 0.38, y: petal.y - r * 0.38, width: r * 0.76, height: r * 0.76))
            }
        case .hearts:
            ctx.move(to: CGPoint(x: c.x, y: c.y + r))
            ctx.addCurve(to: CGPoint(x: c.x, y: c.y - r * 0.4), control1: CGPoint(x: c.x - r * 1.9, y: c.y - r * 0.2), control2: CGPoint(x: c.x - r * 0.7, y: c.y - r * 1.5))
            ctx.addCurve(to: CGPoint(x: c.x, y: c.y + r), control1: CGPoint(x: c.x + r * 0.7, y: c.y - r * 1.5), control2: CGPoint(x: c.x + r * 1.9, y: c.y - r * 0.2))
        default:
            ctx.addEllipse(in: around.insetBy(dx: r * 0.35, dy: r * 0.35))
        }
        ctx.fillPath()
    }
}

nonisolated extension PageElements {
    /// The strips open, or covering: all of them, or one.
    static func opened(_ elements: [PageElement], _ open: Bool, only id: UUID? = nil) -> [PageElement] {
        elements.map { element in
            guard var tape = element.tape, tape.open != open, id == nil || id == element.id else { return element }
            tape.open = open
            var element = element
            element.kind = .tape(tape)
            return element
        }
    }

    /// The elements with each strip as open as it is among `now`.
    static func opened(_ elements: [PageElement], as now: [PageElement]) -> [PageElement] {
        elements.map { element in
            guard element.tape != nil, let open = now.first(where: { $0.id == element.id })?.tape?.open else { return element }
            return opened([element], open)[0]
        }
    }
}
