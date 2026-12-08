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
}
#endif
