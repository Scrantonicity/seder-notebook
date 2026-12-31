import CoreGraphics
import Foundation
#if canImport(UIKit)
import PencilKit
import UIKit
#endif

/// The middle line of a shape, whatever it goes around or crosses: the shape is thinned to lines a pixel wide,
/// and one walk goes over all of them, from the place where the outline begins.
nonisolated enum InkCentre {
    struct Point { var at: CGPoint, width: CGFloat }

    /// No more of them than are thinned in a moment.
    private static let mostPixels: CGFloat = 600_000

    static func line(of body: CGPath, width: CGFloat, from begin: CGPoint, _ limit: InkLimit) throws -> [Point] {
        try limit.check()
        let box = body.boundingBoxOfPath
        // Some pixels across the thinnest line.
        let scale = min(max(6 / max(width, 0.2), 2), 16, sqrt(mostPixels / max((box.width + 2) * (box.height + 2), 1)))
        let place = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: 3 - box.minX * scale, ty: 3 - box.minY * scale)
        let w = Int((box.width * scale).rounded(.up)) + 6
        guard let ink = greys(width: w, height: Int((box.height * scale).rounded(.up)) + 6, { ctx in
            ctx.concatenate(place)
            ctx.addPath(body)
            ctx.fillPath()
        }) else { return [] }
        let h = ink.count / w, far = InkTracing.distances(ink.map { $0 > 60 ? 1 : 0 }, width: w, height: h, step: 100, slope: 141)
        func deep(_ at: Int) -> CGFloat { CGFloat(far[at]) / 100 }
        // The bitmap's first row is its top.
        func back(_ at: Int) -> CGPoint { CGPoint(x: (CGFloat(at % w) + 0.5 - 3) / scale + box.minX, y: (CGFloat(h - 1 - at / w) + 0.5 - 3) / scale + box.minY) }
        let first = begin.applying(place)
        let walk = try walk(InkTracing.thinned(far, width: w), deep, width: w, from: CGPoint(x: first.x, y: CGFloat(h - 1) - first.y), limit)
        guard !walk.isEmpty else { return [Point(at: CGPoint(x: box.midX, y: box.midY), width: max(box.width, box.height))] }
        // The steps of the pixels taken out, and a place to each part of the line as long as it is wide.
        var points: [Point] = []
        let gap = max(0.6, min(width * 0.8, 3))
        for i in walk.indices {
            let near = walk[max(0, i - 2)...min(walk.count - 1, i + 2)], soft = near.map(back)
            let at = CGPoint(x: soft.reduce(0) { $0 + $1.x } / CGFloat(soft.count), y: soft.reduce(0) { $0 + $1.y } / CGFloat(soft.count))
            let wide = near.reduce(0) { max($0, deep($1)) } * 2 / scale
            if let last = points.last, i < walk.count - 1, at.distance(to: last.at) < gap {
                points[points.count - 1].width = max(last.width, wide)
            } else { points.append(Point(at: at, width: wide)) }
        }
        return points
    }

    /// One way over all the pixels that are on: straight on where lines cross, and back by the shortest way to what is left.
    private static func walk(_ thin: [UInt8], _ deep: (Int) -> CGFloat, width: Int, from begin: CGPoint, _ limit: InkLimit) throws -> [Int] {
        // 1: to go over, 2: gone over, 3: looked at.
        var on = thin
        let all = on.indices.filter { on[$0] == 1 }, around = [-width, 1, width, -1, -width + 1, width + 1, width - 1, -width - 1]
        func way(_ from: Int, _ to: Int) -> CGPoint { CGPoint(x: to % width - from % width, y: to / width - from / width) }
        let ends = all.filter { at in around.reduce(0) { $0 + Int(on[at + $1]) } == 1 }
        func off(_ at: Int) -> CGFloat { CGPoint(x: at % width, y: at / width).distance(to: begin) }
        guard var here = (ends.isEmpty ? all : ends).min(by: { off($0) < off($1) }) else { return [] }
        var path = [here], left = all.count - 1, back: [Int32] = []
        on[here] = 2
        while left > 0 {
            let along = way(path[max(0, path.count - 6)], here)
            var best: Int?, most = -CGFloat.infinity
            for step in around where on[here + step] == 1 {
                let next = way(here, here + step), long = hypot(next.x, next.y)
                let score = along == .zero ? -long : (along.x * next.x + along.y * next.y) / long
                if score > most { (best, most) = (here + step, score) }
            }
            if let best {
                here = best
                on[here] = 2
                left -= 1
                path.append(here)
                continue
            }
            // The nearest that was not gone over, along what was.
            try limit.check()
            if back.isEmpty { back = [Int32](repeating: -1, count: on.count) } else { for at in all { back[at] = -1 } }
            var queue = [here], next = 0, found: Int?
            back[here] = Int32(here)
            search: while next < queue.count {
                let at = queue[next]
                next += 1
                for step in around where on[at + step] != 0 && back[at + step] < 0 {
                    back[at + step] = Int32(at)
                    if on[at + step] == 1 { found = at + step; break search }
                    queue.append(at + step)
                }
            }
            guard let found else { break }
            // How much is left there: a hair at the side of a thick line, or the corner of a stair, is no line.
            var rest = [found], k = 0
            on[found] = 3
            while k < rest.count, rest.count < 4000 {
                for step in around where on[rest[k] + step] == 1 { on[rest[k] + step] = 3; rest.append(rest[k] + step) }
                k += 1
            }
            let root = Int(back[found]), reach = deep(root) * 1.25 + 1.5
            if rest.allSatisfy({ let to = way(root, $0); return hypot(to.x, to.y) + deep($0) <= reach }) {
                for at in rest { on[at] = 2 }
                left -= rest.count
                continue
            }
            for at in rest { on[at] = 1 }
            var again: [Int] = [], at = found
            while at != here { again.append(at); at = Int(back[at]) }
            path += again.reversed()
            here = found
            on[here] = 2
            left -= 1
        }
        return path
    }
}

/// A picture of white on black, one byte for a pixel, the top row first.
private nonisolated func greys(width: Int, height: Int, _ draw: (CGContext) -> Void) -> [UInt8]? {
    var pixels = [UInt8](repeating: 0, count: width * height)
    let isDrawn = pixels.withUnsafeMutableBytes { room in
        guard let ctx = CGContext(data: room.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
        ctx.setFillColor(gray: 1, alpha: 1)
        draw(ctx)
        return true
    }
    return isDrawn ? pixels : nil
}

#if canImport(UIKit)
nonisolated enum InkBuild {
    /// More than the shape is wide, so that its edge is always the mask's and never the pen's.
    private static let slack: CGFloat = 1.6

    /// The stroke as PencilKit keeps it: a pen along the middle, seen through the shape. `place`: from the PDF page to the notebook's.
    /// Nil when the pen does not cover all of the shape: then it stays in the page.
    static func stroke(_ shape: InkShape, place: CGAffineTransform, date: Date, _ limit: InkLimit) throws -> PKStroke? {
        var place = place
        guard let body = shape.body.copy(using: &place), let mask = shape.mask.copy(using: &place), !mask.isEmpty, let colour = colour(of: shape) else { return nil }
        let width = shape.width * abs(place.a * place.d - place.b * place.c).squareRoot(), isMarker = shape.isMarker
        // Thinning takes a line of near half a right angle away whole; its two ends are then line enough.
        // And where neither goes over all of the shape, a closer look finds what was too thin.
        for turn in 0..<3 {
            var line = try turn == (shape.isStraight ? 0 : 1) ? ends(of: body, width: width) : InkCentre.line(of: body, width: turn == 2 ? width / 4 : width, from: firstPlace(of: mask), limit)
            guard let widest = line.max(by: { $0.width < $1.width }) else { continue }
            // A line that stays in one place is drawn as nothing at all: a dot moves a little.
            if line.allSatisfy({ $0.at.distance(to: line[0].at) < 0.3 }) {
                line = [-0.2, 0.2].map { InkCentre.Point(at: CGPoint(x: widest.at.x + $0, y: widest.at.y), width: widest.width) }
            }
            for more in [slack, slack * 2, slack * 4 + width * 0.6] {
                try limit.check()
                let path = PKStrokePath(controlPoints: line.enumerated().map { i, point in
                    // A pen is drawn twice as wide as its size is above 2; a marker's nib is 0.47 of its size where it is narrow.
                    // A marker's point of 2.5 lays all of its colour down at once: then it is as strong as the colour's alpha, and no stronger where it crosses itself.
                    let size = isMarker ? (point.width + more) / 0.47 : (point.width + more) / 2 + 2
                    return PKStrokePoint(location: point.at, timeOffset: Double(i) * 0.008, size: CGSize(width: size, height: size), opacity: isMarker ? 2.5 : 1, force: 1, azimuth: .pi / 2, altitude: .pi / 2)
                }, creationDate: date)
                guard covers(path, mask, isMarker) else { continue }
                return PKStroke(ink: PKInk(isMarker ? .marker : .pen, color: colour), path: path, transform: .identity, mask: UIBezierPath(cgPath: fine(mask)))
            }
        }
        return nil
    }

    private static func colour(of shape: InkShape) -> UIColor? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let c = shape.colour.converted(to: space, intent: .defaultIntent, options: nil)?.components, c.count == 4 else { return nil }
        return UIColor(red: min(max(c[0], 0), 1), green: min(max(c[1], 0), 1), blue: min(max(c[2], 0), 1), alpha: shape.alpha)
    }

    /// The shape in straight pieces, none farther than 0.02 pt from the curve. PencilKit makes pieces of a mask's
    /// curves itself, up to 0.15 pt off, which shows when the page is enlarged; pieces it is given it keeps.
    private static func fine(_ path: CGPath) -> CGPath {
        let out = CGMutablePath()
        var here = CGPoint.zero, first = CGPoint.zero
        path.applyWithBlock { element in
            let p = element.pointee.points
            func bend(_ a: CGPoint, _ b: CGPoint, _ to: CGPoint) {
                let far = max(hypot(here.x - 2 * a.x + b.x, here.y - 2 * a.y + b.y), hypot(a.x - 2 * b.x + to.x, a.y - 2 * b.y + to.y))
                for place in curve(here, a, b, to, parts: min(200, max(1, Int((0.75 * far / 0.02).squareRoot().rounded(.up))))) { out.addLine(to: place) }
                here = to
            }
            switch element.pointee.type {
            case .moveToPoint:
                out.move(to: p[0])
                (here, first) = (p[0], p[0])
            case .addLineToPoint:
                out.addLine(to: p[0])
                here = p[0]
            case .addCurveToPoint: bend(p[0], p[1], p[2])
            case .addQuadCurveToPoint:
                func handle(_ from: CGPoint) -> CGPoint { CGPoint(x: from.x + (p[0].x - from.x) * 2 / 3, y: from.y + (p[0].y - from.y) * 2 / 3) }
                bend(handle(here), handle(p[1]), p[1])
            default:
                out.closeSubpath()
                here = first
            }
        }
        return out
    }

    /// Whether the pen on its way goes over all of the shape.
    private static func covers(_ path: PKStrokePath, _ mask: CGPath, _ isMarker: Bool) -> Bool {
        let box = mask.boundingBoxOfPath, scale = min(8, sqrt(400_000 / max((box.width + 1) * (box.height + 1), 1)))
        var all = 0
        guard let left = greys(width: Int(box.width * scale) + 3, height: Int(box.height * scale) + 3, { ctx in
            ctx.translateBy(x: 1, y: 1)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.addPath(mask)
            ctx.fillPath()
            if let room = ctx.data { all = UnsafeRawBufferPointer(start: room, count: ctx.bytesPerRow * ctx.height).reduce(0) { $0 + Int($1) } }
            ctx.setFillColor(gray: 0, alpha: 1)
            for point in path.interpolatedPoints(by: .distance(0.5)) {
                let half = isMarker ? point.size.width * 0.235 : point.size.width - 2
                ctx.fillEllipse(in: CGRect(x: point.location.x - half, y: point.location.y - half, width: 2 * half, height: 2 * half))
            }
        }) else { return false }
        return left.reduce(0) { $0 + Int($1) } * 500 <= all
    }

    /// The two ends of a straight line: a slope of exactly half a right angle is thinned to nothing.
    private static func ends(of body: CGPath, width: CGFloat) -> [InkCentre.Point] {
        guard let (a, b) = InkRules.ends(of: InkRules.flat(body)) else { return [] }
        let parts = max(1, min(1000, Int(a.distance(to: b) / 20)))
        return (0...parts).map { k in
            let t = CGFloat(k) / CGFloat(parts)
            return InkCentre.Point(at: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), width: width)
        }
    }

    private static func firstPlace(of path: CGPath) -> CGPoint {
        var first: CGPoint?
        path.applyWithBlock { if first == nil, $0.pointee.type == .moveToPoint { first = $0.pointee.points[0] } }
        return first ?? .zero
    }
}
#endif
