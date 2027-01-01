import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// Where the ruler lies, what it rests at, and the lines along it.
struct RulerTests {
    let ruler = Ruler(middle: CGPoint(x: 400, y: 300), reach: 300, half: 40, from: -100, to: 100)

    private func near(_ a: CGPoint, _ b: CGPoint, _ slack: CGFloat = 0.01) -> Bool { hypot(a.x - b.x, a.y - b.y) < slack }

    @Test func aPlaceIsReadAlongTheRulerAndOutOfIt() {
        #expect(near(ruler.place(100, off: 40), CGPoint(x: 500, y: 260)))
        var turned = ruler
        turned.turn = 90
        #expect(near(turned.place(100), CGPoint(x: 400, y: 200)) && near(turned.place(0, off: 40), CGPoint(x: 360, y: 300)))
        for turn: CGFloat in [0, 33, 90, 200, -70] {
            turned.turn = turn
            let read = turned.read(turned.place(37, off: -12))
            #expect(abs(read.x - 37) < 0.001 && abs(read.off + 12) < 0.001)
        }
        #expect(ruler.holds(CGPoint(x: 699, y: 339)) && !ruler.holds(CGPoint(x: 701, y: 300)) && !ruler.holds(CGPoint(x: 400, y: 341)))
        #expect(near(ruler.shown(zoom: 2, offset: CGPoint(x: 5, y: 7)).onPage(zoom: 2, offset: CGPoint(x: 5, y: 7)).middle, ruler.middle))
    }

    @Test(arguments: [(0, 0), (44.6, 45), (180, 0), (179.7, 0), (-30, 150), (270, 90)]) func theDegreesAreThoseOfALine(_ turn: Double, _ shown: Int) {
        var turned = ruler
        turned.turn = CGFloat(turn)
        #expect(turned.degrees == shown)
    }

    @Test func itRestsLightlyAtTheRoundAngles() {
        #expect(Ruler.held(44) == (45, true) && Ruler.held(46.4) == (45, true) && Ruler.held(47) == (47, false) && Ruler.held(-0.9) == (0, true))
        // While an angle is measured the round ones are counted from where it began.
        #expect(Ruler.held(41, from: 10) == (40, true) && Ruler.held(45, from: 10) == (45, false))
    }

    @Test func twoFingersCarryAndTurnItAroundThem() {
        // A quarter against the clock around its middle.
        let (left, right) = (CGPoint(x: 300, y: 300), CGPoint(x: 500, y: 300))
        let turned = ruler.carried(from: (left, right), to: (CGPoint(x: 400, y: 400), CGPoint(x: 400, y: 200)))
        #expect(turned.ruler.turn == 90 && turned.round && near(turned.ruler.middle, ruler.middle))
        // Around a place beside it, the middle goes around too.
        let far = ruler.carried(from: (CGPoint(x: 500, y: 300), CGPoint(x: 600, y: 300)), to: (CGPoint(x: 550, y: 350), CGPoint(x: 550, y: 250)))
        #expect(far.ruler.turn == 90 && near(far.ruler.middle, CGPoint(x: 550, y: 450)))
        let moved = ruler.carried(from: (left, right), to: (CGPoint(x: 310, y: 320), CGPoint(x: 510, y: 320)))
        #expect(moved.ruler.turn == 0 && near(moved.ruler.middle, CGPoint(x: 410, y: 320)))
    }

    @Test func aLineBesideItGoesAlongTheNearerEdge() {
        #expect(ruler.side(of: CGPoint(x: 420, y: 250), near: 30) == 1 && ruler.side(of: CGPoint(x: 420, y: 350), near: 30) == -1)
        #expect(ruler.side(of: CGPoint(x: 420, y: 320), near: 30) == -1) // on it as well
        #expect(ruler.side(of: CGPoint(x: 420, y: 220), near: 30) == nil && ruler.side(of: CGPoint(x: 740, y: 300), near: 30) == nil)
        // The ink touches the edge from outside, and does not go past the ruler's end.
        let line = ruler.line(-50, 900, side: 1, width: 6)
        #expect(near(line.0, CGPoint(x: 350, y: 257)) && near(line.1, CGPoint(x: 700, y: 257)))
        let stamp = ruler.stamp(width: 2)
        #expect(near(stamp.0, CGPoint(x: 300, y: 259)) && near(stamp.1, CGPoint(x: 500, y: 259)))
    }

    @Test func aHeldLineBegunFarFromItIsPutOnTheEdgeAnyway() throws {
        // It comes near the ruler on its way, and goes much as the ruler does.
        let line = try #require(ruler.takes(CGPoint(x: 250, y: 160), CGPoint(x: 550, y: 215), near: 60, width: 2))
        #expect(near(line.0, CGPoint(x: 250, y: 259)) && near(line.1, CGPoint(x: 550, y: 259)))
        #expect(try #require(ruler.takes(CGPoint(x: 550, y: 380), CGPoint(x: 250, y: 370), near: 60, width: 2)).0.y == 341) // the nearer edge
        #expect(ruler.takes(CGPoint(x: 300, y: 180), CGPoint(x: 400, y: 245), near: 60, width: 2) == nil) // too steep to be meant so
        #expect(ruler.takes(CGPoint(x: 250, y: 100), CGPoint(x: 550, y: 110), near: 60, width: 2) == nil) // nowhere near it
        #expect(ruler.takes(CGPoint(x: 710, y: 250), CGPoint(x: 900, y: 250), near: 60, width: 2) == nil) // past its end
    }

    @Test func itIsSeenOrNot() {
        let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
        #expect(ruler.crosses(screen))
        var away = ruler
        away.middle = CGPoint(x: 400, y: 700)
        #expect(!away.crosses(screen))
        away.turn = 90 // it reaches up into the screen again
        #expect(away.crosses(screen))
    }

    @Test func anAngleIsCountedFromWhereItBegan() {
        var angle = RulerAngle(reference: 10)
        #expect(angle.degrees(at: 55) == 45 && angle.degrees(at: 10) == 0 && angle.degrees(at: -20) == 330 && angle.degrees(at: 200) == 190)
        angle.completes = true
        #expect(angle.degrees(at: 101) == 269 && angle.degrees(at: 10) == 0 && angle.degrees(at: -350) == 0)
    }

    // MARK: Marks

    /// A sheet 210 mm wide is 768 points at this zoom.
    private func marks(zoom: Double, metric: Bool = true, scale: Double = 1) -> RulerMarks {
        let paper = 0.210 / 768 / zoom
        return RulerMarks(length: 768 * zoom, metres: paper * scale, paper: paper, metric: metric)
    }

    @Test func theMarksAreMillimetresWithANumberAtEachCentimetre() throws {
        let marks = marks(zoom: 1)
        #expect(marks.unit == .centimetre && marks.marks.count == 211)
        #expect(marks.marks[1].rank == .small && marks.marks[5].rank == .middle && marks.marks[10].rank == .whole)
        #expect(marks.marks[10].number == "1" && marks.marks[200].number == "20" && marks.marks[5].number == nil)
        #expect(abs(marks.marks[100].at - 768.0 / 2.1) < 0.01)
    }

    @Test func theyGrowApartWithTheZoomAndNeverCrowd() {
        for zoom in [0.3, 0.5, 1, 2, 5, 8] {
            for metric in [true, false] {
                for scale in [1.0, 7, 50, 1000] {
                    let marks = marks(zoom: zoom, metric: metric, scale: scale).marks
                    #expect(marks.count > 2)
                    #expect(marks[1].at - marks[0].at >= RulerMarks.apart)
                    let numbers = marks.filter { $0.number != nil }
                    #expect(zip(numbers, numbers.dropFirst()).allSatisfy { $1.at - $0.at >= RulerMarks.numbersApart })
                }
            }
        }
        // The paper's millimetre is the finest, however large the page is shown.
        #expect(marks(zoom: 8).marks.count == 211)
    }

    @Test func inInchesAndInAScaleOfItsOwn() {
        let inches = marks(zoom: 2, metric: false)
        #expect(inches.unit == .inch && inches.marks.last { $0.number != nil }?.number == "8")
        // A plan drawn at 1:100: a centimetre of paper is a metre.
        let plan = marks(zoom: 1, scale: 100)
        #expect(plan.unit == .metre && plan.marks.last { $0.number != nil }?.number == "21")
        #expect(RulerMarks(length: 0, metres: 1, paper: 1, metric: true).marks.isEmpty)
    }

    @Test func aScaleIsReadAsItIsTyped() {
        #expect(RulerScale.read("50") == 50 && RulerScale.read("1:50") == 50 && RulerScale.read(" 2 : 1 ") == 0.5 && RulerScale.read("1:2,5") == 2.5)
        for wrong in ["", "0", "1:0", "a", "1:2:3", "-3", ":"] { #expect(RulerScale.read(wrong) == nil) }
        #expect(RulerScale.name(50) == "1:50" && RulerScale.name(0.5) == "2:1" && RulerScale.name(1) == "1:1")
    }
}

/// The fingers on the ruler.
struct RulerHandTests {
    var ruler = Ruler(middle: CGPoint(x: 400, y: 300), reach: 300, half: 40, from: -100, to: 100)
    var hand = RulerHand()
    let room = CGRect(x: 0, y: 0, width: 800, height: 600)

    private mutating func tap(_ place: CGPoint, at time: TimeInterval, measures: Bool = false) -> RulerHand.Act? {
        hand.down(1, on: RulerHand.part(of: ruler, at: place, compass: 32), at: place, time: time, ruler: ruler)
        return hand.up(1, time: time + 0.08, ruler: ruler, room: room, measures: measures)
    }

    @Test func theCompassAndTheTrianglesAreFoundUnderTheFinger() {
        #expect(RulerHand.part(of: ruler, at: CGPoint(x: 410, y: 310), compass: 32) == .compass)
        #expect(RulerHand.part(of: ruler, at: CGPoint(x: 295, y: 275), compass: 32) == .from && RulerHand.part(of: ruler, at: CGPoint(x: 510, y: 275), compass: 32) == .to)
        #expect(RulerHand.part(of: ruler, at: CGPoint(x: 295, y: 325), compass: 32) == .body && RulerHand.part(of: ruler, at: CGPoint(x: 600, y: 300), compass: 32) == .body)
    }

    @Test mutating func oneFingerMovesIt() {
        hand.down(1, on: .body, at: CGPoint(x: 200, y: 300), time: 0, ruler: ruler)
        _ = hand.move(1, to: CGPoint(x: 203, y: 300), ruler: &ruler)
        #expect(ruler.middle.x == 400) // the hand is never quite still
        _ = hand.move(1, to: CGPoint(x: 210, y: 300), ruler: &ruler)
        _ = hand.move(1, to: CGPoint(x: 240, y: 350), ruler: &ruler)
        #expect(ruler.middle == CGPoint(x: 430, y: 350) && ruler.turn == 0)
        #expect(hand.up(1, time: 1, ruler: ruler, room: room, measures: false) == nil)
    }

    @Test mutating func twoFingersTurnItAndASecondFingerDoesNotMakeItJump() {
        hand.down(1, on: .body, at: CGPoint(x: 300, y: 300), time: 0, ruler: ruler)
        _ = hand.move(1, to: CGPoint(x: 320, y: 300), ruler: &ruler)
        let before = ruler
        hand.down(2, on: .body, at: CGPoint(x: 520, y: 300), time: 0.5, ruler: ruler)
        #expect(ruler == before)
        _ = hand.move(2, to: CGPoint(x: 520, y: 200), ruler: &ruler)
        #expect(abs(ruler.turn - 26.565) < 0.01)
        let turned = ruler.turn
        #expect(hand.up(1, time: 1, ruler: ruler, room: room, measures: false) == nil)
        _ = hand.move(2, to: CGPoint(x: 530, y: 200), ruler: &ruler)
        #expect(ruler.turn == turned) // one finger only moves it
    }

    @Test mutating func aTriangleMovesItsEndAndShowsTheLine() {
        #expect(!hand.showsLine)
        hand.down(1, on: .to, at: CGPoint(x: 500, y: 270), time: 0, ruler: ruler)
        #expect(hand.showsLine)
        _ = hand.move(1, to: CGPoint(x: 510, y: 270), ruler: &ruler)
        _ = hand.move(1, to: CGPoint(x: 560, y: 290), ruler: &ruler)
        #expect(ruler.to == 150 && ruler.from == -100 && ruler.middle.x == 400)
        // The other one with another finger, both at once.
        hand.down(2, on: .from, at: CGPoint(x: 300, y: 270), time: 0, ruler: ruler)
        _ = hand.move(2, to: CGPoint(x: 280, y: 270), ruler: &ruler)
        _ = hand.move(1, to: CGPoint(x: 1000, y: 290), ruler: &ruler)
        #expect(ruler.from == -120 && ruler.to == 300)
        // They never pass one another.
        _ = hand.move(2, to: CGPoint(x: 1000, y: 270), ruler: &ruler)
        #expect(ruler.from == 300 - Ruler.least)
    }

    @Test mutating func twoTapsStampTheLineAndOneDoesNothing() {
        #expect(tap(CGPoint(x: 250, y: 300), at: 0) == nil)
        #expect(tap(CGPoint(x: 252, y: 303), at: 0.25) == .stamp)
        #expect(tap(CGPoint(x: 250, y: 300), at: 0.5) == nil) // a third is a first one again
        #expect(tap(CGPoint(x: 250, y: 300), at: 2) == nil)
        #expect(tap(CGPoint(x: 600, y: 300), at: 2.2) == nil)
    }

    @Test mutating func theCompassMeasures() {
        hand.down(1, on: .compass, at: CGPoint(x: 400, y: 300), time: 0, ruler: ruler)
        #expect(hand.rested(until: 0.3) == nil && hand.rested(until: 0.61) == .measure && hand.rested(until: 0.7) == nil)
        #expect(hand.up(1, time: 0.8, ruler: ruler, room: room, measures: true) == nil)
        #expect(tap(CGPoint(x: 400, y: 300), at: 2, measures: true) == .complete)
        #expect(tap(CGPoint(x: 400, y: 300), at: 2.2, measures: true) == .reference)
        // A finger that moves the ruler by its compass does not measure.
        hand.down(1, on: .compass, at: CGPoint(x: 400, y: 300), time: 9, ruler: ruler)
        _ = hand.move(1, to: CGPoint(x: 420, y: 300), ruler: &ruler)
        #expect(hand.rested(until: 20) == nil)
    }

    @Test mutating func theCompassTurnsTheRuler() {
        // A tap goes on to the next round angle, and two add a right angle to where it was.
        for (turn, next) in [(10, 45), (45, 90), (44.9, 90), (-20, 0), (0, 45)] as [(CGFloat, CGFloat)] { #expect(Ruler.next(after: turn) == next) }
        ruler.turn = 10
        #expect(tap(CGPoint(x: 400, y: 300), at: 2) == .turn(45))
        ruler.turn = 45
        #expect(tap(CGPoint(x: 400, y: 300), at: 2.2) == .turn(100))
        // A finger that slides up it turns the ruler in its place, with a light hold at the round angles.
        ruler.turn = 0
        hand.down(1, on: .compass, at: CGPoint(x: 400, y: 300), time: 9, ruler: ruler)
        _ = hand.move(1, to: CGPoint(x: 400, y: 290), ruler: &ruler)
        let away = hand.move(1, to: CGPoint(x: 405, y: 250), ruler: &ruler)
        #expect(!away.round && ruler.turn == 20)
        let near = hand.move(1, to: CGPoint(x: 405, y: 201), ruler: &ruler)
        #expect(near.round && ruler.turn == 45)
        #expect(ruler.middle == CGPoint(x: 400, y: 300) && hand.up(1, time: 10, ruler: ruler, room: room, measures: false) == nil)
    }

    @Test mutating func itIsPutAwayByAHoldAPinchOrASlide() {
        hand.down(1, on: .body, at: CGPoint(x: 200, y: 300), time: 0, ruler: ruler)
        hand.down(2, on: .body, at: CGPoint(x: 600, y: 300), time: 0.1, ruler: ruler)
        #expect(hand.rested(until: 0.65) == nil && hand.rested(until: 0.71) == .close)
        _ = hand.up(1, time: 1, ruler: ruler, room: room, measures: false)
        #expect(hand.up(2, time: 1, ruler: ruler, room: room, measures: false) == nil)

        hand.down(1, on: .body, at: CGPoint(x: 200, y: 300), time: 2, ruler: ruler)
        hand.down(2, on: .body, at: CGPoint(x: 600, y: 300), time: 2, ruler: ruler)
        let nearer = hand.move(2, to: CGPoint(x: 450, y: 300), ruler: &ruler).act
        #expect(nearer == nil)
        // It is measured from where the fingers were when the ruler began to move.
        let pinched = hand.move(2, to: CGPoint(x: 310, y: 300), ruler: &ruler).act
        #expect(pinched == .close)
        hand.stop()

        hand.down(1, on: .body, at: CGPoint(x: 400, y: 300), time: 4, ruler: ruler)
        _ = hand.move(1, to: CGPoint(x: 400, y: 320), ruler: &ruler)
        _ = hand.move(1, to: CGPoint(x: 400, y: 900), ruler: &ruler)
        #expect(hand.up(1, time: 5, ruler: ruler, room: room, measures: false) == .close)
    }
}

#if canImport(UIKit)
import PencilKit
import UIKit

/// The ruler over a notebook that is written in.
@MainActor
struct RulerLayerTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: Notebook
    let tools: ToolState
    let settings: UserDefaults
    let manager = UndoManager()
    let view: NotebookCanvasView
    let handle = CanvasHandle()

    init() throws {
        notebook = store.create(title: "סטטיסטיקה א")
        let name = "ruler-\(UUID().uuidString)"
        settings = try #require(UserDefaults(suiteName: name))
        settings.removePersistentDomain(forName: name)
        settings.set(RulerUnits.metric.rawValue, forKey: RulerUnits.key)
        tools = ToolState(defaults: settings, notebook: notebook.id)
        view = NotebookCanvasView(store: store, notebookID: notebook.id, settings: settings)
        view.history = { [manager] _ in manager }
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.toggleRuler()
    }

    private var strokes: [PKStroke] { view.paper.drawing.strokes }

    private func steps(_ places: [CGPoint]) -> [HeldFigure.Step] {
        places.enumerated().map { HeldFigure.Step(place: $1, time: Double($0) / 120) }
    }

    /// The pencil goes over `places` of the page and lifts.
    private func pen(_ places: [CGPoint]) {
        let all = steps(places)
        view.ruler.penBegan(at: all.first)
        for end in 1...all.count { view.ruler.penWent(Array(all[..<end])) }
        view.ruler.penLifted()
    }

    @Test func aFingerMovesItAndTwoTurnIt() throws {
        let ruler = view.ruler, was = try #require(ruler.shown)
        #expect(was.turn == 0 && abs(was.middle.x - 590) < 1)
        ruler.down(1, at: CGPoint(x: was.middle.x + 100, y: was.middle.y), time: 1)
        ruler.move(1, to: CGPoint(x: was.middle.x + 109, y: was.middle.y)) // from here on it goes with the finger
        ruler.move(1, to: CGPoint(x: was.middle.x + 139, y: was.middle.y + 40))
        var now = try #require(ruler.shown)
        #expect(abs(now.middle.x - was.middle.x - 30) < 1 && abs(now.middle.y - was.middle.y - 40) < 1)
        // A second finger, and the two turn a quarter of a circle against the clock.
        let (a, b) = (CGPoint(x: now.middle.x - 100, y: now.middle.y), CGPoint(x: now.middle.x + 100, y: now.middle.y))
        ruler.up(1, time: 1.4)
        ruler.down(2, at: a, time: 3)
        ruler.down(3, at: b, time: 3)
        for step in 1...32 { // the first two are the fingers' setting out
            let turn = min(CGFloat(step) * 3, 94.5) * .pi / 180
            ruler.move(2, to: CGPoint(x: now.middle.x - 100 * cos(turn), y: now.middle.y + 100 * sin(turn)))
            ruler.move(3, to: CGPoint(x: now.middle.x + 100 * cos(turn), y: now.middle.y - 100 * sin(turn)))
        }
        ruler.up(2, time: 4)
        ruler.up(3, time: 4)
        let middle = now.middle
        now = try #require(ruler.shown)
        #expect(now.degrees == 90 && hypot(now.middle.x - middle.x, now.middle.y - middle.y) < 8, "\(now.degrees) \(now.middle) \(middle)")
    }

    @Test func aPenAlongItIsStraightAndOneStepBack() throws {
        let ruler = try #require(view.ruler.ruler), edge = ruler.half
        // It starts on the ruler and trembles; the line lies along the lower edge.
        pen((0..<60).map { ruler.place(CGFloat($0) * 3, off: -edge + 4 + CGFloat($0 % 3)) })
        #expect(strokes.count == 1 && view.pencilWrites && !view.ruler.isDrawing)
        let stroke = try #require(strokes.first)
        let width = (view.paper.tool as? PKInkingTool)?.width ?? 0
        for point in stroke.path { #expect(abs(ruler.read(point.location).off + edge + width / 2) < 0.6) }
        #expect(stroke.renderBounds.width > 150)
        manager.undo()
        #expect(strokes.isEmpty)
        manager.redo()
        #expect(strokes.count == 1)
    }

    /// A highlighter of 20 draws a line of 17, along the ruler as anywhere: its side is on the ruler's edge.
    @Test(arguments: [false, true]) func aHighlighterAlongItIsAsWideAsItIsWithoutIt(stamped: Bool) async throws {
        tools.tap(.highlighter)
        tools.setWidth(20)
        try await Task.sleep(for: .milliseconds(30))
        let ruler = try #require(view.ruler.ruler), shown = try #require(view.ruler.shown)
        if stamped {
            for time in [1.0, 1.2] {
                view.ruler.down(1, at: CGPoint(x: shown.middle.x + 150, y: shown.middle.y), time: time)
                view.ruler.up(1, time: time + 0.05)
            }
        } else {
            pen((0..<60).map { ruler.place(CGFloat($0) * 3, off: -ruler.half + 4) })
        }
        let stroke = try #require(strokes.first)
        #expect(stroke.ink.inkType == .marker && strokes.count == 1)
        for point in stroke.path {
            #expect(abs(point.size.height - 13.333) < 0.05)
            #expect(abs(abs(ruler.read(point.location).off) - ruler.half - 8.5) < 0.6)
        }
    }

    /// A squeeze or a tap on the pencil takes another tool before it lifts: the line was drawn all
    /// the same, by the pen that drew it.
    @Test(arguments: [ToolKind.eraser, .lasso, .highlighter]) func aLineAlongItOutlivesTheToolThatDrewIt(_ next: ToolKind) async throws {
        let ruler = try #require(view.ruler.ruler), all = steps((0..<60).map { ruler.place(CGFloat($0) * 3, off: -ruler.half + 4) })
        view.ruler.penBegan(at: all.first)
        for end in 1...all.count { view.ruler.penWent(Array(all[..<end])) }
        #expect(view.ruler.isDrawing)
        tools.tap(next)
        try await Task.sleep(for: .milliseconds(30))
        view.ruler.penLifted()
        #expect(strokes.map(\.ink.inkType) == [.pen] && !view.ruler.isDrawing)
        #expect(view.pencilWrites == next.isCanvasTool)
    }

    /// The other hand puts it away before the pencil lifts: what was drawn along it is on the page.
    @Test func aLineAlongItOutlivesTheRuler() throws {
        let ruler = try #require(view.ruler.ruler), all = steps((0..<60).map { ruler.place(CGFloat($0) * 3, off: -ruler.half + 4) })
        view.ruler.penBegan(at: all.first)
        for end in 1...all.count { view.ruler.penWent(Array(all[..<end])) }
        view.toggleRuler()
        view.ruler.penLifted()
        #expect(strokes.count == 1 && !view.ruler.follows && view.pencilWrites)
    }

    /// Words written close to it, and a line far from it, are PencilKit's own.
    @Test func whatIsWrittenBesideItIsNotItsOwn() throws {
        let ruler = try #require(view.ruler.ruler)
        view.ruler.penBegan(at: HeldFigure.Step(place: ruler.place(0, off: -ruler.half - 10), time: 0))
        #expect(view.ruler.follows)
        view.ruler.penWent(steps([ruler.place(0, off: -ruler.half - 10), ruler.place(3, off: -ruler.half - 30)]))
        #expect(!view.ruler.follows && view.pencilWrites)
        view.ruler.penBegan(at: HeldFigure.Step(place: ruler.place(0, off: -ruler.half - 100), time: 0))
        #expect(!view.ruler.follows)
    }

    @Test func twoTapsStampTheLineBetweenItsTriangles() throws {
        let ruler = try #require(view.ruler.ruler), shown = try #require(view.ruler.shown)
        let place = CGPoint(x: shown.middle.x + 150, y: shown.middle.y)
        for time in [1.0, 1.2] {
            view.ruler.down(1, at: place, time: time)
            view.ruler.up(1, time: time + 0.05)
        }
        let stroke = try #require(strokes.first)
        #expect(strokes.count == 1 && abs(stroke.renderBounds.width - (ruler.to - ruler.from)) < 8)
        manager.undo()
        #expect(strokes.isEmpty)
    }

    @Test func anAngleIsMeasuredFromWhereItStood() throws {
        let shown = try #require(view.ruler.shown)
        view.ruler.down(1, at: shown.middle, time: 1)
        view.ruler.rested(until: 1 + RulerHand.hold + 0.01)
        view.ruler.up(1, time: 2)
        #expect(view.ruler.angle?.reference == 0)
        view.ruler.perform(.complete)
        #expect(view.ruler.angle?.degrees(at: 30) == 330)
        view.ruler.perform(.measure)
        #expect(view.ruler.angle == nil)
    }

    /// It is as long as the paper's width at every size the page is shown at, and stays in view.
    @Test func itGrowsWithThePageAndStaysInView() throws {
        let before = try #require(view.ruler.shown), paper = view.paper
        let zoom = min(paper.zoomScale * 1.5, paper.maximumZoomScale)
        let grown = zoom / paper.zoomScale
        paper.zoomScale = zoom
        view.layoutIfNeeded()
        view.scrollViewDidZoom(paper)
        #expect(abs(try #require(view.ruler.shown).reach / before.reach - grown) < 0.01)
        paper.contentOffset.y += 5000
        view.scrollViewDidScroll(paper)
        #expect(view.bounds.insetBy(dx: -1, dy: -1).contains(try #require(view.ruler.shown).middle)) // on the edge itself
    }

    @Test func slidOffThePageItIsPutAwayAndComesBackInTheMiddle() throws {
        let shown = try #require(view.ruler.shown), place = CGPoint(x: shown.middle.x + 100, y: shown.middle.y)
        view.ruler.down(1, at: place, time: 1)
        view.ruler.move(1, to: CGPoint(x: place.x, y: place.y + 10))
        view.ruler.move(1, to: CGPoint(x: place.x, y: place.y + 700))
        view.ruler.up(1, time: 2)
        #expect(!view.ruler.isOn && !handle.rulerOn)
        view.toggleRuler()
        #expect(view.bounds.contains(try #require(view.ruler.shown).middle))
    }

    /// A line away from the ruler costs what it costs with none on the page.
    @Test func aLineAwayFromItCostsNothing() throws {
        let ruler = view.ruler
        let far = steps((0..<400).map { CGPoint(x: 100 + CGFloat($0), y: 40 + CGFloat($0 % 7)) })
        #expect(try #require(ruler.ruler).side(of: far[0].place, near: 40) == nil)
        func quickest() -> Double {
            (0..<7).map { _ in
                let clock = ContinuousClock()
                let time = clock.measure {
                    for _ in 0..<50 {
                        ruler.penBegan(at: far.first)
                        // What `rest.onMove` does for every touch of the pencil.
                        for end in 1...far.count where ruler.follows { ruler.penWent(Array(far[..<end])) }
                        ruler.penLifted()
                    }
                }
                return Double(time.components.attoseconds) / 1e15 / 50
            }.min() ?? 0
        }
        let on = quickest()
        ruler.show(false)
        let off = quickest()
        print("MEASURE a line of 400 touches: \(on) ms with the ruler on the page, \(off) ms without")
        #expect(on - off < 0.05 * pace)
    }
}
#endif
