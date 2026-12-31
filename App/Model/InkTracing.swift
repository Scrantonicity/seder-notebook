import CoreGraphics
import Foundation

/// Lines of writing or of a drawing, found in a picture of them. What is darker than the ground
/// around it is thinned until it is a line one pixel wide, and that is followed from end to end:
/// so a line of the picture becomes one stroke, and not the two edges of it.
nonisolated enum InkTracing {
    struct Line: Hashable, Sendable {
        /// In the picture's pixels, from its top left.
        var points: [CGPoint]
        var width: CGFloat
        /// Red, green and blue in 0...1; nil when it is as good as black or grey.
        var colour: [CGFloat]?
    }

    /// More than this on one page is no writing, and slows the hand: the longest stay.
    static let most = 3000

    /// `pixels`: red, green, blue and a fourth byte for each, row by row from the top.
    static func lines(in pixels: [UInt8], width: Int, height: Int) -> [Line] {
        guard width > 2, height > 2, pixels.count >= width * height * 4 else { return [] }
        let far = distances(ink(in: pixels, width: width, height: height), width: width, height: height)
        var trace = Trace(skeleton: thinned(far, width: width), far: far, width: width)
        var found = trace.lines(speck: max(width, height) / 400).map { path in
            var line = Line(points: smooth(path.map { CGPoint(x: CGFloat($0 % width) + 0.5, y: CGFloat($0 / width) + 0.5) }), width: 1)
            var sums = [0, 0, 0], wide = 0
            for at in path {
                wide += 2 * Int(far[at]) - 1
                for part in 0..<3 { sums[part] += Int(pixels[at * 4 + part]) }
            }
            line.width = CGFloat(wide) / CGFloat(path.count)
            let colour = sums.map { CGFloat($0) / CGFloat(path.count) / 255 }
            if (colour.max() ?? 0) - (colour.min() ?? 0) > 0.2 { line.colour = colour }
            return line
        }
        if found.count > most {
            let least = found.map(\.points.count).sorted(by: >)[most - 1]
            found = Array(found.filter { $0.points.count >= least }.prefix(most))
        }
        return found
    }

    // MARK: What is ink

    /// 1 where there is ink. A shadow over half a page is no ink: each pixel is held against the
    /// ground around it. A dark board with light writing is read as its negative.
    private static func ink(in pixels: [UInt8], width: Int, height: Int) -> [UInt8] {
        var grey = [Int32](repeating: 0, count: width * height)
        var all = 0
        for at in 0..<width * height {
            // The darkest of the three counts most, so that yellow and light blue ink are seen too.
            let (r, g, b) = (Int32(pixels[at * 4]), Int32(pixels[at * 4 + 1]), Int32(pixels[at * 4 + 2]))
            grey[at] = (min(r, g, b) * 2 + (r + g + b) / 3) / 3
            all += Int(grey[at])
        }
        if all / (width * height) < 100 { for at in grey.indices { grey[at] = 255 - grey[at] } }

        // Sums from the top left corner to each pixel: any square is then four of them.
        let row = width + 1
        var sums = [Int32](repeating: 0, count: row * (height + 1))
        for y in 0..<height {
            var line: Int32 = 0
            for x in 0..<width {
                line += grey[y * width + x]
                sums[(y + 1) * row + x + 1] = sums[y * row + x + 1] + line
            }
        }
        let reach = max(8, max(width, height) / 24)
        var ink = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            let (top, bottom) = (max(0, y - reach), min(height, y + reach + 1))
            for x in 0..<width {
                let (left, right) = (max(0, x - reach), min(width, x + reach + 1))
                let sum = sums[bottom * row + right] - sums[top * row + right] - sums[bottom * row + left] + sums[top * row + left]
                let ground = Int(sum) / ((bottom - top) * (right - left))
                let here = Int(grey[y * width + x])
                if here * 100 < ground * 84, ground - here > 16 { ink[y * width + x] = 1 }
            }
        }
        return ink
    }

    /// How deep each pixel lies in the ink: 0 outside it, `step` on its edge and as much more with each
    /// pixel further in. `slope`: the same for one that lies aslant; a pixel is as deep as its shortest way out.
    static func distances(_ ink: [UInt8], width: Int, height: Int, step: UInt16 = 1, slope: UInt16 = 1) -> [UInt16] {
        var far = ink.map { $0 == 0 ? UInt16(0) : 60_000 }
        // The picture's own edge counts as outside.
        for x in 0..<width { (far[x], far[(height - 1) * width + x]) = (0, 0) }
        for y in 0..<height { (far[y * width], far[y * width + width - 1]) = (0, 0) }
        let inside = far.indices.filter { far[$0] > 0 }
        far.withUnsafeMutableBufferPointer { far in
            for at in inside { far[at] = min(far[at], min(far[at - 1], far[at - width]) + step, min(far[at - width - 1], far[at - width + 1]) + slope) }
            for at in inside.reversed() { far[at] = min(far[at], min(far[at + 1], far[at + width]) + step, min(far[at + width + 1], far[at + width - 1]) + slope) }
        }
        return far
    }

    /// The ink made one pixel wide, its ends and crossings where they were (Zhang and Suen's way).
    static func thinned(_ far: [UInt16], width: Int) -> [UInt8] {
        var on = far.map { $0 == 0 ? UInt8(0) : 1 }
        var left = on.indices.filter { on[$0] == 1 }
        // Around a pixel, clockwise from the one over it.
        let around = [-width, -width + 1, 1, width + 1, width, width - 1, -1, -width - 1]
        on.withUnsafeMutableBufferPointer { on in
            /// Whether what is around a pixel holds together without it.
            func isSpare(_ at: Int) -> Bool {
                var count = 0, turns = 0, before = on[at + around[7]]
                for step in around {
                    let now = on[at + step]
                    if now == 1 { count += 1; if before == 0 { turns += 1 } }
                    before = now
                }
                return (2...6).contains(count) && turns == 1
            }
            var changed = true
            while changed {
                changed = false
                for second in [false, true] {
                    let gone = left.filter { at in
                        guard isSpare(at) else { return false }
                        let (n, e, s, w) = (on[at + around[0]], on[at + around[2]], on[at + around[4]], on[at + around[6]])
                        return second ? n * e * w == 0 && n * s * w == 0 : n * e * s == 0 && e * s * w == 0
                    }
                    // Asked again as the others go: a dot of four pixels would else go whole.
                    for at in gone where isSpare(at) { (on[at], changed) = (0, true) }
                    left.removeAll { on[$0] == 0 }
                }
            }
        }
        return on
    }

    /// Rid of the pixels' steps, and a point to each few of them.
    private static func smooth(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count > 3 else { return points }
        let soft = points.indices.map { i -> CGPoint in
            let reach = min(2, i, points.count - 1 - i) // the ends stay where they are
            let near = points[i - reach...i + reach]
            return CGPoint(x: near.reduce(0) { $0 + $1.x } / CGFloat(near.count), y: near.reduce(0) { $0 + $1.y } / CGFloat(near.count))
        }
        return soft.enumerated().filter { $0.offset % 3 == 0 || $0.offset == soft.count - 1 }.map(\.element)
    }

    // MARK: From end to end

    private struct Trace {
        /// 1 where a line passes that was not followed yet, 2 where one was.
        var skeleton: [UInt8]
        let far: [UInt16]
        let width: Int
        private let around: [Int]

        init(skeleton: [UInt8], far: [UInt16], width: Int) {
            (self.skeleton, self.far, self.width) = (skeleton, far, width)
            around = [-width, -width + 1, 1, width + 1, width, width - 1, -1, -width - 1]
        }

        /// The lines, each as the places of its pixels. What is no larger than `speck` is dust.
        mutating func lines(speck: Int) -> [[Int]] {
            let all = skeleton.indices.filter { skeleton[$0] == 1 }
            // Loose ends first, so that a line is followed from its end; then what is left, loops too.
            let ends = all.filter { at in
                let near = around.indices.filter { skeleton[at + around[$0]] != 0 }
                return near.count <= 1 || near.count == 2 && [1, 7].contains(near[1] - near[0])
            }
            var lines: [[Int]] = []
            for start in ends + all where skeleton[start] == 1 {
                skeleton[start] = 2
                let one = walk(from: start, along: nil)
                let other = walk(from: start, along: one.count > 1 ? step(from: one[min(4, one.count - 1)], to: start) : nil)
                var line = Array(other.dropFirst().reversed()) + one
                let (head, tail) = (join(line[0], beside: line.prefix(4)), join(line[line.count - 1], beside: line.suffix(4)))
                // A slope that thinning left two pixels wide is one line, and it was followed already.
                let own = Set(line)
                if line.allSatisfy({ at in around.contains { skeleton[at + $0] == 2 && !own.contains(at + $0) } }) { continue }
                // A hair that thinning leaves on the side of a thick line, and dust.
                if head != nil || tail != nil {
                    let root = max(head.map { far[$0] } ?? 0, tail.map { far[$0] } ?? 0)
                    if line.count <= Int(root) + 1 { continue }
                } else if line.count + 2 * Int(far[line[line.count / 2]]) - 1 <= speck {
                    continue
                }
                if let head { line.insert(head, at: 0) }
                if let tail { line.append(tail) }
                lines.append(line)
            }
            return lines
        }

        private func step(from: Int, to: Int) -> CGPoint { CGPoint(x: to % width - from % width, y: to / width - from / width) }

        /// Goes on from `start` the straightest way there is, until there is none.
        private mutating func walk(from start: Int, along first: CGPoint?) -> [Int] {
            var path = [start]
            while true {
                let here = path[path.count - 1]
                let way = path.count > 1 ? step(from: path[max(0, path.count - 5)], to: here) : first
                let free = around.map { here + $0 }.filter { skeleton[$0] == 1 }
                func straight(_ at: Int) -> CGFloat {
                    let to = step(from: here, to: at)
                    guard let way else { return -abs(to.x) - abs(to.y) } // the nearest
                    return (way.x * to.x + way.y * to.y) / hypot(to.x, to.y)
                }
                guard let next = free.max(by: { straight($0) < straight($1) }) else { return path }
                skeleton[next] = 2
                // The corner of a stair beside both is part of this step, not a line of its own.
                for at in free where at != next && abs(step(from: at, to: next).x) + abs(step(from: at, to: next).y) == 1 {
                    if around.count(where: { skeleton[at + $0] == 1 }) == 0 { skeleton[at] = 2 }
                }
                path.append(next)
            }
        }

        /// The place of another line that this end touches, or of the start of a closed one.
        private func join(_ end: Int, beside own: some Sequence<Int>) -> Int? {
            let own = Set(own)
            return around.map { end + $0 }.first { skeleton[$0] == 2 && !own.contains($0) }
        }
    }
}
