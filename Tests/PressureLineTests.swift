#if canImport(UIKit)
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The pencil, as it tells of itself.
@MainActor
private final class Pencil: UITouch {
    var at = CGPoint.zero, press: CGFloat = 0.5, seconds: TimeInterval = 0, stage = UITouch.Phase.began
    var isFinger = false, isGuess = false
    override var type: UITouch.TouchType { isFinger ? .direct : .pencil }
    override var phase: UITouch.Phase { stage }
    override var force: CGFloat { press }
    override var timestamp: TimeInterval { seconds }
    override var altitudeAngle: CGFloat { 1 }
    override var estimatedPropertiesExpectingUpdates: UITouch.Properties { isGuess ? .force : [] }
    override var estimationUpdateIndex: NSNumber? { 7 }
    override func azimuthAngle(in view: UIView?) -> CGFloat { 0 }
    override func location(in view: UIView?) -> CGPoint { at }
    override func preciseLocation(in view: UIView?) -> CGPoint {
        let zoom = (view as? UIScrollView)?.zoomScale ?? 1
        return CGPoint(x: at.x * zoom, y: at.y * zoom)
    }
}

/// PencilKit's own steps, on a canvas it cannot be asked to draw on here: each is of a view inside
/// the canvas, and does nothing once the app has set another drawing than the one it was made on.
@MainActor
private final class Landing: UIView, PKCanvasViewDelegate {
    private final class Command: NSObject {
        let (ink, sets): (PKDrawing, Int)
        init(_ ink: PKDrawing, _ sets: Int) { (self.ink, self.sets) = (ink, sets) }
    }

    private unowned let canvas: PKCanvasView
    private let owner: (any PKCanvasViewDelegate)?
    private var sets = 0, mine = false

    init(_ canvas: PKCanvasView) {
        (self.canvas, owner) = (canvas, canvas.delegate)
        super.init(frame: .zero)
        canvas.addSubview(self)
        canvas.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    func land(_ stroke: PKStroke) {
        let steps = canvas.undoManager
        steps?.asOneStep { steps?.registerUndo(withTarget: self, selector: #selector(goBack), object: Command(canvas.drawing, sets)) }
        set(PKDrawing(strokes: canvas.drawing.strokes + [stroke]))
    }

    @objc private func goBack(to command: Command) {
        guard command.sets == sets else { return }
        canvas.undoManager?.registerUndo(withTarget: self, selector: #selector(goBack), object: Command(canvas.drawing, sets))
        set(command.ink)
    }

    private func set(_ ink: PKDrawing) {
        mine = true
        canvas.drawing = ink
        mine = false
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { owner?.canvasViewDidBeginUsingTool?(canvasView) }
    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) { owner?.canvasViewDidEndUsingTool?(canvasView) }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { owner?.scrollViewDidZoom?(scrollView) }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { owner?.scrollViewDidScroll?(scrollView) }
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        if !mine { sets += 1 }
        owner?.canvasViewDrawingDidChange?(canvasView)
    }
}

/// The hand on one canvas: its touches, and what PencilKit makes of them.
@MainActor
private final class Writer {
    let canvas: PKCanvasView
    private let watcher: RestWatcher, landing: Landing
    private(set) var touch = Pencil()
    private var steps: [(place: CGPoint, force: CGFloat)] = []
    private var begun = Date()

    /// The pencil comes down for the next stroke before PencilKit has told that this one ended.
    func upAndDownAgain(at: CGPoint, force: CGFloat) {
        touch.stage = .ended
        watcher.touchesEnded([touch], with: UIEvent())
        touchDown(at, force: force)
        move(to: CGPoint(x: at.x, y: at.y + 4), force: force + 0.1)
    }

    /// PencilKit tells that the stroke before ended, and that the one under the pencil began.
    func pencilKitFollows() {
        canvas.delegate?.canvasViewDidEndUsingTool?(canvas)
        canvas.delegate?.canvasViewDidBeginUsingTool?(canvas)
        begun = Date()
    }

    init(_ canvas: PKCanvasView) {
        self.canvas = canvas
        watcher = canvas.gestureRecognizers!.compactMap { $0 as? RestWatcher }.first!
        landing = Landing(canvas)
    }

    /// `early`: PencilKit tells of the stroke before the touch is seen.
    func down(_ at: CGPoint, force: CGFloat, finger: Bool = false, early: Bool = false) {
        if early { canvas.delegate?.canvasViewDidBeginUsingTool?(canvas) }
        touchDown(at, force: force, finger: finger)
        if !early { canvas.delegate?.canvasViewDidBeginUsingTool?(canvas) }
        begun = Date()
    }

    private func touchDown(_ at: CGPoint, force: CGFloat, finger: Bool = false) {
        touch = Pencil()
        (touch.at, touch.press, touch.isFinger, touch.seconds) = (at, force, finger, ProcessInfo.processInfo.systemUptime)
        steps = [(at, force)]
        watcher.touchesBegan([touch], with: UIEvent())
    }

    func move(to at: CGPoint, force: CGFloat) {
        (touch.at, touch.press, touch.stage) = (at, force, .moved)
        touch.seconds += 0.01
        steps.append((at, force))
        watcher.touchesMoved([touch], with: UIEvent())
    }

    func tells(force: CGFloat) {
        touch.press = force
        watcher.touchesEstimatedPropertiesUpdated([touch])
    }

    func up() {
        touch.stage = .ended
        watcher.touchesEnded([touch], with: UIEvent())
        canvas.delegate?.canvasViewDidEndUsingTool?(canvas)
    }

    func cancel() {
        touch.stage = .cancelled
        watcher.touchesCancelled([touch], with: UIEvent())
        canvas.delegate?.canvasViewDidEndUsingTool?(canvas)
    }

    /// The stroke PencilKit makes of it, with the pen the canvas has.
    var stroke: PKStroke {
        let tool = canvas.tool as! PKInkingTool
        let points = steps.enumerated().map { i, step in
            PKStrokePoint(location: step.place, timeOffset: Double(i) * 0.01, size: CGSize(width: 2 + tool.width / 3, height: 2 + tool.width / 3), opacity: 1, force: step.force, azimuth: 0, altitude: 1)
        }
        return PKStroke(ink: tool.ink, path: PKStrokePath(controlPoints: points, creationDate: begun))
    }

    /// It comes to the drawing.
    func land(_ made: PKStroke? = nil) { landing.land(made ?? stroke) }

    /// A line down the page, 30 steps long.
    func write(at x: CGFloat, as press: Press = .rising, finger: Bool = false, then lift: (Writer) -> Void = { $0.up() }) {
        down(CGPoint(x: x, y: 200), force: press.at(0), finger: finger)
        for i in 1...30 { move(to: CGPoint(x: x + CGFloat(i % 3), y: 200 + CGFloat(i) * 4), force: press.at(CGFloat(i) / 30)) }
        lift(self)
    }

    /// How hard the hand presses along the line, light to firm or the same all along.
    enum Press {
        case rising, level
        func at(_ part: CGFloat) -> CGFloat { self == .rising ? 0.4 + 1.6 * part : 1 }
    }
}

/// The pen's line under the force of the hand, on the canvas: seen while it is written, and in the
/// drawing from the lift on, whatever comes in between.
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
    private var drawn: CGFloat { (view.paper.tool as! PKInkingTool).width }
    private func widths(_ stroke: PKStroke) -> [CGFloat] { stroke.path.map { PenPressure.width(ofSize: $0.size.width) } }
    /// The line is as wide as the hand pressed: much wider at its end than where it began.
    private func swells(_ stroke: PKStroke) -> Bool {
        let all = widths(stroke)
        return all.last! > 2 * all[0] && all.min()! > 0.3
    }
    private func turn() async throws { try await Task.sleep(for: .milliseconds(50)) }
    private func pause() async throws { try await until { view.owed.isEmpty } }

    // MARK: What is seen, and what is kept

    @Test func theLineIsThereUnderThePencilAndItsStrokeHasTheSameWidths() async throws {
        hand.write(at: 300) { hand in
            #expect(!view.line.isEmpty && strokes.isEmpty)
            hand.up()
        }
        #expect(!view.line.isEmpty) // until the drawing has it
        hand.land()
        // In the drawing at once, as PencilKit made it: seen, and wide enough to be.
        #expect(strokes.count == 1 && widths(strokes[0]).allSatisfy { $0 > 0.3 })
        try await pause()
        #expect(swells(strokes[0]))
        let stroke = strokes[0], marks = stroke.path.map { ($0.location, $0.timeOffset, $0.force) }
        #expect(zip(widths(stroke), PenPressure.widths(marks, pen: pen)!).allSatisfy { abs($0 - $1) < 0.01 })
        try await until { view.line.isEmpty }
    }

    @Test func pencilKitsLineIsFinerUnderOursOnceThePencilToldItsForce() async throws {
        #expect(drawn == pen)
        hand.write(at: 300)
        hand.land()
        try await pause()
        #expect(drawn < pen && drawn >= PKInk.InkType.pen.validWidthRange.lowerBound)
        // One whose force says nothing gets its own pen back, and its line is as wide as that pen's.
        hand.write(at: 400, as: .level)
        hand.land()
        try await pause()
        #expect(drawn == pen && widths(strokes[1]).allSatisfy { abs($0 - PenPressure.middle(pen)) < 0.01 })
        try await until { view.line.isEmpty }
        hand.write(at: 500, as: .level) { hand in
            #expect(view.line.isEmpty)
            hand.up()
        }
        hand.land()
        let before = widths(strokes[2])
        try await pause()
        #expect(widths(strokes[2]) == before)
    }

    /// A pen finer than PencilKit has writes as fine as it says, under a pencil that presses, one
    /// whose force says nothing, and a finger; and it is seen.
    @Test(arguments: [0.3, 0.5, 0.7] as [CGFloat]) func aPenFinerThanPencilKitsWritesAsFineAsItSays(_ fine: CGFloat) async throws {
        tools.setWidth(fine)
        (view.tools, view.tools) = (nil, tools)
        #expect(tools.style.width(of: .ballPen) == fine && view.pressurePen?.width == fine)
        hand.write(at: 300)
        hand.land()
        try await pause()
        let pressed = widths(strokes[0])
        #expect(pressed.last! > 1.5 * pressed[0] && pressed.min()! > 0)
        hand.write(at: 400, as: .level)
        hand.land()
        try await pause()
        #expect(widths(strokes[1]).allSatisfy { abs($0 - PenPressure.middle(fine)) < 0.01 })
        hand.write(at: 500, as: .level, finger: true)
        hand.land()
        try await pause()
        #expect(widths(strokes[2]).allSatisfy { abs($0 - PenPressure.middle(fine)) < 0.01 })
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
    }

    // MARK: No ink is lost

    @Test func aStrokeThatWasTakenAwayLeavesNoLineAndTheNextIsWhole() async throws {
        hand.write(at: 300) { $0.cancel() }
        #expect(view.line.isEmpty && strokes.isEmpty)
        hand.write(at: 400)
        hand.land()
        try await pause()
        #expect(strokes.count == 1 && swells(strokes[0]))
        // PencilKit may keep such a stroke all the same: then it is a stroke like any other.
        hand.write(at: 500) { $0.cancel() }
        hand.land()
        try await pause()
        #expect(strokes.count == 2 && swells(strokes[1]))
    }

    @Test func whoLeavesRightAfterTheLiftFindsTheWholeLine() throws {
        hand.write(at: 300)
        hand.land()
        view.leave()
        let page = notebook.pages[0].id
        #expect(swells(try #require(NotebookStore(directory: store.directory).drawing(notebook: notebook.id, page: page).strokes.first)))
        // With the pencil still on the page nothing is set under it, and what was there is saved.
        hand.down(CGPoint(x: 500, y: 300), force: 0.5)
        hand.move(to: CGPoint(x: 520, y: 340), force: 1.5)
        view.leave()
        #expect(strokes.count == 1)
        hand.up()
        hand.land()
        view.leave()
        #expect(NotebookStore(directory: store.directory).drawing(notebook: notebook.id, page: page).strokes.count == 2)
    }

    @Test func theDrawingIsNotSetUnderTheNextStroke() async throws {
        hand.write(at: 300)
        hand.land()
        let before = widths(strokes[0])
        hand.down(CGPoint(x: 500, y: 300), force: 0.5)
        hand.move(to: CGPoint(x: 510, y: 320), force: 1.9)
        try await Task.sleep(for: .milliseconds(600))
        #expect(widths(strokes[0]) == before)
        for i in 1...30 { hand.move(to: CGPoint(x: 510, y: 320 + CGFloat(i) * 3), force: 1.9) }
        hand.up()
        try await Task.sleep(for: .milliseconds(350))
        #expect(widths(strokes[0]) == before) // it lifted, and has not landed
        hand.land()
        try await pause()
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
    }

    @Test func aStrokeThatNeverLandedHoldsNothingBack() async throws {
        hand.write(at: 300)
        try await until { view.line.isEmpty }
        #expect(strokes.isEmpty)
        hand.write(at: 400)
        hand.land()
        try await pause()
        #expect(strokes.count == 1 && swells(strokes[0]))
    }

    // MARK: Touches that come faster than PencilKit tells of them

    /// A line long enough that its beginning is drawn for good (`PressureLine.longest`).
    private func long(at x: CGFloat) {
        for i in 1...90 { hand.move(to: CGPoint(x: x + CGFloat(i % 3), y: 200 + CGFloat(i) * 2), force: 0.4 + 1.6 * CGFloat(i) / 90) }
    }

    @Test func thePencilIsDownAgainBeforePencilKitEndedTheStroke() async throws {
        hand.down(CGPoint(x: 300, y: 200), force: 0.4)
        long(at: 300)
        let first = hand.stroke
        hand.upAndDownAgain(at: CGPoint(x: 500, y: 200), force: 0.4)
        hand.pencilKitFollows()
        hand.land(first)
        long(at: 500)
        hand.up()
        hand.land()
        try await pause()
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
        try await until { view.line.isEmpty }
    }

    @Test func pencilKitTellsOfAStrokeBeforeItsTouchIsSeen() async throws {
        for x in [300, 500] as [CGFloat] {
            hand.down(CGPoint(x: x, y: 200), force: 0.4, early: true)
            #expect(view.line.isEmpty || x == 500)
            long(at: x)
            #expect(!view.line.isEmpty)
            hand.up()
            hand.land()
        }
        try await pause()
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
    }

    @Test func theWritingWindowIsWrittenInAsFast() async throws {
        handle.writing.open(on: view)
        let strip = handle.writing.strip
        strip.frame = CGRect(x: 0, y: 0, width: 1180, height: handle.writing.height)
        strip.layoutIfNeeded()
        strip.restedAtLift = { 0 }
        let hand = Writer(strip.canvas)
        func long(at x: CGFloat) {
            for i in 1...90 { hand.move(to: CGPoint(x: x + CGFloat(i % 3), y: 200 + CGFloat(i)), force: 0.4 + 1.6 * CGFloat(i) / 90) }
        }
        hand.down(CGPoint(x: 300, y: 200), force: 0.4)
        long(at: 300)
        let first = hand.stroke
        hand.upAndDownAgain(at: CGPoint(x: 340, y: 200), force: 0.4)
        hand.land(first)
        hand.pencilKitFollows()
        long(at: 340)
        hand.up()
        hand.land()
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
    }

    // MARK: What it joins

    @Test func undoAndRedoBringTheLineAsItWas() async throws {
        hand.write(at: 300)
        hand.land()
        try await Task.sleep(for: .milliseconds(120))
        view.undo() // before it has its widths
        #expect(strokes.isEmpty && view.line.isEmpty)
        view.redo()
        try await pause()
        #expect(strokes.count == 1 && swells(strokes[0]))
        view.undo()
        #expect(strokes.isEmpty)
        view.redo()
        #expect(strokes.count == 1 && swells(strokes[0]))
    }

    @Test func aSteadiedLineSwellsAndComesBackAsItWasSeen() async throws {
        tools.style.smoothing = .high
        try await turn()
        hand.write(at: 300)
        hand.land()
        #expect(swells(strokes[0]))
        try await pause()
        #expect(strokes.count == 1 && swells(strokes[0]))
        // Held at its end it is a straight line, and one undo brings back the one that was drawn.
        view.restedAtLift = { 2 }
        hand.write(at: 500)
        hand.land()
        try await until { strokes.count == 1 }
        view.undo()
        #expect(strokes.count == 2 && swells(strokes[1]))
    }

    @Test func anotherToolFindsTheInkAsItStays() async throws {
        hand.write(at: 300)
        hand.land()
        #expect(!swells(strokes[0]))
        tools.tap(.eraser)
        try await turn()
        #expect(swells(strokes[0]) && view.owed.isEmpty)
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
        handle.writing.open(on: view)
        let strip = handle.writing.strip
        strip.frame = CGRect(x: 0, y: 0, width: 1180, height: handle.writing.height)
        strip.layoutIfNeeded()
        strip.restedAtLift = { 0 }
        let hand = Writer(strip.canvas)
        for x in [300, 340] as [CGFloat] {
            hand.write(at: x) { hand in
                #expect(!strip.line.isEmpty)
                hand.up()
            }
            hand.land()
        }
        #expect(strokes.count == 2 && strokes.allSatisfy(swells))
        #expect(strip.canvas.drawing.strokes.count == 2 && strip.canvas.drawing.strokes.allSatisfy(swells))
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

    // MARK: What the student does to it before its widths came

    /// The time the drawing gets the widths in, tried at many moments: what was taken back stays so.
    @Test func undoAtAnyMomentTakesTheStrokeAndItsLineAway() async throws {
        for wait in stride(from: 270, through: 480, by: 15) {
            hand.write(at: 300)
            hand.land()
            try await Task.sleep(for: .milliseconds(wait))
            view.undo()
            #expect(strokes.isEmpty && view.line.isEmpty)
            #expect(!view.paper.undoManager!.canUndo) // the widths were no step of their own
        }
        try await Task.sleep(for: .milliseconds(500))
        #expect(strokes.isEmpty)
        view.redo()
        try await pause()
        #expect(strokes.count == 1 && swells(strokes[0]))
    }

    @Test func aStrokeThatWasTakenOrMovedMeanwhileStaysSo() async throws {
        for x in [300, 400, 500] as [CGFloat] {
            hand.write(at: x)
            hand.land()
        }
        // As the lasso, or the notebook where it is open beside itself, does it.
        var moved = strokes[2]
        moved.transform = CGAffineTransform(translationX: 40, y: 0)
        view.paper.change(InkChange(out: [(0, strokes[0]), (2, strokes[2])], put: [(1, moved)]), undoManager: view.paper.undoManager)
        try await pause()
        #expect(strokes.count == 2 && strokes.allSatisfy(swells) && strokes[1].transform.tx == 40)
        view.undo()
        try await pause()
        #expect(strokes.count == 3 && swells(strokes[1]) && strokes[2].transform == .identity)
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
        hand.down(CGPoint(x: 260, y: 200), force: 0.4)
        for i in 1...24 {
            let (from, to) = (CGFloat(i % 2 == 0 ? 340 : 260), CGFloat(i % 2 == 0 ? 260 : 340))
            for step in 1...5 { hand.move(to: CGPoint(x: from + (to - from) * CGFloat(step) / 5, y: 195 + CGFloat(i) * 5), force: 1.5) }
        }
        hand.up()
        hand.land()
        try await until { strokes.isEmpty }
        #expect(view.line.isEmpty)
        hand.write(at: 500) // a stroke after it: what waited before that is waited for no more
        hand.land()
        try await pause()
        view.undo()
        view.undo()
        #expect(strokes.count == 1 && swells(strokes[0]))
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
        try await pause()
        try await until { view.line.isEmpty }
        #expect(strokes.count == 1)
        let fill = try #require(store.elements(notebook: notebook.id, page: page).first)
        #expect(abs(fill.frame.width - 120) < 6 && abs(fill.frame.height - 120) < 6)
    }

    /// The picture of a view or of ink, and how much of each row of it is not see-through, in points.
    private struct Picture {
        let pixels: [UInt8], wide: Int, scale: CGFloat
        init(_ size: CGSize, scale: CGFloat = 4, _ draw: (CGContext) -> Void) {
            let format = UIGraphicsImageRendererFormat()
            (format.scale, format.opaque) = (scale, false)
            let image = UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }.cgImage!
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            (self.pixels, wide, self.scale) = (pixels, image.width, scale)
        }
        /// The ink of the row at `y`: where its middle lies, how wide it is, and how light.
        func row(_ y: CGFloat) -> (middle: CGFloat, width: CGFloat, light: CGFloat) {
            let row = Int(y * scale) * wide * 4
            var (sum, places, light) = (CGFloat(0), CGFloat(0), CGFloat(0))
            for x in 0..<wide {
                let there = CGFloat(pixels[row + x * 4 + 3]) / 255
                sum += there
                places += there * (CGFloat(x) + 0.5)
                light += CGFloat(pixels[row + x * 4]) / 255
            }
            return sum > 0 ? (places / sum / scale, sum / scale, light / sum) : (0, 0, 0)
        }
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
        try await pause()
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
        try await pause()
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
        hand.land()
        let drawn = try #require(await mark())
        try await pause()
        let kept = try #require(await mark())
        #expect(swells(strokes[0]) && abs(kept.second - 20) < 2)
        #expect(kept.second == drawn.second && kept.lasted == drawn.lasted && kept.path.boundingBoxOfPath == drawn.path.boundingBoxOfPath)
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
    @Test func whoWritesFastLeavesFewLinesWaitingAndAllOfThemSwell() async throws {
        var most = 0
        for i in 0..<60 {
            hand.down(CGPoint(x: 200 + CGFloat(i % 20) * 20, y: 200 + CGFloat(i / 20) * 150), force: 0.4)
            for step in 1...12 {
                hand.move(to: CGPoint(x: 200 + CGFloat(i % 20) * 20 + CGFloat(step % 3), y: 200 + CGFloat(i / 20) * 150 + CGFloat(step) * 8), force: 0.4 + CGFloat(step) / 8)
                try await Task.sleep(for: .milliseconds(8))
            }
            hand.up()
            hand.land()
            most = max(most, view.owed.count)
            if i % 10 == 9 { view.paper.contentOffset.y += 7 }
            try await Task.sleep(for: .milliseconds(60))
        }
        print("MEASURE strokes that waited for their widths in fast writing: \(most) of 60 at most")
        try await pause()
        #expect(strokes.count == 60 && strokes.allSatisfy(swells) && most < 30)
        #expect(zip(strokes, strokes.dropFirst()).allSatisfy { $0.path.creationDate < $1.path.creationDate })
        try await until { view.line.isEmpty }
    }

    // MARK: What stays as it was

    enum Same: CaseIterable { case finger, level, even, dashed, dotted, seeThrough, pencil, highlighter, fountain }

    @Test(arguments: Same.allCases) func theseAreDrawnByPencilKitAlone(_ what: Same) async throws {
        defaults.set(what != .finger, forKey: InputSettings.pencilPresses) // it was seen to press before
        switch what {
        case .finger: defaults.set(true, forKey: InputSettings.fingerDraws)
        case .level: defaults.set(false, forKey: InputSettings.pencilPresses)
        case .even: tools.style.even = true
        case .dashed: tools.style.line = .dashed
        case .dotted: tools.style.line = .dotted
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
        guard what != .dashed, what != .dotted else { return } // cut in parts, as ever
        #expect(strokes.count == 1 && zip(strokes[0].path, stroke.path).allSatisfy { abs($0.size.width - $1.size.width) < 0.01 })
    }

    @Test func whatIsWrittenAlreadyStaysAsItIs() async throws {
        let old = testInk(at: CGPoint(x: 100, y: 500)).strokes[0]
        view.paper.drawing = PKDrawing(strokes: [old])
        hand.write(at: 300)
        hand.land()
        try await pause()
        #expect(strokes.count == 2 && widths(strokes[0]) == widths(old) && swells(strokes[1]))
    }

    // MARK: Time

    /// What the main thread does between the lift and the ink being in the drawing, and when the
    /// strokes get their widths, in a long notebook.
    @Test func aLongNotebookIsNoSlower() async throws {
        let ink = PKDrawing(strokes: (0..<30_000).map { testInk(at: CGPoint(x: 60 + CGFloat($0 % 10) * 40, y: 60 + CGFloat($0 / 10) * 28)).strokes[0] })
        view.paper.drawing = ink
        view.flush()
        let clock = ContinuousClock()
        func lift(_ at: CGFloat, finger: Bool) -> Double {
            hand.write(at: at, finger: finger) { _ in }
            let up = clock.measure { hand.up() }
            let stroke = hand.stroke, whole = PKDrawing(strokes: strokes + [stroke])
            return (up + clock.measure { view.paper.drawing = whole }) / .milliseconds(1)
        }
        let before = (0..<5).map { lift(300 + CGFloat($0), finger: true) }.sorted()[2]
        let after = (0..<5).map { lift(400 + CGFloat($0), finger: false) }.sorted()[2]
        let owed = view.owed, drawing = view.paper.drawing
        #expect(owed.count == 5)
        let made = clock.measure { _ = PenPressure.settle(owed, in: drawing) } / .milliseconds(1)
        let new = try #require(PenPressure.settle(owed, in: drawing).drawing)
        let set = clock.measure { view.paper.drawing = new } / .milliseconds(1)
        print("MEASURE lift to ink with 30000 strokes: before \(before) ms, with the pressure line \(after) ms; the widths a moment later: made aside in \(made) ms, set in \(set) ms")
        #expect(after < before + 8 * pace)
    }
}
#endif
