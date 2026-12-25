import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook

struct PageSelectionTests {
    private static let page = CGSize(width: 768, height: 1024)

    private static func stroke(_ points: [CGPoint], at seconds: TimeInterval = 0, width: CGFloat = 2) -> PKStroke {
        let points = points.enumerated().map {
            PKStrokePoint(location: $1, timeOffset: Double($0) / 60, size: CGSize(width: width, height: width), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: seconds)))
    }

    private static func line(_ a: CGPoint, _ b: CGPoint, at seconds: TimeInterval = 0) -> PKStroke {
        stroke((0...20).map { CGPoint(x: a.x + (b.x - a.x) * CGFloat($0) / 20, y: a.y + (b.y - a.y) * CGFloat($0) / 20) }, at: seconds)
    }

    private static func square(_ box: CGRect) -> [CGPoint] {
        [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
    }

    private static func near(_ a: CGPoint, _ b: CGPoint, _ slack: CGFloat = 0.01) -> Bool { hypot(a.x - b.x, a.y - b.y) < slack }

    // MARK: Choosing

    @Test func aStrokeIsTakenAlsoByItsTipAlone() {
        let strokes = [Self.line(CGPoint(x: 10, y: 10), CGPoint(x: 40, y: 10)), // inside
                       Self.line(CGPoint(x: 90, y: 50), CGPoint(x: 300, y: 50)), // its first tenth
                       Self.line(CGPoint(x: 110, y: 10), CGPoint(x: 300, y: 300)), // its box, not itself
                       Self.line(CGPoint(x: 500, y: 500), CGPoint(x: 600, y: 600))]
        #expect(InkPick.touched(by: Self.square(CGRect(x: 0, y: 0, width: 100, height: 100)), in: strokes) == [0, 1])
    }

    @Test func aLoopThatCrossesItselfHoldsBothItsRounds() {
        let eight = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 100), CGPoint(x: 100, y: 0), CGPoint(x: 0, y: 100)]
        let strokes = [Self.line(CGPoint(x: 10, y: 45), CGPoint(x: 20, y: 55)), Self.line(CGPoint(x: 180, y: 45), CGPoint(x: 190, y: 55)),
                       Self.line(CGPoint(x: 98, y: 2), CGPoint(x: 102, y: 2))]
        #expect(InkPick.touched(by: eight, in: strokes).prefix(2) == [0, 1])
    }

    @Test func aStrokeThatWasMovedIsTakenWhereItIs() {
        var moved = Self.line(CGPoint(x: 10, y: 10), CGPoint(x: 40, y: 10))
        moved.transform = CGAffineTransform(translationX: 300, y: 0)
        #expect(InkPick.touched(by: Self.square(CGRect(x: 0, y: 0, width: 100, height: 100)), in: [moved]).isEmpty)
        #expect(InkPick.stroke(at: CGPoint(x: 325, y: 13), reach: 8, in: [moved]) == 0)
        #expect(InkPick.stroke(at: CGPoint(x: 325, y: 40), reach: 8, in: [moved]) == nil)
    }

    /// A stroke that touches a place is never passed over there, however it was drawn; and what
    /// is written pages away is told without its outline.
    @Test func aStrokeIsPassedOverOnlyWhereItIsNot() {
        var moved = Self.line(CGPoint(x: 10, y: 10), CGPoint(x: 40, y: 10))
        moved.transform = CGAffineTransform(rotationAngle: .pi / 2).concatenating(CGAffineTransform(translationX: 300, y: 7000))
        let round = Self.stroke((0...40).map { at in
            let turn = CGFloat(at) * .pi / 20
            return CGPoint(x: 400 + 300 * sin(turn), y: 5000 - 2400 * cos(turn))
        })
        let strokes = [Self.line(CGPoint(x: 10, y: 10), CGPoint(x: 40, y: 10)), Self.line(CGPoint(x: 90, y: 100), CGPoint(x: 90, y: 6000)),
                       Self.stroke([CGPoint(x: 50, y: 4000)]), round, moved]
        for y in stride(from: CGFloat(-500), to: 9000, by: 50) {
            let box = CGRect(x: 0, y: y, width: 768, height: 60)
            for stroke in strokes where stroke.renderBounds.intersects(box) { #expect(InkPick.near(stroke, box)) }
        }
        #expect(!InkPick.near(strokes[0], CGRect(x: 0, y: 3000, width: 768, height: 60)) && !InkPick.near(moved, CGRect(x: 0, y: 0, width: 768, height: 60)))
    }

    /// An eraser, a lasso and a pencil that hovers ask which stroke lies under them. In a drawing
    /// that was just put together no stroke has its outline yet, and only those near by make theirs.
    @Test func whatLiesUnderTheHandIsFoundInALongNotebookToo() {
        for pages in [30, 100, 300] {
            let strokes = (0..<pages * 300).map { (at: Int) -> PKStroke in
                let (x, y) = (CGFloat(40 + at % 20 * 35), CGFloat(40 + at / 300 * 1110 + at % 300 / 20 * 65))
                return Self.stroke((0..<30).map { CGPoint(x: x + CGFloat($0), y: y + CGFloat($0 % 5 * 3)) }, at: TimeInterval(at))
            }
            let last = strokes.count - 1, place = strokes[last].path[10].location, clock = ContinuousClock()
            let took = clock.measure { #expect(InkPick.stroke(at: place, reach: 4, in: strokes) == last) } / .milliseconds(1)
            let whole = clock.measure { for stroke in strokes { _ = stroke.renderBounds } } / .milliseconds(1)
            print("MEASURE a stroke found among \(pages) pages of 300: \(took) ms; the outlines of all of them: \(whole) ms")
            #expect(took < whole / 2)
        }
    }

    @Test func aThingIsTakenByItsOutlineAndNotByWhatLiesOnIt() {
        let picture = PageElement(frame: CGRect(x: 100, y: 100, width: 400, height: 400), kind: .picture(PictureBody(file: "a.jpg")))
        let small = PageElement(frame: CGRect(x: 220, y: 220, width: 40, height: 40), kind: .shape(ShapeBody(form: .ellipse)), angle: 30)
        var locked = small
        locked.locked = true
        let later = PageElement(frame: small.frame, kind: .unknown(["later": .number(1)]))
        let loop = Self.square(CGRect(x: 200, y: 200, width: 100, height: 100))
        #expect(PageSelection.things(in: loop, of: [picture, small, locked, later]).map(\.id) == [small.id])
        #expect(PageSelection.things(in: Self.square(CGRect(x: 50, y: 50, width: 100, height: 100)), of: [picture]).count == 1)
    }

    // MARK: Moved, sized, turned

    @Test func everythingInAFrameGoesWithIt() throws {
        let old = PageSelection.frame(CGRect(x: 100, y: 100, width: 200, height: 100))
        let new = PageSelection.frame(CGRect(x: 200, y: 300, width: 400, height: 200), angle: 90)
        let move = FrameMove(from: old, to: new)
        // The top left corner is, turned a quarter clockwise, the top right one.
        #expect(Self.near(CGPoint(x: 100, y: 100).applying(move.way), CGPoint(x: 500, y: 200)))
        let text = move.element(PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 100), kind: .text(TextBody(string: "שלום"))))
        #expect(text.angle == 90 && Self.near(ElementGeometry.centre(of: text.frame), CGPoint(x: 400, y: 400)))
        #expect(abs(text.frame.width - 400) < 0.01 && text.text?.size == TextBody(string: "שלום").size * 2)
        var line = ShapeBody(form: .line)
        line.route = .straight
        let laid = line.laid(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 200))
        let moved = move.element(PageElement(frame: laid.frame, kind: .shape(laid.body)))
        let ends = try #require(moved.shape).ends(in: moved.frame)
        #expect(Self.near(ends.start, CGPoint(x: 500, y: 200)) && Self.near(ends.end, CGPoint(x: 300, y: 600)))
        let tape = try #require(TapeBody.laid(along: [CGPoint(x: 100, y: 150), CGPoint(x: 300, y: 150)], width: 10, colour: [0, 0, 0], pattern: .dots))
        guard case .tape(let strip) = move.element(tape).kind else { Issue.record("no strip"); return }
        #expect(abs(strip.width - 20) < 0.01 && Self.near(strip.track(in: move.element(tape).frame)[0], CGPoint(x: 400, y: 200), 1))
    }

    /// What tells when a stroke was written, and how it looks, is not touched by moving it.
    @Test func aMovedStrokeKeepsItsMomentAndItsLook() {
        let stroke = Self.line(CGPoint(x: 110, y: 2110), CGPoint(x: 140, y: 2110), at: 77)
        let move = FrameMove(from: PageSelection.frame(CGRect(x: 100, y: 100, width: 50, height: 50)), to: PageSelection.frame(CGRect(x: 200, y: 200, width: 100, height: 100)))
        let moved = move.stroke(stroke, page: CGPoint(x: 0, y: 2000))
        #expect(moved.path.creationDate == stroke.path.creationDate && moved.path.count == stroke.path.count)
        #expect(moved.ink.inkType == stroke.ink.inkType && moved.ink.color == stroke.ink.color)
        #expect(Self.near(moved.path[0].location.applying(moved.transform), CGPoint(x: 220, y: 2220)))
        #expect(InkPick.width(of: moved) == 4)
    }

    @Test(arguments: [CGPoint(x: 900, y: 0), CGPoint(x: -900, y: 40), CGPoint(x: 0, y: 1200), CGPoint(x: 10, y: -5000)])
    func aFrameNeverLeavesItsPage(_ by: CGPoint) {
        let box = PageSelection.frame(CGRect(x: 300, y: 300, width: 200, height: 120), angle: 30)
        var away = box
        away.frame.origin = CGPoint(x: 300 + by.x, y: 300 + by.y)
        let kept = ElementGeometry.bounds(of: PageSelection.kept(away, was: box, page: Self.page))
        #expect(CGRect(origin: .zero, size: Self.page).insetBy(dx: -0.01, dy: -0.01).contains(kept))
        #expect(PageSelection.kept(box, was: box, page: Self.page).frame == box.frame)
        var large = box
        large.frame = CGRect(x: -500, y: 0, width: 2000, height: 1200)
        #expect(CGRect(origin: .zero, size: Self.page).insetBy(dx: -0.01, dy: -0.01).contains(ElementGeometry.bounds(of: PageSelection.kept(large, was: box, page: Self.page))))
    }

    @Test func twoFingersMoveSizeAndTurn() {
        let box = PageSelection.frame(CGRect(x: 100, y: 100, width: 100, height: 100))
        let twice = PageSelection.pinched(box, from: (CGPoint(x: 100, y: 150), CGPoint(x: 200, y: 150)), to: (CGPoint(x: 200, y: 250), CGPoint(x: 400, y: 250)))
        #expect(Self.near(twice.frame.origin, CGPoint(x: 200, y: 150)) && abs(twice.frame.width - 200) < 0.01 && twice.angle == 0)
        let turned = PageSelection.pinched(box, from: (CGPoint(x: 100, y: 150), CGPoint(x: 200, y: 150)), to: (CGPoint(x: 150, y: 100), CGPoint(x: 150, y: 200)))
        #expect(abs(turned.angle - 90) < 0.01 && Self.near(turned.frame.origin, box.frame.origin))
    }

    @Test func aMirrorTwiceIsAsItWas() throws {
        let box = PageSelection.frame(CGRect(x: 0, y: 0, width: 400, height: 400))
        let picture = PageElement(frame: CGRect(x: 10, y: 20, width: 100, height: 50), kind: .picture(PictureBody(file: "a.jpg")), angle: 30)
        let triangle = PageElement(frame: CGRect(x: 10, y: 20, width: 100, height: 50), kind: .shape(ShapeBody(form: .triangle)))
        for across in [true, false] {
            let move = FrameMove(mirroring: box, across: across)
            let once = move.element(picture)
            #expect(once.angle == (across ? 330 : 150) && once != picture)
            let twice = move.element(once)
            #expect(abs(twice.angle - 30) < 0.01 && twice.kind == picture.kind && Self.near(twice.frame.origin, picture.frame.origin))
            let turned = try #require(move.element(triangle).shape)
            #expect(turned.corners.contains(CGPoint(x: 0.5, y: across ? 0 : 1)))
        }
    }

    // MARK: Ink that changes, and back

    @Test func aChangeOfInkAndItsWayBackLoseNothing() throws {
        let strokes = (0..<8).map { Self.line(CGPoint(x: 0, y: $0 * 10), CGPoint(x: 50, y: $0 * 10), at: TimeInterval($0)) }
        func dates(_ strokes: [PKStroke]) -> [TimeInterval] { strokes.map { $0.path.creationDate.timeIntervalSinceReferenceDate } }
        let new = Self.line(.zero, CGPoint(x: 9, y: 9), at: 100)
        let change = InkChange(out: [1, 4, 5].map { ($0, strokes[$0]) }, put: [(0, new), (7, strokes[4])])
        let made = try #require(change.made(on: strokes))
        #expect(dates(made.strokes) == [100, 0, 2, 3, 6, 7, 4])
        let back = try #require(made.back.made(on: made.strokes))
        #expect(dates(back.strokes) == dates(strokes))
        #expect(dates(try #require(back.back.made(on: back.strokes)).strokes) == dates(made.strokes))
        // One that has to go and is not there: nothing changes at all.
        #expect(change.made(on: [strokes[0], strokes[1]]) == nil)
    }
}
