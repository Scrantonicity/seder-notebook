import CoreGraphics

/// A figure the pencil made by resting, carried on from there while the pencil is still down.
extension RecognizedShape {
    /// Within this much of where it was, or of upright, a figure is not turned.
    nonisolated static let steady: CGFloat = 5 * .pi / 180

    /// The figure after the pencil went on from `start`, where it rested, to `end`. A line keeps
    /// the end it began at, and its other end follows the pencil, straight when nearly so; an
    /// arrow, its tip; a bend does too, and keeps its form. A closed figure keeps its middle,
    /// and grows and turns with the pencil.
    nonisolated func carried(from start: CGPoint, to end: CGPoint) -> RecognizedShape {
        switch self {
        case .line(let a, let b):
            return .line(a, ElementGeometry.straightened(from: a, to: CGPoint(x: b.x + end.x - start.x, y: b.y + end.y - start.y)))
        case .arrow(let tail, let tip):
            return .arrow(tail, ElementGeometry.straightened(from: tail, to: CGPoint(x: tip.x + end.x - start.x, y: tip.y + end.y - start.y)))
        case .rectangle(let rect, let rotation):
            let (scale, turn) = Self.grown(about: CGPoint(x: rect.midX, y: rect.midY), from: start, to: end)
            return .rectangle(Self.scaled(rect, by: scale), rotation: Self.upright(rotation + turn))
        case .ellipse(let rect, let rotation):
            let (scale, turn) = Self.grown(about: CGPoint(x: rect.midX, y: rect.midY), from: start, to: end)
            return .ellipse(Self.scaled(rect, by: scale), rotation: rect.width == rect.height ? 0 : Self.upright(rotation + turn))
        case .triangle(let a, let b, let c):
            let move = Self.move(about: Self.middle([a, b, c]), from: start, to: end)
            return .triangle(a.applying(move), b.applying(move), c.applying(move))
        case .polygon(let corners):
            let move = Self.move(about: Self.middle(corners), from: start, to: end)
            return .polygon(corners.map { $0.applying(move) })
        case .curve(let a, let pull, let b):
            let move = Self.move(about: a, from: b, to: CGPoint(x: b.x + end.x - start.x, y: b.y + end.y - start.y))
            return .curve(a, pull.applying(move), b.applying(move))
        }
    }

    /// The eighth of a turn a line lies along, when it lies along one: what the hand feels.
    nonisolated var eighth: Int? {
        let (a, b) = switch self {
        case .line(let a, let b), .arrow(let a, let b): (a, b)
        case .rectangle, .ellipse, .triangle, .polygon, .curve: (CGPoint.zero, CGPoint.zero)
        }
        guard a != b else { return nil }
        let turns = atan2(b.y - a.y, b.x - a.x) * 4 / .pi
        return abs(turns - turns.rounded()) < 0.001 ? Int(turns.rounded()) : nil
    }

    /// How much further from the middle the pencil is, and how far round it went.
    private nonisolated static func grown(about centre: CGPoint, from start: CGPoint, to end: CGPoint) -> (scale: CGFloat, turn: CGFloat) {
        let (was, now) = (CGPoint(x: start.x - centre.x, y: start.y - centre.y), CGPoint(x: end.x - centre.x, y: end.y - centre.y))
        let from = hypot(was.x, was.y)
        guard from > 1 else { return (1, 0) }
        return (max(0.1, hypot(now.x, now.y) / from), (atan2(now.y, now.x) - atan2(was.y, was.x)).remainder(dividingBy: 2 * .pi))
    }

    /// The same, as a move of the page's points.
    private nonisolated static func move(about centre: CGPoint, from start: CGPoint, to end: CGPoint) -> CGAffineTransform {
        let (scale, turn) = grown(about: centre, from: start, to: end)
        return CGAffineTransform(translationX: centre.x, y: centre.y).rotated(by: abs(turn) <= steady ? 0 : turn)
            .scaledBy(x: scale, y: scale).translatedBy(x: -centre.x, y: -centre.y)
    }

    private nonisolated static func middle(_ points: [CGPoint]) -> CGPoint {
        CGPoint(x: points.map(\.x).reduce(0, +) / CGFloat(max(1, points.count)), y: points.map(\.y).reduce(0, +) / CGFloat(max(1, points.count)))
    }

    private nonisolated static func scaled(_ rect: CGRect, by scale: CGFloat) -> CGRect {
        rect.insetBy(dx: rect.width * (1 - scale) / 2, dy: rect.height * (1 - scale) / 2)
    }

    private nonisolated static func upright(_ angle: CGFloat) -> CGFloat {
        let quarter = (angle / (.pi / 2)).rounded() * .pi / 2
        return abs(angle - quarter) <= steady ? quarter : angle
    }
}
