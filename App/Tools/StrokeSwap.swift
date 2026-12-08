#if canImport(UIKit)
import PencilKit
import UIKit

/// How the canvas puts the strokes of `StrokeProcessor` in the place of the stroke the student
/// drew, so that nothing drawn is ever out of reach: one undo brings the stroke back exactly as
/// it was drawn, and a second removes it, as it would have without the swap.
///
/// PencilKit registers the drawing of a stroke with the canvas' undo manager as a step of its
/// own. The swap is registered as the step after it: undone, it sets the drawing back to the
/// one that held the stroke as drawn (the very value, so the stroke is the one PencilKit's own
/// step knows), and redone, it sets the swapped one again. The canvas is set through
/// `drawing`, so its delegate hears of the swap as of any change, and the swap is saved as ink is.
extension PKCanvasView {
    /// The pencil has lifted from the stroke that is last in the drawing: whatever its tool's
    /// choices make of it is put in its place. Call it once for a stroke the pencil drew, and
    /// never for strokes that were put there by a swap, by undo, or from a file. False when the
    /// stroke stays as drawn.
    ///
    /// `rested` is how long the pencil stayed still at the stroke's end (`Rest`); `hold` is
    /// `ToolState.hold`; `pages` are the pages' frames in the canvas' space.
    @discardableResult
    func finishLastStroke(style: ToolStyle, rested: TimeInterval, hold: TimeInterval?, pages: [CGRect], undoManager manager: UndoManager? = nil) -> Bool {
        guard let stroke = drawing.strokes.last,
              let strokes = StrokeProcessor.process(stroke, style: style, rested: rested, hold: hold, zoom: zoomScale, pages: pages) else { return false }
        return swapStroke(at: drawing.strokes.count - 1, for: strokes, undoManager: manager)
    }

    /// Puts `strokes` where the stroke at `index` is, as an undo step of its own. False, and
    /// nothing changes, when there is no such stroke, nothing to put, no undo manager to
    /// bring the drawn stroke back with (`manager`, or else the canvas' own), or an undo or a
    /// redo under way.
    ///
    /// When it is called while the step that drew the stroke is still open (in the same turn
    /// of the run loop as the pencil's lift), the swap waits until that step has closed; else
    /// one undo would take the swap and the stroke together. If the drawing has changed by
    /// then, the stroke stays as drawn.
    @discardableResult
    func swapStroke(at index: Int, for strokes: [PKStroke], undoManager manager: UndoManager? = nil) -> Bool {
        let drawn = drawing
        guard let manager = manager ?? undoManager, drawn.strokes.indices.contains(index), !strokes.isEmpty else { return false }
        // A stroke that undo or redo has just put back is not swapped again: it could never be reached.
        guard !manager.isUndoing, !manager.isRedoing else { return false }
        var swapped = drawn
        swapped.strokes.replaceSubrange(index...index, with: strokes)
        guard manager.groupingLevel > 0 else {
            put(swapped, inPlaceOf: drawn, manager: manager)
            return true
        }
        let asked = drawn.strokes.count
        nonisolated(unsafe) var waiting: (any NSObjectProtocol)?
        waiting = NotificationCenter.default.addObserver(forName: .NSUndoManagerDidCloseUndoGroup, object: manager, queue: nil) { [weak self, weak manager] _ in
            MainActor.assumeIsolated {
                guard let manager, manager.groupingLevel == 0 else { return } // a step within the step closed
                if let waiting { NotificationCenter.default.removeObserver(waiting) }
                guard let self, !manager.isUndoing, !manager.isRedoing, self.drawing.strokes.count == asked else { return }
                self.put(swapped, inPlaceOf: drawn, manager: manager)
            }
        }
        return true
    }

    /// Sets the drawing, and registers the way back. Undoing registers the way forward again.
    private func put(_ new: PKDrawing, inPlaceOf old: PKDrawing, manager: UndoManager) {
        manager.registerUndo(withTarget: self) { [weak manager] canvas in
            if let manager { canvas.put(old, inPlaceOf: new, manager: manager) }
        }
        drawing = new
    }
}
#endif
