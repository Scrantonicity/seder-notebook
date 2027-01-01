#if canImport(UIKit)
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The pen's line under the force of the hand, on the canvas: seen while it is written, and in the
/// drawing in the frame of the lift, whatever comes in between.
@MainActor
struct PressureLineTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: Notebook
    let tools: ToolState
    let defaults: UserDefaults
    let view: NotebookCanvasView
    let handle = CanvasHandle()
    private let hand: Writer

    init() throws {
        notebook = store.create(title: "סטטיסטיקה א")
        let name = "pressure-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defaults.set(false, forKey: InputSettings.fingerDraws)
        tools = ToolState(defaults: defaults, notebook: notebook.id)
        view = NotebookCanvasView(store: store, notebookID: notebook.id, settings: defaults)
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.restedAtLift = { 0 }
        hand = Writer(view.paper)
    }

    private var strokes: [PKStroke] { view.paper.drawing.strokes }
    private var pen: CGFloat { (tools.canvasTool as! PKInkingTool).width }
    private func widths(_ stroke: PKStroke) -> [CGFloat] { stroke.path.map { PenPressure.width(ofSize: $0.size.width) } }
    /// The line is as wide as the hand pressed: much wider at its end than where it began.
    private func swells(_ stroke: PKStroke) -> Bool {
        let all = widths(stroke)
        return all.last! > 2 * all[0] && all.min()! > 0.3
    }
    private func turn() async throws { try await Task.sleep(for: .milliseconds(50)) }
    /// The tools as they are now, as the canvas has them.
    private func followNow() { (view.tools, view.tools) = (nil, tools) }
    /// Fingers write too, or no more: the canvas takes the choice when the settings are closed.
    private func fingersWrite(_ on: Bool = true) {
        defaults.set(on, forKey: InputSettings.fingerDraws)
        view.showTools()
        #expect(view.paper.drawingPolicy == (on ? .anyInput : .pencilOnly))
    }
    private func isSaved(_ count: Int) -> Bool {
        let kept = NotebookStore(directory: store.directory).drawing(notebook: notebook.id, page: notebook.pages[0].id).strokes
        return kept.count == count && kept.allSatisfy(swells)
    }

    // MARK: What is seen, and what is kept

    @Test func theStrokeIsInTheDrawingInTheFrameOfTheLift() async throws {
        hand.write(at: 300) { hand in
            #expect(!hand.isPencilKits && !view.line.isEmpty && strokes.isEmpty && view.ours)
            hand.up()
        }
        #expect(strokes.count == 1 && swells(strokes[0]) && !view.ours)
        #expect(view.paper.undoManager!.canUndo)
        #expect(!view.line.isEmpty) // until the canvas shows it
        let stroke = strokes[0]
        try await until { view.line.isEmpty }
        #expect(strokes.count == 1 && widths(strokes[0]) == widths(stroke) && strokes[0].path.creationDate == stroke.path.creationDate)
    }

    /// A pencil whose force says nothing has the pen's own width all along, and from its next stroke on
    /// PencilKit writes it; one that presses again is the app's again.
    @Test func aPencilThatTellsNoForceWritesThroughPencilKit() async throws {
        hand.write(at: 300, as: .level)
        #expect(strokes.count == 1 && widths(strokes[0]).allSatisfy { abs($0 - PenPressure.middle(pen)) < 0.01 })
        try await turn()
        hand.write(at: 400, as: .level) { hand in
            #expect(hand.isPencilKits && !view.ours)
            hand.up()
        }
        #expect(strokes.count == 1)
        let made = hand.stroke
        hand.land(made)
        #expect(strokes.count == 2 && widths(strokes[1]) == widths(made) && view.line.isEmpty)
        hand.write(at: 500)
        hand.land()
        hand.write(at: 600)
        #expect(!hand.isPencilKits && strokes.count == 4 && swells(strokes[3]))
    }

    /// A pen finer than PencilKit has writes as fine as it says, under a pencil that presses, one
    /// whose force says nothing, and a finger; and it is seen.
    @Test(arguments: [0.3, 0.5, 0.7] as [CGFloat]) func aPenFinerThanPencilKitsWritesAsFineAsItSays(_ fine: CGFloat) async throws {
        fingersWrite()
        tools.setWidth(fine)
        followNow()
        try await turn()
        #expect(tools.style.width(of: .ballPen) == fine && view.pressurePen?.width == fine)
        hand.write(at: 300)
        let pressed = widths(strokes[0])
        #expect(pressed.last! > 1.5 * pressed[0] && pressed.min()! > 0)
        for x in [400, 450] as [CGFloat] { hand.write(at: x, as: .level) }
        hand.write(at: 500, as: .level, finger: true) { hand in
            #expect(hand.isPencilKits)
            hand.up()
        }
        hand.land()
        #expect(strokes.count == 4 && strokes.dropFirst().allSatisfy { widths($0).allSatisfy { abs($0 - PenPressure.middle(fine)) < 0.01 } })
        view.undo() // its own width is no step of its own
        #expect(strokes.count == 3)
        // As fine when the notebook is opened again.
        let again = try PKDrawing(data: view.paper.drawing.dataRepresentation()).strokes
        #expect(again.map(widths) == strokes.map(widths))
    }

    @Test func aForceThatThePencilCorrectsIsTheOneThatCounts() {
        let watcher = view.paper.gestureRecognizers!.compactMap { $0 as? RestWatcher }.first!
        hand.down(CGPoint(x: 300, y: 200), force: 0.4)
        hand.touch.isGuess = true
        hand.move(to: CGPoint(x: 300, y: 210), force: 0.4)
        hand.touch.isGuess = false
        hand.tells(force: 1.7)
        #expect(watcher.steps.map(\.force) == [0.4, 1.7])
        hand.tells(force: 2) // told of once
        #expect(watcher.steps.map(\.force) == [0.4, 1.7])
        hand.up()
        // What was seen stays, whatever the pencil still tells.
        let kept = strokes.map(widths)
        hand.tells(force: 0.2)
        #expect(kept.count == 1 && strokes.map(widths) == kept)
    }

    // MARK: No ink is lost

    /// A call, or the palm: what was written until then stays, as it was drawn, and is saved.
    @Test func aStrokeWhoseTouchIsTakenAwayStaysAsItWasWritten() async throws {
        view.restedAtLift = { 2 } // no figure is made of it
        hand.write(at: 300) { $0.cancel() }
        #expect(strokes.count == 1 && swells(strokes[0]) && !view.ours && isSaved(1))
        view.restedAtLift = { 0 }
        hand.write(at: 400)
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
        view.undo()
        view.undo()
        #expect(strokes.isEmpty)
    }

    /// Back and forth over the writing, and then a call: nothing is rubbed out.
    @Test func aTouchThatIsTakenAwayRubsNothingOut() async throws {
        defaults.set(true, forKey: InputSettings.scribbleErases)
        hand.write(at: 300)
        scribble()
        hand.cancel()
        try await turn()
        #expect(strokes.count == 2)
    }

    @Test(arguments: [true, false]) func whoLeavesInTheMiddleOfAStrokeFindsItInTheNotebook(_ closes: Bool) async throws {
        hand.write(at: 300) { _ in }
        #expect(strokes.isEmpty)
        if closes { view.close() } else { view.left() }
        #expect(isSaved(1) && !view.ours)
        guard !closes else { return }
        hand.up() // told late, or never
        #expect(strokes.count == 1)
        hand.write(at: 400)
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
    }

    @Test func whoLeavesRightAfterTheLiftFindsTheWholeLine() throws {
        hand.write(at: 300)
        view.leave()
        #expect(isSaved(1))
        // With the pencil still on the page nothing is set under it, and what was there is saved.
        hand.down(CGPoint(x: 500, y: 300), force: 0.5)
        for i in 1...20 { hand.move(to: CGPoint(x: 500, y: 300 + CGFloat(i) * 2), force: 0.5 + CGFloat(i) / 15) }
        view.leave()
        #expect(strokes.count == 1 && isSaved(1) && view.ours)
        hand.up()
        view.leave()
        #expect(isSaved(2))
    }

    /// The page neither moves nor glides under the pencil, and is as before when it lifts.
    @Test func thePageLiesStillWhileThePencilWrites() throws {
        let paper = view.paper, was = (paper.contentOffset, paper.zoomScale)
        hand.write(at: 300) { hand in
            #expect(!paper.panGestureRecognizer.isEnabled && !paper.drawingGestureRecognizer.isEnabled)
            hand.up()
        }
        #expect(paper.panGestureRecognizer.isEnabled && paper.pinchGestureRecognizer?.isEnabled != false)
        #expect(paper.contentOffset == was.0 && paper.zoomScale == was.1)
    }

    /// PencilKit's own recognisers inside the canvas would take a pencil that rests on ink, or dots it
    /// twice, for a choice: none is on while the app writes, on the page and in the writing window.
    @Test(arguments: [false, true]) func whatPencilKitChoosesWithIsOffWhileTheAppWrites(_ inTheWindow: Bool) throws {
        let hand = inTheWindow ? window().1 : self.hand, paper = hand.canvas
        let press = UILongPressGestureRecognizer(), off = UITapGestureRecognizer(), inside = UIView(), deeper = UIView()
        off.isEnabled = false
        inside.addGestureRecognizer(press)
        deeper.addGestureRecognizer(off)
        inside.addSubview(deeper)
        paper.addSubview(inside)
        #expect(paper.ownGestures.contains(press) && !paper.ownGestures.contains(off))
        hand.write(at: 300) { hand in
            #expect(paper.ownGestures.isEmpty)
            hand.up()
        }
        #expect(press.isEnabled && !off.isEnabled, "each is as it was")
    }

    /// The pull from the edge that brings a screen in is no writing: the line it began goes, and what
    /// was written before stays, also a moment before. A pencil that is down writes on.
    @Test func thePullFromTheEdgeLeavesNoLine() async throws {
        let stack = UIView()
        stack.addSubview(view)
        fingersWrite()
        hand.write(at: 300, finger: true)
        hand.land()
        try await turn()
        let was = strokes.count
        try #require(was == 1)
        for keeps in [false, true] { // PencilKit may keep a stroke it was told to let go of
            hand.write(at: 400, finger: true) { hand in
                if keeps { hand.land() }
                NotebookCanvasView.letGoOfFingers(in: stack)
                #expect(view.paper.drawingGestureRecognizer.isEnabled)
                hand.up()
            }
            try await turn()
            #expect(strokes.count == was)
        }
        hand.write(at: 500, finger: true)
        hand.land()
        try await turn()
        #expect(strokes.count == was + 1, "the finger writes again")
        hand.write(at: 600) { hand in
            NotebookCanvasView.letGoOfFingers(in: stack)
            hand.up()
        }
        hand.land()
        try await turn()
        #expect(strokes.count == was + 2, "the pencil's stroke is whole")
    }

    /// Another tool, or the ruler, taken while the pencil writes: the stroke is whole, and the next is the tool's.
    @Test func aToolTakenInTheMiddleOfAStrokeLosesNoInk() async throws {
        hand.write(at: 300) { hand in
            tools.tap(.highlighter)
            followNow()
            hand.move(to: CGPoint(x: 310, y: 330), force: 1.9)
            hand.up()
        }
        #expect(strokes.count == 1 && swells(strokes[0]) && strokes[0].ink.inkType == .pen)
        view.onePage = true
        #expect(view.mayTurn) // and the page is free to turn
        view.onePage = false
        hand.write(at: 400) { hand in
            #expect(hand.isPencilKits)
            hand.up()
        }
    }

    /// The lift of a stroke is never told, and the pencil is down again: both are there.
    @Test func aPencilThatComesDownWithoutALiftLosesNoInk() throws {
        hand.write(at: 300) { _ in }
        hand.write(at: 400)
        #expect(strokes.count == 2 && strokes.allSatisfy(swells) && !view.ours)
        #expect(abs(strokes[0].path[0].location.x - 300) < 1 && abs(strokes[1].path[0].location.x - 400) < 1)
        let (_, hand) = window()
        hand.write(at: 300) { _ in }
        hand.write(at: 400)
        #expect(strokes.count == 4 && strokes.allSatisfy(swells))
    }

    /// The hand lies down beside the pencil, and lifts while it writes.
    @Test func aPalmChangesNothingInTheStroke() throws {
        let watcher = view.paper.gestureRecognizers!.compactMap { $0 as? RestWatcher }.first!
        hand.write(at: 300) { hand in
            let palm = Pencil()
            (palm.isFinger, palm.at) = (true, CGPoint(x: 600, y: 500))
            watcher.touchesBegan([palm], with: UIEvent())
            watcher.touchesMoved([palm], with: UIEvent())
            #expect(view.ours && strokes.isEmpty)
            hand.move(to: CGPoint(x: 300, y: 330), force: 2)
            watcher.touchesCancelled([palm], with: UIEvent())
            #expect(view.ours && strokes.isEmpty)
            hand.move(to: CGPoint(x: 300, y: 340), force: 2)
            hand.up()
        }
        #expect(strokes.count == 1 && swells(strokes[0]) && strokes[0].path.allSatisfy { $0.location.x < 310 })
        #expect(abs(strokes[0].path.last!.location.y - 340) < 1)
    }

    /// Undo under the pencil waits for the lift, and takes that stroke: none is left on the screen alone.
    @Test func undoInTheMiddleOfAStrokeTakesItOnceItLifts() async throws {
        hand.write(at: 300)
        hand.write(at: 400) { hand in
            view.undo()
            #expect(strokes.count == 1 && view.ours)
            hand.up()
        }
        try await until { strokes.count == 1 }
        #expect(abs(strokes[0].path[0].location.x - 300) < 1)
        try await until { view.line.isEmpty }
        view.redo()
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
    }

    /// Another window puts a page before this one while the pencil writes: the stroke stays on its page, where it was.
    @Test func pagesThatMoveUnderAStrokeWaitForItsLift() async throws {
        let page = notebook.pages[0].id, other = try #require(store.addPage(to: notebook.id))
        view.reload()
        try #require(view.layout.ids.first == page)
        let top = try #require(view.layout.origin(of: page))
        hand.write(at: 300) { hand in
            store.movePages([other], in: notebook.id, toLiveIndex: 0)
            view.reload()
            #expect(view.layout.ids.first == page && view.ours)
            hand.up()
        }
        #expect(strokes.count == 1)
        try await until { view.layout.ids.first == other }
        view.leave()
        let kept = store.drawing(notebook: notebook.id, page: page).strokes
        #expect(kept.count == 1 && kept.allSatisfy(swells) && store.drawing(notebook: notebook.id, page: other).strokes.isEmpty)
        let first = try #require(kept.first), at = first.path[0].location.applying(first.transform)
        #expect(abs(at.x - 300 + top.x) < 1 && abs(at.y - 200 + top.y) < 1)
        #expect(strokes.count == 1)
    }

    /// PencilKit loses a stroke that is not in the drawing yet when the drawing is set: the pages wait for one
    /// that is under the finger, and for one that lifted and takes long to land, however long.
    @Test(arguments: [false, true]) func pagesThatMoveWaitForAStrokeOfPencilKits(landsLate: Bool) async throws {
        let page = notebook.pages[0].id, other = try #require(store.addPage(to: notebook.id))
        fingersWrite()
        view.reload()
        func move() {
            store.movePages([other], in: notebook.id, toLiveIndex: 0)
            view.reload()
        }
        hand.write(at: 300, finger: true) { hand in
            #expect(hand.isPencilKits)
            if !landsLate { move() }
            hand.up()
        }
        if landsLate {
            try await Task.sleep(for: .milliseconds(2500))
            move()
        }
        #expect(view.layout.ids.first == page && view.things.isBusy()) // the ink of a picture waits too
        hand.land()
        try await until { view.layout.ids.first == other }
        view.leave()
        #expect(store.drawing(notebook: notebook.id, page: page).strokes.count == 1)
        #expect(store.drawing(notebook: notebook.id, page: other).strokes.isEmpty)
    }

    /// Nothing is put in the drawing before a line of PencilKit's that is still to come: that may lose it.
    @Test(arguments: [false, true]) func aPenThatFollowsALineStillToLandGoesAfterIt(fingers: Bool) async throws {
        if fingers { fingersWrite() }
        tools.tap(.highlighter)
        followNow()
        hand.write(at: 300)
        let marker = hand.stroke
        tools.tap(.ballPen)
        followNow()
        hand.write(at: 400)
        #expect(hand.isPencilKits && strokes.isEmpty)
        let line = hand.stroke
        hand.land(marker)
        hand.land(line)
        #expect(strokes.count == 2)
        try await until { !view.things.isBusy() }
        hand.write(at: 500)
        #expect(!hand.isPencilKits && strokes.count == 3) // and the next is the app's again
    }

    /// What may have been a tap may never land, and holds nothing up for long.
    @Test func aDotThatNeverLandsIsNotWaitedForForEver() async throws {
        fingersWrite()
        hand.down(CGPoint(x: 300, y: 200), force: 1, finger: true)
        hand.up()
        #expect(view.things.isBusy())
        try await until { !view.things.isBusy() }
    }

    /// Nor does the way of a finger that another one joined: the two scroll the page, and PencilKit
    /// may tell that the stroke ended only once both are gone.
    @Test func theFirstFingerOfAScrollIsNotWaitedForForEver() async throws {
        fingersWrite()
        hand.write(at: 300, finger: true) { hand in
            hand.join()
            hand.up()
        }
        #expect(view.things.isBusy())
        try await until { !view.things.isBusy() }
    }

    /// The writing window opens while the pencil writes: the pinch is the window's from then on.
    @Test func theWindowThatOpensUnderAStrokeKeepsThePinch() throws {
        hand.write(at: 300) { hand in
            handle.writing.open(on: view)
            hand.up()
        }
        #expect(strokes.count == 1 && !view.ours && view.paper.pinchGestureRecognizer?.isEnabled != true)
    }

    /// Nothing of the app's own pen holds on to a notebook that was written in and closed.
    @Test func aNotebookThatWasWrittenInIsLetGoOf() async throws {
        weak var gone: NotebookCanvasView?
        autoreleasepool {
            let other = NotebookCanvasView(store: store, notebookID: store.create(title: "חשבונאות").id, settings: defaults)
            other.tools = tools
            other.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
            other.layoutIfNeeded()
            gone = other
            Writer(other.paper).write(at: 300)
            #expect(other.paper.drawing.strokes.count == 1)
            other.leave()
        }
        try await until { gone == nil }
    }

    // MARK: What the pencil may have come for

    private func strip(around at: CGPoint) -> PageElement {
        PageElement(frame: CGRect(x: at.x - 10, y: at.y - 12, width: 120, height: 24), kind: .tape(TapeBody(points: [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)], width: 24, colour: [1, 0.8, 0.2, 1])))
    }

    /// On a strip that covers the page a tap is the strip's to open, and a line is written over it.
    @Test func onAStripATapLeavesNoDotAndALineIsWritten() throws {
        // Where the pencil says it is on the screen, whatever the zoom.
        let under = try #require(view.things.spot(CGPoint(x: 300, y: 200)))
        view.things.set([strip(around: under.at)], on: under.page)
        hand.down(CGPoint(x: 300, y: 200), force: 0.4)
        hand.move(to: CGPoint(x: 301, y: 200), force: 0.6)
        #expect(!view.ours && !hand.isPencilKits)
        hand.up()
        #expect(strokes.isEmpty && view.line.isEmpty)
        hand.write(at: 300)
        #expect(strokes.count == 1 && swells(strokes[0]) && abs(strokes[0].path[0].location.y - 200) < 0.01)
    }

    @Test func alongTheRulerPencilKitWrites() throws {
        view.paper.isRulerActive = true
        view.things.gate()
        hand.write(at: 300) { hand in
            #expect(hand.isPencilKits && !view.ours)
            hand.up()
        }
    }

    // MARK: Touches that come faster than PencilKit tells of them

    /// A line long enough that its beginning is drawn for good (`PressureLine.longest`).
    private func long(at x: CGFloat) {
        for i in 1...90 { hand.move(to: CGPoint(x: x + CGFloat(i % 3), y: 200 + CGFloat(i) * 2), force: 0.4 + 1.6 * CGFloat(i) / 90) }
    }

    @Test func theNextStrokeBeginsAtOnce() async throws {
        hand.down(CGPoint(x: 300, y: 200), force: 0.4)
        long(at: 300)
        hand.upAndDownAgain(at: CGPoint(x: 500, y: 200), force: 0.4)
        #expect(strokes.count == 1 && view.ours)
        let first = widths(strokes[0])
        long(at: 500)
        hand.up()
        #expect(strokes.count == 2 && strokes.allSatisfy(swells) && widths(strokes[0]) == first)
        #expect(strokes[0].path.creationDate < strokes[1].path.creationDate)
        try await until { view.line.isEmpty }
    }

    /// Where fingers write too, PencilKit may begin a stroke before the app knows it for a pencil's.
    @Test func pencilKitTellsOfAStrokeBeforeItsTouchIsSeen() async throws {
        fingersWrite()
        for x in [300, 500] as [CGFloat] {
            hand.down(CGPoint(x: x, y: 200), force: 0.4, early: true)
            #expect(view.ours && !hand.isPencilKits)
            long(at: x)
            #expect(!view.line.isEmpty)
            hand.up()
        }
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
        hand.write(at: 600, as: .level, finger: true) { hand in
            #expect(hand.isPencilKits && view.line.isEmpty)
            hand.up()
        }
        hand.land()
        #expect(strokes.count == 3)
    }

    @Test func theWritingWindowIsWrittenInAsFast() async throws {
        let (strip, hand) = window()
        func long(at x: CGFloat) {
            for i in 1...90 { hand.move(to: CGPoint(x: x + CGFloat(i % 3), y: 200 + CGFloat(i)), force: 0.4 + 1.6 * CGFloat(i) / 90) }
        }
        hand.down(CGPoint(x: 300, y: 200), force: 0.4)
        long(at: 300)
        hand.upAndDownAgain(at: CGPoint(x: 340, y: 200), force: 0.4)
        long(at: 340)
        hand.up()
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
        // Left in the middle of a stroke it keeps that one too.
        hand.write(at: 380) { _ in }
        view.left()
        #expect(strokes.count == 3 && strip.line.isEmpty == false)
    }

    private func window() -> (WritingWindowStrip, Writer) {
        handle.writing.open(on: view)
        let strip = handle.writing.strip
        strip.frame = CGRect(x: 0, y: 0, width: 1180, height: handle.writing.height)
        strip.layoutIfNeeded()
        strip.restedAtLift = { 0 }
        return (strip, Writer(strip.canvas))
    }

    // MARK: What it joins

    /// One step for a stroke, at any moment after the lift, and its line goes with it.
    @Test func undoTakesTheStrokeAndItsLineAwayAndRedoBringsItAsItWas() async throws {
        for wait in [0, 60, 200, 400] {
            hand.write(at: 300)
            let was = widths(strokes[0])
            try await Task.sleep(for: .milliseconds(wait))
            view.undo()
            #expect(strokes.isEmpty && view.line.isEmpty && !view.paper.undoManager!.canUndo)
            view.redo()
            #expect(strokes.map(widths) == [was])
            view.undo()
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(strokes.isEmpty)
    }

    @Test func aSteadiedLineSwellsAndComesBackAsItWasSeen() async throws {
        tools.style.smoothing = .high
        try await turn()
        hand.write(at: 300)
        #expect(strokes.count == 1 && swells(strokes[0]))
        // Held at its end it is a straight line, and one undo brings back the one that was drawn.
        view.restedAtLift = { 2 }
        hand.write(at: 500)
        hand.land()
        try await until { strokes.count == 1 }
        view.undo()
        #expect(strokes.count == 2 && swells(strokes[1]))
    }

    @Test func theOtherHalfOfTheWindowHasTheSameLine() async throws {
        let other = NotebookCanvasView(store: store, notebookID: notebook.id, settings: defaults)
        other.frame = CGRect(x: 0, y: 0, width: 590, height: 750)
        other.layoutIfNeeded()
        hand.write(at: 300)
        hand.land()
        view.flush()
        try await until { other.paper.drawing.strokes.count == 1 }
        #expect(swells(other.paper.drawing.strokes[0]))
        other.close()
    }

    @Test func whatIsWrittenInTheWritingWindowSwellsToo() async throws {
        let (strip, hand) = window()
        for x in [300, 340] as [CGFloat] {
            hand.write(at: x) { hand in
                #expect(!strip.line.isEmpty)
                hand.up()
            }
            hand.land()
        }
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
        try await until { strip.canvas.drawing.strokes.count == 2 }
        #expect(strip.canvas.drawing.strokes.allSatisfy(swells))
        try await until { strip.line.isEmpty }
    }

    @Test func aFigureThatThePencilHeldTakesTheLinesPlace() async throws {
        let watcher = view.paper.gestureRecognizers!.compactMap { $0 as? RestWatcher }.first!
        hand.down(CGPoint(x: 300, y: 200), force: 0.5)
        for i in 1...30 { hand.move(to: CGPoint(x: 300 + CGFloat(i) * 8, y: 200 + CGFloat(i) * 4), force: 0.5 + CGFloat(i) / 20) }
        #expect(!view.line.isEmpty)
        try #require(view.held.make(watcher.steps, pages: view.layout.slots.map(\.frame)))
        #expect(view.line.isEmpty)
        hand.move(to: CGPoint(x: 560, y: 330), force: 1)
        #expect(view.line.isEmpty)
        hand.up()
        view.undo() // comes a moment later: PencilKit might still have a stroke on its way
        try await until { !strokes.isEmpty }
        // The stroke as it was drawn, wide enough to be seen.
        #expect(strokes.count == 1 && swells(strokes[0]))
    }

    /// Of the thinnest pen too: a point of a size of 2 or less is not seen.
    @Test(arguments: [0.9, 1.3, 2.7, 5] as [CGFloat]) func aStrokeMadeOfTheTouchIsAsWideAsThePens(_ width: CGFloat) throws {
        func steps(_ force: (Int) -> CGFloat) -> [HeldFigure.Step] {
            (0..<20).map { HeldFigure.Step(place: CGPoint(x: CGFloat($0) * 5, y: 10), time: Double($0) * 0.01, force: force($0), azimuth: 0, altitude: 1) }
        }
        let even = try #require(HeldFigure.stroke(steps { _ in 1 }, tool: PKInkingTool(.pen, color: .black, width: width)))
        #expect(widths(even).allSatisfy { abs($0 - PenPressure.middle(width)) < 0.01 })
        let pressed = try #require(HeldFigure.stroke(steps { 0.4 + CGFloat($0) * 0.09 }, tool: PKInkingTool(.pen, color: .black, width: width)))
        #expect(swells(pressed))
        let round = try #require(HeldFigure.stroke(steps { _ in 1 }, tool: PKInkingTool(.monoline, color: .black, width: width)))
        #expect(widths(round).allSatisfy { abs($0 - 2 * width) < 0.01 })
    }

    @Test func theLassoMovesItWithItsWidths() async throws {
        hand.write(at: 300)
        hand.land()
        tools.tap(.lasso)
        try await turn()
        let page = notebook.pages[0].id, origin = view.lasso.origin(of: page)
        view.lasso.take([(270, 180), (340, 180), (340, 340), (270, 340)].map { CGPoint(x: $0.0 - origin.x, y: $0.1 - origin.y) }, on: page)
        #expect(view.lasso.selection?.ink == [0])
        func content(_ x: CGFloat, _ y: CGFloat) -> CGPoint { view.paper.convert(view.things.onScreen(CGPoint(x: x - origin.x, y: y - origin.y), of: page), from: view.things) }
        view.lasso.start([content(301, 260)])
        view.lasso.go(on: [content(330, 260)])
        view.lasso.go(on: [content(381, 260)])
        view.lasso.end(at: [content(381, 260)])
        let way = try #require(strokes.first?.transform)
        #expect(strokes.count == 1 && swells(strokes[0]) && abs(way.tx + strokes[0].path[0].location.x - 380) < 8)
        view.undo()
        #expect(strokes.count == 1 && swells(strokes[0]) && abs(strokes[0].path[0].location.applying(strokes[0].transform).x - 300) < 1)
    }

    /// Crossed out at once, and brought back: it is as it was seen.
    @Test func aScribbleTakesItOffAndUndoBringsItWithItsWidths() async throws {
        defaults.set(true, forKey: InputSettings.scribbleErases)
        hand.write(at: 300)
        hand.land()
        scribble()
        hand.up()
        #expect(strokes.isEmpty)
        try await until { view.line.isEmpty }
        hand.write(at: 500)
        view.undo()
        view.undo()
        #expect(strokes.count == 1 && swells(strokes[0]))
    }

    /// Back and forth over the line at 300.
    private func scribble() {
        hand.down(CGPoint(x: 260, y: 200), force: 0.4)
        for i in 1...24 {
            let (from, to) = (CGFloat(i % 2 == 0 ? 340 : 260), CGFloat(i % 2 == 0 ? 260 : 340))
            for step in 1...5 { hand.move(to: CGPoint(x: from + (to - from) * CGFloat(step) / 5, y: 195 + CGFloat(i) * 5), force: 1.5) }
        }
    }

    /// On a board of dots the ink goes onto them, in the frame of the lift too.
    @Test func onADottedBoardTheInkGoesOntoTheDots() async throws {
        defaults.set(true, forKey: InputSettings.inkToDots)
        let board = store.createBoard(title: "לוח")
        let other = NotebookCanvasView(store: store, notebookID: board.id, settings: defaults)
        other.tools = tools
        other.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        other.layoutIfNeeded()
        other.restedAtLift = { 0 }
        let hand = Writer(other.paper), at = other.paper.contentOffset, zoom = other.paper.zoomScale
        func place(_ i: CGFloat) -> CGPoint { CGPoint(x: (at.x + 300) / zoom + i * 4, y: (at.y + 300) / zoom + 3) }
        hand.down(place(0), force: 0.5)
        for i in 1...40 { hand.move(to: place(CGFloat(i)), force: 0.5 + CGFloat(i) / 40) }
        hand.up()
        let ink = other.paper.drawing.strokes
        #expect(ink.count == 1 && !hand.isPencilKits)
        other.undo()
        #expect(other.paper.drawing.strokes.isEmpty)
        other.close()
    }

    // MARK: What else goes by the ink

    @Test func aPlaceClosedByItIsFilledAndTheRestingPenLeavesNoLine() async throws {
        let corners = [CGPoint(x: 300, y: 200), CGPoint(x: 420, y: 200), CGPoint(x: 420, y: 320), CGPoint(x: 300, y: 320), CGPoint(x: 300, y: 198)]
        hand.down(corners[0], force: 0.4)
        for (a, b) in zip(corners, corners.dropFirst()) {
            for i in 1...12 { hand.move(to: CGPoint(x: a.x + (b.x - a.x) * CGFloat(i) / 12, y: a.y + (b.y - a.y) * CGFloat(i) / 12), force: 0.4 + CGFloat(i) / 12) }
        }
        hand.up()
        hand.land()
        try await Task.sleep(for: .milliseconds(150)) // no hand draws it in less
        hand.down(CGPoint(x: 360, y: 260), force: 0.4)
        hand.move(to: CGPoint(x: 360.2, y: 260), force: 0.9)
        #expect(!view.line.isEmpty)
        let page = notebook.pages[0].id
        try await until { !store.elements(notebook: notebook.id, page: page).isEmpty }
        hand.move(to: CGPoint(x: 360.3, y: 260), force: 1.2)
        hand.up()
        try await until { view.line.isEmpty }
        #expect(strokes.count == 1)
        let fill = try #require(store.elements(notebook: notebook.id, page: page).first)
        #expect(abs(fill.frame.width - 120) < 6 && abs(fill.frame.height - 120) < 6)
    }

    /// The line that lies over the canvas, as the screen has it.
    private func shown() -> Picture { Picture(view.line.bounds.size, scale: 2) { view.line.layer.render(in: $0) } }

    @Test func onDarkPaperTheLineIsLightAsItsInkIs() async throws {
        store.setPaper(.lined, color: .dark, pages: nil, in: notebook.id)
        view.reload()
        try #require(view.paper.overrideUserInterfaceStyle == .dark)
        hand.write(at: 300)
        let zoom = view.paper.zoomScale, offset = view.paper.contentOffset
        let live = shown().row(300 * zoom - offset.y)
        #expect(live.width > 1 && live.light > 0.8)
        hand.land()
        var ink: UIImage?
        UITraitCollection(userInterfaceStyle: .dark).performAsCurrent { ink = view.paper.drawing.image(from: CGRect(x: 250, y: 200, width: 100, height: 140), scale: 4) }
        let kept = Picture(CGSize(width: 100, height: 140)) { _ in ink!.draw(at: .zero) }.row(100)
        #expect(abs(kept.light - live.light) < 0.05 && abs(kept.width - live.width / zoom) < 0.3)
    }

    /// The page is scrolled and zoomed before the widths came: the line lies where the ink is, as large.
    @Test func theLineGoesWithThePageWhenItIsMovedAndZoomed() async throws {
        hand.write(at: 300)
        let paper = view.paper, before = shown().row(300 * paper.zoomScale - paper.contentOffset.y), was = paper.zoomScale
        #expect(before.width > 0)
        paper.setZoomScale(2 * was, animated: false)
        paper.contentOffset = CGPoint(x: 120, y: 260)
        view.layoutIfNeeded()
        let after = shown().row(300 * paper.zoomScale - paper.contentOffset.y)
        #expect(abs(after.middle - (301 * paper.zoomScale - paper.contentOffset.x)) < 3)
        #expect(abs(after.width - 2 * before.width) < 0.8)
        hand.land()
        #expect(swells(strokes[0]))
    }

    @Test func itsMomentInTheRecordingIsTheOneItWasWrittenAt() async throws {
        let sound = UUID(), recording = UUID(), page = view.layout.slots[0]
        var book = RecordingBook()
        book.sounds = [.init(id: sound, file: "a.aac", seconds: 100)]
        book.spans = [.init(sound: sound, at: .now.addingTimeInterval(-20), seconds: 100)]
        book.recordings = [.init(id: recording, title: "הרצאה", made: .now, clips: [.init(sound: sound, from: 0, to: 100)])]
        func mark() async -> InkMark? {
            await InkMoments.marks(ink: view.paper.drawing, elements: [], pages: [.init(id: page.id, frame: page.frame)], book: book, map: book.map, first: nil).first
        }
        hand.write(at: 300)
        let kept = try #require(await mark())
        #expect(swells(strokes[0]) && abs(kept.second - 20) < 2 && abs(kept.lasted - 0.3) < 0.1)
    }

    @Test func theExportedPageHasTheWidths() throws {
        hand.write(at: 300)
        hand.land()
        view.leave()
        let made = try #require(store.notebook(notebook.id)), slot = view.layout.slots[0]
        let url = try PDFExport.write(made, store: store)
        let page = try #require(PDFDocument(url: url)?.page(at: 0))
        let size = page.bounds(for: .mediaBox).size, scale: CGFloat = 4
        let picture = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
        // Dark ink on white paper: the row is read as what is not white, between the rules of the page.
        let part = Picture(CGSize(width: 40, height: 160)) { context in
            picture.draw(in: CGRect(x: slot.origin.x - 280, y: slot.origin.y - 190, width: size.width, height: size.height))
        }
        func dark(_ y: CGFloat) -> CGFloat {
            let row = Int((y - 190) * part.scale) * part.wide * 4
            return (0..<part.wide).reduce(0) { $0 + (part.pixels[row + $1 * 4] < 110 ? 1 : 0) } / part.scale
        }
        func middle(_ from: Int) -> CGFloat { (0..<9).map { dark(CGFloat(from + $0)) }.sorted()[4] }
        print("MEASURE exported line: \(middle(204)) wide where it began, \(middle(308)) where it ended")
        #expect(middle(204) > 0.2 && middle(308) > 1.8 * middle(204))
    }

    /// A word after a word with hardly a pause, while the page is scrolled between them.
    @Test func whoWritesFastFindsEveryStroke() async throws {
        for i in 0..<60 {
            hand.down(CGPoint(x: 200 + CGFloat(i % 20) * 20, y: 200 + CGFloat(i / 20) * 150), force: 0.4)
            for step in 1...12 {
                hand.move(to: CGPoint(x: 200 + CGFloat(i % 20) * 20 + CGFloat(step % 3), y: 200 + CGFloat(i / 20) * 150 + CGFloat(step) * 8), force: 0.4 + CGFloat(step) / 8)
            }
            hand.up()
            #expect(strokes.count == i + 1)
            if i % 10 == 9 { view.paper.contentOffset.y += 7 }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(strokes.allSatisfy(swells) && zip(strokes, strokes.dropFirst()).allSatisfy { $0.path.creationDate < $1.path.creationDate })
        try await until { view.line.isEmpty }
    }

    // MARK: What stays as it was

    enum Same: CaseIterable { case finger, level, even, seeThrough, pencil, highlighter, fountain }

    @Test(arguments: Same.allCases) func theseAreDrawnByPencilKitAlone(_ what: Same) async throws {
        defaults.set(what != .finger, forKey: InputSettings.pencilPresses) // it was seen to press before
        switch what {
        case .finger: fingersWrite()
        case .level: defaults.set(false, forKey: InputSettings.pencilPresses)
        case .even: tools.style.even = true
        case .seeThrough: tools.style.opacity = 0.5
        case .pencil: tools.tap(.pencil)
        case .highlighter: tools.tap(.highlighter)
        case .fountain: tools.tap(.fountainPen)
        }
        try await turn()
        #expect(view.paper.tool as? PKInkingTool == tools.canvasTool as? PKInkingTool)
        var stroke: PKStroke!
        hand.write(at: 300, as: what == .level || what == .finger ? .level : .rising, finger: what == .finger) { hand in
            #expect(view.line.isEmpty)
            stroke = hand.stroke
            hand.up()
        }
        hand.land()
        try await Task.sleep(for: .milliseconds(500))
        #expect(strokes.count == 1 && zip(strokes[0].path, stroke.path).allSatisfy { abs($0.size.width - $1.size.width) < 0.01 })
    }

    @Test func whatIsWrittenAlreadyStaysAsItIs() async throws {
        let old = testInk(at: CGPoint(x: 100, y: 500)).strokes[0]
        view.paper.drawing = PKDrawing(strokes: [old])
        hand.write(at: 300)
        hand.land()
        #expect(strokes.count == 2 && widths(strokes[0]) == widths(old) && swells(strokes[1]))
    }

    // MARK: Time

    /// What the main thread does for each step of the pencil and at its lift, in a long notebook; and the
    /// page is where it was.
    @Test func aLongNotebookIsNoSlower() async throws {
        view.paper.drawing = PKDrawing(strokes: (0..<30_000).map { testInk(at: CGPoint(x: 60 + CGFloat($0 % 10) * 40, y: 60 + CGFloat($0 / 10) * 28)).strokes[0] })
        view.flush()
        let clock = ContinuousClock(), was = (view.paper.contentOffset, view.paper.zoomScale)
        func pencilKits(_ at: CGFloat) -> Double {
            hand.write(at: at, finger: true) { _ in }
            let up = clock.measure { hand.up() }
            let whole = PKDrawing(strokes: strokes + [hand.stroke])
            return (up + clock.measure { view.paper.drawing = whole }) / .milliseconds(1)
        }
        var steps: [Double] = []
        func own(_ at: CGFloat) -> Double {
            hand.down(CGPoint(x: at, y: 200), force: 0.4)
            for i in 1...300 {
                steps.append(clock.measure { hand.move(to: CGPoint(x: at + 20 * sin(CGFloat(i) / 9), y: 200 + CGFloat(i)), force: 0.4 + CGFloat(i % 60) / 40) } / .milliseconds(1))
            }
            return clock.measure { hand.up() } / .milliseconds(1)
        }
        fingersWrite()
        let before = (0..<5).map { pencilKits(300 + CGFloat($0)) }.sorted()[2]
        fingersWrite(false)
        let after = (0..<5).map { own(400 + CGFloat($0)) }.sorted()
        #expect(strokes.count == 30_010)
        steps.sort()
        print("MEASURE lift to ink with 30000 strokes: PencilKit's \(before) ms, the app's \(after[2]) ms, at most \(after[4]); a step of the pencil \(steps[steps.count / 2]) ms, one of a hundred over \(steps[steps.count * 99 / 100]), at most \(steps.last!)")
        #expect(after[2] < before + 8 * pace && steps[steps.count * 99 / 100] < 4 * pace)
        #expect(view.paper.contentOffset == was.0 && view.paper.zoomScale == was.1)
    }

    /// Ten seconds without a lift, at the pencil's own pace: its last steps come within a frame as its first do.
    @Test(arguments: [Smoothing.off, .low, .high]) func aLongStrokeIsNoSlowerAtItsEnd(_ smoothing: Smoothing) {
        tools.style.smoothing = smoothing
        followNow()
        let clock = ContinuousClock()
        hand.down(CGPoint(x: 200, y: 200), force: 0.4)
        let steps: [Double] = (1...2400).map { (i: Int) -> Double in
            let part = CGFloat(i), force = 0.4 + CGFloat(i % 60) / 40
            let place = CGPoint(x: 200 + part / 4, y: 260 + 40 * sin(part / 12))
            let took: Duration = clock.measure { hand.move(to: place, force: force) }
            return took / .milliseconds(1)
        }
        let up = clock.measure { hand.up() } / .milliseconds(1), last = steps.suffix(240).sorted()
        print("MEASURE a stroke of 2400 steps, smoothing \(smoothing): a step at its begin \(steps.prefix(240).sorted()[120]) ms, at its end \(last[120]) ms, one of a hundred over \(last[237]); the lift \(up) ms")
        #expect(strokes.count == 1)
        #expect(last[120] < 8 * pace)
    }

    /// The same of a line in dashes or dots, told of in parts: what lies still is not made again. That is asked of the
    /// layers and not of the clock: most of a step goes into finding the way along the whole line, which all of it
    /// anew does once as well, so for dots the two take nearly as long.
    @Test(arguments: [LineStyle.dashed, .dotted]) func aLongLineOfDashesIsNoSlowerAtItsEnd(_ style: LineStyle) throws {
        let pen = Nib(try #require(view.paper.tool as? PKInkingTool), width: 1, line: style), line = PressureLine(), clock = ContinuousClock()
        let steps = (0...2400).map { (i: Int) -> HeldFigure.Step in
            let part = CGFloat(i), place = CGPoint(x: 200 + part / 4, y: 260 + 40 * sin(part / 12))
            return HeldFigure.Step(place: place, time: Double(i) / 240, force: 0.4 + CGFloat(i % 60) / 40)
        }
        /// The layers of the line under the pencil: those that lie still, and last the one that is drawn anew with each step.
        func layers() -> [CALayer] { line.layer.sublayers?.first?.sublayers?.first?.sublayers ?? [] }
        for i in stride(from: 40, to: 2360, by: 40) { line.go(Array(steps[...i]), with: pen, smoothing: .off, on: view.paper) }
        let still = layers().dropLast()
        let last = (2360...2400).map { (i: Int) -> Double in
            let took: Duration = clock.measure { line.go(Array(steps[...i]), with: pen, smoothing: .off, on: view.paper) }
            return took / .milliseconds(1)
        }.sorted()
        let anew = clock.measure { PressureLine().go(steps, with: pen, smoothing: .off, on: view.paper) } / .milliseconds(1)
        print("MEASURE a line of 2400 steps, \(style): a step at its end \(last[20]) ms, at most \(last[40]), all of it \(anew)")
        #expect(last[20] < 8 * pace)
        // A line that is cut anew from its start has other layers from then on.
        let now = layers(), kept = now.starts(with: still) { $0 === $1 }
        #expect(!still.isEmpty && kept, "\(still.count) layers lay still, of \(now.count) now")
        // The line goes from 200 to 800. What a step draws is in its last quarter, however long it is.
        let tail = try #require((now.last as? CAShapeLayer)?.path).boundingBoxOfPath
        #expect(tail.minX > 650, "a step draws from \(tail.minX) on")
    }
}
#endif
