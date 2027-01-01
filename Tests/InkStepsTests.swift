#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// PencilKit's own steps, as they were seen to work with real strokes: each is registered from a view
/// inside the canvas, before the canvas tells of its ink, and does nothing once the app has set
/// another drawing than the one it was made on. One that always worked would hide what is tested here.
@MainActor
private final class OwnSteps: UIView, PKCanvasViewDelegate {
    private final class Command: NSObject {
        let (ink, sets): (PKDrawing, Int)
        init(_ ink: PKDrawing, _ sets: Int) { (self.ink, self.sets) = (ink, sets) }
    }

    private let view: NotebookCanvasView
    private var canvas: PKCanvasView { view.paper }
    private var steps: UndoManager { canvas.undoManager! }
    /// How many times the app has set the drawing.
    private var sets = 0, mine = false

    init(_ view: NotebookCanvasView) {
        self.view = view
        super.init(frame: .zero)
        canvas.addSubview(self)
        canvas.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    func down() { view.canvasViewDidBeginUsingTool(canvas) }
    func up() { view.canvasViewDidEndUsingTool(canvas) }

    /// The canvas has `ink` from here on, and a step takes it back.
    func land(_ ink: [PKStroke]) {
        steps.asOneStep { steps.registerUndo(withTarget: self, selector: #selector(goBack), object: Command(canvas.drawing, sets)) }
        set(PKDrawing(strokes: ink))
    }

    @objc private func goBack(to command: Command) {
        guard command.sets == sets else { return }
        steps.registerUndo(withTarget: self, selector: #selector(goBack), object: Command(canvas.drawing, sets))
        set(command.ink)
    }

    private func set(_ ink: PKDrawing) {
        mine = true
        canvas.drawing = ink
        mine = false
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        if !mine { sets += 1 }
        view.canvasViewDrawingDidChange(canvasView)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { view.scrollViewDidScroll(scrollView) }
}

/// The way back through what was written, whatever the app has done to the ink since.
@MainActor
struct InkStepsTests {
    private let store = NotebookStore(directory: tempDirectory())
    private let notebook: UUID
    private let view: NotebookCanvasView
    private let pencil: OwnSteps

    init() {
        notebook = store.create(title: "סטטיסטיקה א").id
        view = NotebookCanvasView(store: store, notebookID: notebook)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        pencil = OwnSteps(view)
    }

    private var steps: InkSteps { view.paper.undoManager as! InkSteps }
    private var strokes: [PKStroke] { view.paper.drawing.strokes }
    /// The strokes by the hundreds they begin at.
    private var places: [Int] { strokes.map { Int((($0.path.first?.location.x ?? 0) + $0.transform.tx) / 100) } }

    private func ink(_ place: Int) -> PKStroke { testInk(at: CGPoint(x: 100 * place, y: 300), to: CGPoint(x: 100 * place + 60, y: 340)).strokes[0] }

    private func draw(_ place: Int) {
        pencil.down()
        let stroke = ink(place)
        pencil.up()
        pencil.land(strokes + [stroke])
    }

    /// Ink that comes from another window, under what is here.
    private func comes(_ place: Int) { view.paper.drawing = PKDrawing(strokes: [ink(place)] + strokes) }

    /// The stroke in two, as PencilKit's eraser leaves one it went through: each half has the moment and the way of the whole.
    private func halves(_ stroke: PKStroke) -> [PKStroke] {
        let box = stroke.renderBounds
        return [CGRectEdge.minXEdge, .maxXEdge].map { side in
            PKStroke(ink: stroke.ink, path: stroke.path, transform: stroke.transform,
                     mask: UIBezierPath(rect: box.divided(atDistance: box.width * 0.4, from: side).slice), randomSeed: stroke.randomSeed)
        }
    }

    private func allTheWay(_ can: () -> Bool, _ go: () -> Void) -> [[Int]] {
        var seen: [[Int]] = []
        while can(), seen.count < 20 {
            go()
            seen.append(places)
        }
        return seen
    }

    private func back() -> [[Int]] { allTheWay({ steps.canUndo }, view.undo) }
    private func again() -> [[Int]] { allTheWay({ steps.canRedo }, view.redo) }

    @Test func everyStrokeGoesAndComesAgainThroughWhatTheAppDid() {
        for place in 1...3 { draw(place) }
        // As the app's own eraser does.
        view.paper.change(InkChange.recut([0: []], of: strokes), undoManager: steps)
        draw(4)
        #expect(places == [2, 3, 4])
        #expect(back() == [[2, 3], [1, 2, 3], [1, 2], [1], []])
        #expect(again() == [[1], [1, 2], [1, 2, 3], [2, 3], [2, 3, 4]])
        #expect(back() == [[2, 3], [1, 2, 3], [1, 2], [1], []])
    }

    @Test func inkThatCameFromAnotherWindowStaysWhileWhatIsUnderAndOverItGoes() {
        draw(1)
        draw(2)
        comes(9)
        draw(3)
        #expect(places == [9, 1, 2, 3])
        #expect(back() == [[9, 1, 2], [9, 1], [9]])
        #expect(again().last == [9, 1, 2, 3])
    }

    /// PencilKit's eraser takes whole strokes and tells of it before the pencil lifts.
    @Test func whatItsEraserTookComesBackToItsPlace() {
        for place in 1...4 { draw(place) }
        view.paper.tool = PKEraserTool(.vector)
        pencil.down()
        pencil.land([strokes[0], strokes[3]])
        pencil.up()
        // A pass over nothing is no step, and leaves nothing behind for the next one.
        pencil.down()
        pencil.up()
        view.paper.tool = PKInkingTool(.pen)
        draw(5)
        comes(9)
        #expect(places == [9, 1, 4, 5])
        view.undo()
        #expect(places == [9, 1, 4])
        view.undo()
        // By their places in the pile before the ink from the other window came under them.
        #expect(places.sorted() == [1, 2, 3, 4, 9])
        #expect(back().last == [9])
        #expect(again().last?.sorted() == [1, 4, 5, 9])
    }

    /// An eraser of parts tells of what it did a while after the lift, and the pen may be down by then.
    @Test func whatItsEraserCutIsWholeAgain() {
        draw(1)
        draw(2)
        view.paper.tool = PKEraserTool(.fixedWidthBitmap)
        pencil.down()
        let cut = halves(strokes[0]) + [strokes[1]]
        pencil.up()
        view.paper.tool = PKInkingTool(.pen)
        pencil.down()
        let third = ink(3)
        pencil.land(cut)
        pencil.up()
        pencil.land(strokes + [third])
        comes(9)
        #expect(places == [9, 1, 1, 2, 3])
        view.undo()
        #expect(places == [9, 1, 1, 2])
        view.undo()
        #expect(places.sorted() == [1, 2, 9] && strokes.allSatisfy { $0.mask == nil })
        view.redo()
        #expect(places.sorted() == [1, 1, 2, 9] && strokes.filter { $0.mask != nil }.count == 2)
        #expect(back().last == [9])
    }

    /// The pencil is down again before PencilKit tells of the stroke it lifted from; and a stroke it gave up is never told of.
    @Test func aStrokeThatIsToldOfUnderTheNextOneHasItsWayBack() {
        pencil.down()
        let first = ink(1)
        pencil.up()
        pencil.down()
        let second = ink(2)
        pencil.land([first])
        pencil.up()
        pencil.land([first, second])
        pencil.down()
        pencil.up()
        draw(3)
        comes(9)
        #expect(back() == [[9, 1, 2], [9, 1], [9]])
        #expect(again().last == [9, 1, 2, 3])
    }

    /// A stroke that was held until it became a figure: the figure goes first, and then the stroke as it was drawn.
    @Test func aFigureAndTheStrokeUnderItAreTwoStepsAndDashesAreOne() throws {
        draw(1)
        draw(2)
        let drawn = strokes[1], clean = ink(5)
        #expect(view.paper.swapStroke(at: 1, for: [clean]))
        #expect(places == [1, 5])
        #expect(back() == [[1, 2], [1], []])
        #expect(again() == [[1], [1, 2], [1, 5]])
        view.undo()
        #expect(InkChange.same(strokes[1], drawn))
        view.redo()

        draw(6)
        let dashes = try #require(StrokeProcessor.dashed(strokes[2], line: .dashed))
        #expect(dashes.count > 1 && view.paper.swapStroke(at: 2, for: dashes, joined: true))
        #expect(strokes.count == 2 + dashes.count)
        #expect(back() == [[1, 5], [1, 2], [1], []])
        _ = again()
        #expect(strokes.count == 2 + dashes.count)
    }

    /// The canvas takes strokes by its keys too, and tells of no pencil: the last stroke that was written is not that step's.
    @Test func whatNoPencilDidIsLeftToPencilKit() {
        draw(1)
        pencil.land(strokes + [ink(2)])
        view.undo()
        #expect(places == [1])
        view.redo()
        comes(9)
        view.undo()
        #expect(places == [9, 1, 2])
    }

    /// PencilKit loses a stroke that is not in the drawing yet when the app sets the drawing. So the step waits, and takes that stroke.
    @Test(arguments: [false, true]) func aStepThatIsAskedForUnderAStrokeTakesThatStroke(lifted: Bool) async throws {
        draw(1)
        draw(2)
        view.paper.change(InkChange.recut([0: []], of: strokes), undoManager: steps)
        pencil.down()
        let third = ink(3)
        if lifted { pencil.up() }
        view.undo()
        #expect(places == [2])
        if !lifted { pencil.up() }
        pencil.land(strokes + [third])
        #expect(places == [2, 3])
        try await until { places == [2] }
        view.redo()
        #expect(places == [2, 3])
        #expect(back() == [[2], [1, 2], [1], []])
    }

    /// The first of two fingers that tap may begin a stroke, and so may a pencil that only touched: PencilKit gives them up and tells of no ink.
    @Test(arguments: [false, true]) func aStrokeThatNeverComesIsNotWaitedForLong(pencils: Bool) async throws {
        draw(1)
        draw(2)
        pencil.down()
        steps.isPencil = pencils
        pencil.up()
        view.undo()
        #expect(places == [1, 2])
        try await until { places == [1] }
        // And the next one that is steadied is one step with its drawing, as ever.
        draw(3)
        pencil.down()
        pencil.up()
        pencil.down()
        steps.isPencil = pencils
        let fourth = ink(4)
        pencil.up()
        pencil.land(strokes + [fourth])
        #expect(view.paper.swapStroke(at: 2, for: [ink(5)], joined: true))
        #expect(places == [1, 3, 5])
        #expect(back() == [[1, 3], [1], []])
    }

    /// A page that comes between two moves the ink under it, and the drawing is set: a stroke that is not in it
    /// yet would be lost. So the page comes after the stroke, and is gone to then.
    @Test func aPageBetweenTwoComesAfterTheStroke() async throws {
        let first = try #require(view.layout.ids.first), second = try #require(store.addPage(to: notebook))
        view.reload()
        draw(1)
        pencil.down()
        pencil.up()
        pencil.land(strokes + testInk(at: CGPoint(x: 200, y: view.layout.slots[1].frame.minY + 300)).strokes)
        pencil.down()
        let added = try #require(store.addPage(to: notebook, after: first))
        view.reload()
        view.scroll(to: added, animated: false)
        let third = ink(3)
        #expect(view.layout.ids == [first, second])
        pencil.up()
        view.reload()
        #expect(view.layout.ids == [first, second])
        pencil.land(strokes + [third])
        try await until { view.current == added }
        #expect(view.layout.ids.prefix(3) == [first, added, second])
        view.flush()
        #expect([first, added, second].map { store.drawing(notebook: notebook, page: $0).strokes.count } == [2, 0, 1])
        #expect(places == [1, 3, 2])
    }

    /// PencilKit was told to let go of the stroke, and says nothing of it: what came in its place goes at once.
    @Test func whatTookThePlaceOfAStrokeIsNotWaitedFor() {
        pencil.down()
        let way = Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 360)]), by: 2)
        #expect(view.held.make(way.enumerated().map { HeldFigure.Step(place: $1, time: Double($0) / 120) }, pages: view.layout.slots.map(\.frame)))
        view.held.finish()
        #expect(back() == [[1], []])
        pencil.down()
        view.wordMarks.onMade([ink(6)])
        #expect(places == [6])
        #expect(back() == [[]])
    }

    /// Whoever puts another step in the place of the newest one knows that no stroke is under way.
    @Test func theStepThatGivesUpItsPlaceGoesAtOnce() {
        draw(1)
        pencil.down()
        pencil.up()
        steps.leaveNewestToPencilKit()
        view.undo()
        #expect(places == [])
    }

    /// The hand that rests beside the pencil taps nothing back, whichever is told of first, the stroke or its touch.
    @Test(arguments: [false, true]) func fingersThatTapWhileThePencilIsDownTakeNothing(told: Bool) async throws {
        final class Pencil: UITouch { override var type: TouchType { .pencil } }
        let watcher = try #require(view.paper.gestureRecognizers?.compactMap { $0 as? RestWatcher }.first), touch = Pencil()
        draw(1)
        if told { pencil.down() }
        watcher.touchesBegan([touch], with: UIEvent())
        if !told { pencil.down() }
        #expect(steps.isPencil)
        view.tapped(fingers: 2)
        pencil.up()
        watcher.touchesEnded([touch], with: UIEvent())
        pencil.land(strokes + [ink(2)])
        try await Task.sleep(for: .milliseconds(60)) // nor a moment later
        #expect(places == [1, 2])
        view.tapped(fingers: 2)
        #expect(places == [1])
        view.tapped(fingers: 3)
        #expect(places == [1, 2])
    }

    /// A text that is typed on the page has its steps among these, and no ink is theirs.
    @Test func aStepOfAnotherViewIsLeftAsItIs() {
        draw(1)
        let text = UITextView()
        steps.asOneStep { steps.registerUndo(withTarget: text, selector: #selector(UIView.setNeedsLayout), object: nil) }
        pencil.down()
        pencil.up()
        steps.gaveUp()
        comes(9)
        view.undo()
        #expect(places == [9, 1])
        view.undo()
        #expect(places == [9])
    }

    /// In another window the stroke was cut in two and copied higher up: its own step takes both halves, and not the copy.
    @Test func aCopyOfTheStrokeStays() {
        let (steps, canvas, inside) = (InkSteps(), PKCanvasView(), UIView())
        steps.canvas = canvas
        canvas.addSubview(inside)
        steps.began(pencil: true)
        let stroke = ink(1)
        steps.lifted()
        steps.registerUndo(withTarget: inside, selector: #selector(UIView.setNeedsLayout), object: nil)
        canvas.drawing = PKDrawing(strokes: [stroke])
        steps.inkChanged(at: CGPoint(x: 101, y: 299))
        var copy = stroke
        copy.transform = CGAffineTransform(translationX: 0, y: -200)
        canvas.drawing = PKDrawing(strokes: [copy] + halves(stroke))
        steps.inkChanged(at: nil)
        steps.undo()
        #expect(canvas.drawing.strokes.map(\.transform.ty) == [-200])
        steps.redo()
        #expect(canvas.drawing.strokes.map(\.transform.ty) == [-200, 0, 0])
    }

    /// The dashes of a line have one moment, and as many points each.
    @Test func aDashThatWentIsTheOneThatComesBack() {
        let first = ink(1)
        let line = (0..<4).map { at in
            var dash = first
            dash.transform = CGAffineTransform(translationX: CGFloat(100 * at), y: 0)
            return dash
        }
        let left = [line[0], line[1], line[3]], back = InkChange.between(left, line)
        #expect(back.out.isEmpty && back.put.map(\.at) == [2] && back.put.first?.stroke.transform.tx == 200)
        #expect(back.made(on: left)?.strokes.map(\.transform.tx) == [0, 100, 200, 300])
        #expect(InkChange.between(line, line).isEmpty)
    }
}
#endif
