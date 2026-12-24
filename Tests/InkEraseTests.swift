#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// What an eraser leaves of ink and of figures.
struct InkEraseTests {
    static func stroke(_ places: [CGPoint], width: CGFloat = 3, ink: PKInk = PKInk(.pen, color: .black), at moment: Double = 1000) -> PKStroke {
        let way = Track.dense(places, spacing: 4)
        let points = way.enumerated().map { i, place in
            PKStrokePoint(location: place, timeOffset: Double(i) / 60, size: CGSize(width: width, height: width), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: moment)))
    }

    static let marker = PKInk(.marker, color: .yellow)
    static func line(_ y: CGFloat = 100, from: CGFloat = 0, to: CGFloat = 200, width: CGFloat = 3, ink: PKInk = PKInk(.pen, color: .black), at moment: Double = 1000) -> PKStroke {
        stroke([CGPoint(x: from, y: y), CGPoint(x: to, y: y)], width: width, ink: ink, at: moment)
    }
    /// An eraser that comes down across everything at `x`.
    static func across(_ x: CGFloat, width: CGFloat = 20) -> CGPath { Track.swath([CGPoint(x: x, y: 0), CGPoint(x: x, y: 300)], width: width) }

    @Test func aStrokeErasedInItsMiddleIsTwoStrokes() throws {
        let line = Self.line()
        let left = try #require(InkErase.cut(line, by: Self.across(100)))
        try #require(left.count == 2)
        for piece in left {
            #expect(piece.path.creationDate == line.path.creationDate && piece.ink.inkType == .pen)
            #expect(!InkPick.seen(of: piece) { abs($0.x - 100) < 9 })
        }
        #expect(InkPick.places(of: left[0]).allSatisfy { $0.x < 100 } && InkPick.places(of: left[1]).allSatisfy { $0.x > 100 })
        // A second pass over one half leaves the other alone.
        #expect(InkErase.cut(left[1], by: Self.across(50)) == nil)
        #expect(InkErase.cut(left[0], by: Self.across(50))?.count == 2)
    }

    @Test func whatIsNotTouchedStaysAndWhatIsCoveredGoes() throws {
        #expect(InkErase.cut(Self.line(), by: Self.across(400)) == nil)
        #expect(InkErase.cut(Self.line(), by: Track.swath([CGPoint(x: 0, y: 100), CGPoint(x: 200, y: 100)], width: 30))?.isEmpty == true)
        // Its edge alone: one stroke, thinner there.
        let wide = Self.line(width: 30)
        let left = try #require(InkErase.cut(wide, by: Track.swath([CGPoint(x: 90, y: 88), CGPoint(x: 110, y: 88)], width: 10)))
        #expect(left.count == 1 && left[0].mask != nil && InkChange.same(left[0], wide))
    }

    @Test func aStrokeThatWasMovedIsErasedWhereItLies() throws {
        var line = Self.line()
        line.transform = CGAffineTransform(translationX: 300, y: 40).rotated(by: .pi / 2)
        let left = try #require(InkErase.cut(line, by: Track.swath([CGPoint(x: 200, y: 140), CGPoint(x: 260, y: 140)], width: 20)))
        #expect(left.count == 2 && !left.contains { InkPick.seen(of: $0) { abs($0.y - 140) < 9 } })
    }

    @Test func aCleanCircleLeavesARing() throws {
        let circle = ShapeRecognizer.outline(of: .ellipse(CGRect(x: 60, y: 60, width: 80, height: 80), rotation: 0))
        let left = try #require(InkErase.cut(Self.line(), by: Track.swath(circle, width: 20)))
        #expect(left.count == 3)
        #expect(left.contains { InkPick.places(of: $0).allSatisfy { abs($0.x - 100) < 31 } })
    }

    @Test(arguments: [true, false]) func theMarkerGoesBeforeTheInkUnderIt(_ whole: Bool) {
        let strokes = [Self.line(width: 24, ink: Self.marker), Self.line(at: 1001), Self.line(250, at: 1002)]
        let first = InkErase.pass(Self.across(100), over: strokes, at: strokes.indices, whole: whole)
        #expect(first.own && first.pieces[0]?.count == (whole ? 0 : 2))
        // The line under it stays; the one with no marker on it does not.
        #expect(first.pieces[1] == nil && first.pieces[2]?.count == (whole ? 0 : 2))
        let next = InkErase.pass(Self.across(100), over: [strokes[1]], at: [0], whole: whole)
        #expect(!next.own && next.pieces[0]?.count == (whole ? 0 : 2))
    }

    /// A marker no wider than the line, a little below it.
    @Test(arguments: [true, false]) func inkHalfUnderTheMarkersEdgeStaysToo(_ whole: Bool) {
        let strokes = [Self.line(102, ink: Self.marker), Self.line(at: 1001)]
        let (pieces, own) = InkErase.pass(Self.across(100), over: strokes, at: strokes.indices, whole: whole)
        #expect(own && pieces[0]?.count == (whole ? 0 : 2) && pieces[1] == nil)
    }

    @Test func aLineOfDashesGoesAsOne() {
        let strokes = [Self.line(to: 40), Self.line(from: 60, to: 100), Self.line(from: 120, to: 160), Self.line(from: 120, to: 160, at: 1001)]
        let (pieces, own) = InkErase.pass(Self.across(20, width: 6), over: strokes, at: strokes.indices, whole: true)
        #expect(own && Set(pieces.keys) == [0, 1, 2] && pieces.values.allSatisfy(\.isEmpty))
        #expect(Set(InkErase.pass(Self.across(20, width: 6), over: strokes, at: strokes.indices, whole: false).pieces.keys) == [0])
    }

    @Test func thePiecesGoBackToTheStrokesTheyCameFrom() throws {
        let strokes = [Self.line(50), Self.line(at: 1001), Self.line(150, at: 1002)]
        let pieces = InkErase.pass(Self.across(100), over: strokes, at: [0, 2], whole: false).pieces
        let made = try #require(InkChange.recut(pieces, of: strokes).made(on: strokes))
        #expect(made.strokes.count == 5 && InkChange.same(made.strokes[2], strokes[1]))
        let back = try #require(made.back.made(on: made.strokes))
        #expect(InkErase.same(back.strokes, strokes))
    }

    // MARK: Going back and forth

    nonisolated static func zigzag(_ legs: Int, _ long: CGFloat = 80, _ apart: CGFloat = 5) -> [CGPoint] {
        (0...legs).map { CGPoint(x: $0 % 2 == 0 ? 100 : 100 + long, y: 100 + CGFloat($0) * apart) }
    }

    @Test func backAndForthIsAScribbleAndWritingIsNot() {
        #expect(Scribble.isOne(Self.zigzag(7)) && Scribble.isOne(Self.zigzag(12, 40, 2)))
        #expect(Scribble.isOne(Self.zigzag(9).map { CGPoint(x: $0.y, y: $0.x) }))
        for legs in 1...4 { #expect(!Scribble.isOne(Self.zigzag(legs))) } // a z, a w, a letter
        #expect(!Scribble.isOne(Self.zigzag(9, 10, 1))) // too small to be meant
        #expect(!Scribble.isOne([CGPoint(x: 0, y: 0), CGPoint(x: 400, y: 0)]))
        // A wave along the line, as in cursive writing.
        #expect(!Scribble.isOne((0...200).map { CGPoint(x: CGFloat($0) * 2, y: 100 + 15 * sin(CGFloat($0) / 5)) }))
        // Rounds, as when one marks a word.
        #expect(!Scribble.isOne((0...120).map { CGPoint(x: 100 + 40 * cos(CGFloat($0) / 10), y: 100 + 30 * sin(CGFloat($0) / 10)) }))
        // The same scribble on a page that is shown twice as large.
        #expect(Scribble.isOne(Self.zigzag(7, 20, 2), zoom: 2) && !Scribble.isOne(Self.zigzag(7, 20, 2), zoom: 1))
    }

    @Test func itTakesWhatItCoversByHalf() {
        let way = Self.zigzag(8)
        #expect(Scribble.covered(by: way, width: 12, places: InkPick.places(of: Self.line(120, from: 110, to: 170))))
        #expect(!Scribble.covered(by: way, width: 12, places: InkPick.places(of: Self.line(120, from: 150, to: 400))))
        #expect(!Scribble.covered(by: way, width: 12, places: []))
    }
}

/// A figure that an eraser of parts went over.
struct ShapeCutTests {
    private let frame = CGRect(x: 100, y: 100, width: 100, height: 60)
    private func rub(_ shape: ShapeBody, _ way: CGPoint..., width: CGFloat = 20) -> ShapeBody? { shape.erased(along: way, width: width, in: frame) }

    @Test func itIsOpenWhereTheEraserPassedAndStaysOneFigure() throws {
        let whole = ShapeBody(form: .rectangle)
        #expect(rub(whole, CGPoint(x: 150, y: 130)) == whole) // inside it, on nothing
        let cut = try #require(rub(whole, CGPoint(x: 150, y: 80), CGPoint(x: 150, y: 115)))
        #expect(!cut.touches(CGPoint(x: 150, y: 100), in: frame, slack: 2) && cut.touches(CGPoint(x: 110, y: 100), in: frame, slack: 2))
        // With the figure the open places move and grow.
        let large = CGRect(x: 0, y: 0, width: 200, height: 120)
        #expect(!cut.touches(CGPoint(x: 100, y: 0), in: large, slack: 2) && cut.touches(CGPoint(x: 20, y: 0), in: large, slack: 2))
        #expect(cut.touches(CGPoint(x: 150, y: 100), in: frame, slack: 2, inside: true))
    }

    @Test func aFigureWithNothingLeftIsGone() throws {
        let line = ShapeBody(form: .line)
        #expect(rub(line, CGPoint(x: 90, y: 90), CGPoint(x: 210, y: 170), width: 30) == nil)
        #expect(rub(line, CGPoint(x: 90, y: 90), CGPoint(x: 150, y: 130), width: 30) != nil)
        var filled = ShapeBody(form: .rectangle)
        filled.fill = [1, 0, 0, 1]
        let edges = [CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 100), CGPoint(x: 200, y: 160), CGPoint(x: 100, y: 160), CGPoint(x: 100, y: 100)]
        #expect(filled.erased(along: edges, width: 20, in: frame) != nil && ShapeBody(form: .rectangle).erased(along: edges, width: 20, in: frame) == nil)
    }

    @Test func theFileKeepsThePlacesAndAnOldFileHasNone() throws {
        let whole = ShapeBody(form: .ellipse)
        let old = try JSONEncoder().encode(whole)
        #expect(!String(decoding: old, as: UTF8.self).contains("cuts"))
        #expect(try JSONDecoder().decode(ShapeBody.self, from: old) == whole)
        let cut = try #require(rub(whole, CGPoint(x: 150, y: 80), CGPoint(x: 150, y: 115)))
        #expect(cut.cuts?.count == 1)
        #expect(try JSONDecoder().decode(ShapeBody.self, from: JSONEncoder().encode(cut)) == cut)
    }

    @Test func nothingIsDrawnWhereItIsOpen() throws {
        let cut = try #require(rub(ShapeBody(form: .rectangle), CGPoint(x: 150, y: 80), CGPoint(x: 150, y: 115)))
        for (shape, open) in [(ShapeBody(form: .rectangle), false), (cut, true)] {
            var pixels = [UInt8](repeating: 0, count: 300 * 300 * 4)
            let ctx = try #require(CGContext(data: &pixels, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 1200, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.translateBy(x: 0, y: 300)
            ctx.scaleBy(x: 1, y: -1)
            shape.draw(in: frame, ink: { _ in CGColor(gray: 0, alpha: 1) }, on: ctx)
            #expect((pixels[(100 * 300 + 150) * 4 + 3] == 0) == open)
            #expect(pixels[(100 * 300 + 115) * 4 + 3] > 0)
        }
    }
}
#endif
