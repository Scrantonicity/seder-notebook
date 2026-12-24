#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The swap of a drawn stroke for a clean one, on the canvas itself: the stroke as the student
/// drew it is always one undo away.
@MainActor
struct StrokeSwapTests {
    final class Listener: NSObject, PKCanvasViewDelegate {
        var changes = 0
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { changes += 1 }
    }

    let canvas = PKCanvasView(frame: CGRect(x: 0, y: 0, width: 768, height: 1000))
    /// The canvas has an undo manager of its window's; a test has no window.
    let manager = UndoManager()
    let pages = [CGRect(x: 0, y: 0, width: 768, height: 1086)]
    let earlier = [Hand.stroke(Hand.path([CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 140)])),
                   Hand.stroke(Hand.ellipse(CGPoint(x: 400, y: 200), 8, 9))]
    let drawn = Hand.stroke(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 322)]), by: 2), width: 4)

    init() {
        canvas.drawing = PKDrawing(strokes: earlier)
    }

    private func same(_ a: PKStroke, _ b: PKStroke) -> Bool {
        a.path.count == b.path.count && a.ink.inkType == b.ink.inkType && a.renderBounds == b.renderBounds
            && zip(a.path, b.path).allSatisfy { $0.location == $1.location && $0.size == $1.size && $0.timeOffset == $1.timeOffset }
    }

    private func holds(_ strokes: [PKStroke]) -> Bool {
        canvas.drawing.strokes.count == strokes.count && zip(canvas.drawing.strokes, strokes).allSatisfy(same)
    }

    /// The pencil draws a stroke. PencilKit adds it to the drawing and registers the step
    /// that takes it away again; these two functions stand in for that.
    private func pencilDraws(_ stroke: PKStroke) {
        manager.registerUndo(withTarget: canvas) { [self] _ in pencilStrokeTakenBack(stroke) }
        canvas.drawing.strokes.append(stroke)
    }

    private func pencilStrokeTakenBack(_ stroke: PKStroke) {
        manager.registerUndo(withTarget: canvas) { [self] _ in pencilDraws(stroke) }
        canvas.drawing.strokes.removeLast()
    }

    /// The run loop turns: the undo step of the event that just passed closes.
    private func turn() async throws {
        try await Task.sleep(for: .milliseconds(30))
    }

    @Test func oneUndoReturnsTheStrokeAsDrawnAndASecondRemovesIt() async throws {
        let clean = try #require(StrokeProcessor.snapped(drawn, zoom: 1, pages: pages))
        pencilDraws(drawn)
        #expect(manager.groupingLevel == 1) // the step of drawing it is still open
        // Asked in the same event as the lift, the swap waits for that step to close.
        #expect(canvas.swapStroke(at: 2, for: [clean], undoManager: manager))
        #expect(holds(earlier + [drawn]))
        try await turn()
        #expect(holds(earlier + [clean]))
        try await turn()
        #expect(manager.groupingLevel == 0)

        manager.undo()
        #expect(holds(earlier + [drawn])) // exactly as it was drawn
        try await turn()
        manager.undo()
        #expect(holds(earlier)) // and gone, as without the swap
        try await turn()
        #expect(manager.canUndo == false)

        manager.redo()
        #expect(holds(earlier + [drawn]))
        try await turn()
        manager.redo()
        #expect(holds(earlier + [clean]))
        try await turn()
        #expect(!manager.canRedo)
        // And back once more, the same way.
        manager.undo()
        #expect(holds(earlier + [drawn]))
    }

    @Test func aSwapAskedLaterIsAStepOfItsOwnToo() async throws {
        pencilDraws(drawn)
        try await turn()
        #expect(manager.groupingLevel == 0)
        // Dashes: one stroke becomes many, in its place among the others.
        canvas.drawing.strokes.append(earlier[0])
        var style = ToolStyle()
        style.line = .dashed
        let dashes = try #require(StrokeProcessor.process(drawn, style: style, rested: 0, hold: 0.6, zoom: 1, pages: pages))
        #expect(dashes.count > 5)
        #expect(canvas.swapStroke(at: 2, for: dashes, undoManager: manager))
        #expect(holds(earlier + dashes + [earlier[0]])) // at once: no step was open
        try await turn()

        manager.undo()
        #expect(holds(earlier + [drawn, earlier[0]]))
        try await turn()
        manager.redo()
        #expect(holds(earlier + dashes + [earlier[0]]))
    }

    @Test func aStrokeStaysAsDrawnWhenItCannotBeBroughtBack() async throws {
        let clean = try #require(StrokeProcessor.snapped(drawn, zoom: 1, pages: pages))
        canvas.drawing.strokes.append(drawn)
        // Without an undo manager there is no way back, so there is no swap.
        #expect(canvas.undoManager == nil)
        #expect(!canvas.swapStroke(at: 2, for: [clean]))
        #expect(!canvas.swapStroke(at: 3, for: [clean], undoManager: manager))
        #expect(!canvas.swapStroke(at: -1, for: [clean], undoManager: manager))
        #expect(!canvas.swapStroke(at: 2, for: [], undoManager: manager))
        #expect(holds(earlier + [drawn]) && !manager.canUndo)

        // While an undo is under way nothing is swapped: what it brings back stays as drawn.
        var refused = false
        manager.registerUndo(withTarget: canvas) { [manager] canvas in refused = !canvas.swapStroke(at: 2, for: [clean], undoManager: manager) }
        try await turn()
        manager.undo()
        try await turn()
        #expect(refused && holds(earlier + [drawn]))
        manager.removeAllActions()

        // The drawing changed while the swap waited: the stroke is left as drawn.
        manager.registerUndo(withTarget: canvas) { _ in }
        #expect(canvas.swapStroke(at: 2, for: [clean], undoManager: manager))
        canvas.drawing.strokes.append(earlier[1])
        try await turn()
        try await turn()
        #expect(holds(earlier + [drawn, earlier[1]]))
    }

    /// What writing with the pen does to every stroke is part of drawing it: one undo takes
    /// the stroke away, dashes and all, and one redo brings it back as it was left.
    @Test func aStrokeThatWritingChangedIsOneStepWithTheDrawingOfIt() async throws {
        var style = ToolStyle()
        style.line = .dashed
        pencilDraws(drawn)
        #expect(manager.groupingLevel == 1) // asked in the same event as the lift
        #expect(canvas.finishLastStroke(style: style, rested: 0, hold: 0.6, pages: pages, undoManager: manager))
        try await turn()
        try await turn()
        let dashes = Array(canvas.drawing.strokes.dropFirst(2))
        #expect(dashes.count > 5 && manager.groupingLevel == 0)

        manager.undo()
        #expect(holds(earlier)) // one undo, and the stroke is gone
        try await turn()
        #expect(!manager.canUndo)
        manager.redo()
        #expect(holds(earlier + dashes))
        try await turn()
        #expect(!manager.canRedo)
        manager.undo()
        #expect(holds(earlier))
        try await turn()
        manager.redo()
        try await turn()

        // Asked later, when the step of drawing it has closed: the same one step.
        style.line = .solid
        style.smoothing = .high
        pencilDraws(drawn)
        try await turn()
        #expect(manager.groupingLevel == 0)
        #expect(canvas.finishLastStroke(style: style, rested: 0, hold: 0.6, pages: pages, undoManager: manager))
        let steadied = try #require(canvas.drawing.strokes.last)
        #expect(holds(earlier + dashes + [steadied]) && !same(steadied, drawn))
        try await turn()
        manager.undo()
        #expect(holds(earlier + dashes))
        try await turn()
        manager.undo()
        #expect(holds(earlier)) // the step before it is whole, too
        try await turn()
        manager.redo()
        try await turn()
        manager.redo()
        #expect(holds(earlier + dashes + [steadied]))
    }

    /// Held at its end, a stroke of a pen that is steadied or dashed is still two steps: the
    /// first undo returns it exactly as the hand drew it.
    @Test func aHeldStrokeOfAPenThatChangesEveryStrokeStillComesBackAsDrawn() async throws {
        var style = ToolStyle(smoothing: .high)
        style.line = .dashed
        pencilDraws(drawn)
        #expect(canvas.finishLastStroke(style: style, rested: 0.7, hold: 0.6, pages: pages, undoManager: manager))
        try await turn()
        try await turn()
        #expect(canvas.drawing.strokes.count > 3) // a straight line, in dashes
        manager.undo()
        #expect(holds(earlier + [drawn]))
        try await turn()
        manager.undo()
        #expect(holds(earlier))
    }

    /// The one step is made by taking back the step that drew the stroke. When the step on top
    /// is not that one, nothing is lost: it is put back, and the swap is a step of its own.
    @Test func whenTheStepOnTopIsNotTheStrokesTheSwapIsAStepOfItsOwn() async throws {
        var style = ToolStyle()
        style.line = .dashed
        // No step at all for the stroke.
        canvas.drawing.strokes.append(drawn)
        #expect(canvas.finishLastStroke(style: style, rested: 0, hold: nil, pages: pages, undoManager: manager))
        let dashes = Array(canvas.drawing.strokes.dropFirst(2))
        #expect(dashes.count > 5)
        try await turn()
        manager.undo()
        #expect(holds(earlier + [drawn]))
        try await turn()
        #expect(!manager.canUndo)
        manager.redo()
        try await turn()

        // The step on top is another one: the eraser took the first stroke.
        manager.undo()
        try await turn()
        manager.removeAllActions()
        #expect(holds(earlier + [drawn]))
        canvas.drawing.strokes.removeLast()
        erase()
        try await turn()
        canvas.drawing.strokes.append(drawn)
        #expect(canvas.finishLastStroke(style: style, rested: 0, hold: nil, pages: pages, undoManager: manager))
        #expect(holds([earlier[1]] + dashes))
        try await turn()
        manager.undo()
        #expect(holds([earlier[1], drawn])) // the stroke as drawn, and what was erased stays erased
        try await turn()
        manager.undo()
        #expect(holds(earlier + [drawn]))
    }

    /// The eraser takes the first stroke, as a step that can be taken back and done again.
    private func erase() {
        let taken = canvas.drawing.strokes[0]
        manager.registerUndo(withTarget: canvas) { [self] canvas in
            manager.registerUndo(withTarget: canvas) { [self] _ in erase() }
            canvas.drawing.strokes.insert(taken, at: 0)
        }
        canvas.drawing.strokes.remove(at: 0)
    }

    @Test func theCanvasFinishesTheStrokeThePencilLiftedFromAtItsOwnZoom() async throws {
        let listener = Listener()
        canvas.delegate = listener
        // Lifted at once with a plain pen: as drawn, and nothing is registered.
        pencilDraws(drawn)
        try await turn()
        let heard = listener.changes
        #expect(!canvas.finishLastStroke(style: ToolStyle(), rested: 0, hold: 0.6, pages: pages, undoManager: manager))
        #expect(holds(earlier + [drawn]) && listener.changes == heard)
        // Held: a line. The delegate hears of it, as of any change, and so it is saved.
        #expect(canvas.finishLastStroke(style: ToolStyle(), rested: 0.7, hold: 0.6, pages: pages, undoManager: manager))
        try await turn()
        #expect(canvas.drawing.strokes.count == 3 && canvas.drawing.strokes[2].path.count == 6)
        #expect(listener.changes > heard)
        let afterSwap = listener.changes
        manager.undo()
        try await turn()
        #expect(holds(earlier + [drawn]) && listener.changes > afterSwap)

        // A short line is a line only when the page is shown large enough.
        let short = Hand.stroke(Hand.path([CGPoint(x: 100, y: 500), CGPoint(x: 122, y: 500)]))
        canvas.drawing.strokes.append(short)
        #expect(!canvas.finishLastStroke(style: ToolStyle(), rested: 1, hold: 0.6, pages: pages, undoManager: manager))
        canvas.maximumZoomScale = 4
        canvas.zoomScale = 2
        #expect(canvas.zoomScale == 2)
        #expect(canvas.finishLastStroke(style: ToolStyle(), rested: 1, hold: 0.6, pages: pages, undoManager: manager))
    }

    /// The run loop turns until the undo step that is open closes. It is not closed by hand: the
    /// undo manager opens one step for each turn, and would refuse the next one in this turn.
    private func closeStep() {
        for _ in 0..<100 where manager.groupingLevel > 0 {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
    }

    /// The undo manager is the window's, and it outlives the canvas: another notebook opens in
    /// the same window. A step of a canvas that is gone does nothing, and holds nothing of it.
    @Test func aStepOutlivesItsCanvasAndThenDoesNothing() async throws {
        weak var gone: PKCanvasView?
        autoreleasepool {
            let canvas = PKCanvasView(frame: CGRect(x: 0, y: 0, width: 768, height: 1000))
            gone = canvas
            canvas.drawing = PKDrawing(strokes: [drawn])
            #expect(canvas.swapStroke(at: 0, for: earlier, undoManager: manager))
            closeStep()
            #expect(canvas.drawing.strokes.count == 2 && manager.canUndo)
        }
        // PencilKit lets go of a canvas a moment after the app does.
        for _ in 0..<100 where gone != nil { try await turn() }
        #expect(gone == nil)
        manager.undo()
        try await turn()
        #expect(!manager.canRedo)
    }

    /// A page of writing with a steadied pen is hundreds of steps, in a notebook of thousands
    /// of strokes. A step holds the strokes it exchanges and not the notebook. What the steps
    /// hold is what is given back when they go: PencilKit keeps memory of its own for each
    /// change of a drawing, with undo steps or without.
    @Test func aStepHoldsTheStrokesItExchangesAndNotTheDrawing() throws {
        let page: [PKStroke] = (0..<1500).map { i in
            let start = CGPoint(x: CGFloat(60 + (i % 50) * 12), y: CGFloat(40 + (i / 50) * 16))
            let end = CGPoint(x: start.x + 10, y: start.y + 8)
            return Hand.stroke(Hand.path([start, end]))
        }
        canvas.drawing = PKDrawing(strokes: page)
        let clean = try #require(StrokeProcessor.snapped(drawn, zoom: 1, pages: pages))
        let steps = 20
        for _ in 0..<steps {
            autoreleasepool {
                pencilDraws(drawn)
                closeStep()
                #expect(canvas.swapStroke(at: canvas.drawing.strokes.count - 1, for: [clean], joined: true, undoManager: manager))
                closeStep()
            }
        }
        #expect(canvas.drawing.strokes.count == 1500 + steps && manager.canUndo)
        let before = Memory.used
        autoreleasepool { manager.removeAllActions() }
        let held = Double(before - Memory.used) / Double(steps) / 1024
        #expect(held < 100, "a step holds \(held) KB") // a whole drawing of this size is 500
    }

    /// A step that finds the page other than it left it (a stroke that came with no step of
    /// its own) exchanges its own strokes and leaves the others where they are.
    @Test func undoAndRedoOfAStepNeverTakeAnotherStrokeAway() async throws {
        var style = ToolStyle()
        style.line = .dotted
        pencilDraws(drawn)
        #expect(canvas.finishLastStroke(style: style, rested: 0, hold: nil, pages: pages, undoManager: manager))
        try await turn()
        try await turn()
        let hand = Hand.stroke(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 500), CGPoint(x: 340, y: 522)]), by: 2), width: 4)
        let other = PKStroke(ink: hand.ink, path: PKStrokePath(controlPoints: hand.path.map { $0 }, creationDate: Date(timeIntervalSinceReferenceDate: 5000)))
        canvas.drawing.strokes.append(other) // no step of its own
        #expect(canvas.finishLastStroke(style: style, rested: 0, hold: nil, pages: pages, undoManager: manager))
        try await turn()
        let all = canvas.drawing.strokes
        while manager.canUndo {
            manager.undo()
            try await turn()
        }
        #expect(holds(earlier + [other])) // the first is undone, the second is as the hand drew it
        while manager.canRedo {
            manager.redo()
            try await turn()
        }
        #expect(holds(all))
    }

    /// The pencil is down again: nothing is put under the stroke it writes.
    @Test func nothingIsSwappedWhileThePencilWrites() throws {
        let clean = try #require(StrokeProcessor.snapped(drawn, zoom: 1, pages: pages))
        canvas.drawing.strokes.append(drawn)
        #expect(!canvas.swapStroke(at: 2, for: [clean], undoManager: manager) { true })
        #expect(holds(earlier + [drawn]) && !manager.canUndo)
    }
}

/// What the test process holds in memory.
enum Memory {
    static var used: Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return statistics.size_in_use
    }
}
#endif
