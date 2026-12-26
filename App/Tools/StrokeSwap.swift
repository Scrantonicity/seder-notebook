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
/// own. A swap that is a step of its own is registered as the step after it: undone, it puts
/// the stroke as drawn where the clean one is, and redone, the clean one again. A swap that is
/// one step with the drawing takes PencilKit's step back first and then registers one step
/// that puts the clean stroke in. A step holds the strokes it exchanges and their place, never
/// the rest of the drawing: what else is on the page when it is taken back stays there. It
/// does not keep the canvas alive either, and does nothing once the canvas is gone. The canvas
/// is set through `drawing`, so its delegate hears of the swap as of any change, and the swap
/// is saved as ink is.
extension PKCanvasView {
    /// The pencil has lifted from the stroke that is last in the drawing: whatever its tool's
    /// choices make of it is put in its place. Call it once for a stroke the pencil drew, and
    /// never for strokes that were put there by a swap, by undo, or from a file. False when the
    /// stroke stays as drawn.
    ///
    /// `rested` is how long the pencil stayed still at the stroke's end (`Rest`); `hold` is
    /// `ToolState.hold`; `drawn` as `own` in `swapStroke`; `pages` are the pages' frames in the canvas' space; `busy` says whether
    /// the pencil is writing again.
    @discardableResult
    func finishLastStroke(_ drawn: PKStroke? = nil, style: ToolStyle, rested: TimeInterval, hold: TimeInterval?, pages: [CGRect], undoManager manager: UndoManager? = nil,
                          unless busy: @escaping @MainActor () -> Bool = { false }) -> Bool {
        let strokes = drawing.strokes
        guard let stroke = drawn ?? strokes.last,
              let clean = StrokeProcessor.finish(stroke, style: style, rested: rested, hold: hold, zoom: zoomScale, pages: pages) else { return false }
        // Held, and made a line or a figure: the stroke as drawn stays one undo away.
        return swapStroke(at: strokes.count - 1, as: drawn, for: clean.strokes, joined: !clean.held, undoManager: manager, unless: busy)
    }

    /// Puts `strokes` where the stroke at `index` is, as an undo step of its own; when
    /// `joined`, as one step with the drawing of that stroke, which must then be the last thing
    /// done on the canvas. False, and nothing changes, when there is no such stroke, nothing to
    /// put, no undo manager to bring the drawn stroke back with (`manager`, or else the
    /// canvas' own), an undo or a redo under way, or a stroke under way (`busy`).
    ///
    /// When it is called while the step that drew the stroke is still open (in the same turn
    /// of the run loop as the pencil's lift), the swap waits until that step has closed, so
    /// that the steps are the ones described above whenever it is called. If the drawing has
    /// changed by then, or `busy` says the pencil is writing again, the stroke stays as drawn:
    /// the drawing is never set under a stroke that is being written.
    ///
    /// `own` is the stroke at `index` with the widths of its pen: that is the one that comes back.
    ///
    /// `more` is what is put on the page in the stroke's place and is no ink, in the same step;
    /// it registers its own way back. With it `strokes` may be empty.
    @discardableResult
    func swapStroke(at index: Int, as own: PKStroke? = nil, for strokes: [PKStroke], joined: Bool = false, undoManager manager: UndoManager? = nil,
                    unless busy: @escaping @MainActor () -> Bool = { false }, and more: (@MainActor () -> Void)? = nil) -> Bool {
        let before = drawing.strokes
        guard let manager = manager ?? undoManager, before.indices.contains(index), !strokes.isEmpty || more != nil, !busy() else { return false }
        // A stroke that undo or redo has just put back is not swapped again: it could never be reached.
        guard !manager.isUndoing, !manager.isRedoing else { return false }
        let (drawn, asked) = (own ?? before[index], before.count)
        guard manager.groupingLevel > 0 else {
            swap(strokes, for: drawn, at: index, joined: joined, manager: manager, and: more)
            return true
        }
        nonisolated(unsafe) var waiting: (any NSObjectProtocol)?
        waiting = NotificationCenter.default.addObserver(forName: .NSUndoManagerDidCloseUndoGroup, object: manager, queue: nil) { [weak self, weak manager] _ in
            MainActor.assumeIsolated {
                if let manager, manager.groupingLevel > 0 { return } // a step within the step closed
                if let waiting { NotificationCenter.default.removeObserver(waiting) }
                guard let self, let manager, !manager.isUndoing, !manager.isRedoing, self.drawing.strokes.count == asked, !busy() else { return }
                self.swap(strokes, for: drawn, at: index, joined: joined, manager: manager, and: more)
            }
        }
        return true
    }

    /// The swap itself. When `joined`, the step on top of the undo manager is taken to be the
    /// one that drew the stroke: it is taken back, and when that leaves the strokes as they
    /// were before it, one step is registered that puts the clean ones in. When it leaves
    /// anything else, the step was not the stroke's: it is put back, and the swap is a step of
    /// its own, as it is for a held stroke. Either way no stroke is lost and every step can be
    /// taken back. The step is closed at once: what is written in the same turn of the run loop
    /// is not taken back with it.
    private func swap(_ strokes: [PKStroke], for drawn: PKStroke, at index: Int, joined: Bool, manager: UndoManager, and more: (@MainActor () -> Void)?) {
        func put(for old: [PKStroke]) {
            manager.asOneStep {
                exchange(old, for: strokes, at: index, manager: manager)
                more?()
            }
        }
        if joined {
            var before = drawing.strokes
            before.remove(at: index)
            let took = manager.canUndo
            (manager as? InkSteps)?.leaveNewestToPencilKit()
            if took { manager.undo() }
            if Self.same(drawing.strokes, before) {
                return put(for: [])
            }
            if took, manager.canRedo { manager.redo() }
        }
        put(for: [drawn])
    }

    /// Puts `new` in for `drawn`, a stroke that became a figure before the pencil lifted and so
    /// never was in the drawing. The steps are those of a stroke that was drawn and then swapped:
    /// one undo brings the stroke as it was drawn, a second takes it away. `more` as in `swapStroke`.
    func add(_ drawn: PKStroke, as new: [PKStroke], undoManager manager: UndoManager?, and more: (@MainActor () -> Void)? = nil) {
        let at = drawing.strokes.count
        // Two steps, also within one turn of the run loop, where the manager makes one of both.
        func step(and more: (@MainActor () -> Void)? = nil, _ back: @escaping @MainActor (PKCanvasView, UndoManager) -> Void) {
            guard let manager else { return more?() ?? () }
            manager.asOneStep {
                manager.registerUndo(withTarget: manager) { [weak self] manager in
                    if let self { back(self, manager) }
                }
                more?()
            }
        }
        step { $0.exchange([drawn], for: [], at: at, manager: $1) }
        step(and: more) { $0.exchange(new, for: [drawn], at: at, manager: $1) }
        // The drawing is not set for nothing: the pencil may be on its way down again.
        if !new.isEmpty { drawing.append(PKDrawing(strokes: new)) }
    }

    /// Puts the strokes `new` where the strokes `old` are, from `index` on, and registers the
    /// way back: the same exchange the other way round, which registers the way forward again.
    /// Strokes that are not where the step left them are not touched, and nothing is
    /// registered; strokes that only have to be put in always are, at the end if their place
    /// is past it.
    func exchange(_ old: [PKStroke], for new: [PKStroke], at index: Int, manager: UndoManager) {
        var strokes = drawing.strokes
        func isHere(_ at: Int) -> Bool { at >= 0 && at + old.count <= strokes.count && Self.same(strokes[at..<(at + old.count)], old) }
        // Ink that was written in another place where the notebook is open may have moved them along.
        guard let start = old.isEmpty ? min(index, strokes.count) : isHere(index) ? index : strokes.indices.first(where: isHere) else { return }
        let end = start + old.count
        // The manager is its own target: a step whose target is the canvas is a dangling
        // pointer once the canvas is gone, and the manager is the window's, which outlives it.
        manager.registerUndo(withTarget: manager) { [weak self] manager in
            self?.exchange(new, for: old, at: start, manager: manager)
        }
        strokes.replaceSubrange(start..<end, with: new)
        drawing = PKDrawing(strokes: strokes)
    }

    /// Takes strokes out and puts others in, in one go and as one step back, with `more`, what
    /// changes on the page with it and is no ink. `whole` is the drawing the change is of, when what
    /// the canvas shows is not all of it. False, and nothing changes, when a stroke that has to go
    /// is not there.
    @discardableResult
    func change(_ change: InkChange, of whole: PKDrawing? = nil, undoManager manager: UndoManager?, and more: (@MainActor () -> Void)? = nil) -> Bool {
        let was = (whole ?? drawing).strokes, new = change.put.map(\.stroke), back: InkChange, make: () -> Void
        if whole == nil, change.out.isEmpty, change.put.allSatisfy({ $0.at >= was.count }) {
            // What only comes on top is added to the drawing: to make one anew of a long notebook's
            // strokes takes many times as long, and this is each lift of the pen.
            back = InkChange(out: new.enumerated().map { (was.count + $0, $1) })
            make = { self.drawing.append(PKDrawing(strokes: new)) }
        } else if let made = change.made(on: was) {
            back = made.back
            make = { self.drawing = PKDrawing(strokes: made.strokes) }
        } else { return false }
        func goOn() {
            if !change.isEmpty { make() }
            more?()
        }
        guard let manager else {
            goOn()
            return true
        }
        manager.asOneStep {
            if !change.isEmpty {
                manager.registerUndo(withTarget: manager) { [weak self] manager in self?.change(back, undoManager: manager) }
            }
            goOn()
        }
        return true
    }

    /// Whether these are the same strokes in the same order, by what tells one stroke from
    /// another here: when it was drawn and how many points it has.
    private static func same(_ a: some Collection<PKStroke>, _ b: some Collection<PKStroke>) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { InkChange.same($0, $1) }
    }
}
#endif
