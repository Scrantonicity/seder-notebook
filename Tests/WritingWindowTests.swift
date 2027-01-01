#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The writing window: what is written in its strip is on the page, whole and once, whatever
/// the window does meanwhile; it moves on by itself, and never under a stroke.
@MainActor
struct WritingWindowTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let tools: ToolState
    let defaults: UserDefaults
    let manager = UndoManager()

    init() throws {
        notebook = store.create(title: "סטטיסטיקה א").id
        let name = "writing-window-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        self.defaults = defaults
        tools = ToolState(defaults: defaults, notebook: notebook)
    }

    /// A notebook on the screen with the window open on it.
    @MainActor
    struct Desk {
        let view: NotebookCanvasView
        let handle: CanvasHandle
        var window: WritingWindow { handle.writing }
        var strip: WritingWindowStrip { handle.writing.strip }
        /// The strokes of the page, and those the strip shows.
        var page: [PKStroke] { view.paper.drawing.strokes }
        var shown: [PKStroke] { strip.canvas.drawing.strokes }

        /// Both have the same strokes.
        var agree: Bool {
            page.count == shown.count && zip(page, shown).allSatisfy { $0.path.creationDate == $1.path.creationDate && $0.path.count == $1.path.count }
        }

        func down() { strip.canvasViewDidBeginUsingTool(strip.canvas) }

        /// PencilKit puts the stroke in the strip's drawing, and tells of it.
        func ink(_ stroke: PKStroke) {
            strip.canvas.drawing.strokes.append(stroke)
            strip.canvasViewDrawingDidChange(strip.canvas)
        }

        func up() { strip.canvasViewDidEndUsingTool(strip.canvas) }

        func write(_ stroke: PKStroke) {
            down()
            ink(stroke)
            up()
        }

        /// The pause after the lift passed.
        func pause() async { await strip.pausing?.value }

        /// A stroke across the window from `from` to `to`: shares of its width, from its left.
        func stroke(_ from: CGFloat, _ to: CGFloat) -> PKStroke {
            let rect = window.frame?.rect ?? .zero
            let points = Hand.path([CGPoint(x: rect.minX + rect.width * from, y: rect.midY), CGPoint(x: rect.minX + rect.width * to, y: rect.midY + 4)])
            let drawn = Hand.stroke(points)
            return PKStroke(ink: drawn.ink, path: PKStrokePath(controlPoints: drawn.path.map { $0 }, creationDate: .now))
        }
    }

    private func open() throws -> Desk {
        let view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        let handle = CanvasHandle()
        view.history = { [manager] _ in manager }
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        handle.writing.open(on: view)
        let desk = Desk(view: view, handle: handle)
        desk.strip.restedAtLift = { 0 }
        desk.strip.wait = { _ in await Task.yield() }
        desk.strip.frame = CGRect(x: 0, y: 0, width: 1180, height: handle.writing.height)
        desk.strip.layoutIfNeeded()
        try #require(handle.writing.isOpen && handle.writing.frame != nil)
        return desk
    }

    /// The run loop turns, and the undo step of the event that just passed closes.
    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }

    // MARK: The ink

    @Test func whatIsWrittenLargeIsOnThePageAsItWasDrawnAndIsOneStep() async throws {
        let desk = try open()
        let stroke = desk.stroke(0.9, 0.6)
        desk.write(stroke)
        try await turn()
        let kept = try #require(desk.page.count == 1 ? desk.page.first : nil)
        // In the page's own space and width: nothing was scaled on the way.
        #expect(zip(kept.path, stroke.path).allSatisfy { $0.location == $1.location && $0.size == $1.size })
        #expect(kept.path.count == stroke.path.count && desk.agree)

        desk.view.undo()
        try await turn()
        #expect(desk.page.isEmpty && desk.shown.isEmpty && !manager.canUndo)
        desk.view.redo()
        try await turn()
        #expect(desk.page.count == 1 && desk.agree)

        desk.view.flush()
        let page = try #require(store.notebook(notebook)?.livePages.first)
        #expect(store.drawing(notebook: notebook, page: page.id).strokes.count == 1)
    }

    @Test func aStrokeIsTakenOnceWhicheverPencilKitTellsOfFirst() async throws {
        let desk = try open()
        desk.down()
        desk.up()
        #expect(desk.page.isEmpty)
        desk.ink(desk.stroke(0.9, 0.7)) // told of only after the lift
        #expect(desk.page.count == 1 && desk.agree)
        desk.strip.canvasViewDrawingDidChange(desk.strip.canvas) // and told of twice
        desk.write(desk.stroke(0.7, 0.5))
        await desk.pause()
        #expect(desk.page.count == 2 && desk.agree)

        // The next stroke began before the one before it was told of.
        desk.down()
        desk.up()
        desk.down()
        desk.ink(desk.stroke(0.5, 0.4))
        #expect(desk.page.count == 3)
        desk.ink(desk.stroke(0.4, 0.3))
        desk.up()
        #expect(desk.page.count == 4 && desk.agree)
    }

    @Test func aStrokeThatNeverLandsIsNotWaitedForForEver() async throws {
        let desk = try open()
        desk.down()
        desk.up() // cancelled: nothing is told of
        desk.window.newLine()
        let before = try #require(desk.window.frame)
        // What waited happens. The pause may begin anew on its way, so it is the end that is waited for.
        try await until { desk.window.frame?.origin.y != before.origin.y }
        desk.write(desk.stroke(0.9, 0.7))
        #expect(desk.page.count == 1 && desk.agree)
    }

    @Test func withNoUndoTheInkIsStillPutOnThePage() throws {
        let desk = try open()
        desk.view.history = { _ in nil }
        desk.write(desk.stroke(0.9, 0.6))
        desk.write(desk.stroke(0.6, 0.4))
        #expect(desk.page.count == 2 && desk.agree)
    }

    // MARK: Moving on

    @Test func writingInTheZoneMovesTheWindowOnToTheLeftAfterThePause() async throws {
        let desk = try open()
        let start = try #require(desk.window.frame)
        desk.write(desk.stroke(0.9, 0.6))
        await desk.pause()
        #expect(desk.window.frame?.rect == start.rect) // short of the zone

        let crossing = desk.stroke(0.4, 0.05) // begins before the zone and ends in it
        desk.down()
        desk.ink(crossing)
        #expect(desk.window.frame?.rect == start.rect) // never under a stroke
        desk.up()
        #expect(desk.window.frame?.rect == start.rect) // and not at once
        await desk.pause()
        let next = try #require(desk.window.frame)
        #expect(next.rect.minX < start.rect.minX && next.origin.y == start.origin.y)
        // The stroke that crossed is whole, and what was in the zone is at the start of the window.
        let kept = try #require(desk.page.last)
        #expect(kept.path.count == crossing.path.count && kept.path.first?.location == crossing.path.first?.location && desk.agree)
        #expect(abs(next.rect.maxX - start.zoneRect.maxX) < 0.01)
        await desk.pause()
        #expect(desk.window.frame?.rect == next.rect) // once
    }

    @Test func fromLeftToRightItMovesOnToTheRight() async throws {
        let desk = try open()
        desk.window.back()
        desk.window.newLine()
        desk.window.turn()
        for _ in 0..<2 { desk.window.back() } // away from the page's right edge
        let start = try #require(desk.window.frame)
        #expect(!start.leftward)
        desk.write(desk.stroke(0.4, 0.05)) // the zone is at the other side
        await desk.pause()
        #expect(desk.window.frame?.rect == start.rect)
        desk.write(desk.stroke(0.5, 0.95))
        await desk.pause()
        #expect(try #require(desk.window.frame).rect.minX > start.rect.minX)
        #expect(desk.page.count == 2 && desk.agree)
    }

    @Test func thePencilDownAgainInThePausePutsTheMoveOff() async throws {
        let desk = try open()
        let start = try #require(desk.window.frame)
        desk.write(desk.stroke(0.3, 0.05))
        let first = desk.strip.pausing
        desk.down() // a dot over the letter
        await first?.value
        #expect(desk.window.frame?.rect == start.rect)
        desk.window.advance() // and a key touched by the hand that writes does nothing
        desk.window.newLine()
        #expect(desk.window.frame?.rect == start.rect)
        desk.ink(desk.stroke(0.5, 0.45))
        desk.up()
        #expect(desk.window.frame?.rect == start.rect)
        await desk.pause()
        #expect(desk.window.frame?.rect != start.rect)
        #expect(desk.page.count == 2 && desk.agree)
    }

    @Test func aStrokeWrittenRightAfterAMoveIsWhereTheWindowStandsNow() async throws {
        let desk = try open()
        desk.write(desk.stroke(0.3, 0.05))
        await desk.pause()
        let next = try #require(desk.window.frame)
        let canvas = desk.strip.canvas
        #expect(abs(canvas.contentOffset.x - next.origin.x * next.zoom) < 1 && abs(canvas.contentOffset.y - next.origin.y * next.zoom) < 1)
        #expect(abs(canvas.zoomScale - next.zoom) < 0.001)
        desk.write(desk.stroke(0.9, 0.7))
        let last = try #require(desk.page.last)
        #expect(next.rect.insetBy(dx: -4, dy: -4).contains(last.renderBounds) && desk.agree)
    }

    @Test func atTheEndOfTheLineItGoesToTheStartOfTheNextOne() async throws {
        let desk = try open()
        let start = try #require(desk.window.frame)
        for _ in 0..<8 where desk.window.frame?.atLineEnd == false { desk.window.advance() }
        let end = try #require(desk.window.frame)
        #expect(end.atLineEnd && end.origin.y == start.origin.y)
        desk.write(desk.stroke(0.3, 0.05))
        await desk.pause()
        let next = try #require(desk.window.frame)
        #expect(abs(next.origin.x - start.origin.x) < 0.01 && next.origin.y > start.origin.y)
        #expect(desk.page.count == 1 && desk.agree)
    }

    // MARK: Undo

    @Test func undoAcrossAMoveTakesOneStrokeAtATime() async throws {
        let desk = try open()
        desk.write(desk.stroke(0.9, 0.6))
        try await turn()
        desk.write(desk.stroke(0.4, 0.05))
        await desk.pause()
        try await turn()
        desk.write(desk.stroke(0.8, 0.6))
        try await turn()
        #expect(desk.page.count == 3)
        for left in [2, 1, 0] {
            desk.view.undo()
            try await turn()
            #expect(desk.page.count == left && desk.agree)
        }
        #expect(!manager.canUndo)
        for back in [1, 2, 3] {
            desk.view.redo()
            try await turn()
            #expect(desk.page.count == back && desk.agree)
        }
    }

    @Test func undoWhileThePencilIsDownWaitsForItInTheStrip() async throws {
        let desk = try open()
        desk.write(desk.stroke(0.9, 0.7))
        try await turn()
        desk.down()
        desk.view.undo()
        #expect(desk.page.isEmpty && desk.shown.count == 1) // the strip is not set under the stroke
        try await turn()
        let second = desk.stroke(0.6, 0.4)
        desk.ink(second)
        desk.up()
        await desk.pause()
        #expect(desk.page.count == 1 && desk.page.first?.path.creationDate == second.path.creationDate && desk.agree)
    }

    @Test func aStrokeHeldAtItsEndIsALineAndOneUndoBringsItBackAsDrawn() async throws {
        let desk = try open()
        desk.strip.restedAtLift = { 5 }
        let stroke = desk.stroke(0.9, 0.3)
        desk.write(stroke)
        try await turn()
        try await turn()
        await desk.pause()
        #expect(desk.page.count == 1 && desk.page.first?.path.count != stroke.path.count && desk.agree)
        desk.view.undo()
        try await turn()
        #expect(desk.page.count == 1 && desk.page.first?.path.count == stroke.path.count && desk.agree)
        desk.view.undo()
        try await turn()
        #expect(desk.page.isEmpty && desk.agree)
    }

    @Test func theEraserWorksInTheWindowAndIsOneStep() async throws {
        let desk = try open()
        for from in [0.9, 0.7, 0.5] {
            desk.write(desk.stroke(from, from - 0.1))
            try await turn()
        }
        tools.tap(.eraser)
        try await turn()
        #expect(desk.window.isOpen && desk.strip.canvas.tool is PKEraserTool)
        desk.down()
        for _ in 0..<2 { // two strokes, one after the other, under one pass of the eraser
            desk.strip.canvas.drawing.strokes.removeFirst()
            desk.strip.canvasViewDrawingDidChange(desk.strip.canvas)
        }
        #expect(desk.page.count == 3)
        desk.up()
        #expect(desk.page.count == 1 && desk.agree)
        try await turn()
        desk.view.undo()
        try await turn()
        #expect(desk.page.count == 3 && desk.agree)
    }

    // MARK: Opening and closing

    @Test func aToolThatDoesNotWriteClosesTheWindow() async throws {
        let desk = try open()
        #expect(!desk.view.paper.drawingGestureRecognizer.isEnabled) // the page is not written on meanwhile
        tools.tap(.highlighter)
        try await turn()
        #expect(desk.window.isOpen && (desk.strip.canvas.tool as? PKInkingTool)?.inkType == .marker)
        tools.tap(.lasso)
        try await turn()
        #expect(!desk.window.isOpen && desk.window.frame == nil)
        #expect(!desk.view.paper.drawingGestureRecognizer.isEnabled) // the lasso's touch is the app's own
        #expect(!desk.view.things.isLent && desk.window.covered(safeBottom: 20) == 0)
        // With a pen the page is written on again.
        tools.tap(.highlighter)
        try await turn()
        #expect(!desk.window.isOpen && desk.view.paper.drawingGestureRecognizer.isEnabled)
        tools.tap(.lasso)
        try await turn()
        // Opened again with the lasso in hand, the last pen comes to hand.
        desk.window.open(on: desk.view)
        #expect(desk.window.isOpen && tools.tool == .highlighter && desk.strip.canvas.tool is PKInkingTool)
    }

    @Test func closingWaitsForTheStrokeUnderWay() async throws {
        let desk = try open()
        desk.down()
        desk.window.close()
        #expect(desk.window.isOpen)
        desk.ink(desk.stroke(0.9, 0.6))
        desk.up()
        #expect(!desk.window.isOpen && desk.page.count == 1)
        // And it opens where it was.
        desk.window.open(on: desk.view)
        #expect(desk.page.count == 1 && desk.agree)
    }

    @Test func itOpensWhereItWasAndKeepsItsHeight() throws {
        let desk = try open()
        desk.window.newLine()
        desk.window.advance()
        desk.window.setHeight(300)
        let frame = try #require(desk.window.frame)
        desk.window.close()
        desk.window.open(on: desk.view)
        #expect(desk.window.height == 300)
        #expect(desk.window.frame?.origin.y == frame.origin.y)
        desk.window.setHeight(5000)
        #expect(desk.window.height == 375) // half the screen's height
    }

    @Test func aTapOnThePageBringsTheWindowThere() throws {
        let desk = try open()
        desk.window.move(to: CGPoint(x: 300, y: 500))
        let rect = try #require(desk.window.frame?.rect)
        #expect(abs(rect.midX - 300) < 0.01 && abs(rect.midY - 500) < 0.01)
        // Dragged by hand, and resized: twice the width of the page is in the strip.
        desk.window.grab()
        desk.window.drag(by: CGSize(width: 40, height: -60))
        #expect(abs((desk.window.frame?.rect.midX ?? 0) - 340) < 0.01)
        desk.window.letGo()
        desk.window.grab()
        desk.window.resize(by: 2)
        desk.window.letGo()
        #expect(abs((desk.window.frame?.rect.width ?? 0) - rect.width * 2) < 0.01)
    }

    @Test func itStaysOnItsPageWhenPagesMoveAndClosesWhenThePageGoes() async throws {
        let first = try #require(store.notebook(notebook)?.livePages.first?.id)
        let second = try #require(store.addPage(to: notebook, after: first))
        let desk = try open()
        desk.write(desk.stroke(0.9, 0.7))
        let y = try #require(desk.window.frame?.origin.y)
        #expect(desk.window.frame?.page == first)
        store.movePages([second], in: notebook, toLiveIndex: 0)
        desk.view.reload()
        #expect(desk.window.frame?.page == first && (desk.window.frame?.origin.y ?? 0) > y + 1000)
        #expect(desk.page.count == 1 && desk.agree)
        store.trashPages([first], in: notebook)
        desk.view.reload()
        #expect(!desk.window.isOpen)
    }

    // MARK: A stroke that PencilKit is late with, or silent about

    /// Fingers write, so the strokes are PencilKit's.
    private func finger() throws -> (Desk, Writer) {
        defaults.set(true, forKey: InputSettings.fingerDraws)
        let desk = try open(), hand = Writer(desk.strip.canvas)
        try #require(hand.canvas.drawingGestureRecognizer.isEnabled)
        return (desk, hand)
    }

    /// The strip takes what the page has by setting its drawing, and PencilKit loses a stroke that is still to land there.
    @Test func aStrokeThatTakesLongToLandIsWaitedFor() async throws {
        let (desk, hand) = try finger()
        hand.write(at: 300, finger: true)
        desk.view.paper.change(InkChange(put: [(0, desk.stroke(0.9, 0.7))]), undoManager: manager)
        try await Task.sleep(for: .milliseconds(2500))
        #expect(desk.page.count == 1 && desk.shown.isEmpty)
        hand.land()
        try await until { desk.page.count == 2 && desk.agree }
    }

    /// The hand is ahead of PencilKit: the first stroke lands when the second has lifted. The page makes dashes of it,
    /// which the strip takes, and not before the second is there too.
    @Test func theSecondOfTwoLateStrokesIsWaitedForToo() async throws {
        tools.style.line = .dashed
        let (desk, hand) = try finger()
        hand.write(at: 300, finger: true)
        let first = hand.stroke
        try await turn()
        hand.write(at: 400, finger: true)
        let second = hand.stroke
        hand.land(first)
        try await turn()
        #expect(desk.shown.count == 1 && desk.strip.isBusy)
        hand.land(second)
        try await until { desk.agree }
        #expect(Set(desk.page.map(\.path.creationDate)).count == 2)
    }

    /// The notebook closes, or the app leaves, before the stroke is in the strip's drawing: it is on the page, once.
    @Test(arguments: [false, true], [false, true]) func aStrokeStaysWhenTheNotebookOrTheAppGoesBeforeItLands(closes: Bool, lifted: Bool) async throws {
        let (desk, hand) = try finger(), page = desk.view.layout.ids[0]
        func kept() -> Int { NotebookStore(directory: store.directory).drawing(notebook: notebook, page: page).strokes.count }
        hand.write(at: 300, finger: true) { if lifted { $0.up() } }
        desk.view.leave()
        #expect(kept() == 1)
        if closes { desk.view.close() } else { desk.view.left() }
        #expect(desk.page.count == 1 && kept() == 1)
        if lifted { hand.land(anyway: true) } else { hand.cancel() }
        try await until { closes || desk.agree }
        desk.view.leave()
        #expect(desk.page.count == 1 && kept() == 1)
    }

    /// The page has the copy of a stroke, and PencilKit brings the stroke to the strip all the same, over that copy or under it.
    @Test(arguments: [false, true]) func aStrokeThatComesWhenItsCopyIsThereIsThereOnce(under: Bool) async throws {
        let (desk, hand) = try finger()
        hand.write(at: 500, finger: true)
        hand.land()
        hand.write(at: 300, finger: true)
        desk.view.left()
        try await until { desk.page.count == 2 && desk.agree }
        hand.land(anyway: true, under: under)
        try await until { desk.agree }
        #expect(desk.page.count == 2)
    }

    /// The window's strip goes from the screen under the hand. As on the page: the touch is taken away while it goes, or after.
    @Test(arguments: [true, false]) func aStrokeStaysWhenTheStripGoesFromTheScreen(first: Bool) throws {
        let (desk, hand) = try finger(), window = UIWindow(frame: desk.view.frame), going = Going()
        desk.strip.addSubview(going)
        window.addSubview(desk.strip)
        window.isHidden = false
        defer { window.isHidden = true }
        hand.write(at: 300, finger: true) { _ in }
        going.onGo = { if first { hand.cancel() } }
        desk.strip.removeFromSuperview()
        if !first { hand.cancel() }
        #expect(desk.page.count == 1)
    }

    /// A dot that takes longer than a tap is waited for is on the page all the same.
    @Test func aDotOfTheWindowThatNeverLandsIsOnThePage() async throws {
        let (desk, hand) = try finger()
        hand.down(CGPoint(x: 300, y: 200), force: 1, finger: true)
        hand.up()
        try await until { desk.page.count == 1 && desk.agree }
    }

    /// The pencil alone writes from the middle of a finger's stroke on: PencilKit lets go of it, and says nothing.
    /// The window is not held by it once the finger lifts.
    @Test func aStrokeWhoseEndIsNotToldHoldsNothingUp() async throws {
        let (desk, hand) = try finger()
        hand.write(at: 300, finger: true) { hand in
            defaults.set(false, forKey: InputSettings.fingerDraws)
            desk.view.showTools()
            #expect(!hand.canvas.drawingGestureRecognizer.isEnabled && desk.strip.writing)
            hand.up(told: false)
        }
        #expect(!desk.strip.writing)
        let y = try #require(desk.window.frame?.origin.y)
        desk.window.newLine()
        try await until { desk.window.frame?.origin.y != y }
    }
}
#endif
