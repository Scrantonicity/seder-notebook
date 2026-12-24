import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#endif

/// Strokes as a hand draws them, made by rule so that a test draws the same one every time.
nonisolated enum Hand {
    /// Points every 3 along the straight ways between `corners`.
    static func path(_ corners: [CGPoint]) -> [CGPoint] {
        var out: [CGPoint] = []
        for (a, b) in zip(corners, corners.dropFirst()) {
            let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 3))
            out += (0..<steps).map { CGPoint(x: a.x + (b.x - a.x) * CGFloat($0) / CGFloat(steps), y: a.y + (b.y - a.y) * CGFloat($0) / CGFloat(steps)) }
        }
        return out + [corners[corners.count - 1]]
    }

    /// Points along an ellipse about `centre`, from `start` on for `turns` of the way round.
    static func ellipse(_ centre: CGPoint, _ a: CGFloat, _ b: CGFloat, start: CGFloat = -1.2, turns: CGFloat = 1) -> [CGPoint] {
        let count = Int(abs(turns) * 120)
        return (0...count).map { i in
            let angle = start + 2 * .pi * turns * CGFloat(i) / CGFloat(count)
            return CGPoint(x: centre.x + a * cos(angle), y: centre.y + b * sin(angle))
        }
    }

    /// A rectangle drawn in one stroke with its corners cut round.
    static func rounded(_ rect: CGRect, radius r: CGFloat) -> [CGPoint] {
        func arc(_ cx: CGFloat, _ cy: CGFloat, from: CGFloat) -> [CGPoint] {
            (0...8).map { CGPoint(x: cx + r * cos(from + .pi / 2 * CGFloat($0) / 8), y: cy + r * sin(from + .pi / 2 * CGFloat($0) / 8)) }
        }
        let corners = arc(rect.maxX - r, rect.minY + r, from: -.pi / 2) + arc(rect.maxX - r, rect.maxY - r, from: 0)
            + arc(rect.minX + r, rect.maxY - r, from: .pi / 2) + arc(rect.minX + r, rect.minY + r, from: .pi)
        return path(corners + [corners[0]])
    }

    /// The path as an unsteady hand leaves it: every point pushed off by two slow waves and a
    /// little noise, `by` points at the most.
    static func wobbly(_ path: [CGPoint], by amplitude: CGFloat = 2.5, seed: UInt64 = 1) -> [CGPoint] {
        var state = seed &* 6364136223846793005 &+ 1442695040888963407
        func noise() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(state >> 33) / CGFloat(1 << 31) * 2 - 1
        }
        let (phase, other) = (noise() * .pi, noise() * .pi)
        var travelled: CGFloat = 0
        var before = path.first ?? .zero
        return path.map { point in
            travelled += hypot(point.x - before.x, point.y - before.y)
            before = point
            return CGPoint(x: point.x + amplitude * (0.6 * sin(travelled / 37 + phase) + 0.25 * sin(travelled / 11 + other) + 0.15 * noise()),
                           y: point.y + amplitude * (0.6 * cos(travelled / 29 + other) + 0.25 * sin(travelled / 13 + phase) + 0.15 * noise()))
        }
    }

    /// The path turned by `degrees` about `centre` and made `scale` times as large.
    static func placed(_ path: [CGPoint], turned degrees: CGFloat = 0, scale: CGFloat = 1, about centre: CGPoint = CGPoint(x: 300, y: 300)) -> [CGPoint] {
        let angle = degrees * .pi / 180
        return path.map { p in
            let (x, y) = ((p.x - centre.x) * scale, (p.y - centre.y) * scale)
            return CGPoint(x: centre.x + x * cos(angle) - y * sin(angle), y: centre.y + x * sin(angle) + y * cos(angle))
        }
    }
}

/// A stroke that is clearly a figure is recognised, turned and at any size. Anything else is
/// left alone, and writing above all: no letter or digit is ever taken for a figure.
@MainActor
struct ShapeTests {
    static let turns: [CGFloat] = [0, 17, 45, 90, 133, -60]
    static let scales: [CGFloat] = [0.5, 1, 2.5]
    let centre = CGPoint(x: 300, y: 300)

    private func near(_ a: CGPoint, _ b: CGPoint, _ within: CGFloat) -> Bool { hypot(a.x - b.x, a.y - b.y) <= within }
    private func degrees(_ radians: CGFloat) -> CGFloat { radians * 180 / .pi }
    /// How far two directions are apart when a figure looks the same every `period` degrees.
    private func apart(_ a: CGFloat, _ b: CGFloat, period: CGFloat) -> CGFloat {
        abs((a - b).remainder(dividingBy: period))
    }

    // MARK: Figures

    @Test func aStraightStrokeIsALine() throws {
        let (a, b) = (CGPoint(x: 200, y: 290), CGPoint(x: 400, y: 310))
        for turn in Self.turns {
            for scale in Self.scales {
                for seed in 1...3 {
                    let drawn = Hand.placed(Hand.wobbly(Hand.path([a, b]), by: 2, seed: UInt64(seed)), turned: turn, scale: scale)
                    guard case .line(let from, let to) = ShapeRecognizer.recognize(drawn) else {
                        Issue.record("no line at \(turn)° ×\(scale) seed \(seed)")
                        continue
                    }
                    #expect(near(from, Hand.placed([a], turned: turn, scale: scale)[0], 4 * scale))
                    #expect(near(to, Hand.placed([b], turned: turn, scale: scale)[0], 4 * scale))
                }
            }
        }
        // Two points are a line too, when they are far enough apart.
        #expect(ShapeRecognizer.recognize([a, b]) == .line(a, b))
    }

    @Test func aShaftWithAHeadIsAnArrow() throws {
        let (tail, tip) = (CGPoint(x: 200, y: 300), CGPoint(x: 400, y: 300))
        let (up, down) = (CGPoint(x: 366, y: 280), CGPoint(x: 366, y: 320))
        // The head as it is drawn in one stroke: out to a barb, back to the tip, out to the other;
        // or round the head and back to the tip.
        for corners in [[tail, tip, up, tip, down], [tail, tip, down, tip, up], [tail, tip, up, down, tip]] {
            for turn in Self.turns {
                for scale in Self.scales {
                    let drawn = Hand.placed(Hand.wobbly(Hand.path(corners), by: 2), turned: turn, scale: scale)
                    guard case .arrow(let from, let to) = ShapeRecognizer.recognize(drawn) else {
                        Issue.record("no arrow at \(turn)° ×\(scale)")
                        continue
                    }
                    #expect(near(from, Hand.placed([tail], turned: turn, scale: scale)[0], 5 * scale))
                    #expect(near(to, Hand.placed([tip], turned: turn, scale: scale)[0], 6 * scale))
                }
            }
        }
    }

    @Test func aClosedBoxIsARectangle() throws {
        let rect = CGRect(x: 190, y: 230, width: 220, height: 140)
        let corners = [CGPoint(x: 190, y: 230), CGPoint(x: 410, y: 230), CGPoint(x: 410, y: 370), CGPoint(x: 190, y: 370)]
        let ways: [[CGPoint]] = [
            Hand.path(corners + [CGPoint(x: 190, y: 238)]), // not quite closed
            Hand.path(corners + [corners[0], CGPoint(x: 230, y: 231)]), // on past the start
            Hand.path(Array(corners.reversed()) + [corners[3]]), // the other way round
            Hand.rounded(rect, radius: 22), // with its corners cut round: still a rectangle, not an ellipse
        ]
        for (way, path) in ways.enumerated() {
            for turn in Self.turns {
                for scale in Self.scales {
                    let drawn = Hand.placed(Hand.wobbly(path, seed: UInt64(way + 1)), turned: turn, scale: scale)
                    guard case .rectangle(let found, let rotation) = ShapeRecognizer.recognize(drawn) else {
                        Issue.record("no rectangle: way \(way) at \(turn)° ×\(scale): \(String(describing: ShapeRecognizer.recognize(drawn)))")
                        continue
                    }
                    #expect(near(CGPoint(x: found.midX, y: found.midY), centre, 6 * scale))
                    // The same rectangle is said upright or on its side; its long side stays its long side.
                    #expect(abs(max(found.width, found.height) - 220 * scale) < 14 * scale && abs(min(found.width, found.height) - 140 * scale) < 14 * scale)
                    let longSide = degrees(rotation) + (found.width >= found.height ? 0 : 90)
                    #expect(apart(longSide, turn, period: 180) < 6, "turned \(longSide)°, drawn at \(turn)°")
                    #expect(abs(rotation) <= .pi / 4 + 0.001)
                }
            }
        }
        // Drawn almost upright, it stands upright.
        guard case .rectangle(_, let rotation) = ShapeRecognizer.recognize(Hand.placed(Hand.wobbly(ways[0]), turned: 4)) else {
            Issue.record("no rectangle")
            return
        }
        #expect(rotation == 0)
    }

    @Test func aClosedRoundIsAnEllipse() throws {
        for (way, path) in [Hand.ellipse(centre, 110, 70, turns: 0.97), Hand.ellipse(centre, 110, 70, turns: 1.1), Hand.ellipse(centre, 110, 70, start: 2)].enumerated() {
            for turn in Self.turns {
                for scale in Self.scales {
                    let drawn = Hand.placed(Hand.wobbly(path, seed: UInt64(way + 4)), turned: turn, scale: scale)
                    guard case .ellipse(let found, let rotation) = ShapeRecognizer.recognize(drawn) else {
                        Issue.record("no ellipse: way \(way) at \(turn)° ×\(scale): \(String(describing: ShapeRecognizer.recognize(drawn)))")
                        continue
                    }
                    #expect(near(CGPoint(x: found.midX, y: found.midY), centre, 6 * scale))
                    #expect(abs(max(found.width, found.height) - 220 * scale) < 14 * scale && abs(min(found.width, found.height) - 140 * scale) < 14 * scale)
                    let longSide = degrees(rotation) + (found.width >= found.height ? 0 : 90)
                    #expect(apart(longSide, turn, period: 180) < 7, "turned \(longSide)°, drawn at \(turn)°")
                }
            }
        }
        // A round one is a circle, and a circle is not turned.
        for scale in Self.scales {
            guard case .ellipse(let found, let rotation) = ShapeRecognizer.recognize(Hand.placed(Hand.wobbly(Hand.ellipse(centre, 80, 76)), turned: 30, scale: scale)) else {
                Issue.record("no circle ×\(scale)")
                continue
            }
            #expect(found.width == found.height && rotation == 0)
            #expect(abs(found.width - 156 * scale) < 10 * scale)
        }
    }

    @Test func aClosedThreeCornersIsATriangle() throws {
        let corners = [CGPoint(x: 200, y: 380), CGPoint(x: 410, y: 360), CGPoint(x: 290, y: 210)]
        for (way, path) in [Hand.path(corners + [corners[0]]), Hand.path(corners + [CGPoint(x: 206, y: 372)]),
                            Hand.path([corners[2], corners[1], corners[0], corners[2], CGPoint(x: 300, y: 222)])].enumerated() {
            for turn in Self.turns {
                for scale in Self.scales {
                    let drawn = Hand.placed(Hand.wobbly(path, seed: UInt64(way + 7)), turned: turn, scale: scale)
                    guard case .triangle(let a, let b, let c) = ShapeRecognizer.recognize(drawn) else {
                        Issue.record("no triangle: way \(way) at \(turn)° ×\(scale): \(String(describing: ShapeRecognizer.recognize(drawn)))")
                        continue
                    }
                    // Each corner drawn is one of the three found.
                    for corner in Hand.placed(corners, turned: turn, scale: scale) {
                        #expect([a, b, c].contains { near($0, corner, 9 * scale) })
                    }
                }
            }
        }
    }

    /// Corners evenly round the middle, the first at the top; every second one `inner` from it, for a star.
    nonisolated static func ring(_ count: Int, radius: CGFloat = 100, inner: CGFloat? = nil) -> [CGPoint] {
        (0..<count).map { i in
            let (r, angle) = (i % 2 == 0 ? radius : inner ?? radius, CGFloat(i) * 2 * .pi / CGFloat(count) - .pi / 2)
            return CGPoint(x: 300 + r * cos(angle), y: 300 + r * sin(angle))
        }
    }

    /// Figures drawn by going from corner to corner.
    nonisolated static let cornered: [(name: String, corners: [CGPoint])] = [
        ("a diamond", [CGPoint(x: 300, y: 200), CGPoint(x: 370, y: 300), CGPoint(x: 300, y: 400), CGPoint(x: 230, y: 300)]),
        ("a wide diamond", [CGPoint(x: 300, y: 230), CGPoint(x: 420, y: 300), CGPoint(x: 300, y: 370), CGPoint(x: 180, y: 300)]),
        ("five sides", ring(5)), ("six sides", ring(6)), ("seven sides", ring(7)), ("eight sides", ring(8)),
        ("a star", ring(10, inner: 42)),
        ("a house", [CGPoint(x: 220, y: 380), CGPoint(x: 220, y: 280), CGPoint(x: 300, y: 200), CGPoint(x: 380, y: 280), CGPoint(x: 380, y: 380)]),
        ("a trapezoid", [CGPoint(x: 240, y: 230), CGPoint(x: 360, y: 230), CGPoint(x: 420, y: 370), CGPoint(x: 180, y: 370)]),
        ("an L", [CGPoint(x: 200, y: 200), CGPoint(x: 280, y: 200), CGPoint(x: 280, y: 320), CGPoint(x: 400, y: 320), CGPoint(x: 400, y: 400), CGPoint(x: 200, y: 400)]),
    ]

    @Test(arguments: ShapeTests.cornered) func straightSidesFromCornerToCornerAreThatFigure(name: String, corners: [CGPoint]) {
        for way in [corners, corners.reversed()] {
            for turn in Self.turns {
                for scale in Self.scales {
                    for seed in 1...3 {
                        let drawn = Hand.placed(Hand.wobbly(Hand.path(way + [way[0]]), seed: UInt64(seed)), turned: turn, scale: scale)
                        guard case .polygon(let found) = ShapeRecognizer.recognize(drawn), found.count == corners.count else {
                            Issue.record("\(name) at \(turn)° ×\(scale) seed \(seed): \(String(describing: ShapeRecognizer.recognize(drawn)))")
                            continue
                        }
                        for corner in Hand.placed(corners, turned: turn, scale: scale) {
                            #expect(found.contains { near($0, corner, 12 * scale) }, "\(name) at \(turn)° ×\(scale): a corner is off")
                        }
                    }
                }
            }
        }
    }

    @Test func aFigureThatIsNearlyEvenIsMadeEven() throws {
        // Drawn a little turned, it stands straight, and its sides are one length.
        for (corners, sides) in [(Self.ring(6), 6), (Self.ring(5), 5), (Self.ring(8), 8), (Self.cornered[0].corners, 4), (Self.ring(10, inner: 42), 10)] {
            let drawn = Hand.placed(Hand.wobbly(Hand.path(corners + [corners[0]])), turned: 4)
            guard case .polygon(let found) = try #require(ShapeRecognizer.recognize(drawn)) else { Issue.record("no polygon of \(sides)"); continue }
            let lengths = found.indices.map { i in hypot(found[i].x - found[(i + 1) % sides].x, found[i].y - found[(i + 1) % sides].y) }
            let (longest, shortest) = (try #require(lengths.max()), try #require(lengths.min()))
            #expect(longest - shortest < 0.01, "\(sides) sides")
            let top = try #require(found.min { $0.y < $1.y })
            #expect(abs(top.x - found.map(\.x).reduce(0, +) / CGFloat(sides)) < 0.01, "\(sides) sides: not upright")
        }
    }

    /// The star that is drawn without lifting: five strokes that cross. It comes back as the outline of one.
    @Test func aStarOfFiveCrossingStrokesIsAStar() {
        let tips = Self.ring(5)
        for turn in Self.turns {
            for scale in Self.scales {
                let drawn = Hand.placed(Hand.wobbly(Hand.path([0, 2, 4, 1, 3, 0].map { tips[$0] })), turned: turn, scale: scale)
                guard case .polygon(let found) = ShapeRecognizer.recognize(drawn), found.count == 10 else {
                    Issue.record("no star at \(turn)° ×\(scale): \(String(describing: ShapeRecognizer.recognize(drawn)))")
                    continue
                }
                for tip in Hand.placed(tips, turned: turn, scale: scale) { #expect(found.contains { near($0, tip, 12 * scale) }) }
            }
        }
    }

    @Test func oneEvenBendIsACurve() {
        for (way, path) in [Hand.ellipse(centre, 100, 100, start: 0, turns: 0.3), Hand.ellipse(centre, 300, 300, start: 1, turns: 0.1)].enumerated() {
            for turn in Self.turns {
                for scale in [1, 2.5] as [CGFloat] { // at half the size it is as long as a letter
                    for seed in 1...3 {
                        let drawn = Hand.placed(Hand.wobbly(path, by: 2, seed: UInt64(seed)), turned: turn, scale: scale)
                        guard case .curve(let from, _, let to) = ShapeRecognizer.recognize(drawn) else {
                            Issue.record("no curve: way \(way) at \(turn)° ×\(scale) seed \(seed): \(String(describing: ShapeRecognizer.recognize(drawn)))")
                            continue
                        }
                        #expect(near(from, drawn[0], 0.5) && near(to, drawn[drawn.count - 1], 0.5))
                    }
                }
            }
        }
    }

    // MARK: Writing

    /// Letters and digits that are written in one stroke, in a writing hand: 26 points high,
    /// on paper ruled every 32. Each is a list of the pen's way.
    static let writing: [String: [CGPoint]] = [
        // Samekh: round, closed at the top with the end running over the start.
        "ס": Hand.ellipse(CGPoint(x: 112, y: 113), 11, 12, start: -1.9, turns: 1.08),
        // Final mem: a box, begun at the top right, with a small tail where it closes.
        "ם": Hand.path([CGPoint(x: 122, y: 101), CGPoint(x: 101, y: 100), CGPoint(x: 100, y: 125), CGPoint(x: 123, y: 126),
                        CGPoint(x: 123, y: 102), CGPoint(x: 126, y: 99)]),
        // Zero: tall and narrow.
        "0": Hand.ellipse(CGPoint(x: 110, y: 113), 8, 13, start: -1.6, turns: 1.03),
        // One: a flag up to the top, then straight down.
        "1": Hand.path([CGPoint(x: 103, y: 108), CGPoint(x: 110, y: 100), CGPoint(x: 110, y: 126)]),
        // One as a bare stroke down.
        "1 bare": Hand.path([CGPoint(x: 110, y: 100), CGPoint(x: 111, y: 126)]),
        // Vav: a short hook at the top, then down.
        "ו": Hand.path([CGPoint(x: 105, y: 101), CGPoint(x: 110, y: 100), CGPoint(x: 111, y: 104), CGPoint(x: 110, y: 126)]),
        // Final nun: a long stroke down, below the line.
        "ן": Hand.path([CGPoint(x: 107, y: 100), CGPoint(x: 110, y: 101), CGPoint(x: 110, y: 138)]),
        // Six and nine: a loop with a stem.
        "6": Hand.path([CGPoint(x: 116, y: 100), CGPoint(x: 106, y: 110)]) + Hand.ellipse(CGPoint(x: 111, y: 119), 6, 7, start: 3.4, turns: 1),
        "9": Hand.ellipse(CGPoint(x: 111, y: 107), 6, 7, start: 0, turns: 1) + Hand.path([CGPoint(x: 117, y: 108), CGPoint(x: 115, y: 126)]),
        // Eight: two loops.
        "8": Hand.ellipse(CGPoint(x: 110, y: 106), 6, 6, start: 1.57, turns: 1) + Hand.ellipse(CGPoint(x: 110, y: 119), 7, 7, start: -1.57, turns: -1),
        // Two, seven, lamed, a tick: open, with corners.
        "2": Hand.ellipse(CGPoint(x: 110, y: 107), 7, 7, start: 3.3, turns: 0.55) + Hand.path([CGPoint(x: 113, y: 113), CGPoint(x: 102, y: 126), CGPoint(x: 119, y: 126)]),
        "7": Hand.path([CGPoint(x: 101, y: 101), CGPoint(x: 119, y: 100), CGPoint(x: 108, y: 126)]),
        "ל": Hand.path([CGPoint(x: 103, y: 88), CGPoint(x: 104, y: 104), CGPoint(x: 119, y: 104), CGPoint(x: 112, y: 126)]),
        "✓": Hand.path([CGPoint(x: 100, y: 116), CGPoint(x: 107, y: 126), CGPoint(x: 124, y: 100)]),
    ]

    @Test func noLetterOrDigitWrittenInOneStrokeIsAFigure() {
        // As written, half as large again (40 points high: large writing), and a little smaller; upright and leaning.
        for (name, strokes) in Self.writing {
            for scale in [0.8, 1, 1.5] as [CGFloat] {
                for lean in [0, -12, 10] as [CGFloat] {
                    for seed in 1...3 {
                        let drawn = Hand.placed(Hand.wobbly(strokes, by: 0.6, seed: UInt64(seed)), turned: lean, scale: scale, about: CGPoint(x: 110, y: 113))
                        let found = ShapeRecognizer.recognize(drawn)
                        #expect(found == nil, "\(name) ×\(scale) leaning \(lean)° was taken for \(String(describing: found))")
                    }
                }
            }
        }
    }

    /// The student writes at whatever zoom the canvas has: the same movement of the hand is
    /// larger on the page when the page is shown small, and smaller when it is shown large.
    @Test func writingIsWritingAtAnyZoom() {
        for (name, strokes) in Self.writing {
            // The page shown at 200%, in a narrow window (62%), in a narrower one, and in a third of the screen (42%).
            for onPage in [0.5, 1.6, 1.85, 2.4] as [CGFloat] {
                for lean in [0, -12, 10] as [CGFloat] {
                    for seed in 1...3 {
                        let drawn = Hand.placed(Hand.wobbly(strokes, by: 0.6, seed: UInt64(seed)), turned: lean, scale: onPage, about: CGPoint(x: 110, y: 113))
                        let found = ShapeRecognizer.recognize(drawn, zoom: 1 / onPage)
                        #expect(found == nil, "\(name) at zoom \(1 / onPage), leaning \(lean)°, was taken for \(String(describing: found))")
                        #expect(ShapeRecognizer.recognize(stroke(drawn), zoom: 1 / onPage) == nil, "\(name) as a stroke at zoom \(1 / onPage)")
                    }
                }
            }
        }
    }

    @Test func aFigureIsJudgedByItsSizeOnTheScreen() throws {
        // Zoomed in four times, a line of 100 on the screen is 25 on the page, and it is a line there.
        let (a, b) = (CGPoint(x: 300, y: 300), CGPoint(x: 325, y: 301))
        guard case .line(let from, let to) = ShapeRecognizer.recognize(Hand.path([a, b]), zoom: 4) else {
            Issue.record("no line at zoom 4")
            return
        }
        #expect(near(from, a, 0.5) && near(to, b, 0.5))
        #expect(ShapeRecognizer.recognize(Hand.path([a, b]), zoom: 1) == nil)
        // The page shown at half its size: 60 on the page is 30 under the hand, the length of a letter.
        #expect(ShapeRecognizer.recognize(Hand.path([a, CGPoint(x: 360, y: 300)]), zoom: 0.5) == nil)
        #expect(ShapeRecognizer.recognize(Hand.ellipse(centre, 40, 40), zoom: 0.5) == nil) // 126 around on the screen
        // A figure comes back where it lies on the page, at any zoom.
        let box = Hand.wobbly(Hand.path([CGPoint(x: 190, y: 230), CGPoint(x: 410, y: 230), CGPoint(x: 410, y: 370), CGPoint(x: 190, y: 370), CGPoint(x: 190, y: 238)]))
        for zoom in [0.42, 0.62, 1, 2.5, 8] as [CGFloat] {
            guard case .rectangle(let found, _) = ShapeRecognizer.recognize(box, zoom: zoom) else {
                Issue.record("no rectangle at zoom \(zoom)")
                continue
            }
            #expect(near(CGPoint(x: found.midX, y: found.midY), centre, 6))
            #expect(abs(found.width - 220) < 14 && abs(found.height - 140) < 14)
        }
        // A zoom that is no zoom recognises nothing.
        #expect(ShapeRecognizer.recognize(box, zoom: 0) == nil)
        #expect(ShapeRecognizer.recognize(box, zoom: .nan) == nil)
    }

    @Test func aShortStrokeIsNeverAFigure() {
        // Under 40 points of way, whatever it looks like: a dash, a dot, a tiny circle, a tiny box.
        #expect(ShapeRecognizer.recognize(Hand.path([CGPoint(x: 100, y: 100), CGPoint(x: 139, y: 100)])) == nil)
        #expect(ShapeRecognizer.recognize(Hand.path([CGPoint(x: 100, y: 100), CGPoint(x: 141, y: 100)])) != nil)
        #expect(ShapeRecognizer.recognize(Hand.ellipse(centre, 6, 6)) == nil)
        #expect(ShapeRecognizer.recognize(Hand.ellipse(centre, 22, 22)) == nil) // 138 around: still the size of a letter
        #expect(ShapeRecognizer.recognize(Hand.ellipse(centre, 26, 26)) != nil)
        #expect(ShapeRecognizer.recognize([]) == nil)
        #expect(ShapeRecognizer.recognize([centre]) == nil)
        #expect(ShapeRecognizer.recognize([centre, centre, centre]) == nil)
        #expect(ShapeRecognizer.recognize([centre, CGPoint(x: CGFloat.nan, y: 0), CGPoint(x: CGFloat.infinity, y: 9)]) == nil)
    }

    @Test func whatIsNotClearlyAFigureIsLeftAsDrawn() {
        let c = centre
        let notFigures: [String: [CGPoint]] = [
            "a C": Hand.ellipse(c, 80, 100, start: 0.6, turns: 0.75),
            "a U": Hand.path([CGPoint(x: 200, y: 200), CGPoint(x: 200, y: 380), CGPoint(x: 360, y: 380), CGPoint(x: 360, y: 200)]),
            "a corner": Hand.path([CGPoint(x: 200, y: 200), CGPoint(x: 200, y: 380), CGPoint(x: 380, y: 380)]),
            "a Z": Hand.path([CGPoint(x: 200, y: 200), CGPoint(x: 380, y: 200), CGPoint(x: 200, y: 380), CGPoint(x: 380, y: 380)]),
            "a tick": Hand.path([CGPoint(x: 200, y: 300), CGPoint(x: 250, y: 380), CGPoint(x: 400, y: 200)]),
            "a wave": (0...100).map { CGPoint(x: 200 + 2 * CGFloat($0), y: 300 + 14 * sin(CGFloat($0) / 8)) },
            "an underline gone over twice": Hand.path([CGPoint(x: 200, y: 300), CGPoint(x: 400, y: 302), CGPoint(x: 204, y: 305)]),
            "a scribble": Hand.path((0..<12).map { CGPoint(x: 200 + 15 * CGFloat($0), y: $0 % 2 == 0 ? 250 : 350) }),
            "a spiral": (0...200).map { i in
                let t = CGFloat(i) / 200
                return CGPoint(x: c.x + (20 + 80 * t) * cos(4 * .pi * t), y: c.y + (20 + 80 * t) * sin(4 * .pi * t))
            },
            "a figure of eight": Hand.ellipse(CGPoint(x: 300, y: 240), 50, 60, start: 1.57, turns: 1) + Hand.ellipse(CGPoint(x: 300, y: 360), 55, 60, start: -1.57, turns: -1),
            "a circle drawn twice over": Hand.ellipse(c, 80, 80, turns: 2),
            "a crescent": Hand.ellipse(c, 90, 90, start: -1.2, turns: 0.6) + Hand.ellipse(CGPoint(x: 330, y: 300), 70, 80, start: 1.1, turns: -0.4) + [Hand.ellipse(c, 90, 90, start: -1.2, turns: 0.6)[0]],
            "a shaft with one barb": Hand.path([CGPoint(x: 200, y: 300), CGPoint(x: 400, y: 300), CGPoint(x: 366, y: 280)]),
            "a shaft with a long tail back": Hand.path([CGPoint(x: 200, y: 300), CGPoint(x: 400, y: 300), CGPoint(x: 260, y: 240), CGPoint(x: 400, y: 300), CGPoint(x: 260, y: 360)]),
        ]
        for (name, path) in notFigures {
            for turn in [0, 30, 90] as [CGFloat] {
                let found = ShapeRecognizer.recognize(Hand.placed(Hand.wobbly(path), turned: turn))
                #expect(found == nil, "\(name) at \(turn)° was taken for \(String(describing: found))")
            }
        }
    }

    // MARK: The clean stroke

    /// A stroke through `points`, in `ink`.
    private func stroke(_ points: [CGPoint], ink: PKInk = PKInk(.pen, color: .blue), width: CGFloat = 4) -> PKStroke {
        _ = macTestHostHasBundleID
        let path = points.enumerated().map { i, p in
            PKStrokePoint(location: p, timeOffset: Double(i) / 100, size: CGSize(width: width, height: width), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: path, creationDate: Date(timeIntervalSince1970: 1_796_000_000)))
    }

    /// How far `p` is from the straight ways between `corners`.
    private func off(_ p: CGPoint, _ corners: [CGPoint]) -> CGFloat {
        zip(corners, corners.dropFirst()).map { a, b -> CGFloat in
            let (dx, dy) = (b.x - a.x, b.y - a.y)
            let t = min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / max(dx * dx + dy * dy, 0.0001)))
            return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
        }.min() ?? .infinity
    }

    @Test func theCleanStrokeRunsAlongTheFigureInTheSameInk() throws {
        let drawn = stroke(Hand.wobbly(Hand.path([CGPoint(x: 190, y: 230), CGPoint(x: 410, y: 230), CGPoint(x: 410, y: 370), CGPoint(x: 190, y: 370), CGPoint(x: 190, y: 232)])),
                           ink: PKInk(.marker, color: .red), width: 7)
        let figures: [RecognizedShape] = [
            .line(CGPoint(x: 100, y: 100), CGPoint(x: 400, y: 180)),
            .arrow(CGPoint(x: 100, y: 400), CGPoint(x: 380, y: 300)),
            .rectangle(CGRect(x: 190, y: 230, width: 220, height: 140), rotation: 0),
            .rectangle(CGRect(x: 190, y: 230, width: 220, height: 140), rotation: 0.5),
            .ellipse(CGRect(x: 190, y: 230, width: 220, height: 140), rotation: -0.4),
            .ellipse(CGRect(x: 220, y: 220, width: 160, height: 160), rotation: 0),
            .triangle(CGPoint(x: 200, y: 380), CGPoint(x: 410, y: 360), CGPoint(x: 290, y: 210)),
            .polygon(Self.ring(6)),
            .polygon(Self.ring(10, inner: 42)),
            .polygon([CGPoint(x: 220, y: 380), CGPoint(x: 220, y: 280), CGPoint(x: 300, y: 200), CGPoint(x: 380, y: 280), CGPoint(x: 380, y: 380)]),
            .curve(CGPoint(x: 200, y: 200), CGPoint(x: 320, y: 220), CGPoint(x: 400, y: 340)),
        ]
        for figure in figures {
            let clean = ShapeRecognizer.stroke(for: figure, like: drawn)
            #expect(clean.ink.inkType == .marker)
            #expect(clean.ink.color == drawn.ink.color)
            #expect(clean.transform == .identity)
            #expect(clean.path.creationDate == drawn.path.creationDate)
            #expect(clean.path.allSatisfy { $0.size == CGSize(width: 7, height: 7) })
            #expect(zip(clean.path, clean.path.dropFirst()).allSatisfy { $0.timeOffset <= $1.timeOffset })

            // What PencilKit shows of it lies on the figure's outline, and all of the outline is shown.
            let outline = ShapeRecognizer.outline(of: figure)
            let shown = ShapeRecognizer.points(of: clean)
            #expect(shown.count > 20)
            let strayed = shown.map { off($0, outline) }.max() ?? .infinity
            #expect(strayed < 1, "\(figure): \(strayed) off its outline")
            for corner in outline { #expect(shown.contains { hypot($0.x - corner.x, $0.y - corner.y) < 1.5 }, "\(figure): a corner is cut") }
            for point in Hand.path(outline) { #expect(shown.contains { hypot($0.x - point.x, $0.y - point.y) < 3 }, "\(figure): a gap") }

            // And it is the same figure when it is looked at again.
            let again = try #require(ShapeRecognizer.recognize(clean, zoom: 1), "\(figure)")
            switch (figure, again) {
            case (.line, .line), (.arrow, .arrow), (.rectangle, .rectangle), (.ellipse, .ellipse), (.triangle, .triangle), (.curve, .curve): break
            case (.polygon(let was), .polygon(let now)): #expect(was.count == now.count)
            default: Issue.record("\(figure) came back as \(again)")
            }
        }
    }

    @Test func aStrokeIsReadWhereItLiesOnTheCanvas() throws {
        // A stroke that was moved lies where its transform puts it, and the clean one is as wide as it looks.
        var moved = stroke(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 104)]), by: 1.5))
        moved.transform = CGAffineTransform(translationX: 50, y: 400).scaledBy(x: 2, y: 2)
        guard case .line(let a, let b) = try #require(ShapeRecognizer.recognize(moved, zoom: 1)) else {
            Issue.record("no line")
            return
        }
        #expect(near(a, CGPoint(x: 250, y: 600), 6) && near(b, CGPoint(x: 650, y: 608), 6))
        #expect(ShapeRecognizer.stroke(for: .line(a, b), like: moved).path.first?.size == CGSize(width: 8, height: 8))
        // Writing stays writing through the same door.
        #expect(ShapeRecognizer.recognize(stroke(Hand.wobbly(Self.writing["ס"] ?? [], by: 0.6)), zoom: 1) == nil)
    }

    #if canImport(UIKit)
    @Test func theCleanStrokeIsDrawnWholeWithItsCorners() throws {
        let drawn = stroke(Hand.path([CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)]), ink: PKInk(.pen, color: .black), width: 4)
        let rect = CGRect(x: 190, y: 230, width: 220, height: 140)
        let clean = ShapeRecognizer.stroke(for: .rectangle(rect, rotation: 0), like: drawn)
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = PKDrawing(strokes: [clean]).image(from: CGRect(x: 0, y: 0, width: 600, height: 600), scale: 1)
        }
        let pixels = try Pixels(image)
        func inked(_ x: CGFloat, _ y: CGFloat) -> Bool {
            // The picture is clear where there is no ink.
            let at = (Int(y) * pixels.width + Int(x)) * 4
            return pixels.bytes[at + 3] > 100
        }
        func near(_ x: CGFloat, _ y: CGFloat) -> Bool {
            (-2...2).contains { dx in (-2...2).contains { dy in inked(x + CGFloat(dx), y + CGFloat(dy)) } }
        }
        // Along every side, and at each corner.
        for t in stride(from: CGFloat(0), through: 1, by: 0.05) {
            #expect(near(rect.minX + t * rect.width, rect.minY) && near(rect.minX + t * rect.width, rect.maxY))
            #expect(near(rect.minX, rect.minY + t * rect.height) && near(rect.maxX, rect.minY + t * rect.height))
        }
        // Nothing inside it, and nothing away from it.
        #expect(!inked(300, 300) && !inked(210, 250) && !inked(100, 100) && !inked(500, 500) && !inked(180, 220))
    }
    #endif
}
