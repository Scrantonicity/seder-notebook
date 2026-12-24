import CoreGraphics
import Foundation

/// The closed place of a page around a point: what the ink, the figures and the page's edges
/// shut in, as the points of its outline.
nonisolated enum InkFill {
    /// A line that shuts a place in, on the page.
    struct Wall {
        var way: CGPath
        var width: CGFloat
    }

    /// The outline around `point`, on the page. Nil on the ink itself, where the place is open
    /// (it reaches all four sides of the page), where it is next to nothing, and outside the page.
    ///
    /// ponytail: one point of the page is one dot of the picture, and what stands inside the place
    /// (the hole of a ring) is filled too, since a figure has one outline. The ink over it still shows.
    static func outline(around point: CGPoint, on size: CGSize, walls: [Wall]) -> [CGPoint]? {
        let (wide, high) = (Int(size.width.rounded(.up)), Int(size.height.rounded(.up)))
        let (x, y) = (Int(point.x), Int(point.y))
        guard wide > 0, high > 0, wide * high <= most, point.x >= 0, point.y >= 0, x < wide, y < high else { return nil }
        var ink = [UInt8](repeating: 0, count: wide * high)
        let drawn = ink.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            // The first row in memory is the top of the page.
            ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: CGFloat(high)))
            ctx.setStrokeColor(gray: 1, alpha: 1)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            for wall in walls {
                ctx.setLineWidth(max(1.5, wall.width))
                ctx.addPath(wall.way)
                ctx.strokePath()
            }
            return true
        }
        guard drawn, ink[y * wide + x] < half else { return nil }

        // Every dot that is reached from the first one without crossing ink, 1; then the ink around it, 2 and on.
        var place = [UInt8](repeating: 0, count: wide * high), waiting = [y * wide + x]
        var reached = 0, sides = (left: false, right: false, top: false, bottom: false)
        place[waiting[0]] = 1
        func across(_ i: Int, _ step: (Int) -> Void) {
            let column = i % wide
            if column > 0 { step(i - 1) }
            if column < wide - 1 { step(i + 1) }
        }
        func along(_ i: Int, _ step: (Int) -> Void) {
            if i >= wide { step(i - wide) }
            if i < wide * (high - 1) { step(i + wide) }
        }
        // The dots of the place that the ink begins beside.
        var edge: [Int] = []
        while let i = waiting.popLast() {
            reached += 1
            let column = i % wide
            if column == 0 { sides.left = true }
            if column == wide - 1 { sides.right = true }
            if i < wide { sides.top = true }
            if i >= wide * (high - 1) { sides.bottom = true }
            var isEdge = false
            func go(_ next: Int) {
                if ink[next] >= half { isEdge = true } else if place[next] == 0 { place[next] = 1; waiting.append(next) }
            }
            across(i, go)
            along(i, go)
            if isEdge { edge.append(i) }
        }
        guard reached >= least, !(sides.left && sides.right && sides.top && sides.bottom) else { return nil }
        // It goes on under the ink, to about the middle of a thin line: no paper shows between them.
        // Slantwise too, so a corner stays a corner.
        for _ in 0..<under {
            var next: [Int] = []
            func go(_ i: Int) { if place[i] == 0, ink[i] >= half { place[i] = 2; next.append(i) } }
            for i in edge {
                across(i, go)
                along(i) { go($0); across($0, go) }
            }
            edge = next
        }
        let points = border(of: place, wide: wide, high: high)
        // One dot more or less is where the ink's edge fell between two dots, no corner.
        for slack in [1, 1.5, 3, 6] as [CGFloat] {
            let simple = opened(points, slack: slack)
            if (3...ShapeBody.mostPoints).contains(simple.count) { return simple }
        }
        return nil
    }

    private static let half: UInt8 = 128
    /// The fewest dots that are worth a fill, and the most a page can have.
    private static let least = 24, most = 6_000_000
    /// How far it goes on under the ink.
    private static let under = 2

    /// The outer border of the place, from corner to corner of its dots, with the place on its right.
    private static func border(of place: [UInt8], wide: Int, high: Int) -> [CGPoint] {
        func isIn(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < wide && y < high && place[y * wide + x] != 0 }
        guard let first = place.firstIndex(where: { $0 != 0 }) else { return [] }
        let start = (x: first % wide, y: first / wide)
        // Along the top of the first dot, to the right.
        let ways = [(1, 0), (0, 1), (-1, 0), (0, -1)]
        var (x, y, way) = (start.x, start.y, 0), points: [CGPoint] = []
        repeat {
            points.append(CGPoint(x: x, y: y))
            (x, y) = (x + ways[way].0, y + ways[way].1)
            // The dots ahead, on the left and on the right of the way.
            let (left, right) = switch way {
            case 0: (isIn(x, y - 1), isIn(x, y))
            case 1: (isIn(x, y), isIn(x - 1, y))
            case 2: (isIn(x - 1, y), isIn(x - 1, y - 1))
            default: (isIn(x - 1, y - 1), isIn(x, y - 1))
            }
            if !right { way = (way + 1) % 4 } else if left { way = (way + 3) % 4 }
        } while !(x == start.x && y == start.y && way == 0) && points.count < 4 * most
        return points
    }

    /// Fewer points for a way that ends where it began.
    private static func opened(_ points: [CGPoint], slack: CGFloat) -> [CGPoint] {
        guard points.count > 3, let first = points.first,
              let far = points.indices.max(by: { hypot(points[$0].x - first.x, points[$0].y - first.y) < hypot(points[$1].x - first.x, points[$1].y - first.y) }), far > 0 else { return points }
        let there = Track.simplified(Array(points[0...far]), slack: slack), back = Track.simplified(Array(points[far...]) + [first], slack: slack)
        return there + back.dropFirst().dropLast()
    }

    /// The outline of a figure or of a line, as walls. A fill has none.
    static func walls(of thing: PageElement) -> [Wall] {
        guard let shape = thing.shape, shape.outlined else { return [] }
        let middle = ElementGeometry.centre(of: thing.frame)
        var turn = CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: thing.angle * .pi / 180).translatedBy(x: -middle.x, y: -middle.y)
        return shape.path(in: thing.frame).copy(using: &turn).map { [Wall(way: $0, width: shape.width)] } ?? []
    }

    /// Whether a figure in `box` is what a fill in `fill` would fill: the two lie on each other, but for the line.
    static func isSame(_ box: CGRect, _ fill: CGRect, width: CGFloat) -> Bool {
        let slack = width + 4
        return abs(box.minX - fill.minX) <= slack && abs(box.maxX - fill.maxX) <= slack && abs(box.minY - fill.minY) <= slack && abs(box.maxY - fill.maxY) <= slack
    }

    /// The fill as it lies on the page: a figure without a line of its own.
    static func element(_ outline: [CGPoint], colour: [CGFloat]) -> PageElement? {
        let (xs, ys) = (outline.map(\.x), outline.map(\.y))
        guard outline.count >= 3, let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max(), right > left, bottom > top else { return nil }
        var body = ShapeBody(form: .polygon)
        (body.outlined, body.fill) = (false, colour)
        body.points = outline.map { CGPoint(x: ($0.x - left) / (right - left), y: ($0.y - top) / (bottom - top)) }
        return PageElement(frame: CGRect(x: left, y: top, width: right - left, height: bottom - top), kind: .shape(body))
    }
}
