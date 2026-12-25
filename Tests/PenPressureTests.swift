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

    /// A finger, and a pencil that tells no pressure: the pen's own line, as it was.
    @Test func aHandWithNoPressureKeepsThePensOwnLine() {
        #expect(PenPressure.shaped(stroke(Array(repeating: 1, count: 30)), pen: 1.3) == nil)
        #expect(PenPressure.shaped(stroke(Array(repeating: 0, count: 30)), pen: 1.3) == nil)
        // Written with the thinner pen that lies under the live line, it gets the pen's own width.
        for force in [CGFloat(0), 1] {
            let line = widths(PenPressure.shaped(stroke(Array(repeating: force, count: 30)), pen: 1.3, thin: true))
            #expect(line.count == 30 && line.allSatisfy { abs($0 - PenPressure.middle(1.3)) < 0.001 })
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

    /// Only the strokes that were written since get their widths, once; one that never came is not
    /// waited for when a later one is here, and one that may still come is.
    @Test func whatIsOwedGoesToItsOwnStrokes() throws {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func at(_ second: Double) -> PKStroke {
            let one = stroke(rising(from: 0.5, to: 2))
            return PKStroke(ink: one.ink, path: PKStrokePath(controlPoints: Array(one.path), creationDate: start.addingTimeInterval(second)))
        }
        func owed(_ second: Double) -> PenPressure.Owed {
            PenPressure.Owed(begun: start.addingTimeInterval(second - 0.1), lifted: start.addingTimeInterval(second + 0.5), pen: 2.7, thin: true)
        }
        // Lines at 0 and 3 are owed nothing, the one of 2 was given up, and the one of 5 is on its way.
        let ink = PKDrawing(strokes: [at(0), at(1), at(3), at(4)])
        let (new, left) = PenPressure.settle([owed(1), owed(2), owed(4), owed(5)], in: ink)
        let strokes = try #require(new).strokes
        #expect(strokes.map { widths($0) != widths(ink.strokes[0]) } == [false, true, false, true])
        #expect(widths(strokes[1]) == widths(PenPressure.shaped(at(1), pen: 2.7)))
        #expect(left.map(\.begun) == [owed(5).begun])
        #expect(PenPressure.settle([owed(1), owed(4)], in: PKDrawing(strokes: strokes)).drawing == nil)
        #expect(PenPressure.settle([owed(1)], in: PKDrawing()).left.count == 1)
    }

    /// The live line: a filled way as wide as asked, whole wherever it turns.
    @Test func theLiveLineIsAsWideAsTheInk() {
        let marks = (0...40).map { i in
            let angle = CGFloat(i) / 40 * 3 * .pi
            return (place: CGPoint(x: 200 + 40 * cos(angle), y: 200 + 40 * sin(angle)), width: CGFloat(4))
        }
        let way = PenPressure.outline(marks)
        for i in 0..<360 {
            let angle = CGFloat(i) * .pi / 180
            func at(_ r: CGFloat) -> CGPoint { CGPoint(x: 200 + r * cos(angle), y: 200 + r * sin(angle)) }
            #expect(way.contains(at(40)) && way.contains(at(38.6)) && way.contains(at(41.2)))
            #expect(!way.contains(at(42.4)) && !way.contains(at(37.2)))
        }
        #expect(PenPressure.outline([(CGPoint(x: 5, y: 5), 3)]).contains(CGPoint(x: 6, y: 5)))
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
