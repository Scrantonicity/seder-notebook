import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// Figures, lines and strips of tape as they are kept: what they look like, what holds what, and
/// what a file of them says to this build and to another.
nonisolated struct PageShapeTests {
    private func shape(_ form: ShapeBody.Form, _ frame: CGRect, angle: Double = 0, z: Int = 0) -> PageElement {
        PageElement(frame: frame, kind: .shape(ShapeBody(form: form)), z: z, angle: angle)
    }

    private func line(from a: CGPoint, to b: CGPoint, holding start: ShapeBody.Hold? = nil, _ end: ShapeBody.Hold? = nil, route: ShapeBody.Route = .straight) -> PageElement {
        var body = ShapeBody(form: .line)
        (body.start.hold, body.end.hold, body.route) = (start, end, route)
        let laid = body.laid(from: a, to: b)
        return PageElement(frame: laid.frame, kind: .shape(laid.body))
    }

    private func near(_ a: CGPoint, _ b: CGPoint, _ far: CGFloat = 0.01) -> Bool { hypot(a.x - b.x, a.y - b.y) < far }

    // MARK: Figures

    /// The whole of each figure, its outline's width with it, fills its frame and does not leave it.
    @Test(arguments: ShapeBody.Form.allCases.filter { $0 != .line }, [CGFloat(1), 14])
    func aFigureFillsItsFrame(_ form: ShapeBody.Form, width: CGFloat) {
        let frame = CGRect(x: 40, y: 60, width: 200, height: 120)
        for sides in form == .polygon ? Array(ShapeBody.polygonSides) : [6] {
            let body = ShapeBody(form: form, sides: sides, width: width)
            let box = body.path(in: frame).boundingBoxOfPath
            #expect(frame.contains(box), "\(form), \(sides)")
            #expect(abs(box.width - (200 - width)) < 0.5 && abs(box.height - (120 - width)) < 0.5, "\(form), \(sides): \(box)")
            // The middle is inside, and held only when the figure is filled or its middle counts.
            let middle = CGPoint(x: 140, y: 125)
            #expect(!body.touches(middle, in: frame, slack: 4) && body.touches(middle, in: frame, slack: 4, inside: true))
            var filled = body
            filled.fill = [1, 0, 0, 0.3]
            #expect(filled.touches(middle, in: frame, slack: 4))
            // Its sides are where a line holds on: on the outline, and not on the frame's corner.
            for side in ShapeBody.Side.allCases {
                let part = body.point(on: side)
                let at = CGPoint(x: frame.minX + part.x * frame.width, y: frame.minY + part.y * frame.height)
                #expect(body.touches(at, in: frame, slack: width / 2 + 1), "\(form), \(sides), \(side)")
            }
        }
    }

    @Test func aLineLiesWhereItWasLaidWithItsHeadsInItsFrame() {
        for (a, b) in [(CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100)), (CGPoint(x: 300, y: 400), CGPoint(x: 100, y: 90)), (CGPoint(x: 50, y: 20), CGPoint(x: 50, y: 220))] {
            for route in ShapeBody.Route.allCases {
                var body = ShapeBody(form: .line, width: 4)
                (body.route, body.end.head) = (route, .arrow)
                let laid = body.laid(from: a, to: b)
                let ends = laid.body.ends(in: laid.frame)
                #expect(near(ends.start, a) && near(ends.end, b))
                #expect(laid.frame.insetBy(dx: -0.01, dy: -0.01).contains(laid.body.path(in: laid.frame).boundingBoxOfPath), "\(route)")
                #expect(laid.body.touches(a, in: laid.frame, slack: 1) && laid.body.touches(b, in: laid.frame, slack: 1))
            }
        }
    }

    /// A right-angled line has only level and upright pieces, and leaves each side the way it faces.
    @Test(arguments: ShapeBody.Side.allCases, ShapeBody.Side.allCases)
    func aRightAngledLineLeavesEachSideTheWayItFaces(_ out: ShapeBody.Side, _ into: ShapeBody.Side) {
        for b in [CGPoint(x: 420, y: 330), CGPoint(x: 80, y: 60), CGPoint(x: 210, y: 500), CGPoint(x: 520, y: 205)] {
            let a = CGPoint(x: 200, y: 200)
            let way = ShapeBody.way(from: a, to: b, route: .elbow, leaving: out, reaching: into)
            #expect(way.first == a && way.last == b && way.count >= 2)
            #expect(zip(way, way.dropFirst()).allSatisfy { abs($0.x - $1.x) < 0.01 || abs($0.y - $1.y) < 0.01 }, "\(out) \(into): \(way)")
            func leaves(_ side: ShapeBody.Side, _ from: CGPoint, _ next: CGPoint) -> Bool {
                (next.x - from.x) * side.way.x + (next.y - from.y) * side.way.y > 0
            }
            #expect(leaves(out, a, way[1]), "\(out) \(into): \(way)")
            #expect(leaves(into, b, way[way.count - 2]), "\(out) \(into): \(way)")
        }
    }

    @Test func aLineThatIsNearlyStraightIsStraight() {
        let from = CGPoint(x: 100, y: 100)
        for degrees in stride(from: -180.0, to: 180, by: 45) {
            for off in [-4.0, 4] {
                let angle = (degrees + off) * .pi / 180
                let to = ElementGeometry.straightened(from: from, to: CGPoint(x: 100 + 200 * cos(angle), y: 100 + 200 * sin(angle)))
                let now = atan2(to.y - 100, to.x - 100) * 180 / .pi
                #expect(abs(remainder(now - degrees, 360)) < 0.001, "\(degrees) \(off)")
            }
        }
        let between = CGPoint(x: 300, y: 180)
        #expect(ElementGeometry.straightened(from: from, to: between) == between)
    }

    // MARK: Lines that hold on

    @Test func aLineFollowsWhatItHoldsWhenThatIsMovedSizedAndTurned() throws {
        var (one, two) = (shape(.rectangle, CGRect(x: 100, y: 100, width: 100, height: 60)), shape(.ellipse, CGRect(x: 400, y: 300, width: 80, height: 80)))
        let joined = line(from: .zero, to: CGPoint(x: 10, y: 10), holding: PageElements.hold(.right, of: one), PageElements.hold(.left, of: two), route: .elbow)
        func ends() throws -> (start: CGPoint, end: CGPoint) {
            let now = try #require(PageElements.followed([one, two, joined]).last)
            return try #require(now.shape).ends(in: now.frame)
        }
        #expect(near(try ends().start, CGPoint(x: 200, y: 130)))
        #expect(near(try ends().end, CGPoint(x: 400, y: 340)))
        two.frame.origin = CGPoint(x: 500, y: 10)
        #expect(near(try ends().end, CGPoint(x: 500, y: 50)))
        one.frame.size = CGSize(width: 200, height: 100)
        #expect(near(try ends().start, CGPoint(x: 300, y: 150)))
        // Turned a quarter, its right side is below it, and the line leaves downwards.
        one.angle = 90
        #expect(near(try ends().start, CGPoint(x: 200, y: 250)))
        let turned = try #require(PageElements.followed([one, two, joined]).last?.shape)
        #expect(turned.start.hold?.side == .right && turned.start.hold?.way == .bottom)

        // Followed again, nothing changes: a page that is only read is not written.
        let settled = PageElements.followed([one, two, joined])
        #expect(PageElements.followed(settled) == settled)
        // What it held is gone: the line stays where it was, and holds nothing there.
        let alone = PageElements.followed(Array(settled.dropFirst()))
        let left = try #require(alone.last?.shape)
        #expect(left.start.hold == nil && left.end.hold != nil)
        #expect(near(left.ends(in: alone[1].frame).start, CGPoint(x: 200, y: 250)))
    }

    @Test func anEndHoldsTheNearestSideOfWhatIsUnderItOrBesideIt() {
        let box = shape(.rectangle, CGRect(x: 100, y: 100, width: 200, height: 100))
        let text = PageElement(frame: CGRect(x: 500, y: 100, width: 80, height: 40), kind: .text(TextBody(string: "ממוצע")), z: 1)
        let other = line(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 50, y: 0))
        let page = [box, text, other]
        #expect(PageElements.hold(at: CGPoint(x: 310, y: 155), in: page)?.hold == PageElements.hold(.right, of: box))
        #expect(PageElements.hold(at: CGPoint(x: 205, y: 120), in: page)?.hold.side == .top)
        #expect(PageElements.hold(at: CGPoint(x: 540, y: 150), in: page)?.hold == PageElements.hold(.bottom, of: text))
        // Not itself, no other line, and nothing that is far.
        #expect(PageElements.hold(at: CGPoint(x: 310, y: 155), in: page, but: box.id) == nil)
        #expect(PageElements.hold(at: CGPoint(x: 50, y: 0), in: page) == nil)
        #expect(PageElements.hold(at: CGPoint(x: 400, y: 400), in: page) == nil)
    }

    @Test func aFigureIsFoundByItsLineBeforeWhatStandsInsideIt() {
        let inner = PageElement(frame: CGRect(x: 150, y: 150, width: 60, height: 30), kind: .text(TextBody(string: "א")))
        let around = shape(.rectangle, CGRect(x: 100, y: 100, width: 200, height: 200), z: 1)
        func found(_ x: CGFloat, _ y: CGFloat) -> UUID? { ElementGeometry.element(at: CGPoint(x: x, y: y), in: [inner, around], slack: 4)?.id }
        #expect(found(101, 200) == around.id && found(170, 160) == inner.id && found(250, 250) == around.id && found(320, 200) == nil)
    }

    // MARK: Tape

    @Test func aStripLiesWhereItWasDrawnAndEveryPatternIsKept() throws {
        let track = (0...80).map { CGPoint(x: 100 + CGFloat($0) * 3, y: 200 + 20 * sin(CGFloat($0) / 12)) }
        for pattern in TapeBody.Pattern.allCases {
            let strip = try #require(TapeBody.laid(along: track, width: 24, colour: [0.7, 0.8, 1, 1], pattern: pattern))
            let tape = try #require(strip.tape)
            #expect(tape.points.count < track.count / 2, "\(tape.points.count) points")
            #expect(track.allSatisfy { strip.frame.contains($0) && tape.touches($0, in: strip.frame) })
            #expect(!tape.touches(CGPoint(x: 220, y: 260), in: strip.frame))
            #expect(PageElements.decode(try PageElements.encode([strip])) == [strip])
        }
        // A touch in one place is no strip.
        #expect(TapeBody.laid(along: [CGPoint(x: 5, y: 5), CGPoint(x: 5.2, y: 5)], width: 24, colour: [1, 1, 1, 1], pattern: .plain) == nil)
    }

    @Test func aStripIsOpenedAloneOrWithTheOthersAndUndoLeavesItSo() throws {
        let strips = try (0..<3).map { i in
            try #require(TapeBody.laid(along: [CGPoint(x: 10, y: 40 * i), CGPoint(x: 200, y: 40 * i)], width: 20, colour: [1, 1, 0, 1], pattern: .plain))
        }
        func open(_ elements: [PageElement]) -> [Bool] { elements.compactMap { $0.tape?.open } }
        let one = PageElements.opened(strips, true, only: strips[1].id)
        #expect(open(one) == [false, true, false] && open(PageElements.opened(one, true)) == [true, true, true])
        #expect(open(PageElements.opened(strips, as: one)) == [false, true, false])
    }

    // MARK: Letters in a figure

    /// The box of the letters is in the figure whole, and around its middle from side to side.
    @Test(arguments: ShapeBody.Form.allCases.filter { $0 != .line }, [CGSize(width: 200, height: 120), CGSize(width: 60, height: 90)])
    func theLettersOfAFigureStandInsideIt(_ form: ShapeBody.Form, size: CGSize) {
        let frame = CGRect(origin: CGPoint(x: 40, y: 60), size: size)
        for sides in form == .polygon ? Array(ShapeBody.polygonSides) : [6] {
            let body = ShapeBody(form: form, sides: sides), outline = body.path(in: frame), room = body.room(in: frame)
            #expect(abs(room.midX - frame.midX) < 0.01 && room.width > size.width / 6 && room.height > size.height / 4)
            for x in [room.minX, room.maxX] {
                for y in [room.minY + 2, room.maxY - 2] { #expect(outline.contains(CGPoint(x: x, y: y)), "\(form), \(sides): \(x), \(y)") }
            }
        }
    }

    @Test func aFigureIsAsHighAsItsLettersNeed() {
        var figure = shape(.diamond, CGRect(x: 0, y: 0, width: 200, height: 100))
        #expect(figure.takesLetters && figure.letters == nil)
        figure.letters = TextBody(string: "שוק")
        #expect(figure.shape?.text?.string == "שוק" && figure.text == nil)
        #expect(figure.height(ofLines: 30, least: 100) == 100) // there is room for 50
        #expect(abs(figure.height(ofLines: 80, least: 100) - 160) < 0.01)
        let note = PageElement(frame: CGRect(x: 0, y: 0, width: 200, height: 200), kind: .text(TextBody(string: "א", note: .yellow)))
        #expect(note.height(ofLines: 30, least: 200) == 200 && note.height(ofLines: 300, least: 200) == 300 + 2 * TextBody.notePadding)
    }

    /// The letters on a line stand on the middle of its way, whatever way it goes, and the line
    /// is taken by them as well.
    @Test(arguments: ShapeBody.Route.allCases)
    func theLettersOfALineStandOnItsMiddle(_ route: ShapeBody.Route) throws {
        var element = line(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300), route: route)
        element.letters = TextBody(string: "גורם ל")
        let room = element.room, frame = element.frame
        #expect(element.takesLetters && hypot(room.midX - 250, room.midY - 200) < 0.01)
        #expect(element.height(ofLines: 90, least: frame.height) == frame.height)
        let beside = CGPoint(x: room.midX - 30, y: room.midY + 10)
        #expect(ElementGeometry.touches(beside, element, slack: 0, inside: true))
        let read = try #require(PageElements.decode(try PageElements.encode([element])))
        #expect(read == [element])
    }

    // MARK: On disk

    @Test func everyKindReadsAsItWasWritten() throws {
        var figure = ShapeBody(form: .polygon, sides: 8, colour: [0.8, 0.1, 0.1, 1], width: 3, line: .dotted, outlined: false, fill: [1, 1, 0, 0.3])
        figure.outlined = true
        figure.text = TextBody(string: "היצע וביקוש", colour: [0, 0, 1, 1])
        let box = PageElement(frame: CGRect(x: 10, y: 20, width: 90, height: 40), kind: .shape(figure), z: 1, angle: 30, locked: true)
        let joined = line(from: CGPoint(x: 5, y: 5), to: CGPoint(x: 80, y: 60), holding: PageElements.hold(.top, of: box), route: .curved)
        let page = [joined, box]
        let data = try PageElements.encode(page)
        let read = try #require(PageElements.decode(data))
        #expect(read == page)
        #expect(try PageElements.encode(read) == data)
        // The parts a figure does not use are not in its file.
        let plain = String(decoding: try PageElements.encode([shape(.star, CGRect(x: 0, y: 0, width: 50, height: 50))]), as: UTF8.self)
        #expect(["sides", "start", "end", "route", "fill", "outlined", "line", "text"].allSatisfy { !plain.contains("\"\($0)\"") })
    }

    /// A figure of a form a later build has: it is not drawn here, and is kept as it is.
    @Test func aFormOfALaterBuildIsKept() throws {
        let data = try PageElements.encode([shape(.star, CGRect(x: 0, y: 0, width: 50, height: 50)), shape(.diamond, CGRect(x: 60, y: 0, width: 50, height: 50), z: 1)])
        let later = Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"star\"", with: "\"cube\"").utf8)
        let read = try #require(PageElements.decode(later))
        try #require(read.count == 2 && read[1].shape?.form == .diamond)
        #expect(read[0].shape == nil && !read[0].canBeHeld && ElementGeometry.element(at: CGPoint(x: 25, y: 25), in: read, slack: 8) == nil)
        #expect(try PageElements.encode(read) == later)
    }
}
