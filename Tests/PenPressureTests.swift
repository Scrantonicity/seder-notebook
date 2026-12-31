import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#endif

/// The pen's line swells with the force of the hand: how wide it is at each of its points.
nonisolated struct PenPressureTests {
    /// A line of the thin pen as PencilKit leaves it, 120 points a second at 300 points a second.
    private func stroke(_ forces: [CGFloat], every step: CGFloat = 2.5) -> PKStroke {
        let points = forces.enumerated().map { i, force in
            PKStrokePoint(location: CGPoint(x: 100 + step * CGFloat(i), y: 100), timeOffset: Double(i) / 120, size: CGSize(width: 2.4, height: 2.4),
                          opacity: 1, force: force, azimuth: 0, altitude: 1)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_796_000_000)))
    }

    private func rising(from a: CGFloat, to b: CGFloat, _ count: Int = 60) -> [CGFloat] { (0..<count).map { a + (b - a) * CGFloat($0) / CGFloat(count - 1) } }

    /// The widths a stroke is drawn with.
    private func widths(_ stroke: PKStroke?) -> [CGFloat] { stroke.map { $0.path.map { PenPressure.width(ofSize: $0.size.width) } } ?? [] }

    @Test(arguments: [CGFloat(1.3), 2.7, 5.4]) func aFirmHandDrawsAboutTwoAndAHalfTimesALightOnes(pen: CGFloat) {
        let ratio = PenPressure.width(force: 2, pen: pen) / PenPressure.width(force: 0.5, pen: pen)
        #expect(ratio > 2.3 && ratio < 2.7)
    }

    /// The line is no heavier as a whole than the pen's own was: 1.15, 2.13 and 4.02 at a middle force.
    @Test(arguments: [(CGFloat(1.3), CGFloat(1.15)), (2.7, 2.13), (5.4, 4.02)]) func aMiddleHandDrawsThePensOwnWidth(pen: CGFloat, own: CGFloat) {
        #expect(abs(PenPressure.width(force: 1.1, pen: pen) - own) < 0.03 * own)
    }

    /// What a hand really does in a letter is less than from 0.5 to 2: it comes down with 0.7, presses 1.6 and leaves with
    /// 0.7, in a quarter of a second. The thick of the letter is twice as wide as its thin.
    @Test(arguments: [CGFloat(1.3), 2.7, 5.4]) func aLetterHasAThickAndAThin(pen: CGFloat) throws {
        let forces = (0...42).map { 0.7 + 0.9 * sin(.pi * min(1, max(0, CGFloat($0 - 6) / 30))) }
        let line = widths(PenPressure.shaped(stroke(forces), pen: pen)), middle = PenPressure.middle(pen)
        try #require(line.count == 43)
        #expect((line.max() ?? 0) / (line.min() ?? 1) > 2)
        #expect(zip(line, line.dropFirst()).allSatisfy { abs($0 - $1) < 0.12 * middle }) // and there is no step on the way
    }

    /// From its middle up the pen is the one that is liked, and it is nowhere heavier.
    @Test(arguments: [CGFloat(1.3), 2.7, 5.4]) func aHandThatPressesWritesAsItDid(pen: CGFloat) {
        for force in stride(from: CGFloat(0), through: 6, by: 0.05) {
            let was = PenPressure.middle(pen) * max(0.5, 1 + 0.625 * (min(force, 3) - 1.1)), now = PenPressure.width(force: force, pen: pen)
            #expect(force < 1.1 ? now < was + 0.001 : abs(now - was) < 0.001, "\(force): \(now), was \(was)")
        }
    }

    /// Whichever curve is chosen: no step on the way, never thinner under more force, PencilKit's width in the middle, and always seen.
    @Test(arguments: PenPressure.Curve.allCases) func everyCurveIsWhole(_ curve: PenPressure.Curve) {
        let all = stride(from: CGFloat(0), through: 6, by: 0.01).map { PenPressure.width(force: $0, pen: 1, by: curve) }, middle = PenPressure.middle(1)
        #expect(zip(all, all.dropFirst()).allSatisfy { $0 <= $1 && $1 - $0 < 0.011 * middle })
        #expect(all[0] >= 0.45 * middle && all[600] <= 2.2 * middle)
        #expect(abs(PenPressure.width(force: 1.1, pen: 1, by: curve) - middle) < 0.0001)
    }

    /// The stronger one has a thinner thin and a thicker thick than the new one, and the new one a thinner thin than the last.
    @Test func eachCurveIsStrongerThanTheOneBefore() {
        func part(_ force: CGFloat) -> [CGFloat] { PenPressure.Curve.allCases.map { PenPressure.width(force: force, pen: 1, by: $0) } }
        #expect(part(0.7)[0] > part(0.7)[1] && part(0.55)[1] > part(0.55)[2])
        #expect(part(2)[0] == part(2)[1] && part(2)[1] < part(2)[2])
    }

    /// The feel chosen in the settings writes the next line, and is still chosen the next time. With no choice, and with one
    /// that this build does not know, the balanced one writes.
    @Test func theChosenCurveWrites() throws {
        let name = "pen-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(PenPressure.Curve.chosen(in: defaults) == .balanced)
        for curve in PenPressure.Curve.allCases {
            defaults.set(curve.rawValue, forKey: PenPressure.Curve.key)
            #expect(PenPressure.Curve.chosen(in: try #require(UserDefaults(suiteName: name))) == curve)
            let hand: [PenPressure.Mark] = (0..<60).map { (CGPoint(x: 2 * CGFloat($0), y: 0), Double($0) / 60, $0 < 30 ? 0.55 : 2) }
            let line = try #require(PenPressure.widths(hand, pen: 1, by: curve))
            #expect(abs(line[29] - PenPressure.width(force: 0.55, pen: 1, by: curve)) < 0.01 && abs(line[59] - PenPressure.width(force: 2, pen: 1, by: curve)) < 0.01)
        }
        defaults.set("before", forKey: PenPressure.Curve.key)
        #expect(PenPressure.Curve.chosen(in: defaults) == .balanced)
    }

    /// What was chosen before the three had names is still the choice.
    @Test(arguments: [("last", PenPressure.Curve.calm), ("new", .balanced), ("strong", .bold)]) func aChoiceFromBeforeTheNamesIsKept(_ stored: String, _ curve: PenPressure.Curve) throws {
        let name = "pen-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(stored, forKey: PenPressure.Curve.key)
        #expect(PenPressure.Curve.chosen(in: defaults) == curve)
    }

    /// Nobody tells the pen of the choice: each line asks for it where the settings' row keeps it. Here that is a place of
    /// this test's own, so lines that other tests write at the same time are not changed.
    @Test func thePenAsksForTheChosenCurve() throws {
        #expect(PenPressure.Curve.settings === UserDefaults.standard)
        let name = "pen-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let hand: [PenPressure.Mark] = (0..<60).map { (CGPoint(x: 2 * CGFloat($0), y: 0), Double($0) / 60, $0 < 30 ? 0.55 : 2) }
        var seen: Set<CGFloat> = []
        for curve in PenPressure.Curve.allCases {
            defaults.set(curve.rawValue, forKey: PenPressure.Curve.key)
            let light = PenPressure.width(force: 0.55, pen: 5, by: curve), firm = PenPressure.width(force: 2, pen: 5, by: curve)
            seen.insert(light)
            PenPressure.Curve.$suite.withValue(name) {
                // While it is written, and once it lands.
                let spots = PenPressure.spots(hand, pen: 5, zoom: 1), landed = widths(PenPressure.shaped(stroke(hand.map { $0.force }), pen: 5))
                #expect(spots.contains { abs($0.width - light) < 0.01 } && abs((spots.last?.width ?? 0) - firm) < 0.01, "\(curve)")
                #expect(landed.contains { abs($0 - light) < 0.01 } && landed.contains { abs($0 - firm) < 0.01 }, "\(curve) \(landed)")
            }
        }
        #expect(seen.count == PenPressure.Curve.allCases.count)
    }

    // MARK: The end of a line

    /// A line of 30 points and then the way off the glass: 240 places a second, one point from each to the next.
    private func marks(_ off: [CGFloat], every step: CGFloat = 1) -> [PenPressure.Mark] {
        (Array(repeating: CGFloat(1), count: 31) + off).enumerated().map { i, force in
            (CGPoint(x: 0, y: i <= 30 ? CGFloat(i) : 30 + CGFloat(i - 30) * step), Double(i) / 240, force)
        }
    }

    @Test func theWayOffTheGlassIsNoWriting() {
        #expect(PenPressure.written(marks([]), zoom: 1) == 31)
        #expect(PenPressure.written(marks([0.7, 0.3, 0.1]), zoom: 1) == 32) // while the hand still presses it writes
        #expect(PenPressure.written(marks([0.7, 0.3, 0.1, 0]), lifted: true, zoom: 1) == 32)
        #expect(PenPressure.written(marks([1]), lifted: true, zoom: 1) == 31) // where it was found to be gone
        // What is longer, in points or in time, is a swing of the hand.
        #expect(PenPressure.written(marks([0.3, 0.2, 0.1], every: 4), zoom: 1) == 34)
        #expect(PenPressure.written(marks(Array(repeating: 0.3, count: 9), every: 0.5), zoom: 1) == 40)
        // A finger, or a pencil that tells no force, writes all of it.
        #expect(PenPressure.written(marks([1, 1, 1]), zoom: 1) == 34)
        #expect(PenPressure.written([], zoom: 1) == 0 && PenPressure.written(Array(marks([]).prefix(1)), lifted: true, zoom: 1) == 1)
    }

    @Test func aForceThatWasNeverToldFallsToNothingAtTheLift() {
        let line = marks([1, 1, 1]), forces = PenPressure.eased(line, unknown: 31, end: line[33].time + 1.0 / 240)
        #expect(forces.prefix(31).allSatisfy { $0 == 1 })
        #expect(zip(forces[31...], [0.75, 0.5, 0.25]).allSatisfy { abs($0 - $1) < 0.001 })
    }

    @Test func theWidthOnlyGrowsWithTheForceAndStaysWithinBounds() {
        let all = stride(from: CGFloat(0), through: 6, by: 0.1).map { PenPressure.width(force: $0, pen: 1.3) }
        #expect(zip(all, all.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(all.allSatisfy { $0 > 0.5 && $0 < 2.6 })
    }

    @Test func aRisingHandSwellsTheLineWithoutAStep() throws {
        let line = widths(PenPressure.shaped(stroke(rising(from: 0.5, to: 2)), pen: 1.3))
        try #require(line.count == 60)
        #expect(zip(line, line.dropFirst()).allSatisfy { $0 <= $1 && $1 - $0 < 0.05 })
        #expect(line[59] / line[0] > 2.2)
    }

    /// A light hand that presses at once: the line follows within a few points of the page, and has no edge.
    @Test func aJumpOfTheForceIsASwellAndNoStep() throws {
        let line = widths(PenPressure.shaped(stroke(Array(repeating: 0.5, count: 20) + Array(repeating: 2, count: 20)), pen: 1.3))
        try #require(line.count == 40)
        let steps = zip(line, line.dropFirst()).map { $1 - $0 }
        #expect((steps.max() ?? 1) < 0.3 * (line[39] - line[0]))
        #expect(line[19] == line[0] && line[30] - line[0] > 0.9 * (line[39] - line[0]))
    }

    @Test func aHandThatTremblesMakesNoBeads() throws {
        let line = widths(PenPressure.shaped(stroke((0..<60).map { 1 + ($0 % 2 == 0 ? 0.1 : -0.1) }), pen: 1.3)).dropFirst(10)
        #expect((line.max() ?? 2) < 1.05 * (line.min() ?? 1))
    }

    /// Everything but the sizes is as the hand left it, and doing it twice is doing it once.
    @Test func onlyTheWidthsChange() throws {
        let drawn = stroke(rising(from: 0.3, to: 1.4)), shaped = try #require(PenPressure.shaped(drawn, pen: 1.3))
        #expect(shaped.path.creationDate == drawn.path.creationDate && shaped.path.count == drawn.path.count && shaped.randomSeed == drawn.randomSeed)
        #expect(shaped.transform == drawn.transform && shaped.ink.inkType == drawn.ink.inkType)
        #expect(zip(shaped.path, drawn.path).allSatisfy { $0.location == $1.location && $0.force == $1.force && $0.timeOffset == $1.timeOffset })
        #expect(PenPressure.shaped(shaped, pen: 1.3) == nil)
    }

    /// A finger, and a pencil that tells no pressure: as wide as the pen all along, and only once.
    @Test func aHandWithNoPressureHasThePensOwnWidth() {
        for force in [CGFloat(0), 1] {
            let line = PenPressure.shaped(stroke(Array(repeating: force, count: 30)), pen: 1.3)
            #expect(widths(line).count == 30 && widths(line).allSatisfy { abs($0 - PenPressure.middle(1.3)) < 0.001 })
            #expect(line.flatMap { PenPressure.shaped($0, pen: 1.3) } == nil)
        }
    }

    /// The dot of a letter is made with a touch: it is never finer than the pen.
    @Test func aDotIsAsWideAsThePen() {
        let dot = widths(PenPressure.shaped(stroke([0.1, 0.2, 0.3, 0.2], every: 0.1), pen: 1.3))
        #expect(!dot.isEmpty && dot.allSatisfy { $0 >= PenPressure.middle(1.3) })
    }

    @Test func noForceEverMakesInkThatIsNotSeen() {
        for pen in [CGFloat(0.9), 1.3, 25] {
            #expect(widths(PenPressure.shaped(stroke([0, 0, 0.01, 0, 0, 0, 0, 0, 0]), pen: pen)).allSatisfy { $0 > 0.3 })
        }
    }

    private func marks(_ count: Int, every step: CGFloat, force: (Int) -> CGFloat) -> [PenPressure.Mark] {
        (0..<count).map { (CGPoint(x: 100 + step * CGFloat($0), y: 100 + 3 * sin(CGFloat($0) / 4)), Double($0) / 240, force($0)) }
    }

    /// A hand that rests or hardly moves adds nothing to the line but its end, which is where the pencil is.
    @Test func aRestingHandLeavesFewPoints() throws {
        let still = PenPressure.spots(marks(200, every: 0.001) { _ in 1 }.map { (CGPoint(x: $0.place.x, y: 100), $0.time, $0.force) }, pen: 1, zoom: 1)
        #expect(still.count == 2 && still[1].mark == 199)
        let line = PenPressure.spots(marks(200, every: 1) { 0.4 + CGFloat($0) / 100 }, pen: 1, zoom: 1)
        #expect(line.count > 150 && line.last?.mark == 199 && zip(line, line.dropFirst()).allSatisfy { $0.mark < $1.mark })
    }

    /// What lies further back than the last steps stays where it is as the line goes on, also when it is steadied.
    @Test(arguments: [Smoothing.off, .high]) func theBeginningOfTheLineStaysAsTheLineGoesOn(_ smoothing: Smoothing) {
        let all = marks(300, every: 1) { 0.5 + CGFloat($0 % 40) / 40 }
        var before = PenPressure.spots(Array(all.prefix(60)), pen: 1, zoom: 1, smoothing: smoothing)
        for count in 61...300 {
            let now = PenPressure.spots(Array(all.prefix(count)), pen: 1, zoom: 1, smoothing: smoothing)
            #expect(now.prefix(before.count - PenPressure.settled) == before.prefix(before.count - PenPressure.settled))
            before = now
        }
    }

    /// The live line: a filled way as wide as asked, whole wherever it turns.
    @Test func theLiveLineIsAsWideAsTheInk() {
        let marks = (0...40).map { i in
            let angle = CGFloat(i) / 40 * 3 * .pi
            return PenPressure.Spot(place: CGPoint(x: 200 + 40 * cos(angle), y: 200 + 40 * sin(angle)), width: 4, mark: i)
        }
        let way = PenPressure.outline(marks)
        for i in 0..<360 {
            let angle = CGFloat(i) * .pi / 180
            func at(_ r: CGFloat) -> CGPoint { CGPoint(x: 200 + r * cos(angle), y: 200 + r * sin(angle)) }
            #expect(way.contains(at(40)) && way.contains(at(38.6)) && way.contains(at(41.2)))
            #expect(!way.contains(at(42.4)) && !way.contains(at(37.2)))
        }
        #expect(PenPressure.outline([.init(place: CGPoint(x: 5, y: 5), width: 3, mark: 0)]).contains(CGPoint(x: 6, y: 5)))
    }

    #if canImport(UIKit)
    /// How wide the ink is drawn at `x`: all the ink of that column of the picture.
    private func seen(_ stroke: PKStroke, at x: CGFloat) throws -> CGFloat {
        let scale: CGFloat = 8, box = CGRect(x: x, y: 90, width: 1, height: 20)
        let image = try #require(PKDrawing(strokes: [stroke]).image(from: box, scale: scale).cgImage)
        let (w, h) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let context = try #require(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (0..<h).reduce(0) { $0 + CGFloat(pixels[($1 * w + w / 2) * 4 + 3]) / 255 } / scale
    }

    /// PencilKit draws the sizes it is given, also after the page was kept and read again.
    @Test func theInkIsDrawnAsWideAsAskedAndIsKeptSo() throws {
        let shaped = try #require(PenPressure.shaped(stroke(rising(from: 0.5, to: 2, 120)), pen: 2.7))
        let kept = try PKDrawing(data: PKDrawing(strokes: [shaped]).dataRepresentation()).strokes[0]
        for i in [20, 60, 100] {
            let asked = PenPressure.width(ofSize: shaped.path[i].size.width), x = shaped.path[i].location.x
            let (now, later) = (try seen(shaped, at: x), try seen(kept, at: x))
            print("MEASURE the pen's line at force \(shaped.path[i].force): asked \(asked), drawn \(now), read again \(later)")
            #expect(abs(now - asked) < 0.2 && abs(later - now) < 0.05)
        }
    }
    #endif
}
