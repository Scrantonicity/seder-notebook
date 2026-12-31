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
        /// PencilKit may still bring it until then.
        var until = Date.distantPast
        /// It went further than a tap.
        var isLine = false
        var copy: StrokeCopy?
        /// It is among these. One the app has no copy of is known by its time alone.
        func isIn(_ ink: [PKStroke]) -> Bool { copy?.isIn(ink) ?? ink.contains { $0.path.creationDate > begun } }
    }
    private var strokes: [Stroke] = []
    /// The one under the hand was begun then. Nil when there is none, or it is in the drawing.
    var under: Date?
    /// The app was told that it leaves while this stroke was under the hand.
    var isLeaving = false
    /// The copies that are in the drawing. PencilKit brings its strokes in their order, so once it brings a newer one these are done.
    private var kept: [StrokeCopy] = []
    /// The last stroke whose touch was taken away with nobody leaving, as by a palm, and when that was.
    private var taken: (copy: StrokeCopy, at: Date)?

    var isEmpty: Bool { strokes.isEmpty }
    /// PencilKit may still bring a stroke whose copy is in the drawing.
    var hasKept: Bool { !kept.isEmpty }
    private var isAwaited: Bool {
        let now = Date()
        return strokes.contains { now < $0.until }
    }
    /// There is a copy to put in the drawing once its stroke does not come.
    var waits: Bool { strokes.contains { $0.copy != nil } }
    /// One that lifted may still come, or its copy is to be put in its place.
    var isLanding: Bool { waits || isAwaited }
    /// It is time to: none of the strokes is waited for any longer.
    var isOverdue: Bool { waits && !isAwaited }
    /// Of the strokes that are not in the drawing, for the file.
    var copies: [StrokeCopy] { strokes.compactMap(\.copy) }
    /// A line that lifted is still to come.
    var isLineLanding: Bool {
        let now = Date()
        return strokes.contains { $0.isLine && now < $0.until }
    }
    /// The canvas goes from the screen, and the system took the touch away with it, a moment before the canvas is told: it was no palm.
    var justTaken: StrokeCopy? { taken.flatMap { -$0.at.timeIntervalSinceNow < 0.3 ? $0.copy : nil } }

    /// `lifted`: when the one before it did. That one was begun before then, and this one after.
    mutating func began(after lifted: Date) {
        let begun = max(Date().addingTimeInterval(-NotebookCanvasView.early), lifted)
        strokes.append(Stroke(begun: begun))
        (under, isLeaving, taken) = (begun, false, nil)
    }

    /// A stroke of the app's own began, or another tool: those that lifted before it are still to come.
    mutating func beganByApp() { (under, isLeaving, kept, taken) = (nil, false, [], nil) }

    /// `lift`: nil when the touch was not seen to lift. Then PencilKit mostly gave the stroke up, as the one that the first
    /// of two fingers that tap begins; only a stroke of the pencil may take longer. It stays when the app was leaving.
    /// `copy`: when it is PencilKit's to bring, and the app may put it there for it.
    mutating func lifted(_ lift: RestWatcher.Lift?, pencil: Bool, copy: StrokeCopy? = nil) {
        guard let begun = under else { return }
        under = nil
        guard let at = strokes.lastIndex(where: { $0.begun == begun }) else { return }
        // PencilKit puts a stroke in the drawing once it has rendered it, which was under 0.15 s when measured. The rest is
        // for a machine that is busy: what waits for the stroke stands still meanwhile.
        let wait: TimeInterval = switch lift {
        case .line: 5
        case .tap: 2
        case nil: pencil ? 0.5 : 0.1
        }
        strokes[at].until = Date().addingTimeInterval(wait)
        strokes[at].isLine = lift == .line
        if lift == nil, !isLeaving { taken = copy.map { ($0, Date()) } } else { strokes[at].copy = copy }
    }

    /// The copies go in the drawing, from the oldest, `last` after them; PencilKit's strokes are not waited for any longer.
    mutating func take(and last: StrokeCopy?) -> [StrokeCopy] {
        let all = copies + (last.map { [$0] } ?? [])
        guard !all.isEmpty else { return [] }
        (strokes, under, taken) = ([], nil, nil)
        kept += all
        return all
    }

    /// PencilKit put a stroke in the drawing whose copy is there already: where in `ink` it is, which may be under that copy,
    /// and when the copy was begun.
    mutating func cameAfterAll(in ink: @autoclosure () -> [PKStroke]) -> (at: Int, begun: Date)? {
        guard !kept.isEmpty else { return nil }
        let ink = ink()
        for i in kept.indices.reversed() {
            if let at = ink.lastIndex(where: kept[i].isSame) { return (at, kept.remove(at: i).begun) }
        }
        return nil
    }

    /// PencilKit put a stroke in the drawing, the last one of `ink`: when that one was begun. Those before it were given up,
    /// and of them only the ones the app has a copy of are still to go there. None when it was begun before all of these.
    mutating func landed(in ink: () -> [PKStroke]) -> Date? {
        guard !isEmpty else { return nil }
        let there = strokes.count > 1 || hasKept ? ink() : [], date = there.last?.path.creationDate ?? .distantPast
        // One whose copy is there may come so changed that the copy does not know it. It is none of these, which still come.
        guard let at = strokes.lastIndex(where: { $0.begun < date }) ?? (hasKept ? strokes.lastIndex { $0.isIn(there) } : 0) else { return nil }
        kept = []
        let begun = strokes[at].begun
        if under == begun { under = nil }
        strokes = strokes[..<at].filter { $0.copy?.isIn(there) == false } + strokes[(at + 1)...]
        return begun
    }

    /// PencilKit brings none of them any longer.
    mutating func giveUp() {
        for i in strokes.indices { strokes[i].until = .distantPast }
    }

    /// The drawing was set, or changed with no step of PencilKit's, and `ink` is in it now. What is not there comes from its copy.
    mutating func giveUp(in ink: [PKStroke]) {
        giveUp()
        came(in: ink)
    }

    /// Those that lifted and are in `ink` are not on their way any more.
    mutating func came(in ink: [PKStroke]) {
        let under = under
        strokes.removeAll { $0.begun != under && $0.isIn(ink) }
    }
}

/// A stroke of PencilKit's as the app saw it: the steps of its touch, and the pen. It is made into ink only when
/// PencilKit's own does not come.
struct StrokeCopy {
    let steps: [HeldFigure.Step], pen: Nib, begun: Date
    var strokes: [PKStroke] { HeldFigure.stroke(steps, tool: pen, begun: begun).map { pen.cut($0) } ?? [] }

    /// When it was made: at the lift, or before it. What PencilKit made later is another stroke.
    private let seen = Date()

    init(steps: [HeldFigure.Step], pen: Nib, begun: Date) { (self.steps, self.pen, self.begun) = (steps, pen, begun) }

    /// PencilKit's own stroke is among these.
    func isIn(_ ink: [PKStroke]) -> Bool { ink.contains(where: isSame) }

    /// This is PencilKit's own of the same touch, and not the copy itself: made while that touch was down, and it went the same
    /// way, from its first place to its last and no further. When in doubt it is another one, and both stay.
    func isSame(as stroke: PKStroke) -> Bool {
        let made = stroke.path.creationDate
        guard made > begun, made < seen, made.timeIntervalSince(begun) < 1 else { return false }
        let its = Way(stroke.path.map { $0.location.applying(stroke.transform) }), all = steps.map(\.place)
        // PencilKit may leave out where the touch lifted.
        return its.isWithin(Way(all)) || its.isWithin(Way(all.dropLast()))
    }

    /// Where a touch went, as far as two tellings of it agree.
    private struct Way {
        var first = CGPoint.zero, last = CGPoint.zero, box = CGRect.null, length: CGFloat = 0
        init(_ places: some Collection<CGPoint>) {
            guard let start = places.first else { return }
            (first, last) = (start, start)
            for place in places {
                length += hypot(place.x - last.x, place.y - last.y)
                box = box.union(CGRect(origin: place, size: .zero))
                last = place
            }
        }

        /// The two were at most half a point apart when measured.
        func isWithin(_ other: Way) -> Bool {
            guard !box.isNull, !other.box.isNull else { return false }
            let off = [first.x - other.first.x, first.y - other.first.y, last.x - other.last.x, last.y - other.last.y,
                       box.minX - other.box.minX, box.minY - other.box.minY, box.maxX - other.box.maxX, box.maxY - other.box.maxY]
            return off.allSatisfy { abs($0) < 4 } && length <= other.length * 1.1 + 4
        }
    }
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
        defer { isSwapping = false }
        guard canUndo, isSwapping || isClear(or: { $0.undo() }) else { return }
        if !isSwapping { onUndo() }
        repeat {
            isSpent = false
            super.undo()
        } while isSpent && canUndo
    }
    /// At once when only a copy is still to go in the drawing: that is a new step, and leaves nothing to put back.
    override func redo() { if canRedo, !isDown && coming.isOverdue || isClear(or: { $0.redo() }) { super.redo() } }

    /// The step that was just taken back had nothing left to take. One press takes the step before it, too.
    private var isSpent = false
    /// For the step that put `copy` in the drawing. When PencilKit brings the stroke all the same it has a newer step,
    /// which takes the copy.
    // ponytail: when no step is before this one the button is still on, for one press that does nothing.
    func mayBeSpent(_ copy: StrokeCopy) {
        registerUndo(withTarget: self) { steps in
            steps.isSpent = steps.canvas.map { Self.made(copy.begun, in: $0.drawing.strokes).isEmpty } ?? false
        }
    }

    /// Told before a step is taken back, and not when another only takes its place.
    var onUndo: () -> Void = {}
    /// The newest step is taken back for another to take its place.
    private(set) var isSwapping = false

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
        if coming.hasKept { open = nil }
        if !byApp, canvas?.tool is PKInkingTool { return coming.began(after: liftedAt) }
        coming.beganByApp()
        if !byApp { before = canvas?.drawing }
    }

    /// `lift` and `copy`: as `ComingInk` has them.
    func lifted(_ lift: RestWatcher.Lift? = nil, copy: StrokeCopy? = nil) {
        (isDown, liftedAt) = (false, Date())
        coming.lifted(lift, pencil: isPencil, copy: copy)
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
            if !coming.isEmpty { coming.giveUp(in: canvas?.drawing.strokes ?? []) }
            return
        }
        if let late = coming.cameAfterAll(in: canvas.drawing.strokes) {
            var strokes = canvas.drawing.strokes
            // While the next one is on its way both stay: setting the drawing now would lose that.
            let stays = isBusy, begun = stays ? strokes[late.at].path.creationDate : late.begun
            own.back = { Self.made(begun, in: $0) }
            guard !stays else { return coming.came(in: strokes) }
            strokes.remove(at: late.at)
            canvas.drawing = PKDrawing(strokes: strokes)
            return
        }
        if let was {
            let now = canvas.drawing, change = InkChange.between(now.strokes, was.strokes)
            if isDown, coming.under == nil { before = now } // the other tool goes on
            // When the stroke of a pen is still to come it is that one, unless something went.
            if coming.isEmpty || !change.put.isEmpty {
                own.back = { _ in change }
                return
            }
        }
        guard let begun = coming.landed(in: { canvas.drawing.strokes }) else {
            // This was the app putting its copy there after PencilKit had made the step: that one is still to tell of its ink.
            if coming.hasKept { open = own }
            return
        }
        let until = Date()
        own.back = { Self.drawn(after: begun, until: until, at: place, in: $0) }
    }

    /// Another step is about to take the place of the one PencilKit has just made: that is
    /// PencilKit's to take back, which is as quick as making it was. It goes at once: whoever asks
    /// for this knows that no stroke is under way.
    func leaveNewestToPencilKit() {
        newest?.back = nil
        isSwapping = canUndo
        gaveUp()
    }

    /// Takes off what was begun at that very moment: a stroke, or the dashes of one. A drawing gives a date back as it got it, and
    /// with any room around it this may be the line before, which was begun just before it lifted: the moment of a copy may be that lift.
    private static func made(_ begun: Date, in strokes: [PKStroke]) -> InkChange {
        InkChange(out: strokes.enumerated().filter { $1.path.creationDate == begun }.map { ($0, $1) })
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
