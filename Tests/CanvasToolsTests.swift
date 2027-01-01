#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The canvas and the writing tools: it draws with the tool in hand, finishes each stroke of a
/// pen once, and takes strokes back and puts them back. With Apple's tray asked for in the
/// settings it is left to the tray, as it was before the app had tools of its own.
@MainActor
struct CanvasToolsTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let tools: ToolState
    /// The choices of this test alone.
    let defaults: UserDefaults
    /// The canvas has its window's undo manager; a test has no window.
    let manager = UndoManager()
    let drawn = Hand.stroke(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 322)]), by: 2), width: 4)

    init() throws {
        notebook = store.create(title: "סטטיסטיקה א").id
        let name = "canvas-tools-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        self.defaults = defaults
        tools = ToolState(defaults: defaults, notebook: notebook)
    }

    private func open() throws -> (view: NotebookCanvasView, canvas: PKCanvasView, handle: CanvasHandle) {
        let view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        let handle = CanvasHandle()
        view.history = { [manager] _ in manager }
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        return (view, try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first), handle)
    }

    /// The run loop turns: the undo step of the event that just passed closes, and whoever
    /// follows the tools has heard of a change.
    private func turn() async throws {
        try await Task.sleep(for: .milliseconds(30))
    }

    /// PencilKit adds the stroke to the drawing and registers the step that takes it away.
    private func add(_ stroke: PKStroke, to canvas: PKCanvasView) {
        manager.registerUndo(withTarget: canvas) { [self] canvas in
            manager.registerUndo(withTarget: canvas) { [self] canvas in add(stroke, to: canvas) }
            canvas.drawing.strokes.removeLast()
        }
        canvas.drawing.strokes.append(stroke)
    }

    /// The stroke as drawn this moment: PencilKit dates a stroke by when the pencil came down.
    private func now(_ stroke: PKStroke) -> PKStroke {
        PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: stroke.path.map { $0 }, creationDate: .now))
    }

    /// The pencil comes down, draws `stroke` and lifts, as PencilKit tells the canvas of it:
    /// the stroke is in the drawing before the lift is told, or only after.
    private func pencilDraws(_ stroke: PKStroke, on view: NotebookCanvasView, _ canvas: PKCanvasView, addedAfterLift: Bool = false) {
        view.canvasViewDidBeginUsingTool(canvas)
        if addedAfterLift { view.canvasViewDidEndUsingTool(canvas) }
        add(now(stroke), to: canvas)
        view.canvasViewDrawingDidChange(canvas)
        if !addedAfterLift { view.canvasViewDidEndUsingTool(canvas) }
    }

    @Test func theCanvasDrawsWithTheToolInHandAndFollowsEveryChange() async throws {
        let (view, canvas, _) = try open()
        #expect(!view.systemTools)
        // A notebook never written in: the ball pen, black, its middle width.
        var pen = try #require(canvas.tool as? PKInkingTool)
        #expect(pen.inkType == .pen && abs(pen.width - 3) < 0.01)

        tools.tap(.highlighter)
        try await turn()
        pen = try #require(canvas.tool as? PKInkingTool)
        #expect(pen.inkType == .marker && abs(pen.width - 20) < 0.01)
        tools.chooseWidth(2)
        tools.chooseColour(1)
        try await turn()
        pen = try #require(canvas.tool as? PKInkingTool)
        #expect(abs(pen.width - 32) < 0.01)
        #expect(pen.color == (ToolState.canvasTool(.highlighter, tools.style) as? PKInkingTool)?.color)
        tools.setWidth(15)
        try await turn()
        #expect(abs(((canvas.tool as? PKInkingTool)?.width ?? 0) - 15) < 0.01)

        tools.tap(.eraser)
        try await turn()
        #expect((canvas.tool as? PKEraserTool)?.eraserType == .vector)
        tools.style.eraser = .part
        try await turn()
        #expect((canvas.tool as? PKEraserTool)?.eraserType == .fixedWidthBitmap)
        tools.tap(.lasso)
        try await turn()
        #expect(canvas.tool is PKLassoTool)
        tools.tap(.pencil)
        try await turn()
        #expect((canvas.tool as? PKInkingTool)?.inkType == .pencil)
        #expect(!view.systemTools) // the canvas view is alive to here
    }

    /// Stands between the canvas and its view, and counts the times PencilKit tells that the
    /// drawing changed: once for every time anything sets it.
    final class Counting: NSObject, PKCanvasViewDelegate {
        let view: NotebookCanvasView
        var changes = 0

        init(_ view: NotebookCanvasView) { self.view = view }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            changes += 1
            view.canvasViewDrawingDidChange(canvasView)
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { view.canvasViewDidBeginUsingTool(canvasView) }
        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) { view.canvasViewDidEndUsingTool(canvasView) }
    }

    /// A tool that is not steadied is PencilKit's own: with a whole line, no steadying and the pencil
    /// lifted without resting, nothing is put in the place of a finished stroke. The drawing is not
    /// set, and the stroke is the one undo step PencilKit made of it. As the tools come they are
    /// steadied a little, so the student turns that off for this.
    @Test func withNoSteadyingAFinishedStrokeIsLeftToPencilKit() async throws {
        for kind in ToolKind.allCases {
            guard let ink = kind.inkType else { continue }
            let (view, canvas, _) = try open()
            tools.tap(kind)
            try await turn()
            #expect(tools.style == kind.defaultStyle && tools.style.smoothing == .low && tools.style.line == .solid && !tools.style.alwaysStraight, "\(kind)")
            tools.style.smoothing = .off
            try await turn()
            #expect((canvas.tool as? PKInkingTool)?.inkType == ink)
            let counting = Counting(view)
            canvas.delegate = counting

            // What setting the drawing once sounds like.
            canvas.drawing = PKDrawing(strokes: [drawn])
            let once = counting.changes
            try #require(once > 0, "PencilKit does not tell of a drawing that is set: this test would see nothing")
            canvas.drawing = PKDrawing()
            manager.removeAllActions()

            for rested in [0, 0.5] { // lifted at once, and after a rest shorter than a hold
                view.restedAtLift = { rested }
                counting.changes = 0
                let stroke = now(Hand.stroke(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 322)]), by: 2), ink: ink, width: kind.widths[1]))
                counting.canvasViewDidBeginUsingTool(canvas)
                add(stroke, to: canvas) // the pencil's own stroke: the one time the drawing is set
                counting.canvasViewDidEndUsingTool(canvas)
                try await turn()
                try await turn()
                #expect(counting.changes == once, "\(kind), rested \(rested): the drawing was set \(counting.changes / once) times")
                let kept = try #require(canvas.drawing.strokes.count == 1 ? canvas.drawing.strokes.first : nil, "\(kind)")
                #expect(kept.path.creationDate == stroke.path.creationDate && kept.path.count == stroke.path.count && kept.ink.inkType == ink)
                #expect(zip(kept.path, stroke.path).allSatisfy { $0.location == $1.location && $0.size == $1.size && $0.timeOffset == $1.timeOffset })
                // One step, PencilKit's: one undo takes the stroke, and there is nothing under it.
                view.undo()
                try await turn()
                #expect(canvas.drawing.strokes.isEmpty && !manager.canUndo && manager.canRedo, "\(kind)")
                manager.removeAllActions()
            }

            // The same watch does see a pen the student set to be steadied: there the drawing is set again.
            tools.style.smoothing = .high
            try await turn()
            view.restedAtLift = { 0 }
            counting.changes = 0
            counting.canvasViewDidBeginUsingTool(canvas)
            add(now(Hand.stroke(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 322)]), by: 2), ink: ink, width: kind.widths[1])), to: canvas)
            counting.canvasViewDidEndUsingTool(canvas)
            try await turn()
            try await turn()
            #expect(counting.changes > once, "\(kind)")
            tools.style.smoothing = .off
            manager.removeAllActions()
        }
    }

    /// What steadying adds to the lift of a pen that PencilKit draws, in a long notebook: the line is on the
    /// screen while it is drawn, as without it, and the steadied one is put in its place once the pencil is up.
    @Test(arguments: [3_000, 30_000]) func whatSteadyingAddsToALiftInALongNotebook(_ count: Int) async throws {
        let (view, canvas, _) = try open()
        canvas.drawing = PKDrawing(strokes: (0..<count).map { testInk(at: CGPoint(x: 60 + CGFloat($0 % 10) * 40, y: 60 + CGFloat($0 / 10) * 28)).strokes[0] })
        view.flush()
        tools.tap(.fountainPen)
        try await turn()
        manager.groupsByEvent = false
        var took: [Smoothing: Double] = [:]
        for level in [Smoothing.off, .low] {
            tools.style.smoothing = level
            took[level] = (0..<5).map { _ in
                view.canvasViewDidBeginUsingTool(canvas)
                let stroke = now(drawn)
                manager.beginUndoGrouping()
                add(stroke, to: canvas)
                manager.endUndoGrouping()
                view.canvasViewDrawingDidChange(canvas)
                let lift = ContinuousClock().measure { view.canvasViewDidEndUsingTool(canvas) } / .milliseconds(1)
                let moved = canvas.drawing.strokes.last.map { zip($0.path, stroke.path).contains { $0.location != $1.location } }
                #expect(moved == (level == .low), "\(level)")
                return lift
            }.sorted()[2]
        }
        #expect(canvas.drawing.strokes.count == count + 10)
        print("MEASURE lift of a fountain pen with \(count) strokes: not steadied \(took[.off]!) ms, steadied a little \(took[.low]!) ms")
    }

    @Test func aStrokeOfAPenIsFinishedOnceWhicheverPencilKitTellsOfFirst() async throws {
        let (view, canvas, _) = try open()
        tools.style.line = .dashed
        tools.style.smoothing = .off
        try await turn()
        for addedAfterLift in [false, true] {
            pencilDraws(drawn, on: view, canvas, addedAfterLift: addedAfterLift)
            try await turn()
            try await turn()
            let dashes = canvas.drawing.strokes.count
            #expect(dashes > 5, "added after the lift: \(addedAfterLift)")
            // What the swap, an undo and a redo tell the canvas is no stroke to finish.
            view.canvasViewDrawingDidChange(canvas)
            try await turn()
            #expect(canvas.drawing.strokes.count == dashes)
            // Dashes are part of writing the stroke: one undo takes it away, one redo brings it back.
            view.undo()
            #expect(canvas.drawing.strokes.isEmpty)
            view.canvasViewDrawingDidChange(canvas)
            try await turn()
            view.redo()
            view.canvasViewDrawingDidChange(canvas)
            try await turn()
            #expect(canvas.drawing.strokes.count == dashes)
            view.undo()
            try await turn()
            #expect(canvas.drawing.strokes.isEmpty && !manager.canUndo)
            manager.removeAllActions()
        }
        // The dashes reach the page's file as any ink does.
        pencilDraws(drawn, on: view, canvas)
        try await turn()
        try await turn()
        view.flush()
        let page = try #require(store.notebook(notebook)?.livePages.first)
        #expect(store.drawing(notebook: notebook, page: page.id).strokes.count == canvas.drawing.strokes.count)
        #expect(canvas.drawing.strokes.count > 5)
    }

    /// Only the stroke of this pen-down is finished, and only while the pencil is up.
    @Test func aStrokeToldOfLateAndAStrokeUnderWayAreLeftAlone() async throws {
        let (view, canvas, _) = try open()
        tools.style.line = .dashed
        tools.style.smoothing = .off
        try await turn()
        // PencilKit tells of an earlier stroke only after the pencil is down for the next one:
        // it is not the stroke of this pen-down, and stays as it was drawn.
        view.canvasViewDidBeginUsingTool(canvas)
        add(drawn, to: canvas) // made before the pencil came down
        view.canvasViewDrawingDidChange(canvas)
        view.canvasViewDidEndUsingTool(canvas)
        try await turn()
        try await turn()
        #expect(canvas.drawing.strokes.count == 1)
        manager.removeAllActions()

        // The swap waits for the step of drawing the stroke to close. The pencil is down again
        // before it has: the drawing is not set under the stroke being written.
        pencilDraws(drawn, on: view, canvas)
        #expect(manager.groupingLevel > 0 && canvas.drawing.strokes.count == 2)
        view.canvasViewDidBeginUsingTool(canvas)
        try await turn()
        try await turn()
        #expect(canvas.drawing.strokes.count == 2)
        view.canvasViewDidEndUsingTool(canvas)
        try await turn()
        #expect(canvas.drawing.strokes.count == 2)

        // And the stroke after these is finished as ever.
        manager.removeAllActions()
        pencilDraws(drawn, on: view, canvas)
        try await turn()
        try await turn()
        #expect(canvas.drawing.strokes.count > 7)
    }

    /// PencilKit may tell of a stroke only after its lift, and then the pencil can be down again
    /// already. The stroke it tells of is the earlier one, not the one being written.
    @Test func aStrokeToldOfOnlyAfterTheNextPenDownIsNotTakenForTheNextOne() async throws {
        let (view, canvas, _) = try open()
        tools.style.line = .dotted
        tools.style.smoothing = .off
        try await turn()
        view.canvasViewDidBeginUsingTool(canvas)
        let first = now(drawn)
        view.canvasViewDidEndUsingTool(canvas)
        view.canvasViewDidBeginUsingTool(canvas)
        add(first, to: canvas)
        view.canvasViewDrawingDidChange(canvas)
        view.canvasViewDidEndUsingTool(canvas)
        try await turn()
        try await turn()
        #expect(canvas.drawing.strokes.count == 1)
        // The stroke of the second pen-down is told of now, and is finished as ever.
        add(now(drawn), to: canvas)
        view.canvasViewDrawingDidChange(canvas)
        try await turn()
        try await turn()
        #expect(canvas.drawing.strokes.count > 5)
        #expect(canvas.drawing.strokes.first?.path.count == first.path.count)
    }

    /// The pencil came down and lifted and PencilKit made no stroke of it (a pinch began). The
    /// strokes after it are finished, each of them.
    @Test func afterAStrokeThatCameToNothingTheNextOnesAreFinished() async throws {
        let (view, canvas, _) = try open()
        tools.style.line = .dotted
        tools.style.smoothing = .off
        try await turn()
        view.canvasViewDidBeginUsingTool(canvas)
        view.canvasViewDidEndUsingTool(canvas)
        var strokes = 0
        for _ in 0..<2 {
            pencilDraws(drawn, on: view, canvas)
            try await turn()
            try await turn()
            #expect(canvas.drawing.strokes.count > strokes + 5)
            strokes = canvas.drawing.strokes.count
        }
    }

    /// A stroke steadied moves between its ends and keeps them. It is another stroke, and the
    /// page's file has it as it is on the screen.
    @Test func aSteadiedStrokeReachesThePagesFile() async throws {
        let (view, canvas, _) = try open()
        tools.style.smoothing = .high
        try await turn()
        view.canvasViewDidBeginUsingTool(canvas)
        add(now(drawn), to: canvas)
        view.canvasViewDrawingDidChange(canvas)
        view.canvasViewDidEndUsingTool(canvas)
        view.flush() // the page is written with the stroke as the hand drew it
        try await turn()
        try await turn()
        view.flush()
        view.leave()
        let page = try #require(store.notebook(notebook)?.pages.first)
        let onScreen = try #require(canvas.drawing.strokes.first).path.map(\.location)
        let onDisk = try #require(NotebookStore(directory: store.directory).drawing(notebook: notebook, page: page.id).strokes.first).path.map(\.location)
        #expect(onScreen != drawn.path.map(\.location) && onScreen.count == onDisk.count)
        // On disk a point is counted from its page's corner.
        let corner = try #require(store.notebook(notebook).map { NotebookLayout(pages: $0.livePages) }?.frame(of: page.id)).origin
        for (screen, disk) in zip(onScreen, onDisk) {
            #expect(abs(screen.x - corner.x - disk.x) < 0.01 && abs(screen.y - corner.y - disk.y) < 0.01)
        }
    }

    /// The undo steps of a notebook are its window's, and the window stays when the notebook
    /// is closed: they go with the notebook, and the ink is on disk.
    @Test func closingTheNotebookTakesItsUndoStepsAlong() async throws {
        let (view, canvas, _) = try open()
        pencilDraws(drawn, on: view, canvas)
        try await turn()
        view.leave() // the screen is covered, or the app goes to the background: undo stays
        #expect(manager.canUndo)
        NotebookCanvas.dismantleUIView(view, coordinator: ())
        #expect(!manager.canUndo)
        let page = try #require(store.notebook(notebook)?.pages.first)
        #expect(NotebookStore(directory: store.directory).drawing(notebook: notebook, page: page.id).strokes.count == 1)
    }

    @Test func aStrokeHeldAtItsEndBecomesALineAndTheFirstUndoReturnsItAsDrawn() async throws {
        let (view, canvas, _) = try open()
        tools.style.smoothing = .off
        try await turn()
        // Lifted at once: as drawn.
        view.restedAtLift = { 0 }
        pencilDraws(drawn, on: view, canvas)
        try await turn()
        #expect(canvas.drawing.strokes.count == 1 && canvas.drawing.strokes[0].path.count == drawn.path.count)
        view.undo()
        try await turn()

        view.restedAtLift = { 0.7 }
        pencilDraws(drawn, on: view, canvas)
        try await turn()
        try await turn()
        // A straight line, which is a thing on the page and no ink.
        let page = try #require(store.notebook(notebook)?.pages.first).id
        #expect(canvas.drawing.strokes.isEmpty && view.things.elements(on: page).map(\.shape?.form) == [.line])
        view.undo()
        #expect(canvas.drawing.strokes.count == 1 && canvas.drawing.strokes.first?.path.count == drawn.path.count && view.things.elements(on: page).isEmpty)
        try await turn()
        view.undo()
        #expect(canvas.drawing.strokes.isEmpty && view.things.elements(on: page).isEmpty)
        try await turn()

        // The student turned holding off in the settings: as drawn, however long the pencil rests.
        tools.snapsOnHold = false
        pencilDraws(drawn, on: view, canvas)
        try await turn()
        #expect(canvas.drawing.strokes.count == 1 && canvas.drawing.strokes[0].path.count == drawn.path.count)
    }

    @Test func theEraserAndTheLassoFinishNoStrokeAndTheEraserGivesThePenBackWhenSetTo() async throws {
        let (view, canvas, _) = try open()
        tools.style.line = .dashed
        tools.tap(.eraser)
        tools.style.backToPen = false
        try await turn()
        // A change while the eraser is down is the eraser's: nothing is made of it.
        pencilDraws(drawn, on: view, canvas)
        try await turn()
        #expect(canvas.drawing.strokes.count == 1 && tools.tool == .eraser)

        tools.style.backToPen = true
        view.canvasViewDidBeginUsingTool(canvas)
        view.canvasViewDidEndUsingTool(canvas)
        #expect(tools.tool == .ballPen)
        #expect(canvas.tool is PKInkingTool) // at once, not a turn later
    }

    /// What the hand feels in the pencil, counted: one tick when the eraser gives the pen back by
    /// itself, one when a double tap or a squeeze takes another tool, and none for writing or for
    /// an eraser that stays. The switch in the settings turns all of it off.
    @Test func theHandFeelsATickForEachChangeOfToolItDidNotSeeAndNoneForWriting() async throws {
        let (view, canvas, _) = try open()
        var ticks: [Feeler.Tick] = []
        view.drawing.feeler.give = { tick, _ in ticks.append(tick) }
        func erases() {
            view.canvasViewDidBeginUsingTool(canvas)
            view.canvasViewDidEndUsingTool(canvas)
        }
        pencilDraws(drawn, on: view, canvas)
        try await turn()
        #expect(ticks.isEmpty)
        tools.tap(.eraser) // from the bar, seen
        try await turn()
        #expect(ticks.isEmpty)
        erases()
        #expect(tools.tool == .ballPen && ticks == [.made])
        try await turn()
        view.liftedAfterErasing() // told of twice, felt once
        #expect(ticks == [.made])

        ticks = []
        view.pencilAsked(.eraser)
        #expect(ticks == [.made])
        tools.style.backToPen = false
        erases()
        #expect(tools.tool == .eraser && ticks == [.made])
        tools.style.backToPen = true
        // The eraser lent by a held squeeze goes back when the pencil lifts, and not again when the fingers let go.
        tools.tap(.ballPen)
        ticks = []
        view.pencilSqueezed(.began, asks: .eraser, now: 10)
        erases()
        view.pencilSqueezed(.ended, asks: .eraser, now: 11)
        #expect(tools.tool == .ballPen && ticks == [.made, .made])

        ticks = []
        defaults.set(false, forKey: Feel.key)
        view.pencilAsked(.eraser)
        erases()
        #expect(tools.tool == .ballPen && ticks.isEmpty)
    }

    @Test func theBarIsToldWhatCanBeTakenBackAndWhetherTheRulerIsOut() async throws {
        let (view, canvas, handle) = try open()
        tools.style.smoothing = .off
        try await turn()
        #expect(!handle.canUndo && !handle.canRedo && !handle.rulerOn)
        view.undo() // nothing to take back: nothing happens
        pencilDraws(drawn, on: view, canvas)
        try await turn()
        #expect(handle.canUndo && !handle.canRedo)
        view.undo()
        try await turn()
        #expect(!handle.canUndo && handle.canRedo && canvas.drawing.strokes.isEmpty)
        view.redo()
        try await turn()
        #expect(handle.canUndo && !handle.canRedo && canvas.drawing.strokes.count == 1)

        view.toggleRuler()
        #expect(view.ruler.isOn && handle.rulerOn && !canvas.isRulerActive) // the app's own, not the system's
        view.toggleRuler()
        #expect(!view.ruler.isOn && !handle.rulerOn)
    }

    /// A short squeeze changes the tool; one that is held lends it until the fingers let go.
    @Test func aSqueezeThatIsHeldLendsTheTool() throws {
        let (view, canvas, _) = try open()
        view.pencilSqueezed(.began, asks: .eraser, now: 10)
        #expect(tools.tool == .eraser && canvas.tool is PKEraserTool)
        view.pencilSqueezed(.goesOn, asks: .eraser, now: 10.5)
        view.pencilSqueezed(.ended, asks: .eraser, now: 11)
        #expect(tools.tool == .ballPen && (canvas.tool as? PKInkingTool)?.inkType == .pen)
        view.pencilSqueezed(.began, asks: .eraser, now: 20)
        view.pencilSqueezed(.ended, asks: .eraser, now: 20.1)
        #expect(tools.tool == .eraser)
        // Another tool taken meanwhile stays.
        view.pencilSqueezed(.began, asks: .lastTool, now: 30)
        #expect(tools.tool == .ballPen)
        tools.tap(.highlighter)
        view.pencilSqueezed(.ended, asks: .lastTool, now: 31)
        #expect(tools.tool == .highlighter)
        // What is not a tool opens once, when the squeeze ends.
        var asked = 0
        view.onPencilOptions = {
            asked += 1
            return true
        }
        view.pencilSqueezed(.began, asks: .options, now: 40)
        #expect(asked == 0)
        view.pencilSqueezed(.ended, asks: .options, now: 40.1)
        #expect(asked == 1)
    }

    /// The end of a squeeze is told to another app, or to nobody: the tool goes back when this one leaves the screen.
    @Test func aToolLentBySqueezeGoesBackWhenTheEndIsNotTold() throws {
        let (view, _, _) = try open()
        view.pencilSqueezed(.began, asks: .eraser, now: 10)
        #expect(tools.tool == .eraser)
        view.left()
        #expect(tools.tool == .ballPen)
        // One that was forgotten has no say in the next.
        view.pencilSqueezed(.began, asks: .eraser, now: 20)
        tools.tap(.hand)
        view.pencilSqueezed(.began, asks: .eraser, now: 30)
        #expect(tools.tool == .hand)
        tools.tap(.eraser)
        view.pencilSqueezed(.ended, asks: .eraser, now: 31)
        #expect(tools.tool == .eraser)
    }

    /// A double tap or a squeeze of the pencil, as the iPad's settings have it.
    @Test func thePencilSwitchesToolsAndAsksForTheChoicesOfTheToolInHand() throws {
        let (view, canvas, _) = try open()
        #expect(view.interactions.contains { $0 is UIPencilInteraction })
        var asked = 0
        view.onPencilOptions = {
            asked += 1
            return true
        }
        view.pencilAsked(.nothing)
        #expect(tools.tool == .ballPen && asked == 0)
        // To the eraser, and back to the pen: the canvas has the tool at once.
        view.pencilAsked(.eraser)
        #expect(tools.tool == .eraser && canvas.tool is PKEraserTool)
        view.pencilAsked(.eraser)
        #expect(tools.tool == .ballPen && (canvas.tool as? PKInkingTool)?.inkType == .pen)
        // The last tool.
        tools.tap(.highlighter)
        view.pencilAsked(.lastTool)
        #expect(tools.tool == .ballPen && (canvas.tool as? PKInkingTool)?.inkType == .pen)
        view.pencilAsked(.lastTool)
        #expect(tools.tool == .highlighter && (canvas.tool as? PKInkingTool)?.inkType == .marker)
        // The choices of the tool in hand are the bar's to open.
        view.pencilAsked(.options)
        #expect(asked == 1 && tools.tool == .highlighter)
        // The arc opens around the pencil; only its band takes a touch, and asked for again it closes.
        view.frame = CGRect(x: 0, y: 0, width: 820, height: 1000)
        view.pencilAsked(.palette, at: CGPoint(x: 400, y: 500))
        let arc = try #require(view.arc)
        #expect(tools.tool == .highlighter)
        #expect(arc.point(inside: arc.plan.keys[1], with: nil) && !arc.point(inside: CGPoint(x: 400, y: 500), with: nil))
        view.pencilAsked(.palette, at: CGPoint(x: 200, y: 500))
        #expect(view.arc == nil)

        // With Apple's tray the pencil's gestures are the tray's.
        defaults.set(true, forKey: InputSettings.systemTools)
        view.showTools()
        #expect(!view.interactions.contains { $0 is UIPencilInteraction })
        view.pencilAsked(.eraser)
        view.pencilAsked(.options)
        #expect(tools.tool == .highlighter && asked == 1)
        defaults.set(false, forKey: InputSettings.systemTools)
        view.showTools()
        #expect(view.interactions.contains { $0 is UIPencilInteraction })
    }

    /// A screen, and what is presented over it.
    final class Screen: UIViewController {
        var over: UIViewController?
        override var presentedViewController: UIViewController? { over }

        convenience init(_ style: UIModalPresentationStyle, over: UIViewController? = nil) {
            self.init()
            modalPresentationStyle = style
            self.over = over
        }
    }

    /// Under a sheet the student does not see the tools change, so the pencil's gestures do
    /// nothing. A panel of the bar leaves the page in sight, and they work.
    @Test func thePencilsGesturesDoNothingUnderASheet() throws {
        let (view, _, _) = try open()
        let screen = Screen(.fullScreen)
        screen.view.addSubview(view)
        screen.over = Screen(.pageSheet)
        view.pencilAsked(.eraser)
        #expect(tools.tool == .ballPen)
        screen.over = Screen(.popover, over: Screen(.pageSheet)) // a sheet that a panel opened
        view.pencilAsked(.eraser)
        #expect(tools.tool == .ballPen)
        screen.over = Screen(.popover)
        view.pencilAsked(.eraser)
        #expect(tools.tool == .eraser)
        screen.over = nil
        view.pencilAsked(.eraser)
        #expect(tools.tool == .ballPen)
    }

    /// The bar is told what paper its colours are seen on, for the tools it is given at any time.
    @Test func theBarIsToldWhenThePaperIsDark() async throws {
        let page = try #require(store.notebook(notebook)?.pages.first)
        let (view, _, _) = try open()
        try await turn()
        #expect(!tools.darkPaper)
        store.setPaper(page.paper, color: .dark, pages: nil, in: notebook)
        view.reload()
        view.layoutIfNeeded()
        try await turn()
        #expect(tools.darkPaper)
        let others = ToolState(defaults: defaults, notebook: notebook)
        view.tools = others
        try await turn()
        #expect(others.darkPaper)
    }

    /// The paper turned dark and light again before the bar was told of either, as the app's look
    /// does while it goes to the background: black is black in the bar.
    @Test func theBarIsToldThePaperAsItIsAndNotAsItWasOnTheWay() async throws {
        let (view, _, _) = try open()
        try await turn()
        view.night = true
        view.reload()
        view.night = false
        view.reload()
        #expect(view.paper.overrideUserInterfaceStyle == .light)
        try await turn()
        #expect(!tools.darkPaper && tools.shown([0, 0, 0, 1]) == [0, 0, 0, 1])
    }

    /// The page runs from side to side, and can always be scrolled clear of what floats over it: the
    /// canvas keeps room for the keys at the top, and past the last page for a box docked there.
    @Test func theCanvasKeepsRoomForWhatFloatsSoThePageScrollsClearOfIt() throws {
        let (view, canvas, _) = try open()
        #expect(canvas.contentInset == .zero)
        #expect(canvas.contentSize.width == canvas.bounds.width)

        view.bars = true
        view.bar = .bottom
        view.layoutIfNeeded()
        #expect(canvas.contentInset == UIEdgeInsets(top: 64, left: 0, bottom: 64, right: 0))
        // The first page starts under the keys, and scrolls on from there.
        view.bar = .top
        view.layoutIfNeeded()
        #expect(canvas.contentInset == UIEdgeInsets(top: 64, left: 0, bottom: 0, right: 0))
        #expect(canvas.contentOffset.y == -64)
        let page = try #require(store.notebook(notebook)?.livePages.first)
        view.scroll(to: page.id, animated: false)
        #expect(canvas.contentOffset.y == -64)

        // A jump to a page lands with the page's top under the keys' room, not under the keys.
        let second = try #require(store.addPage(to: notebook))
        view.reload()
        view.scroll(to: second, animated: false)
        let top = try #require(store.notebook(notebook).map { NotebookLayout(pages: $0.livePages) }?.frame(of: second)?.minY)
        #expect(top * canvas.zoomScale - canvas.contentOffset.y >= 64)

        // Only the page: no room.
        view.scroll(to: page.id, animated: false)
        view.bars = false
        view.bar = nil
        view.layoutIfNeeded()
        #expect(canvas.contentInset == .zero)
        #expect(canvas.contentOffset.y == 0)
    }

    /// The bar of the search stands over no line of the first page: the page goes down under it and
    /// back up. A page that was scrolled on stays where it is, when it opens and when it closes.
    @Test func theFirstPageStartsUnderTheSearch() throws {
        let (view, canvas, _) = try open()
        (view.bars, view.bar) = (true, .top)
        view.layoutIfNeeded()
        view.searchHeight = 44
        view.layoutIfNeeded()
        #expect(canvas.contentInset.top == 64 + 44 + Space.s2 && canvas.contentOffset.y == -canvas.contentInset.top)
        view.searchHeight = 92 // what it was found in came under it
        view.layoutIfNeeded()
        #expect(canvas.contentOffset.y == -(64 + 92 + Space.s2))
        view.searchHeight = 0
        view.layoutIfNeeded()
        #expect(canvas.contentInset.top == 64 && canvas.contentOffset.y == -64)

        canvas.contentOffset.y = 200
        view.searchHeight = 44
        view.layoutIfNeeded()
        #expect(canvas.contentOffset.y == 200)
        view.searchHeight = 0
        view.layoutIfNeeded()
        #expect(canvas.contentOffset.y == 200)
    }

    /// The name stands over the first page, under the keys, scrolls away with the page and takes its
    /// room with it when it goes.
    @Test func theNotebooksNameStandsAtTheHeadOfItsFirstPageAndScrollsAway() throws {
        let (view, canvas, _) = try open()
        view.bars = true
        view.bar = .top
        var asked = 0
        view.onName = { asked += 1 }
        view.name = "סטטיסטיקה א · Lecture 3"
        view.layoutIfNeeded()
        let title = try #require(view.title)
        #expect(canvas.contentInset.top == 64 + PageName.height && canvas.contentOffset.y == -canvas.contentInset.top)
        #expect(title.frame.minY == 64 && title.frame.height == PageName.height && !title.isHidden)
        title.sendActions(for: .primaryActionTriggered)
        #expect(asked == 1)
        #expect(view.hitTest(CGPoint(x: view.bounds.maxX - 40, y: 64 + PageName.height / 2), with: nil)?.isDescendant(of: title) == true)

        canvas.contentOffset.y = 200
        view.scrollViewDidScroll(canvas)
        #expect(title.isHidden)
        canvas.contentOffset.y = -20
        view.scrollViewDidScroll(canvas)
        #expect(!title.isHidden && title.frame.maxY == 20)

        view.name = nil
        view.layoutIfNeeded()
        #expect(view.title == nil && canvas.contentInset.top == 64)
    }

    @Test func aNotebookOpensOnThePageItWasLeftOnClearOfWhatFloatsOverIt() throws {
        let second = try #require(store.addPage(to: notebook))
        store.setLastPage(second, in: notebook)
        let view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        (view.bar, view.bars) = (.top, true)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        let canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        let top = try #require(store.notebook(notebook).map { NotebookLayout(pages: $0.livePages) }?.frame(of: second)?.minY)
        let onScreen = top * canvas.zoomScale - canvas.contentOffset.y
        #expect(onScreen >= 64 && onScreen < 64 + 24 * canvas.zoomScale)

        // The screen is still finding its size: the page stays where it opened.
        view.frame.size.height = 709
        view.layoutIfNeeded()
        #expect(abs(top * canvas.zoomScale - canvas.contentOffset.y - onScreen) < 0.5)
        // Once the student has scrolled, a change of height is a bar going or coming, as before.
        view.scrollViewWillBeginDragging(canvas)
        view.frame.size.height = 750
        view.layoutIfNeeded()
        #expect(abs(top * canvas.zoomScale - canvas.contentOffset.y - (onScreen + 41)) < 0.5)
    }

    /// A tap on the top of the screen scrolls to the first page. That is the student's scroll
    /// too: a bar that comes or goes does not bring the page the notebook opened on back.
    @Test func aScrollToTheTopIsNotUndoneByAChangeOfHeight() throws {
        store.setLastPage(try #require(store.addPage(to: notebook)), in: notebook)
        let (view, canvas, _) = try open()
        #expect(canvas.contentOffset.y > 0)
        canvas.contentOffset.y = -canvas.contentInset.top
        view.scrollViewDidScrollToTop(canvas)
        view.frame.size.height = 709
        view.layoutIfNeeded()
        #expect(canvas.contentOffset.y < 100)
    }

    /// The way back to Apple's tray: with the switch on, the tray sets the tool and nothing is
    /// done to a stroke after the pencil lifts; with it off again, the app's tools are back.
    @Test func withApplesTrayAskedForTheCanvasIsLeftToIt() async throws {
        defaults.set(true, forKey: InputSettings.systemTools)
        tools.tap(.highlighter)
        tools.style.line = .dashed
        let (view, canvas, _) = try open()
        #expect(view.systemTools)
        let trays = canvas.tool
        #expect((trays as? PKInkingTool)?.inkType != .marker) // the tray's own tool, not the bar's
        tools.tap(.eraser)
        try await turn()
        #expect(canvas.tool is PKInkingTool)
        tools.tap(.highlighter)

        pencilDraws(drawn, on: view, canvas)
        try await turn()
        try await turn()
        #expect(canvas.drawing.strokes.count == 1 && canvas.drawing.strokes[0].path.count == drawn.path.count)
        view.toggleRuler()
        #expect(!canvas.isRulerActive) // the tray has its own

        // Switched off in the settings while the notebook is open: taken up when the sheet closes.
        defaults.set(false, forKey: InputSettings.systemTools)
        view.showTools()
        #expect(!view.systemTools)
        #expect((canvas.tool as? PKInkingTool)?.inkType == .marker)
        tools.tap(.pencil)
        try await turn()
        #expect((canvas.tool as? PKInkingTool)?.inkType == .pencil)

        // And on again.
        defaults.set(true, forKey: InputSettings.systemTools)
        view.showTools()
        tools.tap(.eraser)
        try await turn()
        #expect(view.systemTools && canvas.tool is PKInkingTool)
    }

    /// The tray's tools write at once, whatever tool of the bar was in hand: one that leaves no ink
    /// does not go on holding the pen.
    @Test(arguments: [ToolKind.lasso, .shapes, .hand]) func applesTrayTakesTheToolOutOfTheHand(_ tool: ToolKind) async throws {
        let (view, canvas, _) = try open()
        let fingers = canvas.panGestureRecognizer.allowedTouchTypes
        tools.tap(tool)
        try await turn()
        #expect(!canvas.drawingGestureRecognizer.isEnabled)
        defaults.set(true, forKey: InputSettings.systemTools)
        view.showTools()
        #expect(canvas.drawingGestureRecognizer.isEnabled && !view.lasso.isOn && canvas.panGestureRecognizer.allowedTouchTypes == fingers)
        defaults.set(false, forKey: InputSettings.systemTools)
        view.showTools()
        #expect(!canvas.drawingGestureRecognizer.isEnabled && tools.tool == tool)
    }

    /// A pencil that rests on the page with a tool of the app's, or with the text, is neither a dot nor a choice
    /// of PencilKit's: what it writes and chooses with is off, and as it was once a pen is in the hand.
    @Test(arguments: [ToolKind.lasso, .shapes, .hand, nil]) func pencilKitDoesNothingWithAToolOfTheApps(_ tool: ToolKind?) async throws {
        let (view, canvas, handle) = try open()
        let press = UILongPressGestureRecognizer(), off = UITapGestureRecognizer(), inside = UIView()
        off.isEnabled = false
        [press, off].forEach(inside.addGestureRecognizer)
        canvas.addSubview(inside)
        for _ in 0..<2 {
            tools.tap(.pencil)
            handle.objects.mode = .ink
            try await turn()
            #expect(view.pencilWrites && press.isEnabled && !off.isEnabled)
            if let tool { tools.tap(tool) } else { handle.objects.mode = .text }
            try await turn()
            #expect(!canvas.drawingGestureRecognizer.isEnabled && canvas.ownGestures.isEmpty)
        }
    }

    /// Another tool is taken while the pencil is on the page: PencilKit lets go of the stroke and
    /// may say nothing of it. Once the pencil lifts the page can be turned.
    @Test func aToolTakenInTheMiddleOfAStrokeLeavesThePageFree() async throws {
        store.addPage(to: notebook)
        let (view, canvas, _) = try open()
        view.onePage = true
        view.reload()
        let watcher = try #require(canvas.gestureRecognizers?.compactMap { $0 as? RestWatcher }.first)
        tools.tap(.pencil) // the app writes the ballpoint's line itself; this one is PencilKit's
        try await turn()
        #expect(canvas.drawingGestureRecognizer.isEnabled)
        view.canvasViewDidBeginUsingTool(canvas)
        #expect(!view.mayTurn)
        watcher.onLift()
        #expect(!view.mayTurn) // PencilKit has the stroke, and tells of its end itself
        tools.tap(.shapes)
        try await turn()
        #expect(!view.mayTurn)
        watcher.onLift()
        #expect(view.mayTurn)
        // The eraser too: it leaves nothing it rubbed with.
        tools.tap(.eraser)
        try await turn()
        view.canvasViewDidBeginUsingTool(canvas)
        tools.tap(.lasso)
        try await turn()
        watcher.onLift()
        #expect(view.mayTurn)
    }

    /// PencilKit cancelled a stroke, and nothing lands: the window that comes to the front has its
    /// tools a moment later all the same.
    @Test func aStrokeThatNeverLandsDoesNotKeepTheToolsAway() async throws {
        let (view, canvas, _) = try open()
        view.canvasViewDidBeginUsingTool(canvas)
        view.canvasViewDidEndUsingTool(canvas)
        defaults.set(true, forKey: InputSettings.systemTools)
        view.comeForward()
        #expect(!view.systemTools) // it may still land
        try await until { view.systemTools }
    }

    /// The tools around the pencil's tip go when the notebook is only read: they change nothing there.
    @Test func thePencilsToolsCloseWhenTheNotebookIsOnlyRead() throws {
        let (view, _, _) = try open()
        view.pencilAsked(.palette, at: CGPoint(x: 400, y: 400))
        #expect(view.arc != nil)
        view.isReading = true
        #expect(view.arc == nil)
    }
}
#endif
