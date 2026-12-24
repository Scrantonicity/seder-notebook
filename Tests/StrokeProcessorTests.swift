import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension Hand {
    /// A stroke as the pencil leaves it: through `points`, pressed harder and softer, the
    /// pencil leaning this way and that, and faster in some places than in others. `speed` is
    /// in points a second.
    /// (Before the first one is made, `macTestHostHasBundleID` must have been read.)
    nonisolated static func stroke(_ points: [CGPoint], ink: PKInk.InkType = .pen, width: CGFloat = 2.7, seed: UInt64 = 1, speed: CGFloat = 300) -> PKStroke {
        var state = seed &* 6364136223846793005 &+ 1442695040888963407
        func noise() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(state >> 33) / CGFloat(1 << 31) * 2 - 1
        }
        var (travelled, time): (CGFloat, TimeInterval) = (0, 0)
        var before = points.first ?? .zero
        let path = points.map { point -> PKStrokePoint in
            let step = hypot(point.x - before.x, point.y - before.y)
            travelled += step
            time += TimeInterval(step / speed * (1 + 0.5 * noise()))
            before = point
            let force = 0.6 + 0.3 * sin(travelled / 20) + 0.1 * noise()
            let size = width * (0.8 + 0.4 * force)
            return PKStrokePoint(location: point, timeOffset: time, size: CGSize(width: size, height: size), opacity: 1, force: force,
                                 azimuth: 0.8 + 0.1 * noise(), altitude: 1 + 0.1 * noise())
        }
        return PKStroke(ink: PKInk(ink, color: .blue), path: PKStrokePath(controlPoints: path, creationDate: Date(timeIntervalSince1970: 1_796_000_000)))
    }
}

/// What is done to a stroke after the pencil lifts. Above all what is not done: nothing the
/// student writes is straightened or made a figure unless the pencil was held still at its end.
///
/// These are many strokes and none of them needs the screen, so they run beside the main actor
/// and leave it to the tests that time what the canvas does.
nonisolated struct StrokeProcessorTests {
    /// Two pages, one under the other, as the canvas lays them out.
    let pages = [CGRect(x: 0, y: 0, width: 768, height: 1086), CGRect(x: 0, y: 1110, width: 768, height: 1086)]
    let plain = ToolStyle()
    /// Every letter and digit, in a small careful hand.
    let letters: [String: [CGPoint]]
    /// Everything that is writing and no figure, whatever is done.
    let writing: [String: [CGPoint]]

    init() async {
        let hebrewAndDigits = await MainActor.run {
            _ = macTestHostHasBundleID
            return ShapeTests.writing
        }
        letters = hebrewAndDigits.merging(Self.latin) { a, _ in a }
        writing = letters.merging(["cursive": Self.cursive, "humps": Self.humps, "a large tick": Self.tick]) { a, _ in a }
    }

    // MARK: Things a student writes

    /// Latin letters that are one stroke, in the same hand as the Hebrew ones and the digits.
    static let latin: [String: [CGPoint]] = [
        "o": Hand.ellipse(CGPoint(x: 110, y: 118), 7, 8, start: -1.5, turns: 1.05),
        "c": Hand.ellipse(CGPoint(x: 110, y: 118), 7, 8, start: -0.7, turns: -0.75),
        "e": Hand.path([CGPoint(x: 103, y: 118), CGPoint(x: 117, y: 117)]) + Hand.ellipse(CGPoint(x: 110, y: 118), 7, 8, start: -0.1, turns: -0.85),
        "l": Hand.ellipse(CGPoint(x: 110, y: 112), 3, 14, start: 1.6, turns: -0.92),
        "s": Hand.ellipse(CGPoint(x: 110, y: 112), 6, 6, start: -0.3, turns: -0.6) + Hand.ellipse(CGPoint(x: 110, y: 123), 6, 5.5, start: -1.9, turns: 0.6),
        "n": Hand.path([CGPoint(x: 102, y: 110), CGPoint(x: 102, y: 126), CGPoint(x: 102, y: 114)]) + Hand.ellipse(CGPoint(x: 109, y: 116), 7, 6, start: .pi, turns: 0.5)
            + Hand.path([CGPoint(x: 116, y: 116), CGPoint(x: 116, y: 126)]),
        "v": Hand.path([CGPoint(x: 101, y: 110), CGPoint(x: 109, y: 126), CGPoint(x: 118, y: 109)]),
        "a": Hand.ellipse(CGPoint(x: 109, y: 118), 7, 8, start: -0.3, turns: -1) + Hand.path([CGPoint(x: 116, y: 112), CGPoint(x: 117, y: 126)]),
        "t": Hand.path([CGPoint(x: 110, y: 98), CGPoint(x: 110, y: 122), CGPoint(x: 114, y: 126), CGPoint(x: 119, y: 124)]),
    ]

    /// A word written without lifting, quickly: loops leaning along the line.
    static let cursive: [CGPoint] = (0...260).map { i in
        let t = CGFloat(i)
        return CGPoint(x: 100 + 0.75 * t + 9 * sin(t / 6), y: 116 + 11 * cos(t / 6) - (i % 90 < 20 ? 9 : 0))
    }
    /// The same, as humps: mmm.
    static let humps: [CGPoint] = (0...200).map { i in CGPoint(x: 100 + CGFloat(i), y: 126 - 12 * abs(sin(CGFloat(i) / 9))) }

    /// Things a student draws while writing that are, to the eye, a line or a figure.
    static let marks: [String: [CGPoint]] = [
        "an underline": Hand.path([CGPoint(x: 100, y: 130), CGPoint(x: 220, y: 132)]),
        "a strike-through": Hand.path([CGPoint(x: 100, y: 116), CGPoint(x: 190, y: 113)]),
        "a circled word": Hand.ellipse(CGPoint(x: 160, y: 116), 62, 19, start: -2, turns: 1.04),
    ]

    /// A large tick beside an answer.
    static let tick = Hand.path([CGPoint(x: 100, y: 140), CGPoint(x: 118, y: 165), CGPoint(x: 160, y: 100)])

    static var inks: [PKInk.InkType] { [.pen, .fountainPen, .pencil, .marker] }

    private func near(_ a: CGPoint, _ b: CGPoint, _ within: CGFloat) -> Bool { hypot(a.x - b.x, a.y - b.y) <= within }

    /// How far `p` is from the straight way from `a` to `b`.
    private func off(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let (dx, dy) = (b.x - a.x, b.y - a.y)
        let t = min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / max(dx * dx + dy * dy, 0.0001)))
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    /// How far the points of one stroke are from the same points of another, at the most:
    /// along what PencilKit shows of them, and where they lie on the canvas.
    private func furthest(_ a: PKStroke, _ b: PKStroke) -> CGFloat {
        let (one, other) = (Array(a.path.interpolatedPoints(by: .parametricStep(0.25))), Array(b.path.interpolatedPoints(by: .parametricStep(0.25))))
        guard one.count == other.count else { return .infinity }
        return zip(one, other).map { p, q in
            let (p, q) = (p.location.applying(a.transform), q.location.applying(b.transform))
            return hypot(p.x - q.x, p.y - q.y)
        }.max() ?? 0
    }

    /// How much a stroke shakes: the turns between its points, summed.
    private func roughness(_ stroke: PKStroke) -> CGFloat {
        let points = stroke.path.map(\.location)
        return zip(zip(points, points.dropFirst()), points.dropFirst(2)).reduce(0) { sum, three in
            let ((a, b), c) = three
            return sum + hypot(a.x - 2 * b.x + c.x, a.y - 2 * b.y + c.y)
        }
    }

    // MARK: Must not

    @Test func withoutAHoldNothingIsEverStraightenedOrMadeAFigure() {
        // Every letter and mark, in every ink, however large the page is shown, lifted at once
        // or after a rest shorter than the hold: the stroke is left exactly as drawn.
        for (name, points) in writing.merging(Self.marks, uniquingKeysWith: { a, _ in a }) {
            for ink in Self.inks {
                for zoom in [0.42, 1, 2.5] as [CGFloat] {
                    let onPage = Hand.placed(Hand.wobbly(points, by: 0.6), scale: 1 / zoom, about: CGPoint(x: 110, y: 113))
                    let stroke = Hand.stroke(onPage, ink: ink, width: ink == .marker ? 20 : 2.7, speed: name == "cursive" ? 1500 : 300)
                    for rested in [0, 0.2, 0.59] {
                        #expect(StrokeProcessor.process(stroke, style: plain, rested: rested, hold: 0.6, zoom: zoom, pages: pages) == nil,
                                "\(name) in \(ink.rawValue) at zoom \(zoom), rested \(rested)")
                    }
                    // And with the hold turned off, however long the pencil rests.
                    #expect(StrokeProcessor.process(stroke, style: plain, rested: 5, hold: nil, zoom: zoom, pages: pages) == nil, "\(name), hold off")
                }
            }
        }
    }

    @Test func withAHoldWritingIsStillWriting() {
        // The pencil rests at the end of a letter while the student thinks. It is still a letter.
        for (name, points) in writing {
            for zoom in [0.42, 0.62, 1, 2.5] as [CGFloat] {
                for seed in 1...3 {
                    let onPage = Hand.placed(Hand.wobbly(points, by: 0.6, seed: UInt64(seed)), scale: 1 / zoom, about: CGPoint(x: 110, y: 113))
                    for ink in Self.inks {
                        let stroke = Hand.stroke(onPage, ink: ink, seed: UInt64(seed))
                        #expect(StrokeProcessor.process(stroke, style: plain, rested: 0.8, hold: 0.6, zoom: zoom, pages: pages) == nil,
                                "\(name) in \(ink.rawValue) at zoom \(zoom), held")
                    }
                }
            }
        }
    }

    @Test func aPenThatSteadiesNeverStraightens() throws {
        // A pen the student set to steady a little (as it comes, a pen does not steady at all).
        // Whatever is written with it stays what it was: the same points, none of them moved
        // by more than half a point on the screen.
        var pen = ToolKind.ballPen.defaultStyle
        #expect(pen.smoothing == .off)
        pen.smoothing = .low
        for (name, points) in writing.merging(Self.marks, uniquingKeysWith: { a, _ in a }) {
            for zoom in [0.42, 1, 2.5] as [CGFloat] {
                let onPage = Hand.placed(Hand.wobbly(points, by: 0.6), scale: 1 / zoom, about: CGPoint(x: 110, y: 113))
                let stroke = Hand.stroke(onPage)
                guard let result = StrokeProcessor.process(stroke, style: pen, rested: 0, hold: 0.6, zoom: zoom, pages: pages) else { continue }
                let steadied = try #require(result.count == 1 ? result.first : nil, "\(name): \(result.count) strokes")
                #expect(steadied.path.count == stroke.path.count, "\(name)")
                #expect(furthest(steadied, stroke) * zoom <= 0.5 + 0.001, "\(name) at zoom \(zoom) moved \(furthest(steadied, stroke) * zoom) on the screen")
            }
        }
    }

    // MARK: Hold to straighten

    @Test func aLineHeldAtItsEndIsStraightened() throws {
        let (a, b) = (CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 322))
        let stroke = Hand.stroke(Hand.wobbly(Hand.path([a, b]), by: 2), width: 4)
        // Lifted at once it is as drawn; held for the time, it is straight.
        #expect(StrokeProcessor.process(stroke, style: plain, rested: 0.599, hold: 0.6, zoom: 1, pages: pages) == nil)
        let result = try #require(StrokeProcessor.process(stroke, style: plain, rested: 0.6, hold: 0.6, zoom: 1, pages: pages))
        #expect(result.count == 1)
        let line = try #require(result.first)
        let shown = ShapeRecognizer.points(of: line)
        let drawn = ShapeRecognizer.points(of: stroke)
        #expect(near(shown[0], drawn[0], 0.5) && near(shown[shown.count - 1], drawn[drawn.count - 1], 0.5)) // from where it began to where it ended
        #expect(shown.allSatisfy { off($0, drawn[0], drawn[drawn.count - 1]) < 0.5 })
        #expect(drawn.contains { off($0, drawn[0], drawn[drawn.count - 1]) > 1 }) // which the drawn one was not
        // In the ink it was drawn in, its colour, and as wide as it was at its middle.
        #expect(line.ink.inkType == .pen && line.ink.color == stroke.ink.color)
        #expect(line.path.allSatisfy { $0.size == stroke.path[stroke.path.count / 2].size })
        #expect(line.path.creationDate == stroke.path.creationDate)

        // The time to hold is the student's: from three tenths of a second to a whole one.
        #expect(StrokeProcessor.process(stroke, style: plain, rested: 0.35, hold: 0.3, zoom: 1, pages: pages) != nil)
        #expect(StrokeProcessor.process(stroke, style: plain, rested: 0.9, hold: 1, zoom: 1, pages: pages) == nil)
        #expect(StrokeProcessor.process(stroke, style: plain, rested: 60, hold: nil, zoom: 1, pages: pages) == nil)
    }

    @Test func aFigureHeldAtItsEndIsMadeClean() throws {
        let box = Hand.wobbly(Hand.path([CGPoint(x: 190, y: 230), CGPoint(x: 410, y: 230), CGPoint(x: 410, y: 370), CGPoint(x: 190, y: 370), CGPoint(x: 190, y: 238)]))
        let figures: [String: [CGPoint]] = [
            "a box": box,
            "a round": Hand.wobbly(Hand.ellipse(CGPoint(x: 300, y: 300), 110, 70, turns: 1.05)),
            "a triangle": Hand.wobbly(Hand.path([CGPoint(x: 200, y: 380), CGPoint(x: 410, y: 360), CGPoint(x: 290, y: 210), CGPoint(x: 204, y: 374)])),
            "an arrow": Hand.wobbly(Hand.path([CGPoint(x: 200, y: 300), CGPoint(x: 400, y: 300), CGPoint(x: 366, y: 280), CGPoint(x: 400, y: 300), CGPoint(x: 366, y: 320)]), by: 2),
            "an underline": Hand.wobbly(Self.marks["an underline"] ?? [], by: 1),
            "a circled word": Hand.wobbly(Self.marks["a circled word"] ?? [], by: 1),
        ]
        for (name, points) in figures {
            for ink in [PKInk.InkType.pen, .marker] {
                let stroke = Hand.stroke(points, ink: ink, width: 4)
                #expect(StrokeProcessor.process(stroke, style: plain, rested: 0.1, hold: 0.6, zoom: 1, pages: pages) == nil, "\(name), not held")
                let result = try #require(StrokeProcessor.process(stroke, style: plain, rested: 0.7, hold: 0.6, zoom: 1, pages: pages), "\(name) in \(ink.rawValue)")
                #expect(result.count == 1)
                let clean = try #require(result.first)
                #expect(clean.ink.inkType == ink && clean.ink.color == stroke.ink.color)
                #expect(clean.path.first?.size == stroke.path[stroke.path.count / 2].size)
                // It is the figure the recogniser saw, where it was drawn.
                let shape = try #require(ShapeRecognizer.recognize(stroke, zoom: 1))
                #expect(ShapeRecognizer.recognize(clean, zoom: 1) != nil)
                let outline = Hand.path(ShapeRecognizer.outline(of: shape))
                #expect(ShapeRecognizer.points(of: clean).allSatisfy { p in outline.contains { near($0, p, 3) } }, "\(name)")
                #expect(clean.renderBounds.insetBy(dx: -12, dy: -12).contains(stroke.renderBounds), "\(name)")
            }
        }
    }

    @Test func whatIsSmallUnderTheHandIsNeverAFigureHoweverLongItIsHeld() {
        func line(_ length: CGFloat) -> PKStroke { Hand.stroke(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 100 + length, y: 301)])) }
        func held(_ stroke: PKStroke, zoom: CGFloat) -> [PKStroke]? {
            StrokeProcessor.process(stroke, style: plain, rested: 2, hold: 0.6, zoom: zoom, pages: pages)
        }
        // Under 40 points of the screen: a dash, a minus, the bar of a letter.
        #expect(held(line(39), zoom: 1) == nil)
        #expect(held(line(44), zoom: 1) != nil)
        // The same on the page is longer under the hand when zoomed in, and shorter when zoomed out.
        #expect(held(line(22), zoom: 2) != nil)
        #expect(held(line(70), zoom: 0.5) == nil)
        #expect(held(line(90), zoom: 0.5) != nil)
        // A small circle is the size of a letter.
        #expect(held(Hand.stroke(Hand.ellipse(CGPoint(x: 300, y: 300), 20, 20, turns: 1.03)), zoom: 1) == nil)
        #expect(held(Hand.stroke(Hand.ellipse(CGPoint(x: 300, y: 300), 20, 20, turns: 1.03)), zoom: 2) != nil)
        // No zoom, no figure.
        #expect(held(line(200), zoom: 0) == nil && held(line(200), zoom: .nan) == nil && held(line(200), zoom: -1) == nil)
    }

    @Test func aHeldStrokeIsLeftAloneWhereACleanOneWouldDoHarm() throws {
        let points = Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 322)]), by: 2)
        func held(_ stroke: PKStroke, on pages: [CGRect]) -> [PKStroke]? {
            StrokeProcessor.process(stroke, style: plain, rested: 1, hold: 0.6, zoom: 1, pages: pages)
        }
        #expect(held(Hand.stroke(points), on: pages) != nil)
        // In every ink the tools write with, and it stays that ink.
        for ink in [PKInk.InkType.pencil, .fountainPen, .marker, .monoline] {
            #expect(held(Hand.stroke(points, ink: ink), on: pages)?.first?.ink.inkType == ink, "\(ink)")
        }
        #expect(StrokeProcessor.snapped(Hand.stroke(points, ink: .crayon), zoom: 1, pages: pages) == nil)
        // A stroke the eraser has cut is not one stroke any more.
        var cut = Hand.stroke(points)
        cut.mask = EraserMask.rectangle(CGRect(x: 0, y: 0, width: 200, height: 600))
        #expect(held(cut, on: pages) == nil)
        // A stroke that runs from one page to the next belongs to neither as a figure.
        let across = Hand.stroke(Hand.path([CGPoint(x: 300, y: 1000), CGPoint(x: 304, y: 1180)]))
        #expect(held(across, on: pages) == nil)
        #expect(held(across, on: [CGRect(x: 0, y: 0, width: 768, height: 2196)]) != nil) // on one tall page it is a line
        // In the gap between the pages, and with no pages told, nothing is a figure.
        #expect(held(Hand.stroke(Hand.path([CGPoint(x: 100, y: 1098), CGPoint(x: 300, y: 1099)])), on: pages) == nil)
        #expect(held(Hand.stroke(points), on: []) == nil)
        // A round drawn over the edge of the page.
        let atEdge = Hand.stroke(Hand.wobbly(Hand.ellipse(CGPoint(x: 720, y: 300), 66, 60, turns: 1.04)))
        #expect(held(atEdge, on: pages) == nil)
        #expect(held(atEdge, on: [CGRect(x: 0, y: 0, width: 900, height: 1086)]) != nil)
    }

    // MARK: The highlighter

    @Test func aHighlighterThatIsAlwaysStraightDrawsTheLineBetweenItsEnds() throws {
        var straight = ToolKind.highlighter.defaultStyle
        straight.alwaysStraight = true
        straight.smoothing = .off
        // Over a line of text, a little uphill: level, half way between its ends.
        let over = Hand.stroke(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 306)]), by: 3), ink: .marker, width: 20)
        let result = try #require(StrokeProcessor.process(over, style: straight, rested: 0, hold: 0.6, zoom: 1, pages: pages))
        #expect(result.count == 1)
        let line = try #require(result.first)
        let (drawn, shown) = (ShapeRecognizer.points(of: over), ShapeRecognizer.points(of: line))
        let level = (drawn[0].y + drawn[drawn.count - 1].y) / 2
        #expect(shown.allSatisfy { abs($0.y - level) < 0.01 })
        #expect(abs(shown[0].x - drawn[0].x) < 0.01 && abs(shown[shown.count - 1].x - drawn[drawn.count - 1].x) < 0.5)
        #expect(line.ink.inkType == .marker && line.ink.color == over.ink.color)
        #expect(line.path.first?.size == over.path[over.path.count / 2].size)
        // With the switch off the same stroke is as drawn.
        var free = straight
        free.alwaysStraight = false
        #expect(StrokeProcessor.process(over, style: free, rested: 0, hold: 0.6, zoom: 1, pages: pages) == nil)

        // Downhill by more than a few degrees, and straight up: straight, between the ends as they are.
        for end in [CGPoint(x: 380, y: 400), CGPoint(x: 104, y: 520), CGPoint(x: 400, y: 345)] {
            let drawn = Hand.stroke(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), end]), by: 3), ink: .marker, width: 20)
            let line = try #require(StrokeProcessor.straightened(drawn, pages: pages))
            let (from, to) = (try #require(ShapeRecognizer.points(of: drawn).first), try #require(ShapeRecognizer.points(of: drawn).last))
            let shown = ShapeRecognizer.points(of: line)
            #expect(near(shown[0], from, 0.01) && near(shown[shown.count - 1], to, 0.5))
            #expect(shown.allSatisfy { off($0, from, to) < 0.5 })
        }
        // Within the few degrees, either way, it is level.
        for rise in [-24, 24] as [CGFloat] {
            let drawn = Hand.stroke(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 300 + rise)]), ink: .marker, width: 20)
            let shown = ShapeRecognizer.points(of: try #require(StrokeProcessor.straightened(drawn, pages: pages)))
            #expect(shown.allSatisfy { abs($0.y - (300 + rise / 2)) < 0.01 })
        }
    }

    @Test func alwaysStraightIsTheHighlightersAlone() {
        var straight = ToolKind.highlighter.defaultStyle
        straight.alwaysStraight = true
        straight.smoothing = .off
        let points = Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 306)]), by: 3)
        // Whatever a style says, a pen's stroke is not a highlighter's.
        for ink in [PKInk.InkType.pen, .pencil, .fountainPen] {
            #expect(StrokeProcessor.process(Hand.stroke(points, ink: ink), style: straight, rested: 0, hold: 0.6, zoom: 1, pages: pages) == nil)
        }
        // Colouring an area in, back and forth: left as it was coloured.
        let filled = Hand.stroke(Hand.path((0..<8).map { CGPoint(x: $0 % 2 == 0 ? 100 : 300, y: 300 + 14 * CGFloat($0)) }), ink: .marker, width: 20)
        #expect(StrokeProcessor.process(filled, style: straight, rested: 0, hold: 0.6, zoom: 1, pages: pages) == nil)
        // A ring round a word, and a dab.
        let ring = Hand.stroke(Self.marks["a circled word"] ?? [], ink: .marker, width: 20)
        #expect(StrokeProcessor.process(ring, style: straight, rested: 0, hold: 0.6, zoom: 1, pages: pages) == nil)
        let dab = Hand.stroke([CGPoint(x: 100, y: 300)], ink: .marker, width: 20)
        #expect(StrokeProcessor.process(dab, style: straight, rested: 0, hold: 0.6, zoom: 1, pages: pages) == nil)
        // From one page on to the next: as drawn.
        let across = Hand.stroke(Hand.path([CGPoint(x: 300, y: 1000), CGPoint(x: 304, y: 1180)]), ink: .marker, width: 20)
        #expect(StrokeProcessor.process(across, style: straight, rested: 0, hold: 0.6, zoom: 1, pages: pages) == nil)
        // Every letter written with a highlighter that is always straight becomes a short
        // line: that is what the switch says. With it off, none does (the tests above).
    }

    // MARK: Smoothing

    @Test func smoothingSteadiesAStrokeWithinItsLimitAndKeepsThePencilsHand() throws {
        // A line and a curve from a shaking hand.
        let shaky = [Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 340)]), by: 6, seed: 3),
                     Hand.wobbly(Hand.ellipse(CGPoint(x: 300, y: 500), 120, 80, turns: 0.8), by: 6, seed: 5)]
        for points in shaky {
            let stroke = Hand.stroke(points, ink: .fountainPen, width: 4, seed: 9)
            #expect(StrokeProcessor.smoothed(stroke, level: .off, zoom: 1) == nil)
            var before = roughness(stroke)
            for level in [Smoothing.low, .medium, .high] {
                let steadied = try #require(StrokeProcessor.smoothed(stroke, level: level, zoom: 1), "\(level)")
                // No point further than the level's limit from where it was drawn.
                #expect(furthest(steadied, stroke) <= StrokeProcessor.limit(level) + 0.001, "\(level): \(furthest(steadied, stroke))")
                #expect(zip(steadied.path, stroke.path).allSatisfy { near($0.location, $1.location, StrokeProcessor.limit(level) + 0.001) })
                // Steadier than the level before.
                #expect(roughness(steadied) < before, "\(level)")
                before = roughness(steadied)
                // It begins and ends where it did, and every point keeps its pressure, tilt and time.
                #expect(steadied.path.count == stroke.path.count)
                #expect(steadied.path.first?.location == stroke.path.first?.location && steadied.path.last?.location == stroke.path.last?.location)
                for (now, was) in zip(steadied.path, stroke.path) {
                    #expect(now.force == was.force && now.size == was.size && now.opacity == was.opacity)
                    // PencilKit keeps an angle to about a thousandth of a turn.
                    #expect(abs(now.azimuth - was.azimuth) < 0.001 && abs(now.altitude - was.altitude) < 0.001 && now.timeOffset == was.timeOffset)
                    #expect(now.secondaryScale == was.secondaryScale)
                }
                #expect(steadied.ink.inkType == .fountainPen && steadied.ink.color == stroke.ink.color)
                #expect(steadied.transform == stroke.transform && steadied.randomSeed == stroke.randomSeed)
                #expect(steadied.path.creationDate == stroke.path.creationDate)
            }
        }
        #expect(StrokeProcessor.limit(.off) == 0 && StrokeProcessor.limit(.low) == 0.5)
        #expect(StrokeProcessor.limit(.low) < StrokeProcessor.limit(.medium) && StrokeProcessor.limit(.medium) < StrokeProcessor.limit(.high))
    }

    @Test func lowSmoothingLeavesCarefulSmallWritingAsItLooks() throws {
        // A small careful hand, 26 points high and smaller. Whatever low smoothing does to it
        // is under half a point of the screen, at any zoom.
        func length(_ stroke: PKStroke) -> CGFloat {
            let points = stroke.path.interpolatedPoints(by: .parametricStep(0.1)).map(\.location)
            return zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        }
        for (name, points) in letters {
            for scale in [0.6, 1] as [CGFloat] {
                for zoom in [0.62, 1, 2] as [CGFloat] {
                    let onPage = Hand.placed(Hand.wobbly(points, by: 0.3), scale: scale / zoom, about: CGPoint(x: 110, y: 113))
                    let stroke = Hand.stroke(onPage)
                    guard let steadied = StrokeProcessor.smoothed(stroke, level: .low, zoom: zoom) else { continue }
                    #expect(furthest(steadied, stroke) * zoom <= 0.5 + 0.001, "\(name) ×\(scale) at zoom \(zoom): \(furthest(steadied, stroke) * zoom)")
                    // As long as it was, within a twentieth: nothing is rounded off or pulled straight. The most
                    // is lost where the pen turns back on its own line (the stem of an n, 16 points high: half
                    // a point at the tip, there and back).
                    #expect(abs(length(steadied) / length(stroke) - 1) < 0.05, "\(name) ×\(scale) at zoom \(zoom): \(length(steadied) / length(stroke))")
                }
            }
        }
        // Medium and high stay within theirs on the same writing.
        for (name, points) in letters {
            let stroke = Hand.stroke(Hand.wobbly(points, by: 0.3))
            for level in [Smoothing.medium, .high] {
                guard let steadied = StrokeProcessor.smoothed(stroke, level: level, zoom: 1) else { continue }
                #expect(furthest(steadied, stroke) <= StrokeProcessor.limit(level) + 0.001, "\(name) \(level)")
            }
        }
    }

    @Test func smoothingMeasuresOnTheScreen() throws {
        let points = Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 340)]), by: 6, seed: 3)
        let stroke = Hand.stroke(points)
        // Zoomed in four times, a point of the page is four on the screen: a quarter of the way.
        let zoomed = try #require(StrokeProcessor.smoothed(stroke, level: .high, zoom: 4))
        #expect(furthest(zoomed, stroke) <= 1.001)
        // A stroke that was made twice as large moves no further on the canvas for that.
        var large = stroke
        large.transform = CGAffineTransform(scaleX: 2, y: 2)
        let steadied = try #require(StrokeProcessor.smoothed(large, level: .medium, zoom: 1))
        #expect(furthest(steadied, large) <= 1.501 && steadied.transform == large.transform)
        // What is steady already is left as drawn, and so is what has no middle to steady.
        #expect(StrokeProcessor.smoothed(Hand.stroke(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 340)])), level: .high, zoom: 1) == nil)
        #expect(StrokeProcessor.smoothed(Hand.stroke([CGPoint(x: 100, y: 300), CGPoint(x: 140, y: 300)]), level: .high, zoom: 1) == nil)
        #expect(StrokeProcessor.smoothed(Hand.stroke([CGPoint(x: 100, y: 300)]), level: .high, zoom: 1) == nil)
        #expect(StrokeProcessor.smoothed(stroke, level: .high, zoom: 0) == nil)
        var cut = stroke
        cut.mask = EraserMask.rectangle(CGRect(x: 0, y: 0, width: 200, height: 600))
        #expect(StrokeProcessor.smoothed(cut, level: .high, zoom: 1) == nil)
        // A held line is straightened, not steadied; lifted at once it is steadied, not straightened.
        var pen = plain
        pen.smoothing = .medium
        let held = try #require(StrokeProcessor.process(Hand.stroke(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 340)]), by: 2)),
                                                        style: pen, rested: 1, hold: 0.6, zoom: 1, pages: pages))
        #expect(held.first?.path.count == 6) // a line is its two ends, each three times
        let lifted = try #require(StrokeProcessor.process(stroke, style: pen, rested: 0, hold: 0.6, zoom: 1, pages: pages))
        #expect(lifted.count == 1 && lifted.first?.path.count == stroke.path.count)
    }

    // MARK: Dashes and dots

    /// Where a dash begins and ends, and how long it is along itself.
    private func span(_ dash: PKStroke) -> (from: CGPoint, to: CGPoint, length: CGFloat) {
        let points = dash.path.map(\.location)
        return (points[0], points[points.count - 1], zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) })
    }

    @Test func aDashedStrokeIsEvenDashesFromItsStartToItsEnd() throws {
        let (a, b) = (CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 300))
        let stroke = Hand.stroke(Hand.path([a, b]), ink: .pen, width: 3)
        let width = stroke.path[stroke.path.count / 2].size.width
        #expect(StrokeProcessor.dashed(stroke, line: .solid) == nil)
        let dashes = try #require(StrokeProcessor.dashed(stroke, line: .dashed))
        // A dash and a gap of three widths each: 300 points hold about seventeen of them.
        #expect(abs(CGFloat(dashes.count) - (300 + 3 * width) / (6 * width)) <= 0.5)
        let spans = dashes.map(span)
        #expect(near(spans[0].from, a, 0.3) && near(spans[spans.count - 1].to, b, 0.3)) // a whole dash at each end
        // All alike, near three widths long, the gaps between them alike too.
        let lengths = spans.map(\.length)
        #expect(lengths.allSatisfy { abs($0 - lengths[0]) < 0.1 })
        #expect(abs(lengths[0] / (3 * width) - 1) < 0.2)
        let gaps = zip(spans, spans.dropFirst()).map { hypot($1.from.x - $0.to.x, $1.from.y - $0.to.y) }
        #expect(gaps.allSatisfy { abs($0 - gaps[0]) < 0.1 && $0 > width }) // ink does not touch ink across a gap
        // The same ink, and the hand's pressure and time where each dash lies.
        for dash in dashes {
            #expect(dash.ink.inkType == .pen && dash.ink.color == stroke.ink.color && dash.transform == stroke.transform)
            #expect(dash.randomSeed == stroke.randomSeed && dash.path.creationDate == stroke.path.creationDate)
            #expect(dash.path.allSatisfy { abs($0.location.y - 300) < 0.01 && $0.size.width > 0.7 * width && $0.size.width < 1.4 * width })
        }
        let times = dashes.flatMap { $0.path.map(\.timeOffset) }
        #expect(zip(times, times.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(times[0] == stroke.path.first?.timeOffset && abs(times[times.count - 1] - (stroke.path.last?.timeOffset ?? 0)) < 0.01)

        // Twice as wide, dashes twice as long: half as many.
        let wide = try #require(StrokeProcessor.dashed(Hand.stroke(Hand.path([a, b]), ink: .pen, width: 6), line: .dashed))
        #expect(abs(CGFloat(wide.count) - CGFloat(dashes.count) / 2) <= 1)
        #expect(abs(span(wide[0]).length / lengths[0] - 2) < 0.4)
    }

    @Test func theFirstAndTheLastDashAreNeverStubs() throws {
        // Whatever the length, a stroke is a whole stroke or begins and ends with a dash like the rest.
        for length in stride(from: CGFloat(4), through: 400, by: 3.7) {
            let stroke = Hand.stroke(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 100 + length, y: 300 + length / 5)]), width: 3)
            let width = stroke.path[stroke.path.count / 2].size.width
            guard let dashes = StrokeProcessor.dashed(stroke, line: .dashed) else {
                // Two dashes and the gap between them are nine widths, and squeeze into six.
                #expect(length * 1.02 < 6 * width + 0.5, "\(length) is long enough for two dashes")
                continue
            }
            #expect(dashes.count >= 2)
            let lengths = dashes.map { span($0).length }
            let (first, last) = (lengths[0], lengths[lengths.count - 1])
            #expect(first >= 0.5 * 3 * width && last >= 0.5 * 3 * width, "\(length): \(first), \(last)")
            #expect(abs(first - last) < 0.1 && lengths.allSatisfy { abs($0 - first) < 0.1 }, "\(length)")
            let whole = span(stroke)
            #expect(near(span(dashes[0]).from, whole.from, 0.3) && near(span(dashes[dashes.count - 1]).to, whole.to, 0.3), "\(length)")
        }
    }

    @Test func aDottedStrokeIsEvenDotsFromItsStartToItsEnd() throws {
        let (a, b) = (CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 300))
        let stroke = Hand.stroke(Hand.path([a, b]), width: 3)
        let width = stroke.path[stroke.path.count / 2].size.width
        let dots = try #require(StrokeProcessor.dashed(stroke, line: .dotted))
        #expect(dots.allSatisfy { $0.path.count == 1 && $0.ink.inkType == .pen }) // a dot is one touch of the pen
        let places = dots.compactMap { $0.path.first?.location }
        #expect(near(places[0], a, 0.3) && near(places[places.count - 1], b, 0.3))
        let steps = zip(places, places.dropFirst()).map { $1.x - $0.x }
        #expect(steps.allSatisfy { abs($0 - steps[0]) < 0.1 })
        #expect(abs(steps[0] / (2.5 * width) - 1) < 0.2 && steps[0] > width)
        // Too short for two dots, or for two dashes: left as drawn.
        let short = Hand.stroke(Hand.path([a, CGPoint(x: 103, y: 300)]), width: 3)
        #expect(StrokeProcessor.dashed(short, line: .dotted) == nil && StrokeProcessor.dashed(short, line: .dashed) == nil)
        #expect(StrokeProcessor.dashed(Hand.stroke([a], width: 3), line: .dotted) == nil)
        var cut = stroke
        cut.mask = EraserMask.rectangle(CGRect(x: 0, y: 0, width: 200, height: 600))
        #expect(StrokeProcessor.dashed(cut, line: .dashed) == nil)
    }

    @Test func dashesFollowTheStrokeRoundItsTurns() throws {
        // A curve, moved and made larger after it was drawn: the dashes lie on it where it lies.
        var stroke = Hand.stroke(Hand.ellipse(CGPoint(x: 150, y: 150), 60, 40, turns: 0.8), ink: .marker, width: 5)
        stroke.transform = CGAffineTransform(translationX: 40, y: 300).scaledBy(x: 1.5, y: 1.5)
        let whole = ShapeRecognizer.points(of: stroke)
        for line in [LineStyle.dashed, .dotted] {
            let pieces = try #require(StrokeProcessor.dashed(stroke, line: line))
            #expect(pieces.count > 4)
            for piece in pieces {
                #expect(piece.transform == stroke.transform && piece.ink.inkType == .marker)
                for point in piece.path.map({ $0.location.applying(piece.transform) }) {
                    #expect(whole.contains { near($0, point, 2.5) }, "\(line): a piece off the stroke")
                }
            }
            // And all of the stroke is walked: something lies near both of its ends.
            let ends = pieces.flatMap { $0.path.map { $0.location.applying(stroke.transform) } }
            #expect(near(ends[0], whole[0], 1) && near(ends[ends.count - 1], whole[whole.count - 1], 3))
        }
    }

    @Test func aStrokeIsMadeCleanFirstAndDashedAfter() throws {
        var dashedPen = plain
        dashedPen.line = .dashed
        let points = Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 400, y: 330)]), by: 2)
        let stroke = Hand.stroke(points, width: 3)
        // Lifted at once: dashes along the line as the hand drew it.
        let free = try #require(StrokeProcessor.process(stroke, style: dashedPen, rested: 0, hold: 0.6, zoom: 1, pages: pages))
        let drawn = ShapeRecognizer.points(of: stroke)
        #expect(free.count > 8)
        #expect(free.allSatisfy { dash in dash.path.allSatisfy { p in drawn.contains { near($0, p.location, 1.5) } } })
        #expect(free.contains { dash in dash.path.contains { off($0.location, drawn[0], drawn[drawn.count - 1]) > 1 } })
        // Held: dashes along the straight line.
        let held = try #require(StrokeProcessor.process(stroke, style: dashedPen, rested: 1, hold: 0.6, zoom: 1, pages: pages))
        #expect(held.count > 8)
        #expect(held.allSatisfy { dash in dash.path.allSatisfy { off($0.location, drawn[0], drawn[drawn.count - 1]) < 0.5 } })
        // A dotted, steadied pen: dots, on the steadied line.
        var dotted = ToolKind.ballPen.defaultStyle
        dotted.line = .dotted
        let dots = try #require(StrokeProcessor.process(stroke, style: dotted, rested: 0, hold: 0.6, zoom: 1, pages: pages))
        #expect(dots.count > 20 && dots.allSatisfy { $0.path.count == 1 })
        // A letter written with a dashed pen is too short to dash at this width, or is dashed along itself; never a figure.
        for (name, letter) in letters {
            let written = Hand.stroke(Hand.wobbly(letter, by: 0.6), width: 3)
            guard let pieces = StrokeProcessor.process(written, style: dashedPen, rested: 0, hold: 0.6, zoom: 1, pages: pages) else { continue }
            let shown = ShapeRecognizer.points(of: written)
            #expect(pieces.allSatisfy { piece in piece.path.allSatisfy { p in shown.contains { near($0, p.location, 1.5) } } }, "\(name)")
        }
    }

    // MARK: Resting

    @Test func thePencilRestsWhileItStaysWithinTwoPoints() {
        var rest = Rest()
        #expect(rest.rested(until: 10) == 0) // nothing was drawn
        // A stroke across, then still for seven tenths of a second, the hand trembling a little.
        for i in 0...20 { rest.moved(to: CGPoint(x: 100 + 10 * CGFloat(i), y: 300), at: 1 + 0.01 * Double(i)) }
        for i in 1...70 { rest.moved(to: CGPoint(x: 300 + 0.8 * sin(CGFloat(i)), y: 300 + 0.8 * cos(CGFloat(i) * 1.3)), at: 1.2 + 0.01 * Double(i)) }
        #expect(abs(rest.rested(until: 1.9) - 0.7) < 0.011)
        #expect(rest.rested(until: 5) == 0) // the next stroke starts anew

        // Lifted in passing: no rest to speak of.
        for i in 0...20 { rest.moved(to: CGPoint(x: 100 + 10 * CGFloat(i), y: 300), at: 1 + 0.01 * Double(i)) }
        #expect(rest.rested(until: 1.21) < 0.02)

        // Still, then a move of more than two points: the rest begins again from there.
        rest.moved(to: CGPoint(x: 100, y: 100), at: 0)
        rest.moved(to: CGPoint(x: 101.9, y: 100), at: 0.5)
        rest.moved(to: CGPoint(x: 102.5, y: 100), at: 0.6)
        #expect(abs(rest.rested(until: 0.9) - 0.3) < 0.0001)
        // Creeping on slowly is moving: every step is small, the way is not.
        for i in 0...100 { rest.moved(to: CGPoint(x: 100 + 0.3 * CGFloat(i), y: 100), at: 0.01 * Double(i)) }
        #expect(rest.rested(until: 1) < 0.08)
        // A pencil that only touched and stayed.
        rest.moved(to: CGPoint(x: 5, y: 5), at: 2)
        #expect(rest.rested(until: 3) == 1)
        #expect(Rest.slack == 2)
    }

    // MARK: Drawn

    #if canImport(UIKit)
    @MainActor @Test func dashesAndDotsAreInkWithPaperBetween() throws {
        let stroke = Hand.stroke(Hand.path([CGPoint(x: 50, y: 100), CGPoint(x: 350, y: 100)]), width: 4)
        for line in [LineStyle.dashed, .dotted] {
            let pieces = try #require(StrokeProcessor.dashed(stroke, line: line))
            var image = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                image = PKDrawing(strokes: pieces).image(from: CGRect(x: 0, y: 0, width: 400, height: 200), scale: 2)
            }
            let pixels = try Pixels(image)
            func inked(_ x: CGFloat, _ y: CGFloat) -> Bool { pixels.bytes[(Int(y * 2) * pixels.width + Int(x * 2)) * 4 + 3] > 100 }
            // Along the stroke the ink comes and goes once for every piece.
            var runs = 0
            var on = false
            for x in stride(from: CGFloat(40), through: 360, by: 0.5) {
                if inked(x, 100), !on { runs += 1 }
                on = inked(x, 100)
            }
            #expect(runs == pieces.count, "\(line): \(runs) runs of ink for \(pieces.count) pieces")
            #expect(inked(51, 100) && inked(349, 100) && !inked(200, 60))
        }
    }
    #endif
}

/// A mask for a stroke, as the eraser leaves one. (The path type is UIKit's on an iPad and
/// AppKit's where the local tests run.)
nonisolated enum EraserMask {
    #if canImport(UIKit)
    static func rectangle(_ rect: CGRect) -> UIBezierPath { UIBezierPath(rect: rect) }
    #else
    static func rectangle(_ rect: CGRect) -> NSBezierPath { NSBezierPath(rect: rect) }
    #endif
}
