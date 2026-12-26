#if canImport(UIKit)
import PencilKit
import UIKit

/// What was done on one canvas and can be taken back. While the notebook is only read the steps
/// wait: the keyboard and the system's gesture find nothing to take back either.
///
/// PencilKit makes a step of its own of each stroke, and of each pass of its eraser. Such a step
/// knows the drawing it was made on, and does nothing once the app has set another, as it does for
/// a move, a clean figure, its own eraser, and ink that comes from another window. So every one of
/// them also gets the app's way back. That runs first, on whatever ink is there by then: it takes
/// off what came with the step and puts back what went. PencilKit's, after it, finds another drawing
/// and does nothing.
final class InkSteps: UndoManager {
    var rest = false
    override var canUndo: Bool { !rest && super.canUndo }
    override var canRedo: Bool { !rest && super.canRedo }
    override func undo() {
        let swaps = isSwapping
        isSwapping = false
        guard canUndo, isClear(or: { $0.undo() }) else { return }
        if !swaps { onUndo() }
        super.undo()
    }
    override func redo() { if canRedo, isClear(or: { $0.redo() }) { super.redo() } }

    /// Told before a step is taken back, and not when another only takes its place.
    var onUndo: () -> Void = {}
    private var isSwapping = false

    /// The canvas whose steps these are.
    weak var canvas: PKCanvasView?

    /// A step of PencilKit: what takes it back, once the canvas has told of the ink it changed.
    private final class Own { var back: (([PKStroke]) -> InkChange)? }
    /// The step whose ink is still to be told of, and the one that was the last thing to change the ink.
    private var open: Own?, newest: Own?
    /// When the strokes of a pen that are not in the drawing yet began: the one under the pencil,
    /// and those before it, which PencilKit may tell of only now or have given up.
    private var coming: [Date] = []
    /// The ink before a pass of another tool.
    private var before: PKDrawing?
    private var isDown = false, lands = false, liftedAt = Date.distantPast
    /// It is the pencil that is down, or was the last to lift, and no finger.
    var isPencil = false

    /// What the tool did is not in the drawing yet. It is there a moment after the lift, and what
    /// is not was given up, as the stroke that the first of two fingers that tap begins. Only a
    /// stroke of the pencil may take longer, and one whose touch was seen to lift much longer: it lands.
    private var isLanding: Bool {
        guard before != nil || !coming.isEmpty else { return false }
        return -liftedAt.timeIntervalSinceNow < (coming.isEmpty ? 0.1 : lands ? Self.longest : isPencil ? 0.5 : 0.1)
    }

    /// The first stroke after the app opens, and one in a long notebook, may take this long to land.
    static let longest: TimeInterval = 2

    /// A stroke is under the pencil, or on its way to the drawing: PencilKit loses it when the
    /// drawing is set now.
    var isBusy: Bool { isDown || isLanding }

    /// A step that is asked for under a stroke comes a moment after it: `again` asks for it once
    /// more, and the first to go is that stroke.
    private func isClear(or again: @escaping (InkSteps) -> Void) -> Bool {
        guard isBusy else { return true }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(15))
            // PencilKit's steps are of a view inside the canvas, and go with it.
            if let self, canvas != nil { again(self) }
        }
        return false
    }

    override func registerUndo(withTarget target: Any, selector: Selector, object: Any?) {
        super.registerUndo(withTarget: target, selector: selector, object: object)
        // Only what comes from inside the canvas: a text that is typed on the page has its steps here too.
        guard !isUndoing, !isRedoing, let canvas, (target as? UIView)?.isDescendant(of: canvas) == true else { return }
        let own = Own()
        open = own
        registerUndo(withTarget: self) { steps in
            guard let canvas = steps.canvas, let change = own.back?(canvas.drawing.strokes) else { return }
            canvas.change(change, undoManager: steps)
        }
    }

    /// The pencil came down with the canvas' tool, or a finger where fingers write. `byApp`: its stroke is
    /// the app's to write, and comes with a step of the app's.
    func began(pencil: Bool, byApp: Bool = false) {
        (isDown, isPencil) = (true, pencil)
        if byApp { return }
        guard canvas?.tool is PKInkingTool else { return (coming, before) = ([], canvas?.drawing) }
        // The one before it was begun before it lifted, and this one after.
        coming.append(max(Date().addingTimeInterval(-NotebookCanvasView.early), liftedAt))
    }

    /// `lands`: its touch was seen to lift. One that is still on the screen, or was taken away, may have been given up.
    func lifted(lands: Bool = false) { (isDown, self.lands, liftedAt) = (false, lands, Date()) }

    /// PencilKit was told to let go of the stroke: it is not on its way.
    func gaveUp() { (isDown, liftedAt) = (false, .distantPast) }

    /// The drawing changed. When PencilKit has just made a step, this is what the step did. A stroke
    /// is looked for only when it is taken back: reading the ink takes longer the more there is.
    /// `place`: where the pencil came down.
    func inkChanged(at place: CGPoint?) {
        let (own, was) = (open, before)
        (open, newest) = (nil, own)
        if own != nil || !isDown { before = nil }
        guard let own, let canvas else {
            // What is in the drawing is not on its way, also when it came without a step.
            if !coming.isEmpty, let last = canvas?.drawing.strokes.last?.path.creationDate { coming.removeAll { $0 < last } }
            return
        }
        if let was {
            let now = canvas.drawing, change = InkChange.between(now.strokes, was.strokes)
            // When a pen is down by now it is the stroke of the pen that came, unless something went.
            if coming.isEmpty || !change.put.isEmpty {
                own.back = { _ in change }
                if isDown, coming.isEmpty { before = now }
                return
            }
        }
        guard !coming.isEmpty else { return }
        // Those that began before the one that came and are not here were given up.
        let last = coming.count > 1 ? canvas.drawing.strokes.last?.path.creationDate : nil
        let at = last.flatMap { last in coming.lastIndex { $0 < last } } ?? 0
        let (begun, until) = (coming[at], Date())
        coming.removeFirst(at + 1)
        own.back = { Self.drawn(after: begun, until: until, at: place, in: $0) }
    }

    /// Another step is about to take the place of the one PencilKit has just made: that is
    /// PencilKit's to take back, which is as quick as making it was. It goes at once: whoever asks
    /// for this knows that no stroke is under way.
    func leaveNewestToPencilKit() {
        newest?.back = nil
        isSwapping = true
        gaveUp()
    }

    /// Takes off the last stroke begun in that time: what was drawn after it has gone before it.
    /// A copy that was made of it in another window has the same moment, and lies elsewhere; what
    /// an eraser left of it there begins where it began, and goes with it.
    private static func drawn(after begun: Date, until: Date, at place: CGPoint?, in strokes: [PKStroke]) -> InkChange {
        let drawn = strokes.indices.filter { strokes[$0].path.creationDate > begun && strokes[$0].path.creationDate <= until }
        guard let last = drawn.map({ strokes[$0].path.creationDate }).max() else { return InkChange() }
        func away(_ at: Int) -> CGFloat {
            guard let place, let first = strokes[at].path.first?.location.applying(strokes[at].transform) else { return 0 }
            return hypot(first.x - place.x, first.y - place.y)
        }
        let same = drawn.filter { strokes[$0].path.creationDate == last }, nearest = same.map(away).min()
        return InkChange(out: same.filter { away($0) == nearest }.map { ($0, strokes[$0]) })
    }
}
#endif
