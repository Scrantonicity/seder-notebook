#if canImport(UIKit)
import PencilKit
import UIKit

/// The strokes of a pen that are not in the drawing yet, from the oldest: the one under the pencil, and
/// those that lifted, which PencilKit may tell of only now or have given up. Setting the drawing while one
/// is on its way loses it.
///
/// PencilKit cannot be waited for for ever, and it lets go of a stroke when the drawing is set, or when the app or the
/// canvas goes with the hand still down. So each comes with the app's copy, which is put in the drawing in its place.
struct ComingInk {
    private struct Stroke {
        let begun: Date
        var until = Date.distantPast
        var copy: StrokeCopy?
        /// Its touch was taken away as the app was leaving. It stays only if the app does go out of sight.
        var isTaken = false
    }
    private var strokes: [Stroke] = []
    /// The one under the hand was begun then. Nil when there is none, or its copy is in the drawing.
    var under: Date?
    /// The app was told that it leaves while this stroke was under the hand.
    var isLeaving = false
    /// When the strokes were begun whose copies are in the drawing, since the last stroke began.
    private var kept: [Date] = []

    var isEmpty: Bool { strokes.isEmpty }
    /// One that lifted may still come, or its copy is to be put in its place.
    var isLanding: Bool {
        let now = Date()
        return strokes.contains { now < $0.until || $0.copy != nil && !$0.isTaken }
    }
    /// There is a copy to put in the drawing once its stroke does not come.
    var waits: Bool { strokes.contains { $0.copy != nil && !$0.isTaken } }
    /// It is time to: none of the strokes is waited for any longer.
    var isOverdue: Bool {
        let now = Date()
        return waits && strokes.allSatisfy { $0.until <= now }
    }
    /// Of the strokes that are not in the drawing, for the file.
    var copies: [StrokeCopy] { strokes.compactMap(\.copy) }
    /// A line that lifted is still to come, however long it takes.
    var isLineLanding: Bool { strokes.contains { $0.until == .distantFuture } }

    /// `lifted`: when the one before it did. That one was begun before then, and this one after.
    mutating func began(after lifted: Date) {
        beganByApp()
        let begun = max(Date().addingTimeInterval(-NotebookCanvasView.early), lifted)
        strokes.append(Stroke(begun: begun))
        under = begun
    }

    /// A stroke of the app's own began: what became of the one before is settled.
    mutating func beganByApp() {
        (under, kept) = (nil, [])
        forgetTaken()
    }

    /// The app has the screen again, or is only now told that it leaves: who wrote saw that stroke go.
    mutating func forgetTaken() {
        strokes.removeAll { $0.isTaken }
        isLeaving = false
    }

    /// `landsBy`: as `RestWatcher` tells it. One whose touch was not seen to lift was mostly given up, as the stroke that
    /// the first of two fingers that tap begins; only a stroke of the pencil may take longer.
    /// `copy`: when it is PencilKit's to bring, and the app may put it there for it.
    mutating func lifted(landsBy: Date?, pencil: Bool, copy: StrokeCopy? = nil) {
        defer { under = nil }
        guard !isEmpty else { return }
        let last = strokes.count - 1
        strokes[last].until = landsBy ?? Date().addingTimeInterval(pencil ? 0.5 : 0.1)
        (strokes[last].copy, strokes[last].isTaken) = (copy, copy != nil && landsBy == nil)
    }

    /// The copies go in the drawing, from the oldest, `last` after them; PencilKit's strokes are not waited for any longer.
    mutating func take(and last: StrokeCopy?, taken: Bool) -> [StrokeCopy] {
        let all = strokes.filter { taken || !$0.isTaken }.compactMap(\.copy) + (last.map { [$0] } ?? [])
        guard !all.isEmpty else { return [] }
        (strokes, under) = ([], nil)
        kept += all.map(\.begun)
        return all
    }

    /// PencilKit put a stroke in the drawing whose copy is there already: when that one was begun. `made`: when PencilKit
    /// says that it was made, which is a moment later.
    mutating func cameAfterAll(_ made: @autoclosure () -> Date?) -> Date? {
        guard !kept.isEmpty, let date = made(), let at = kept.lastIndex(where: { $0 < date && date.timeIntervalSince($0) < 1 }) else { return nil }
        return kept.remove(at: at)
    }

    /// A stroke is in the drawing; `last` is when the last one there was made. Those begun before it that are
    /// not there were given up. When the one that came was begun.
    mutating func landed(_ last: () -> Date?) -> Date? {
        guard !isEmpty else { return nil }
        let at = (strokes.count > 1 ? last() : nil).flatMap { last in strokes.lastIndex { $0.begun < last } } ?? 0
        defer { strokes.removeFirst(at + 1) }
        return strokes[at].begun
    }

    /// None of them is waited for any longer; `before`: and those begun before then have come.
    mutating func giveUp(before: Date = .distantPast) {
        strokes.removeAll { $0.begun < before }
        for i in strokes.indices { strokes[i].until = .distantPast }
    }
}

/// A stroke of PencilKit's as the app saw it: the steps of its touch, and the pen. It is made into ink only when
/// PencilKit's own does not come.
struct StrokeCopy {
    let steps: [HeldFigure.Step], pen: Nib, begun: Date
    var strokes: [PKStroke] { HeldFigure.stroke(steps, tool: pen, begun: begun).map { pen.cut($0) } ?? [] }
}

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
    var coming = ComingInk()
    /// The ink before a pass of another tool.
    private var before: PKDrawing?
    private var isDown = false, liftedAt = Date.distantPast
    /// It is the pencil that is down, or was the last to lift, and no finger.
    var isPencil = false

    /// What the tool did is not in the drawing yet: a stroke that is still to land, or what another tool
    /// did, which is there a moment after the lift.
    private var isLanding: Bool { coming.isLanding || before != nil && -liftedAt.timeIntervalSinceNow < 0.1 }

    /// A line that PencilKit wrote is not in the drawing yet.
    var isLineLanding: Bool { coming.isLineLanding }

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
        if byApp { return coming.beganByApp() }
        guard canvas?.tool is PKInkingTool else { return (coming, before) = (ComingInk(), canvas?.drawing) }
        coming.began(after: liftedAt)
    }

    /// `landsBy`: as `RestWatcher` tells it. `copy`: as `ComingInk` has it.
    func lifted(landsBy: Date? = nil, copy: StrokeCopy? = nil) {
        (isDown, liftedAt) = (false, Date())
        coming.lifted(landsBy: landsBy, pencil: isPencil, copy: copy)
    }

    /// PencilKit was told to let go of the stroke: it is not on its way.
    func gaveUp() {
        (isDown, liftedAt) = (false, .distantPast)
        coming.under = nil
        coming.giveUp()
    }

    /// The drawing changed. When PencilKit has just made a step, this is what the step did. A stroke
    /// is looked for only when it is taken back: reading the ink takes longer the more there is.
    /// `place`: where the pencil came down.
    func inkChanged(at place: CGPoint?) {
        let (own, was) = (open, before)
        (open, newest) = (nil, own)
        if own != nil || !isDown { before = nil }
        guard let own, let canvas else {
            // What is in the drawing is not on its way, also when it came without a step; and one that is, is lost by now.
            if !coming.isEmpty { coming.giveUp(before: canvas?.drawing.strokes.last?.path.creationDate ?? .distantPast) }
            return
        }
        if let begun = coming.cameAfterAll(canvas.drawing.strokes.last?.path.creationDate) {
            own.back = { Self.drawn(after: begun - 0.001, until: begun + 0.001, at: nil, in: $0) }
            canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes.dropLast())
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
        guard let begun = coming.landed({ canvas.drawing.strokes.last?.path.creationDate }) else { return }
        let until = Date()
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
