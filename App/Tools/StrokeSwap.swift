#if canImport(UIKit)
import PencilKit
import UIKit

/// How the canvas puts the strokes of `StrokeProcessor` in the place of the stroke the student
/// drew.
///
/// A stroke the student asked to be made a line or a figure, by holding the pencil still at
/// its end, is never out of reach: one undo brings the stroke back exactly as it was drawn,
/// and a second removes it, as it would have without the swap. What writing with the pen does
/// to every stroke (it is steadied, or cut into dashes or dots, and a highlighter set to
/// straight lines draws one) is part of drawing it: one undo takes the stroke away.
///
/// PencilKit registers the drawing of a stroke with the canvas' undo manager as a step of its
/// own. A swap that is a step of its own is registered as the step after it: undone, it sets
/// the drawing back to the one that held the stroke as drawn (the very value, so the stroke is
/// the one PencilKit's own step knows), and redone, it sets the swapped one again. A swap that
/// is one step with the drawing takes PencilKit's step back first and then registers one step
/// from the drawing before the stroke to the swapped one. The canvas is set through `drawing`,
/// so its delegate hears of the swap as of any change, and the swap is saved as ink is.
extension PKCanvasView {
    /// The pencil has lifted from the stroke that is last in the drawing: whatever its tool's
    /// choices make of it is put in its place. Call it once for a stroke the pencil drew, and
    /// never for strokes that were put there by a swap, by undo, or from a file. False when the
    /// stroke stays as drawn.
    ///
    /// `rested` is how long the pencil stayed still at the stroke's end (`Rest`); `hold` is
    /// `ToolState.hold`; `pages` are the pages' frames in the canvas' space; `busy` says, when
    /// the swap had to wait, whether the pencil is writing again.
    @discardableResult
    func finishLastStroke(style: ToolStyle, rested: TimeInterval, hold: TimeInterval?, pages: [CGRect], undoManager manager: UndoManager? = nil,
                          unless busy: @escaping @MainActor () -> Bool = { false }) -> Bool {
        guard let stroke = drawing.strokes.last,
              let strokes = StrokeProcessor.process(stroke, style: style, rested: rested, hold: hold, zoom: zoomScale, pages: pages) else { return false }
        // Held, and made a line or a figure: the stroke as drawn stays one undo away.
        let held = hold.map { rested >= $0 } == true && StrokeProcessor.snapped(stroke, zoom: zoomScale, pages: pages) != nil
        return swapStroke(at: drawing.strokes.count - 1, for: strokes, joined: !held, undoManager: manager, unless: busy)
    }

    /// Puts `strokes` where the stroke at `index` is, as an undo step of its own; when
    /// `joined`, as one step with the drawing of that stroke, which must then be the last thing
    /// done on the canvas. False, and nothing changes, when there is no such stroke, nothing to
    /// put, no undo manager to bring the drawn stroke back with (`manager`, or else the
    /// canvas' own), or an undo or a redo under way.
    ///
    /// When it is called while the step that drew the stroke is still open (in the same turn
    /// of the run loop as the pencil's lift), the swap waits until that step has closed, so
    /// that the steps are the ones described above whenever it is called. If the drawing has
    /// changed by then, or `busy` says the pencil is writing again, the stroke stays as drawn:
    /// the drawing is never set under a stroke that is being written.
    @discardableResult
    func swapStroke(at index: Int, for strokes: [PKStroke], joined: Bool = false, undoManager manager: UndoManager? = nil,
                    unless busy: @escaping @MainActor () -> Bool = { false }) -> Bool {
        let drawn = drawing
        guard let manager = manager ?? undoManager, drawn.strokes.indices.contains(index), !strokes.isEmpty else { return false }
        // A stroke that undo or redo has just put back is not swapped again: it could never be reached.
        guard !manager.isUndoing, !manager.isRedoing else { return false }
        var swapped = drawn
        swapped.strokes.replaceSubrange(index...index, with: strokes)
        guard manager.groupingLevel > 0 else {
            if joined { join(swapped, drawn: drawn, without: index, manager: manager) } else { put(swapped, inPlaceOf: drawn, manager: manager) }
            return true
        }
        let asked = drawn.strokes.count
        nonisolated(unsafe) var waiting: (any NSObjectProtocol)?
        waiting = NotificationCenter.default.addObserver(forName: .NSUndoManagerDidCloseUndoGroup, object: manager, queue: nil) { [weak self, weak manager] _ in
            MainActor.assumeIsolated {
                guard let manager, manager.groupingLevel == 0 else { return } // a step within the step closed
                if let waiting { NotificationCenter.default.removeObserver(waiting) }
                guard let self, !manager.isUndoing, !manager.isRedoing, self.drawing.strokes.count == asked, !busy() else { return }
                if joined { self.join(swapped, drawn: drawn, without: index, manager: manager) } else { self.put(swapped, inPlaceOf: drawn, manager: manager) }
            }
        }
        return true
    }

    /// The swap as one step with the drawing of the stroke. The step on top of the undo
    /// manager is taken to be the one that drew it: it is taken back, and when that leaves
    /// the drawing as it was before the stroke, one step is registered from there to the
    /// swapped drawing. When it leaves anything else, the step was not the stroke's: it is put
    /// back, and the swap is a step of its own, as it is for a held stroke. Either way no
    /// stroke is lost and every step can be taken back.
    private func join(_ swapped: PKDrawing, drawn: PKDrawing, without index: Int, manager: UndoManager) {
        var strokes = drawn.strokes
        strokes.remove(at: index)
        let before = PKDrawing(strokes: strokes)
        let took = manager.canUndo
        if took { manager.undo() }
        if Self.same(drawing, before) {
            put(swapped, inPlaceOf: before, manager: manager)
            return
        }
        if took, manager.canRedo { manager.redo() }
        if Self.same(drawing, drawn) { put(swapped, inPlaceOf: drawn, manager: manager) }
    }

    /// Whether two drawings hold the same strokes in the same order, by what tells one stroke
    /// from another here: when it was drawn and how many points it has, and for the last one
    /// also where it lies.
    // ponytail: a stroke's bounds cost twenty microseconds each, so only the last one's are
    // read; this runs after every stroke of a pen that is steadied, over the whole notebook.
    private static func same(_ a: PKDrawing, _ b: PKDrawing) -> Bool {
        let (a, b) = (a.strokes, b.strokes)
        return a.count == b.count && a.last?.renderBounds == b.last?.renderBounds
            && zip(a, b).allSatisfy { $0.path.creationDate == $1.path.creationDate && $0.path.count == $1.path.count }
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
