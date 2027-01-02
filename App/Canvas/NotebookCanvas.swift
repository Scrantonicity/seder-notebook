import PDFKit
import PencilKit
import SwiftUI

/// The whole notebook as one sheet to scroll: Apple's PencilKit canvas over the pages' paper.
/// It draws with the tool the app's bar has in hand (`ToolState`), or, when the student asked
/// for it in the settings, with Apple's own tray of tools.
struct NotebookCanvas: UIViewRepresentable {
    let store: NotebookStore
    let notebookID: UUID
    let tools: ToolState
    /// The notebook's live pages. The canvas reads them from the store; they are here so that
    /// a change to them is what makes SwiftUI call `updateUIView`.
    let pages: [Page]
    let handle: CanvasHandle
    /// The page it opens on; nil for the one the student left.
    var startAt: UUID?
    /// Where the student was looking when the app was closed. Nil opens the page as wide as the screen.
    var sight: Sight?
    /// Only the page: the pen tools are put away, as the bars around the canvas are.
    var focused = false
    /// One page on screen at a time, turned sideways, in the place of one long scroll.
    var onePage = false
    /// The light pages are shown on dark paper.
    var night = false
    /// No touch writes on the pages.
    var reading = false
    /// Where the box of tools floats over the canvas, nil when it is not shown.
    var bar: ToolBarDock?
    /// The keys at the page's top corners are on screen.
    var bars = false
    /// How high the bar of the search stands under those keys; 0 while it is closed.
    var searchHeight: CGFloat = 0
    /// The notebook's name at the head of its first page; nil where it is not shown there.
    var name: String?
    var onName: () -> Void = {}
    /// A tap with four fingers asks for the bars and the pen tools to go, or to come back.
    var onFocusTap: () -> Void = {}
    /// A key asks for night, or for day.
    var onNight: () -> Void = {}
    /// The pencil asked for the choices of the tool in hand; true when the bar opened them.
    var onPencilOptions: () -> Bool = { false }
    /// Where the student looks, told when they go away; nil while the notebook lies as it opened.
    var onSight: (Sight?) -> Void = { _ in }
    let onCurrentPageChange: (UUID) -> Void

    func makeUIView(context: Context) -> NotebookCanvasView {
        let view = NotebookCanvasView(store: store, notebookID: notebookID, startAt: startAt, sight: sight, night: night)
        handle.view = view
        view.handle = handle
        view.tools = tools
        updateUIView(view, context: context)
        // The canvas tells only of a change, and the page it opened on is one too for the screen
        // around it. Not from here: the listener changes SwiftUI state.
        Task { if let page = view.currentPage { onCurrentPageChange(page) } }
        return view
    }

    func updateUIView(_ view: NotebookCanvasView, context: Context) {
        view.onCurrentPageChange = onCurrentPageChange
        view.onSight = onSight
        view.onFocusTap = onFocusTap
        view.onNight = onNight
        view.night = night
        view.isReading = reading
        view.onPencilOptions = onPencilOptions
        view.toolsAway = focused
        view.onePage = onePage
        view.bar = bar
        view.bars = bars
        view.searchHeight = searchHeight
        view.onName = onName
        view.name = name
        view.reload()
    }

    static func dismantleUIView(_ view: NotebookCanvasView, coordinator: ()) {
        view.close()
    }
}

/// When ink that changed is written. A pause in the writing is the moment for it, so a change
/// waits `pause` for the next one. Someone who writes without a pause would then have nothing
/// on disk, so no change waits more than `longest` from the first one not yet written.
enum SaveTiming {
    static let pause: Duration = .milliseconds(400)
    static let longest: Duration = .milliseconds(600)

    /// How long the save waits from now, when the oldest unwritten change was made `waited` ago.
    static func wait(alreadyWaited waited: Duration) -> Duration {
        max(.zero, min(pause, longest - waited))
    }
}

/// How the screen around the canvas reaches it: `flush()` before a store call that reads ink
/// from disk or changes the pages, `scroll(to:animated:)` for a jump, `undo()` and `redo()`.
/// And what the canvas tells the bar of tools: whether there is something to take back or to
/// put back, and whether the ruler lies on the page.
@Observable
final class CanvasHandle {
    @ObservationIgnored weak var view: NotebookCanvasView?
    fileprivate(set) var canUndo = false
    fileprivate(set) var canRedo = false
    fileprivate(set) var rulerOn = false
    /// A finger, or a stylus that is one to the iPad, was drawn over the page with a pen in hand.
    var asksWhatWrites = false
    /// The text, the pictures and the notes on the pages.
    @ObservationIgnored let objects = PageObjects()
    /// The strip at the bottom that shows part of the page enlarged, to write in.
    let writing = WritingWindow()
    /// What the screen says of a board: that its writing is out of sight.
    let board = BoardSight()
    /// Measuring to scale.
    let measures = Measures()
    /// How much larger than the paper itself the page is shown. Told when the pinch ends.
    fileprivate(set) var zoom: CGFloat = 1
    /// Closes what the bar of tools has open over the page; nil when nothing is.
    @ObservationIgnored var closePanel: (() -> Void)?
}

/// Watches the touches on the canvas and never takes one from it: all it keeps is how long
/// the touch that wrote had been resting when it lifted (`RestWatch`).
final class RestWatcher: UIGestureRecognizer {
    private var watch = RestWatch<ObjectIdentifier>()
    /// Told of each step of a touch. It is the canvas' touch: nothing here takes it.
    var onMove: (UITouch, UIEvent) -> Void = { _, _ in }
    /// Told when there is more to know of the touch that writes: `steps`, and where it lifted.
    var onSteps: () -> Void = {}
    /// Told when the touch that wrote was taken away, before `onLift`.
    var onCancel: () -> Void = {}
    /// Told when the touch that wrote is gone, however it went.
    var onLift: () -> Void = {}
    /// Told each time a touch comes down.
    var onDown: () -> Void = {}
    /// Told of a pencil that comes down to write, once its first step is known.
    var onPen: (UITouch) -> Void = { _ in }
    /// Told of the first pencil that comes down.
    var onPencil: (() -> Void)?
    /// The canvas is in the middle of a stroke, as PencilKit tells it.
    var isStroking: () -> Bool = { false }

    /// What is known of one touch that writes.
    private struct Trace {
        var steps: [HeldFigure.Step] = []
        var ahead: [HeldFigure.Step] = []
        var isPencil = false
        /// The steps whose force the pencil has yet to tell for certain.
        var guessed: [NSNumber: Int] = [:]
        /// How long it had rested when it lifted, once another touch writes.
        var rested: TimeInterval?
        /// PencilKit told of its stroke.
        var isTold = false
        /// PencilKit was switched off under it, so it lets go of the stroke: nothing comes of it.
        var isLetGo = false
        /// PencilKit's own gesture came to its end with it.
        var isDrawn = false
        /// Another finger came down beside this one: the two may scroll the page, and then nothing comes of the stroke.
        var isJoined = false
        /// It came down at the very edge of the screen, where the system's own swipes begin.
        var isFromEdge = false
        weak var touch: UITouch?
        /// From which step on no force is known for certain. Nil when the last one's is.
        var unknown: Int? {
            let waiting = Set(guessed.values)
            guard var i = steps.indices.last, waiting.contains(i) else { return nil }
            while i > 0, waiting.contains(i - 1) { i -= 1 }
            return i
        }
        /// Its force changed along the way.
        var presses: Bool { steps.contains { abs($0.force - steps[0].force) > 0.005 } }
    }

    /// PencilKit tells that a stroke ended, or began, a moment after the touch did: a fast hand has
    /// the pencil down again by then. Until the canvas is told of the next stroke, `now` stays the
    /// one it is in the middle of, and `next` gathers the touch that came after it.
    private var now = Trace(), next: Trace?

    /// Where the touch of the stroke has been since it came down.
    var steps: [HeldFigure.Step] { now.steps }
    /// Where it lifted, once it did.
    var ahead: [HeldFigure.Step] { now.ahead }

    /// What the app's pen writes of the touch: up to where the pencil is; once it lifted, all of the stroke.
    var written: [HeldFigure.Step] {
        let all = steps + (pencilDown ? [] : ahead)
        return Array(all.prefix(PenPressure.written(all.map { $0.mark }, lifted: !pencilDown && !ahead.isEmpty, zoom: zoom)))
    }

    private var zoom: CGFloat { (view as? UIScrollView)?.zoomScale ?? 1 }

    /// The touch of the stroke, or of the last one, is the pencil's.
    var isPencil: Bool { now.isPencil }
    /// The touch of the stroke was seen, and lifted by itself, with PencilKit there to the end.
    private var isLifted: Bool { !now.steps.isEmpty && !now.isLetGo && [nil, .ended].contains(now.touch?.phase) }

    /// How the stroke that just ended lifted: a line, or what may have been a tap, or the first finger of a scroll.
    enum Lift { case line, tap }
    /// Nil when the touch is still on the screen, or was taken away, or PencilKit from it.
    var lift: Lift? {
        guard isLifted, let first = now.steps.first?.place else { return nil }
        return !now.isJoined && now.steps.contains { hypot($0.place.x - first.x, $0.place.y - first.y) * zoom > Self.tap } ? .line : .tap
    }
    /// PencilKit was to make ink of the stroke that just ended: it said so, or the touch was taken from it while it wrote.
    var isInk: Bool { lift == nil ? (view as? PKCanvasView)?.drawingGestureRecognizer.isEnabled == true : isDrawn }
    var isFromEdge: Bool { now.isFromEdge }

    /// The stroke as the app saw it, with the pen it was written with, for when PencilKit does not bring its own. Not of
    /// a finger that another one joined, nor once PencilKit was switched off under it: there it lets go of what is no writing.
    func seen(by pen: Nib, begun: Date) -> StrokeCopy? {
        now.steps.isEmpty || now.isLetGo || now.isJoined ? nil : StrokeCopy(steps: now.steps + now.ahead, pen: pen, begun: begun)
    }

    /// PencilKit's gesture ended with a stroke, which it tells before the canvas tells that the tool did. One that failed tells
    /// nothing: the touch was a tap on a picture or a link, and no ink comes of it.
    func drew() { now.isDrawn = true }
    var isDrawn: Bool { now.isDrawn }

    @objc private func pencilKitDrew(_ gesture: UIGestureRecognizer) { if gesture.state == .ended { drew() } }

    /// Watches this canvas.
    func follow(_ canvas: PKCanvasView) {
        canvas.addGestureRecognizer(self)
        canvas.drawingGestureRecognizer.addTarget(self, action: #selector(pencilKitDrew))
    }

    /// A touch that goes no further than this, in points of the screen, may be a tap.
    private static let tap: CGFloat = 10

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false // else a palm that rests first hides the pencil
    }

    var pencilDown: Bool { watch.pencilDown }

    var restedAtLift: TimeInterval { now.rested ?? watch.restedAtLift(now: ProcessInfo.processInfo.systemUptime) }

    /// The canvas tells that a stroke began: from here on `steps` are those of its touch.
    func strokeBegan() {
        watch.strokeBegan()
        // One that was told of and is gone is the stroke before: the touch of this one is still to be seen.
        if let next { now = next } else if now.isTold, !watch.isDown { now = Trace() }
        next = nil
        now.isTold = !now.steps.isEmpty
    }

    /// Changes what is known of the touch that writes.
    private func change(_ change: (inout Trace) -> Void) {
        if next != nil { change(&next!) } else { change(&now) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // In the screen's points: the window's.
        if let pencilCame = onPencil, touches.contains(where: { $0.type == .pencil }) {
            onPencil = nil
            pencilCame()
        }
        for touch in touches {
            let rested = restedAtLift
            watch.began(ObjectIdentifier(touch), pencil: touch.type == .pencil, at: touch.location(in: nil), time: touch.timestamp)
            if watch.isWriting(ObjectIdentifier(touch)) {
                let came = Trace(isPencil: touch.type == .pencil, isFromEdge: isAtEdge(touch), touch: touch), stroking = isStroking()
                if stroking, now.isTold {
                    if next == nil { now.rested = rested }
                    next = came
                } else {
                    (now, next) = (came, nil)
                    now.isTold = stroking
                }
                add([touch])
            }
        }
        if !watch.pencilDown, touches.contains(where: { !watch.isWriting(ObjectIdentifier($0)) }) { change { $0.isJoined = true } }
        onDown()
        if let pen = touches.first(where: { $0.type == .pencil && watch.isWriting(ObjectIdentifier($0)) }) { onPen(pen) }
    }

    private func isAtEdge(_ touch: UITouch) -> Bool {
        guard let window = view?.window else { return false }
        let screen = window.screen
        return !screen.bounds.insetBy(dx: 16, dy: 16).contains(window.convert(touch.location(in: nil), to: screen.coordinateSpace))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            watch.moved(ObjectIdentifier(touch), to: touch.location(in: nil), time: touch.timestamp)
            let writes = watch.isWriting(ObjectIdentifier(touch))
            // Not where the system expects it next: at the end of a letter that is ink which is taken back.
            if writes { add(event.coalescedTouches(for: touch) ?? [touch]) }
            onMove(touch, event)
            if writes { onSteps() }
        }
    }

    private func add(_ touches: [UITouch]) {
        for touch in touches {
            let step = step(touch), index = touch.estimatedPropertiesExpectingUpdates.contains(.force) ? touch.estimationUpdateIndex : nil
            change {
                if let index { $0.guessed[index] = $0.steps.count }
                $0.steps.append(step)
            }
        }
        seePencilKit()
    }

    private func seePencilKit() {
        if (view as? PKCanvasView)?.drawingGestureRecognizer.isEnabled == false { change { $0.isLetGo = true } }
    }

    /// The pencil tells its force a moment after its place.
    override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
        super.touchesEstimatedPropertiesUpdated(touches)
        var changed = false
        for touch in touches {
            guard let index = touch.estimationUpdateIndex else { continue }
            change {
                guard let at = $0.guessed[index] else { return }
                if !touch.estimatedPropertiesExpectingUpdates.contains(.force) { $0.guessed[index] = nil }
                changed = changed || $0.steps[at].force != touch.force
                $0.steps[at].force = touch.force
            }
        }
        if changed { onSteps() }
    }

    /// Where a touch is on the page, whatever the page is shown at.
    private func step(_ touch: UITouch) -> HeldFigure.Step {
        let at = touch.preciseLocation(in: view)
        return HeldFigure.Step(place: CGPoint(x: at.x / zoom, y: at.y / zoom), time: touch.timestamp, force: touch.type == .pencil ? touch.force : 1,
                               azimuth: touch.azimuthAngle(in: view), altitude: touch.type == .pencil ? touch.altitudeAngle : .pi / 2)
    }

    // Also when it was switched off under a touch.
    override func reset() {
        super.reset()
        onLift()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first(where: { watch.isWriting(ObjectIdentifier($0)) }) {
            // What it told since the last frame comes with its end.
            if let told = event.coalescedTouches(for: touch), told.count > 1 { add(told.dropLast()) }
            var end = step(touch)
            change {
                if let unknown = $0.unknown {
                    for (i, force) in PenPressure.eased($0.steps.map { $0.mark }, unknown: unknown, end: end.time).enumerated() { $0.steps[i].force = force }
                }
                // A pencil that is gone presses nothing; one that never told its force says nothing now.
                end.force = $0.presses ? 0 : $0.steps.last?.force ?? end.force
                $0.ahead = [end]
            }
            seePencilKit()
        }
        lift(touches, event)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if touches.contains(where: { watch.isWriting(ObjectIdentifier($0)) }) {
            change { $0.ahead = [] }
            if next == nil { onCancel() } // else the stroke under way is the one before it, which lifted
        }
        lift(touches, event)
    }

    private func lift(_ touches: Set<UITouch>, _ event: UIEvent) {
        for touch in touches {
            let wrote = watch.isWriting(ObjectIdentifier(touch))
            watch.lifted(ObjectIdentifier(touch), time: touch.timestamp)
            if wrote { onLift() }
        }
        // Done only when no touch is left: a hand may rest on the screen through many strokes,
        // and each of them is to be watched.
        let left = event.allTouches?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        if !left { state = .failed }
    }

    // It only watches: it stops no other recogniser, and none stops it.
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

/// A canvas whose ink always has the look the canvas has. PencilKit draws the ink in squares, and
/// one that is on its way when the look turns stays as it was, for good: black on dark paper, or white
/// on light paper. Setting the drawing again does not help, and turning the look there and back is two
/// such turns. So the look of the ink turns once, when all of it is drawn.
class InkCanvas: PKCanvasView {
    /// The look it was given.
    private var look = UIUserInterfaceStyle.unspecified
    /// Ink may be on its way to the screen.
    private var draws = true
    /// By then all is drawn, told or not.
    private var due = Date.distantPast
    private var wait: Task<Void, Never>?

    /// The ink does not have that look yet.
    var turned: Bool { super.overrideUserInterfaceStyle != look }

    override var overrideUserInterfaceStyle: UIUserInterfaceStyle {
        get { look }
        set {
            guard newValue != look else { return }
            look = newValue
            // The first look is given before there is ink.
            guard super.overrideUserInterfaceStyle != .unspecified else { return super.overrideUserInterfaceStyle = newValue }
            // On its way to the background the app is turned dark and light, for pictures of it.
            guard UIApplication.shared.applicationState != .background else {
                NotificationCenter.default.removeObserver(self, name: UIApplication.willEnterForegroundNotification, object: nil)
                return NotificationCenter.default.addObserver(self, selector: #selector(turn), name: UIApplication.willEnterForegroundNotification, object: nil)
            }
            guard draws else { return turn() }
            // A canvas with nothing to draw may never tell.
            if drawing.strokes.isEmpty { due = min(due, Date(timeIntervalSinceNow: 0.1)) }
            turnWhenDue()
        }
    }

    override var drawing: PKDrawing {
        // ponytail: one that was given the ink it had may never tell either, so it is not waited for for ever.
        // A page that takes longer to draw may keep a square of the old look.
        didSet { (draws, due) = (true, Date(timeIntervalSinceNow: 4)) }
    }

    /// All the ink is drawn. True when it turns now.
    /// `writing`: a stroke is under way, so it does not turn yet.
    @discardableResult func rendered(writing: Bool = false) -> Bool {
        draws = false
        guard turned, !writing else { return false }
        turn()
        return true
    }

    @objc private func turn() {
        guard turned else { return }
        super.overrideUserInterfaceStyle = look
        // Of ink that turned PencilKit does not tell when it is drawn.
        (draws, due) = (true, Date(timeIntervalSinceNow: 1))
        turnWhenDue()
    }

    private func turnWhenDue() {
        wait?.cancel()
        wait = Task { [weak self] in
            while let left = self?.due.timeIntervalSinceNow, left > 0 { // ink that comes meanwhile is waited for too
                guard (try? await Task.sleep(for: .seconds(left))) != nil else { return }
            }
            if !Task.isCancelled { self?.rendered() }
        }
    }
}

/// The canvas of the pages. It holds the keys of the page without typing, and when a menu opens over a
/// first responder that names no input view the system brings its keyboard up: over the menu, and long to load.
final class PageCanvas: InkCanvas {
    private let noKeyboard = UIView()

    /// For what is in it too, such as what PencilKit chose: the input view is looked for up the chain.
    /// Nothing in the canvas is typed in; a text on the page lies beside it, in `ElementLayer`.
    override var inputView: UIView? { noKeyboard }
}

/// Owns the one canvas of a notebook, the pages behind it and the save cycle.
/// In the canvas the pages are stacked in one space (`NotebookLayout`); on disk each page
/// keeps its own ink (`StrokeSplitter`, `InkLedger`).
/// ponytail: opening reads the ink of every page, a file each, on the main thread; if a long
/// notebook is slow to open, read the pages around `lastPage` first and the rest after.
final class NotebookCanvasView: UIView, PKCanvasViewDelegate, UIPencilInteractionDelegate {
    /// Called with the page the student is on, each time it changes.
    var onCurrentPageChange: ((UUID) -> Void)?
    var onSight: ((Sight?) -> Void)?
    /// Called when four fingers tap the page.
    var onFocusTap: (() -> Void)?
    /// Called when a key asks for night, or for day.
    var onNight: (() -> Void)?
    /// The light pages are shown on dark paper, from the next `reload()`. Only shown: the store has them as they are.
    var night: Bool {
        didSet { things.isNight = night }
    }
    /// What shows this notebook on an outside screen. Nil while nobody watches.
    weak var audience: AudienceView? {
        didSet { drawing.onLight = audience == nil ? nil : { [weak self] in self?.audience?.shine($0) } }
    }
    /// The notebook is only read: every touch scrolls, whatever tool is in hand, and there is
    /// nothing to take back until it is written in again.
    var isReading = false {
        didSet {
            guard isReading != oldValue else { return }
            (things.isReading, steps.rest) = (isReading, isReading)
            if isReading { closeArc() }
            followTools()
            reportHistory()
        }
    }
    /// Only the page: the pen tools stay away until this is false again.
    var toolsAway = false {
        didSet { if toolsAway != oldValue { showTools() } }
    }
    /// Where the app's bar of tools floats over the canvas; nil when there is none. The canvas
    /// keeps room for it, so that the page can be scrolled clear of the bar.
    var bar: ToolBarDock? {
        didSet { if bar != oldValue { setNeedsLayout() } }
    }
    /// Whether the keys at the page's top corners are there. The first page starts under them.
    var bars = false {
        didSet { if bars != oldValue { setNeedsLayout() } }
    }
    /// How high the bar of the search stands under them. The first page starts under it too, and goes back up when it closes.
    var searchHeight: CGFloat = 0 {
        didSet { if searchHeight != oldValue { setNeedsLayout() } }
    }
    /// What the search takes of the page's top, with the gap under it.
    private var searchRoom: CGFloat { searchHeight > 0 ? searchHeight + Space.s2 : 0 }
    /// The notebook's name at the head of the first page, when it stands there.
    var name: String? {
        didSet {
            guard name != oldValue else { return }
            if let name {
                if title == nil {
                    let title = PageName { [weak self] in self?.onName() }
                    insertSubview(title, aboveSubview: canvas)
                    self.title = title
                }
                title?.name = name
            } else {
                title?.removeFromSuperview()
                title = nil
            }
            setNeedsLayout()
        }
    }
    var onName: () -> Void = {}
    private(set) var title: PageName?
    /// The tools of the app's bar. The canvas draws with the one in hand, as it is set.
    var tools: ToolState? {
        didSet {
            guard tools !== oldValue else { return }
            followTools()
            tellPaper()
        }
    }
    /// Where the bar reads whether there is something to take back.
    weak var handle: CanvasHandle? {
        didSet {
            things.objects = handle?.objects
            handle?.measures.follow(things, drawing)
            reportHistory()
        }
    }
    /// The pencil asked for the choices of the tool in hand: the bar opens them, and says
    /// whether it could (in focus there is no bar).
    var onPencilOptions: (() -> Bool)?
    /// Where strokes are taken back and put back: this canvas' own steps. A value, so that a
    /// test can give one.
    var history: @MainActor (PKCanvasView) -> UndoManager? = { $0.undoManager }
    /// Two notebooks may lie side by side in one window, so the window's manager will not do:
    /// undo in one of them would take back what was written in the other.
    private let steps = InkSteps()
    override var undoManager: UndoManager? { steps }
    /// How long the pencil had rested at the end of the stroke it lifted from.
    lazy var restedAtLift: @MainActor () -> TimeInterval = { [rest] in rest.restedAtLift }

    /// Lies over the ink while a recording is open in the player, and moves with it. Nil at any other time.
    var veil: InkVeil? {
        didSet {
            guard veil !== oldValue else { return }
            oldValue?.removeFromSuperview()
            if let veil {
                insertSubview(veil, belowSubview: zoomPill) // over the texts and pictures too: they wait for their moment as ink does
                veil.handIsBusy = { [weak things] in things.map { $0.doing != .nothing || $0.objects?.mode != .ink || $0.windowIsOpen() } ?? false }
            }
            syncUnderlay()
        }
    }

    private let store: NotebookStore
    private let notebookID: UUID
    /// Where the student's choices of the "pen and finger" sheet are kept.
    private let settings: UserDefaults
    let canvas: PKCanvasView = PageCanvas()
    private let underlay = PageUnderlay()
    /// What lies on the pages with the ink, over the canvas while a hand works on it.
    let things: ElementLayer
    /// The tools that draw without ink: figures, tape and the laser.
    let drawing: PageDrawing
    /// The eraser of whole strokes is on the page: it takes figures and tape as well.
    private var erasing = false
    /// The canvas' own eraser is on the page.
    private var rubbing = false
    /// How a finger scrolls the canvas, while the hand has it otherwise.
    private var scrolling: (touches: [NSNumber], fingers: Int)?
    /// What a search found, marked over the paper and under the ink.
    private lazy var marks = FindMarks(in: underlay)
    private let rest = RestWatcher(target: nil, action: nil)
    /// The figure the stroke in hand became, while the pencil is still down.
    let held: HeldFigure
    /// The pen's line under the pencil, as wide as the hand presses.
    let line = PressureLine()
    /// Shows it a frame sooner, where the settings of a trial build ask for that.
    let quick = QuickInk()
    /// The stroke under way is the app's own: PencilKit knows nothing of it (`takePencil`).
    private(set) var ours = false
    /// Its pen; nil once the stroke became something else.
    private var press: Nib?
    /// Its touch was taken away, by a call or by the palm.
    private var cut = false
    /// The pencil came down on a strip that covers something: a tap opens it, and a line is written.
    private var waits = false
    /// What moves the page, switched off while the app writes.
    private var heldGestures: [UIGestureRecognizer] = []
    /// The pen of a stroke that PencilKit writes wider than the student asked for.
    private var fine: Nib?
    let lasso: LassoLayer
    let eraser: EraserLayer
    let hover: HoverLayer
    let wordMarks: TextMarks
    /// Words of a file that a finger rests on.
    let words: WordPick
    let ruler: RulerLayer
    /// Hears the pencil's double tap and squeeze while the tools are the app's own.
    private let pencil = UIPencilInteraction()
    /// Apple's tray of tools: made only when the student asks for it in the settings.
    private var toolPicker: PKToolPicker?
    /// True while Apple's tray sets the canvas' tool, and the app's bar is not shown.
    private(set) var systemTools = false
    /// Counts the times the canvas started to follow the tools: only the last one goes on.
    private var following = 0
    /// True while a stroke of a pen is under way, or waits to be finished.
    private var penStroke = false
    /// The tool a squeeze of the pencil took, the one before it, and since when.
    private var lent: (took: ToolKind, was: ToolKind, since: TimeInterval)?
    /// The choices of the pen the stroke under way is drawn with. The stroke was begun after
    /// `strokeSince`: one that says it is older is another stroke. Before any was begun, all are.
    private var strokeStyle = ToolStyle()
    private var strokeSince = Date.distantFuture
    /// Waits for a pen that rests where it came down; and whether it filled a place, until it lifts.
    private var filling: Task<Void, Never>?
    private var filled = false
    /// The pencil lifted from it, and when; and the drawing changed since it began.
    private var lifted = false
    private var liftedAt = Date.distantPast
    private var added = false
    /// True from the pencil coming down with any tool until it lifts.
    private var penDown = false
    private let zoomPill = UILabel()
    /// The page going on under a mark that is held at the edge of the screen.
    private var edgeScroll: Task<Void, Never>?
    /// One page on screen at a time: the canvas holds that page alone.
    var onePage = false {
        didSet { if onePage != oldValue { applyInputSettings() } }
    }
    /// Follows the links of a diary's pages.
    private(set) lazy var links = PageLinks(on: canvas, things: things, store: store, notebookID: notebookID) { [weak self] in
        self?.scroll(to: $0, animated: false)
    }
    private lazy var turning = PageTurn(on: self, canvas: canvas)
    /// The notebook's live pages, and those of them the canvas holds.
    private var live: [Page] = []
    private var pages: [Page] = []
    /// True while the drawing on the canvas is that of one page alone.
    private var holdsOne = false
    private var ledger = InkLedger(layout: NotebookLayout(pages: []))
    private(set) var current: UUID?
    /// The page to show once the view has a size.
    private var openAt: UUID?
    /// The page the notebook opened on, until the student scrolls or writes: while the screen
    /// around the canvas is still settling, that page stays where it was put.
    private var opened: UUID?
    /// Where the student was looking before the app was closed, until the view has a size.
    private var openOn: Sight?
    /// Where the student put the page last, and what each size of the screen showed of it since.
    /// The screen passes through sizes when it is turned, and when the system takes pictures of
    /// an app that goes away; one that comes back shows exactly what it did.
    private var put: Put?
    private struct Put {
        var sight: Sight
        var seen: [(size: CGSize, sight: Sight)]
        /// The notebook opened there, and the screen is still finding its size.
        var opens = false
        /// How the last layout left the canvas. Anywhere else, the student went on since.
        var origin = CGPoint.zero, offset = CGPoint.zero, zoom: CGFloat = 0
    }
    private var fitScale: CGFloat = 0
    /// True while a change of width sets the zoom and then the scroll offset: the positions
    /// in between are not where the student is.
    private var settling = false
    private var dirty = false
    /// How many times the ink changed, and true while a save compares it away from the main thread.
    private var inkChanges = 0, comparing = false
    /// An empty page at the end is on its way.
    private var goingOn = false
    private var closed = false
    /// The pages changed under a stroke of the app's own, and are laid out when it lifts.
    private var waitsToReload = false
    /// The save that waits for a pause in the writing, when there is one.
    private(set) var saveTask: Task<Void, Never>?
    /// When that save's wait is over. Nil when no save waits.
    private var saveDue: ContinuousClock.Instant?
    /// How the canvas waits before it saves, and what time it is. Values, so that a test can
    /// let the time pass without waiting for it; the app leaves them as they are.
    var wait: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var now: @MainActor () -> ContinuousClock.Instant = { .now }
    /// How a long notebook's ink is compared: a value too, so that a test can do things meanwhile.
    var compare: @MainActor (InkLedger, PKDrawing) async -> InkLedger.Found = { await $0.found(in: $1) }
    /// When the oldest change that has not been handed to the store was made.
    private var unsavedSince: ContinuousClock.Instant?
    /// Every canvas that is open, in every window.
    private static let open = NSHashTable<NotebookCanvasView>.weakObjects()
    /// The ink of pages that another canvas gave the store, and that this one does not show yet.
    private(set) var waiting: [UUID: PKDrawing] = [:]

    init(store: NotebookStore, notebookID: UUID, startAt: UUID? = nil, sight: Sight? = nil, night: Bool = false, settings: UserDefaults = .standard) {
        self.store = store
        self.notebookID = notebookID
        self.settings = settings
        self.night = night
        things = ElementLayer(store: store, notebookID: notebookID, canvas: canvas, underlay: underlay, settings: settings)
        drawing = PageDrawing(things: things, canvas: canvas, media: store.mediaFolder(notebookID), settings: settings)
        held = HeldFigure(canvas: canvas, over: drawing, feeler: drawing.feeler)
        lasso = LassoLayer(things: things, canvas: canvas, underlay: underlay, media: store.mediaFolder(notebookID), feeler: drawing.feeler)
        eraser = EraserLayer(things: things, canvas: canvas, feeler: drawing.feeler)
        wordMarks = TextMarks(canvas: canvas, over: drawing, feeler: drawing.feeler)
        words = WordPick(canvas: canvas, over: drawing, feeler: drawing.feeler)
        ruler = RulerLayer(things: things, canvas: canvas, feeler: drawing.feeler, settings: settings)
        hover = HoverLayer(things: things, canvas: canvas, settings: settings)
        super.init(frame: .zero)
        steps.canvas = canvas
        things.isNight = night
        things.toolTakes = { [weak drawing, weak lasso] in drawing?.takes($0) ?? false || lasso?.takes($0) ?? false || lasso?.keeps($0) ?? false }
        things.pasteFirst = { [weak lasso] in lasso?.paste() ?? false }
        wordMarks.onBegan = { [weak self] in self?.held.stopWatching() }
        wordMarks.slide = { [weak self] in self?.slide(at: $0) }
        wordMarks.onMade = { [weak self] in self?.mark($0) }
        words.slide = { [weak self] in self?.slide(at: $0) }
        words.onMark = { [weak self] in self?.mark($0, upright: $1) }
        lasso.words = words
        lasso.wordsWent = { [weak self] place in
            guard let self else { return }
            edgeScroll?.cancel()
            guard let place else { return }
            scrollAtEdge(place) { [weak self] in self?.words.go(to: $0) }
        }
        lasso.onWindow = { [weak self] in self?.openWindow(at: $0) }
        lasso.onTools = { [weak self] place in
            guard let self else { return }
            pencilAsked(.palette, at: convert(place, from: canvas))
        }
        rest.onPencil = { [weak self] in
            self?.settings.set(true, forKey: InputSettings.pencilSeen)
            self?.handle?.asksWhatWrites = false
        }
        eraser.lifted = { [weak self] in self?.backToPen() }
        held.onMade = { [weak self] in self?.put($1, of: $2, for: $0) }
        drawing.showOptions = { [weak self] in _ = self?.onPencilOptions?() }
        underlay.source = { [store, notebookID] in store.sourceDocument(notebook: notebookID, source: $0) }
        underlay.sourceURL = { [store, notebookID] in store.sourceURL(notebook: notebookID, source: $0) }
        underlay.elements = { [weak things] in things?.shown(on: $0) ?? [] }
        underlay.films.isHeld = { [weak self] in self.map { $0.ours || [.began, .changed].contains($0.canvas.drawingGestureRecognizer.state) } ?? false }
        things.history = { [weak self] in self.flatMap { $0.history($0.canvas) } }
        things.appWrites = { [weak self] in self.map { $0.ours || $0.canvas.drawingPolicy == .pencilOnly && $0.ownPen != nil && !$0.steps.isLineLanding } ?? false }
        things.isBusy = { [weak self] in self.map { $0.isBusy || $0.inHand != nil } ?? false }
        things.inkIsOut = { [weak self] in self.map { $0.lasso.whole != nil || $0.eraser.whole != nil } ?? false }
        things.windowIsOpen = { [weak self] in self?.handle?.writing.isOpen ?? false }
        things.onWrite = { [weak self] page, old, new in self?.others.forEach { $0.things.changedElsewhere(on: page, from: old, to: new) } }
        things.pagesCame = { [weak self] in self?.reload() }
        things.scroll = { [weak self] in self?.move(by: $0) }
        things.turnTo = { [weak self] page in
            guard let self, onePage else { return }
            show(page)
        }
        underlay.media = store.mediaFolder(notebookID)
        addSubview(underlay)
        addSubview(canvas)
        addSubview(line)
        addSubview(things)
        addSubview(drawing)
        addSubview(eraser)
        addSubview(lasso)
        addSubview(ruler)
        addSubview(hover)
        hover.isBusy = { [weak self] in self?.writing ?? true }
        followRuler()
        // The desk, where the paper is not for a moment: see `hostUnderlay`.
        backgroundColor = .desk
        // The underlay is put inside the canvas, whose look follows the paper (`applyStyle`); its own stays the screen's.
        underlay.overrideUserInterfaceStyle = traitCollection.userInterfaceStyle
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _: UITraitCollection) in
            self.underlay.overrideUserInterfaceStyle = self.traitCollection.userInterfaceStyle
        }
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        applyInputSettings()
        canvas.accessibilityIdentifier = "canvas" // for the UI tests, also of the sample library
        if Launch.isUITest { canvas.isAccessibilityElement = true } // one reads the number of strokes from outside
        canvas.alwaysBounceVertical = true
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.delegate = self
        if #available(iOS 17.5, *) { canvas.maximumSupportedContentVersion = .ours }
        pencil.delegate = self
        addInteraction(pencil)
        useSystemTools(InputSettings.isOn(InputSettings.systemTools, in: settings))
        rest.follow(canvas)
        // The system may say nothing to a hover that ends in a touch until the pencil lifts.
        rest.onDown = { [weak self] in
            guard let self else { return }
            hover.leave()
            handle?.closePanel?()
            guard rest.pencilDown else { return }
            steps.isPencil = true // the canvas may have told of its stroke already
            closeArc() // a finger's touch may be the hand that rests: its arc closes once it writes or scrolls
        }
        for touch in [drawing.touch, lasso.touch, eraser.touch] { touch.addTarget(self, action: #selector(toolTouched)) }
        rest.onMove = { [weak self] in
            guard let self else { return }
            erase(with: $0, $1)
            if rubbing { eraser.canvasWent(to: $0.preciseLocation(in: canvas)) { [weak self] in self?.rest.steps.map(\.place) ?? [] } }
            if held.isOn, let last = rest.steps.last { held.go(to: last.place) }
            if wordMarks.isOn, let last = rest.steps.last {
                wordMarks.go(to: last.place)
                scrollAtEdge($0.location(in: self)) { [weak self] in self?.wordMarks.go(to: $0) }
            }
            if ruler.follows { ruler.penWent(rest.steps) }
            if waits, let first = rest.steps.first, let last = rest.steps.last,
               hypot(last.place.x - first.place.x, last.place.y - first.place.y) * canvas.zoomScale > 10 { writes() }
        }
        rest.onPen = { [weak self] in self?.takePencil($0) }
        rest.isStroking = { [weak self] in self?.penDown ?? false }
        rest.onSteps = { [weak self] in self?.pressed() }
        rest.onCancel = { [weak self] in
            guard let self else { return }
            if ours { cut = true } else { dropLine() }
        }
        steps.onUndo = { [weak line] in line?.clear() }
        held.pen = { [weak self] in self.flatMap { page in page.pressurePen ?? (page.canvas.tool as? PKInkingTool).map { Nib($0) } } }
        held.onTake = { [weak self] in self?.dropLine() }
        rest.onLift = { [weak self] in
            self?.edgeScroll?.cancel()
            self?.held.finish()
            self?.wordMarks.finish()
            self?.ruler.penLifted()
            // A pencil that is gone fills nothing: no lift would come to let the next one write.
            self?.filling?.cancel()
            if self?.filled == true { self?.putInPlace([]) }
            guard let self else { return }
            waits = false
            if ours { return liftOwn() }
            // Another tool was taken in the middle, and PencilKit may not tell that it let go of the stroke.
            if penDown, !canvas.drawingGestureRecognizer.isEnabled { canvasViewDidEndUsingTool(canvas) }
        }
        for name in [Notification.Name.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(reportHistory), name: name, object: nil)
        }
        // Taps of fingers only, so a pencil resting on the page is never one of them:
        // two take back a stroke, three put it back, four leave only the page.
        for (fingers, action) in [(2, #selector(twoFingersTapped)), (3, #selector(threeFingerTap)), (4, #selector(fourFingerTap))] {
            let tap = UITapGestureRecognizer(target: self, action: action)
            tap.numberOfTouchesRequired = fingers
            tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            canvas.addGestureRecognizer(tap)
            if fingers < 4 { stepTaps.append(tap) }
        }
        zoomPill.font = .app(.label, .medium)
        zoomPill.textColor = .text
        zoomPill.textAlignment = .center
        zoomPill.backgroundColor = .systemBackground
        zoomPill.layer.cornerRadius = Radius.surface
        zoomPill.layer.masksToBounds = true
        zoomPill.layer.borderWidth = 1
        zoomPill.layer.borderColor = UIColor.edge.cgColor
        zoomPill.alpha = 0
        zoomPill.isAccessibilityElement = false
        addSubview(zoomPill)
        NotificationCenter.default.addObserver(self, selector: #selector(leave),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sceneLeft),
                                               name: UIScene.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(slowDown),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(quicken),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        _ = links
        // Opens on the page the student left, and a diary on today.
        let live = store.notebook(notebookID)?.livePages ?? []
        let last = startAt ?? store.notebook(notebookID)?.opens()
        current = live.first { $0.id == last }?.id ?? live.first?.id
        openAt = current
        // A diary that opens on another day than it was left on opens there.
        if startAt != nil || current == store.notebook(notebookID)?.lastPage { openOn = sight }
        Self.open.add(self)
        store.inkOpened = { [weak store] notebook, page, now in
            for place in Self.open.allObjects where place.store === store && place.notebookID == notebook { place.take(now, on: page) }
        }
        store.elementsOpened = { [weak store] notebook, page, was, now in
            for place in Self.open.allObjects where place.store === store && place.notebookID == notebook { place.things.changedElsewhere(on: page, from: was, to: now) }
        }
        if !others.isEmpty { flush() } // it is open in another place: its last strokes come from the store
        reload()
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    /// Brings the canvas up to date with the notebook's live pages. When their order, number
    /// or sizes changed, the ink is first written with the layout it was drawn in, then laid
    /// out again in the new one.
    func reload() {
        let was = live
        live = (store.notebook(notebookID)?.livePages ?? []).map { $0.shown(night: night) }
        let pages = held(was)
        let layout = NotebookLayout(pages: pages)
        if layout != ledger.layout {
            let old = ledger.layout
            // Another page came in the place of one. The ink of the page that went is with the
            // store, on disk or on its way, and the store gives it back from there.
            let turned = (onePage || holdsOne) && old.ids != layout.ids
            // Only empty pages came, after the last one, as while the student writes: no ink moves,
            // so what was just drawn waits for its own save and the pen does not wait here.
            let grew = !turned && !old.slots.isEmpty && layout.slots.starts(with: old.slots) && ledger.fits(layout)
                && layout.ids.dropFirst(old.slots.count).allSatisfy { store.drawing(notebook: notebookID, page: $0).strokes.isEmpty }
            // The ink is laid out anew, and not under a stroke: its steps lie where the pages are now,
            // and PencilKit loses one that is not in the drawing yet. The pages come a moment after it.
            guard !ours, grew || !isBusy, handle.map({ $0.writing.isOpen && $0.writing.strip.isBusy }) != true else {
                live = was
                return reloadAtLift()
            }
            // The lasso keeps its loop and what it chose, too, as long as no ink is off the canvas in a hand.
            if !grew || inHand != nil {
                lasso.letGo() // the ink it has in the hand is back on the canvas
                words.letGo() // they are of the page that lay there
                things.putInkBack()
                eraser.stop()
            }
            if grew { things.flush() } else { flush() }
            // Ink of this notebook is not on disk yet. Keep the canvas as it is; the save that
            // goes through changes the notebook, and that brings us back here.
            guard old.slots.isEmpty || turned || grew || !store.hasUnsaved(in: notebookID) else { return }
            // An empty notebook became a board, or was opened as one: its zooms are others.
            if layout.isBoard != old.isBoard {
                if fitScale > 0 { openOn = nil }
                (openAt, opened, fitScale) = (layout.ids.first, nil, 0)
                setNeedsLayout()
            }
            let had = Set(old.ids)
            let added = store.drawings(notebook: notebookID, pages: layout.ids.filter { !had.contains($0) })
            // Where the student is, measured from the top of the page they are on.
            let zoom = canvas.zoomScale
            let top = canvas.contentOffset.y / zoom
            let pageTop = current.flatMap { old.frame(of: $0) }?.minY
            // (A page turned to always starts clean: a stroke put back would land on it.)
            if !turned, ledger.fits(layout), added.values.allSatisfy({ $0.strokes.isEmpty }) {
                // No page with ink moved (pages added at the end, say): the drawing stays,
                // and with it the undo history and a stroke in mid-air.
                ledger.move(to: layout)
            } else {
                let drawings = ledger.split(canvas.drawing).merging(added) { _, fromDisk in fromDisk }
                canvas.drawing = StrokeSplitter.merge(drawings, layout: layout)
                line.clear()
                ledger = InkLedger(drawings, layout: layout, canvas: canvas.drawing)
                // Undo would put strokes back where their pages no longer are.
                history(canvas)?.removeAllActions()
                reportHistory()
            }
            updateContentSize()
            // Pages added at the end alone move nothing, and must not stop a scroll on its way.
            if fitScale > 0, old.slots.isEmpty || !layout.slots.starts(with: old.slots) {
                var newTop = top
                if let pageTop, let frame = current.flatMap({ layout.frame(of: $0) }) {
                    newTop = frame.minY + top - pageTop
                }
                canvas.contentOffset.y = layout.clampedY(newTop, zoom: zoom, viewportHeight: canvas.bounds.height)
            }
        }
        holdsOne = onePage
        self.pages = pages
        canvas.isUserInteractionEnabled = !pages.isEmpty // no page, nothing to write on
        underlay.show(pages, layout: layout, beside: onePage ? [1, -1].compactMap { neighbour($0) } : [])
        marks.lay(out: layout)
        syncUnderlay()
        updateCurrentPage()
        applyStyle()
        prepareTurns()
        reportStrokes()
        handle?.writing.pagesChanged(on: self)
        audience?.pagesChanged()
        goOn()
    }

    private func reloadAtLift() {
        guard !waitsToReload else { return }
        waitsToReload = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(50))
            guard let self else { return }
            waitsToReload = false
            if !closed { reload() }
        }
    }

    /// There is always another page below. When the end of the notebook comes within a screen
    /// of what is in view, or the last page is the one on screen, an empty page follows it.
    private func goOn() {
        // While the ink of a change waits for the disk the canvas keeps the pages it has (`reload`).
        guard fitScale > 0, !goingOn, !ledger.layout.isBoard, onePage || live.count == pages.count, let last = live.last else { return }
        let near = onePage ? current == last.id
            : canvas.contentOffset.y + 2 * canvas.bounds.height > canvas.contentSize.height
        guard near else { return }
        goingOn = true
        // Not from inside a layout pass: SwiftUI follows the store.
        Task { [weak self] in
            guard let self else { return }
            goingOn = false
            // Where none is added (a diary, pages on their way in) a reload would only ask again, without end.
            guard !closed, store.addWaitingPage(to: notebookID) else { return }
            reload()
        }
    }

    private func reportStrokes() {
        if Launch.isUITest { canvas.accessibilityValue = "strokes: \(canvas.drawing.strokes.count)" }
    }

    /// Brings the pen tools back after a screen that covered the canvas took them away.
    /// In focus they stay away, and the canvas still takes the pencil. What the student chose
    /// in the settings meanwhile holds from here.
    func showTools() {
        applyInputSettings()
        useSystemTools(InputSettings.isOn(InputSettings.systemTools, in: settings))
        toolPicker?.setVisible(systemTools && !toolsAway, forFirstResponder: canvas)
        canvas.becomeFirstResponder()
        Self.open.allObjects.forEach { $0.quicken() }
    }

    /// `QuickInk` runs while the page is on the screen and the app is in front, when it was chosen.
    @objc private func quicken() {
        quick.run(QuickInk.isChosen(in: settings) && !systemTools && window != nil && UIApplication.shared.applicationState == .active, for: self)
    }

    @objc private func slowDown() { quick.run(false, for: self) }

    /// The colour the pen writes in now; nil for a tool that has none (the eraser, the lasso).
    var inkColor: UIColor? {
        (canvas.tool as? PKInkingTool)?.color
    }

    // MARK: The tools

    /// Apple's tray takes the canvas over, or gives it back to the app's bar. With the tray,
    /// everything is as it was before the app had a bar: the tray sets the tool, holds the
    /// ruler and the colours, and no stroke is changed after the pencil lifts.
    private func useSystemTools(_ on: Bool) {
        guard on != systemTools else { return }
        systemTools = on
        rest.isEnabled = !on
        penStroke = false
        if on {
            let picker = toolPicker ?? PKToolPicker()
            picker.showsDrawingPolicyControls = false // one switch for finger writing: the app's own
            if #available(iOS 17.5, *) { picker.maximumSupportedContentVersion = .ours }
            picker.colorUserInterfaceStyle = canvas.overrideUserInterfaceStyle == .dark ? .dark : .light
            toolPicker = picker
            setRuler(false) // the tray has a ruler of its own
            closeArc()
            handle?.writing.close() // and its tools do not reach the writing window
            removeInteraction(pencil) // and the pencil's gestures are the tray's
            picker.addObserver(canvas) // from here the tray sets the canvas' tool
        } else {
            toolPicker?.setVisible(false, forFirstResponder: canvas)
            toolPicker?.removeObserver(canvas)
            setRuler(false)
            addInteraction(pencil)
        }
        followTools() // the tray's tools all write: one of the bar that does not lets go of the page
    }

    // MARK: The pencil's own gestures

    // A double tap and a squeeze do what the student chose for them in the iPad's settings.
    // The choice is read each time, and never changed or overridden.

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        pencilAsked(InputSettings.tapAsk)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        pencilAsked(InputSettings.tapAsk, at: tap.hoverPose?.location)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        let phase: Squeezed = switch squeeze.phase { case .began: .began; case .ended: .ended; case .cancelled: .cancelled; default: .goesOn }
        pencilSqueezed(phase, asks: InputSettings.squeezeAsk, at: squeeze.hoverPose?.location)
    }

    /// The tools around the pencil's tip, while they are open.
    private(set) var arc: ArcLayer?

    enum Squeezed { case began, goesOn, ended, cancelled }

    /// A squeeze this long is held: the tool it took goes when it does.
    static let squeezeHeld: TimeInterval = 0.4

    /// A squeeze that changes the tool does so at once. A short one leaves it so; one that is held
    /// lends the tool, and the one before comes back when the fingers let go. What else it may ask
    /// for opens when it ends.
    func pencilSqueezed(_ phase: Squeezed, asks ask: PencilAsk, at point: CGPoint? = nil, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if phase == .began { lent = nil } // the end of the one before was never told
        if lent == nil, tools?.tool == .hand { return } // the hand only moves the page: a squeeze on the way changes nothing
        switch phase {
        case .began:
            guard ask == .eraser || ask == .lastTool, let was = tools?.tool else { return }
            pencilAsked(ask, at: point)
            if let took = tools?.tool, took != was { lent = (took, was, now) }
        case .goesOn: break
        case .ended, .cancelled:
            guard let lent else {
                if phase == .ended, ask != .eraser, ask != .lastTool { pencilAsked(ask, at: point) }
                return
            }
            self.lent = nil
            // Another tool taken from the bar in the meantime stays.
            guard phase == .cancelled || now - lent.since >= Self.squeezeHeld, tools?.tool == lent.took else { return }
            tools?.tap(lent.was)
            tookTool(at: point)
        }
    }

    /// What the pencil asked of the tools; `point` is where it hovers over this view, when
    /// the iPad tells. Under another screen nothing: the student does not see the tools change.
    func pencilAsked(_ ask: PencilAsk, at point: CGPoint? = nil) {
        guard !systemTools, !covered, !isReading, let tools else { return }
        switch ask {
        case .nothing: break
        case .eraser:
            tools.doubleTapForEraser()
            tookTool(at: point)
        case .lastTool:
            tools.doubleTapForLastTool()
            tookTool(at: point)
        case .options:
            if onPencilOptions?() != true { showPalette(at: point) }
        case .palette: showPalette(at: point)
        }
    }

    /// The hand feels that the pencil holds another tool: the eyes are on the page and not on the bar.
    private func tookTool(at point: CGPoint?) {
        followTools()
        drawing.feeler.made(at: canvas.convert(point ?? CGPoint(x: bounds.midX, y: bounds.midY), from: self))
    }

    private var screen: UIViewController? {
        sequence(first: self as UIResponder, next: \.next).compactMap { $0 as? UIViewController }.first
    }

    /// A sheet or another screen lies over the page. A panel of the bar does not cover it, but
    /// a sheet that a panel opened does.
    private var covered: Bool {
        var over = screen?.presentedViewController
        while let open = over, open.modalPresentationStyle == .popover { over = open.presentedViewController }
        return over != nil
    }

    /// The arc around the pencil's tip, or over the bar of tools when the iPad does not tell where
    /// the pencil is. Asked for while it is open, it closes; in the middle of a stroke, nothing.
    private func showPalette(at point: CGPoint?) {
        guard let tools, !writing else { return }
        guard arc == nil else { return closeArc() }
        guard screen?.presentedViewController == nil else { return } // a panel of the bar is open: it holds what the arc would
        let room = ToolBarLayout.room(bars: bars, dock: bar, safe: (safeTop, safeAreaInsets.bottom))
        let free = bounds.inset(by: UIEdgeInsets(top: room.top, left: 0, bottom: room.bottom, right: 0))
        let overBar = CGPoint(x: bounds.midX, y: bar == .top ? free.minY : free.maxY)
        let layer = ArcLayer(tools: tools, canvas: handle, around: point ?? overBar, in: free) { [weak self] in self?.closeArc() }
        layer.frame = bounds
        addSubview(layer)
        arc = layer
        drawing.feeler.made(at: point ?? overBar)
        UIAccessibility.post(notification: .screenChanged, argument: layer)
    }

    /// A finger draws, erases or goes around things with a tool of the app's.
    @objc private func toolTouched(_ touch: UIGestureRecognizer) {
        if touch.state == .began { closeArc() }
    }

    func closeArc() {
        arc?.leave()
        arc = nil
    }

    /// The canvas draws with the tool in hand, and goes on doing so through every change to
    /// the tool or to its choices.
    private func followTools() {
        following += 1
        line.clear() // the next tool may take what lies there
        let turn = following
        let kind: ToolKind? = withObservationTracking {
            guard !systemTools, let tools else { return nil }
            canvas.tool = tools.canvasTool
            _ = tools.style // a figure that was just drawn follows it
            _ = tools.measuring
            return tools.tool
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.following == turn else { return }
                self.followTools()
            }
        }
        takeInHand(kind)
        things.gate()
        handle?.writing.toolChanged()
    }

    /// The touches on the page are those of this tool; nil: of Apple's own.
    private func takeInHand(_ tool: ToolKind?) {
        let kind = isReading ? .hand : tool
        drawing.tools = kind == nil || isReading ? nil : tools
        things.toolWrites = kind?.isCanvasTool ?? true
        if things.isHand != (kind == .hand) {
            things.isHand = kind == .hand
            applyInputSettings()
        }
        drawing.toolChanged()
        lasso.tools = kind == nil ? nil : tools
        lasso.toolChanged()
        eraser.tools = kind == nil ? nil : tools
        hover.tools = kind == nil ? nil : tools
        hover.leave()
        if kind != .highlighter { wordMarks.toolChanged() }
    }

    /// With the hand every touch scrolls, one finger's and the pencil's.
    private func applyHand() {
        let pan = canvas.panGestureRecognizer
        if things.isHand {
            if scrolling == nil { scrolling = (pan.allowedTouchTypes, pan.minimumNumberOfTouches) }
            canvas.drawingPolicy = .pencilOnly
            pan.allowedTouchTypes = [UITouch.TouchType.direct, .pencil, .indirectPointer].map { NSNumber(value: $0.rawValue) }
            pan.minimumNumberOfTouches = 1
        } else if let was = scrolling {
            (pan.allowedTouchTypes, pan.minimumNumberOfTouches) = was
            scrolling = nil
        }
    }

    /// What lies under the eraser of whole strokes and is no ink goes with it.
    private func erase(with touch: UITouch, _ event: UIEvent) {
        guard erasing else { return }
        for step in event.coalescedTouches(for: touch) ?? [touch] { things.erase(at: step.preciseLocation(in: things)) }
    }

    /// Takes back the last step, as the bar's key and a tap with two fingers do.
    func undo() {
        if things.undoTyping() { return }
        guard let history = history(canvas), history.canUndo else { return }
        history.undo()
    }

    func redo() {
        if things.redoTyping() { return }
        guard let history = history(canvas), history.canRedo else { return }
        history.redo()
    }

    /// The ruler lies on the page, or is put away. With Apple's tray the ruler is the tray's.
    func toggleRuler() {
        if !systemTools { setRuler(!ruler.isOn) }
    }

    private func setRuler(_ on: Bool) {
        ruler.show(on)
        if handle?.rulerOn != on { handle?.rulerOn = on }
    }

    /// What the ruler asks of the canvas.
    private func followRuler() {
        things.isTaken = { [weak ruler] in ruler?.has($0) ?? false }
        ruler.onClose = { [weak self] in self?.handle?.rulerOn = false }
        ruler.moreChoices = { [weak self] in
            [UIAction(title: MeasureWords.title, image: UIImage.icon("ruler.fill")) { [weak self] _ in
                guard let self, let tools = self.tools else { return }
                handle?.measures.begin(with: tools)
            }]
        }
        ruler.onBegan = { [weak self] in
            self?.held.stopWatching()
            self?.wordMarks.stopWatching()
            self?.filling?.cancel()
        }
        held.settled = { [weak self] in self?.ruler.settled($0) ?? $0 }
        ruler.onMade = { [weak self] in self?.mark($0) }
        ruler.pen = { [weak self] in
            guard let tools = self?.tools else { return nil }
            let kind = [tools.tool, tools.before, .ballPen].first { $0.inkType != nil } ?? .ballPen
            let style = tools.style(of: kind)
            return (ToolState.canvasTool(kind, style) as? PKInkingTool).map { Nib($0, width: style.width(of: kind)) }
        }
        ruler.onStamp = { [weak self] stroke in
            guard let self, let tools = self.tools else { return }
            let kind = [tools.tool, tools.before, .ballPen].first { $0.inkType != nil } ?? .ballPen
            let count = canvas.drawing.strokes.count, new = StrokeProcessor.dashed(stroke, line: tools.style(of: kind).line) ?? [stroke]
            canvas.change(InkChange(out: [], put: new.enumerated().map { (count + $0, $1) }), undoManager: history(canvas))
        }
        ruler.paperWidth = { [weak self] in
            let page = self?.live.first { $0.id == self?.current }
            let sheet = page.flatMap { PaperSize.of($0.size, named: $0.sheet.flatMap(PaperSize.init)) }.map { $0.sheet.millimetres(sideways: $0.sideways) } ?? PaperSize.a4.millimetres(sideways: false)
            return Double(sheet.width) / 1000
        }
    }

    @objc private func reportHistory() {
        guard let handle else { return }
        let history = history(canvas)
        let (undo, redo) = (history?.canUndo ?? false, history?.canRedo ?? false)
        if handle.canUndo != undo { handle.canUndo = undo }
        if handle.canRedo != redo { handle.canRedo = redo }
    }

    /// The taps of fingers that take back and put back.
    private var stepTaps: [UITapGestureRecognizer] = []

    /// A UI test has no pencil: there a finger always writes.
    private func applyInputSettings() {
        let fingerDraws = Launch.isUITest || InputSettings.isOn(InputSettings.fingerDraws, in: settings)
        canvas.drawingPolicy = InputSettings.drawingPolicy(fingerDraws: fingerDraws)
        applyHand()
        things.gate()
        turning.set(on: onePage, fingerDraws: fingerDraws && !things.isHand)
        applyPinch()
        for tap in stepTaps { tap.numberOfTapsRequired = InputSettings.isOn(InputSettings.tapsTwice, in: settings) ? 2 : 1 }
        lasso.restOpensWindow = InputSettings.isOn(InputSettings.restOpensWindow, in: settings)
        handle?.writing.toolChanged()
    }

    /// There is no pinch to turn off before the canvas has its zoom limits.
    private func applyPinch() {
        guard handle?.writing.isOpen != true else { return } // the pinch is the writing window's
        canvas.pinchGestureRecognizer?.isEnabled = InputSettings.isOn(InputSettings.pinchZoom, in: settings)
    }

    /// Where a finger writes, two of them on a thing choose it, as one does beside a pencil.
    @objc private func twoFingersTapped(_ tap: UITapGestureRecognizer) {
        if canvas.drawingPolicy == .anyInput, things.chooses(at: tap.location(in: things)) { return }
        twoFingerTap()
    }

    private func twoFingerTap() {
        if !rest.pencilDown, InputSettings.isOn(InputSettings.twoFingerUndo, in: settings) { undo() }
    }

    @objc private func threeFingerTap() {
        if !rest.pencilDown, InputSettings.isOn(InputSettings.threeFingerRedo, in: settings) { redo() }
    }

    @objc private func fourFingerTap() {
        if InputSettings.isOn(InputSettings.fourFingerFocus, in: settings) { onFocusTap?() }
    }

    /// Gives the store the pages whose ink changed since it last had them, from every place this
    /// notebook is open in. The store writes them; a page it cannot write it keeps, shows as not
    /// saved, and tries again every few seconds, also after this view is gone.
    /// `later`: nobody waits for the file, so the store may take its time over a great deal of ink.
    func flush(later: Bool = false) {
        for canvas in [self] + others { canvas.writeInk(later: later) }
        // The student is leaving or asked: also what still waits, for whatever reason, is written now.
        if !later { store.retryFailedSaves() }
        store.inkSettled()
        if handle?.board.isAway == true { lookForContent() } // something may be written here now
    }

    /// All the ink while a tool has some of it in its hand, off the canvas; nil when the canvas has it all.
    private var inHand: PKDrawing? { lasso.whole ?? eraser.whole ?? things.wholeInk?.ink }

    /// All the ink, for the file. The app may be ended before the strokes that are on their way are in the drawing: the file
    /// has them as the app saw them, until the drawing does.
    private var ink: PKDrawing {
        let ink = inHand ?? canvas.drawing, coming = unlanded.flatMap(\.strokes)
        return coming.isEmpty ? ink : ink.appending(PKDrawing(strokes: coming))
    }

    private func writeInk(later: Bool) {
        things.flush()
        saveTask?.cancel() // also one that compares: `dirty` still says what it was to save
        comparing = false
        saveDue = nil
        unsavedSince = nil
        let isComing = !unlanded.isEmpty, changes = dirty || isComing ? ledger.changed(in: ink) : []
        dirty = isComing
        give(changes, later: later)
    }

    private func give(_ changes: [InkLedger.Change], later: Bool) {
        for change in changes {
            let ink = waiting[change.page].map { ledger.whole(change, with: $0) } ?? change.drawing
            if waiting[change.page] != nil { waiting[change.page] = ink }
            store.save(ink, notebook: notebookID, page: change.page, later: later)
            ledger.didSave(change) // the store has it from here, on disk or on its way
            for other in others { other.take(ink, on: change.page) }
        }
    }

    /// `flush(later: true)` in a long notebook. What changed is found away from the main thread,
    /// in the ink as it is when this begins, and given to the store as if no time had passed. Until
    /// then the ink counts as unsaved, so whoever flushes meanwhile compares it all by itself and
    /// ends this; and the ledger is not touched (`takeWaiting`). What is drawn meanwhile is saved after it.
    private func saveAside() async {
        things.flush()
        let before = inkChanges
        (comparing, saveDue, unsavedSince) = (true, nil, nil)
        let found = await compare(ledger, ink)
        guard !Task.isCancelled else { return }
        comparing = false
        ledger.take(found)
        dirty = inkChanges != before || !unlanded.isEmpty
        give(found.changes, later: true)
        for other in others { other.writeInk(later: true) }
        if let unsavedSince {
            store.inkChanged() // what went to disk now is not the last of it
            save(after: SaveTiming.wait(alreadyWaited: now() - unsavedSince))
        } else {
            store.inkSettled()
        }
        if handle?.board.isAway == true { lookForContent() }
    }

    // MARK: The same notebook in two places

    // It may be open in both halves of a window, and in several windows. Each canvas holds all of
    // its ink, and saves whole pages. So whatever one gives the store it gives the others at once,
    // and each joins it with what was drawn there meanwhile: no page is ever written without a
    // stroke that the store has and this canvas has not seen.

    /// The other canvases this notebook is open on.
    private var others: [NotebookCanvasView] {
        Self.open.allObjects.filter { $0 !== self && $0.notebookID == notebookID && $0.store === store }
    }

    /// Every canvas gives the store what it has: before something is read that another one may hold.
    static func flushAll() { open.allObjects.forEach { $0.flush() } }

    /// The half of the window this canvas is in was taken in use: the keys and Apple's tray are
    /// for it. Not under the touch that chose it, which may be a stroke.
    func comeForward() {
        guard !isBusy else { return later { $0.comeForward() } }
        if things.doing != .typing { showTools() }
    }

    /// A stroke is under way, or lifted and not on the canvas yet: PencilKit loses it when the
    /// drawing is set now. One that never lands holds nothing up for long.
    private var isBusy: Bool { writing || steps.isBusy }

    /// What has to wait for a stroke asks again a moment later.
    private func later(_ again: @escaping (NotebookCanvasView) -> Void) {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            if let self, !closed { again(self) }
        }
    }

    private func take(_ ink: PKDrawing, on page: UUID) {
        // A page that is not on this canvas is read from the store when it comes.
        guard ledger.layout.frame(of: page) != nil else { return }
        waiting[page] = ink
        takeWaiting()
    }

    /// Shows what the others wrote. Not under a stroke, and not between the pencil's lift and the
    /// stroke's landing: then a moment later. A stroke that never lands holds nothing up for long.
    /// Not while a tool has ink in its hand either: what is off the canvas would be taken for erased.
    /// And not while ink is compared: what that finds is put in the ledger as it was.
    private func takeWaiting() {
        guard !waiting.isEmpty else { return }
        guard inHand == nil, !comparing, !isBusy else { return later { $0.takeWaiting() } }
        lasso.letGo() // it knows the ink it chose by its place
        for (page, ink) in waiting {
            waiting[page] = nil
            guard let joined = ledger.join(ink, on: page, into: canvas.drawing) else { continue }
            canvas.drawing = joined.drawing
            ledger.took(joined, canvas: canvas.drawing)
        }
    }

    private func save(after delay: Duration) {
        // A save whose wait is over is on its way and takes this change with it. Put off for a
        // new wait, it could be held back for as long as changes keep coming before its turn.
        // And one that compares the ink begins the next itself: cut off by every new stroke, none would end.
        if comparing { return }
        if let saveDue, saveDue <= now() { return }
        saveTask?.cancel()
        saveDue = now() + delay
        saveTask = Task { [weak self, wait] in
            // A wait that was cut short is not over: the next change, or a save, came first.
            guard (try? await wait(delay)) != nil, !Task.isCancelled, let self else { return }
            if ledger.isLong { await saveAside() } else { flush(later: true) }
        }
    }

    /// Scrolls to `page`, so that it becomes the current page.
    func scroll(to page: UUID, animated: Bool) {
        opened = nil
        place(page, animated: animated)
    }

    private func place(_ page: UUID, animated: Bool) {
        reload()
        if waitsToReload { return later { $0.place(page, animated: animated) } } // it may be one of them
        if onePage, page != current {
            // The page beside this one is turned to; any other is just there.
            if animated, let step = [1, -1].first(where: { neighbour($0)?.id == page }) { turning.turn(step) } else { show(page) }
            return
        }
        guard fitScale > 0 else {
            (openAt, openOn) = (page, nil)
            return
        }
        if ledger.layout.isBoard {
            showAll()
            return
        }
        guard let y = ledger.layout.scrollY(for: page, zoom: canvas.zoomScale, viewportHeight: canvas.bounds.height) else { return }
        // Under the room kept for a bar docked over the page, so the bar hides none of the page's top.
        canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: y - canvas.contentInset.top), animated: animated)
    }

    /// Marks what a search found; empty marks take them away.
    func mark(_ found: FindMarks.Marks) {
        marks.show(found, layout: ledger.layout)
        syncUnderlay()
    }

    /// Brings `rect` of `page` into sight, at the zoom the student is at. Nothing moves when it
    /// already is: the next place found on the same screen is only marked.
    func reveal(_ rect: CGRect, on page: UUID) {
        opened = nil
        reload()
        if onePage, page != current { show(page) }
        guard fitScale > 0, let origin = ledger.layout.origin(of: page) else {
            (openAt, openOn) = (page, nil)
            return
        }
        let (zoom, inset) = (canvas.zoomScale, canvas.contentInset)
        let mark = rect.offsetBy(dx: origin.x, dy: origin.y).applying(CGAffineTransform(scaleX: zoom, y: zoom))
        // The bar of the search lies over the top of the page.
        let room = canvas.bounds.inset(by: inset).inset(by: UIEdgeInsets(top: max(Space.s6, 80 - searchRoom), left: 0, bottom: 24, right: 0))
        var offset = canvas.contentOffset
        if mark.minY < room.minY || mark.maxY > room.maxY { offset.y = mark.midY - inset.top - canvas.bounds.inset(by: inset).height / 3 }
        if mark.minX < room.minX || mark.maxX > room.maxX { offset.x = mark.midX - canvas.bounds.width / 2 }
        offset.x = min(max(offset.x, -inset.left), max(-inset.left, canvas.contentSize.width - canvas.bounds.width + inset.right))
        offset.y = min(max(offset.y, -inset.top), max(-inset.top, canvas.contentSize.height - canvas.bounds.height + inset.bottom))
        if offset != canvas.contentOffset { canvas.setContentOffset(offset, animated: !UIAccessibility.isReduceMotionEnabled) }
    }

    /// The student is going away (another app, the home screen, back to the library):
    /// everything is written now, with the page to open on next time.
    @objc func leave() {
        rememberPage()
        // Not from inside a layout pass, or while SwiftUI takes the view away.
        let sight = fitScale == 0 ? openOn : opened == nil ? standing?.sight : nil
        Task { [onSight] in onSight?(sight) }
        steps.coming.isLeaving = underHand != nil && !rest.isFromEdge
        strip?.leave()
        flush()
    }

    /// The app is out of sight, and the pencil's lift may never be told, nor the end of a squeeze:
    /// the stroke under it ends here, and the tool that was lent goes back.
    func left() {
        endStroke()
        leave()
    }

    /// Another window may go while this one is written in.
    @objc private func sceneLeft(_ note: Notification) {
        if let scene = note.object as? UIScene, let mine = window?.windowScene, scene !== mine { leave() } else { left() }
    }

    private func endStroke() {
        cut = true // it is no figure, and rubs nothing out
        rest.onLift()
        keep(underHand) // before the pen it was written with goes back
        strip?.liftOwn()
        strip?.keep()
        pencilSqueezed(.cancelled, asks: .nothing)
    }

    /// The writing window's, while it is open on this notebook.
    private var strip: WritingWindowStrip? { handle.flatMap { $0.writing.isOpen ? $0.writing.strip : nil } }

    // MARK: Ink that PencilKit has yet to put in the drawing, or never will (`ComingInk`)

    /// The stroke under the hand as the app saw it, when it is PencilKit's to write.
    private var underHand: StrokeCopy? {
        guard !ours, !held.isOn, !wordMarks.isOn, !filled, let begun = steps.coming.under, let tool = canvas.tool as? PKInkingTool else { return nil }
        return rest.seen(by: pressurePen ?? Nib(tool, line: strokeStyle.line), begun: begun)
    }

    /// What the drawing does not have yet, for the file.
    private var unlanded: [StrokeCopy] {
        var all = steps.coming.copies
        if steps.coming.isLeaving, let underHand { all.append(underHand) }
        return all + (strip?.unlanded ?? [])
    }

    /// Puts the app's copies of the strokes that are not in the drawing there, each a step of its own, and `last` after
    /// them. PencilKit loses its own by that.
    private func keep(_ last: StrokeCopy? = nil) {
        for copy in steps.coming.take(and: last) {
            penStroke = false // it is as it was seen, and is not finished
            let steps = history(canvas)
            canvas.change(InkChange(put: copy.strokes.map { (Int.max, $0) }), undoManager: steps) { (steps as? InkSteps)?.mayBeSpent(copy) }
        }
    }

    /// A stroke that lifted is in the drawing a moment later. When it is not, and nothing waits for it any longer, its copy goes there.
    private func keepLate() {
        guard steps.coming.waits else { return }
        if steps.coming.isOverdue, !writing, inHand == nil { keep() } else { later { $0.keepLate() } }
    }

    /// The notebook is closed for good. What was drawn in it can no longer be taken back.
    func close() {
        endStroke()
        (closed, things.isClosed) = (true, true)
        leave()
        ReadingAloud.stop() // nothing is left on the screen to stop it with
        Showing.shared.closed(self)
        Self.open.remove(self)
        // Beside another view of the same notebook its empty pages stay: that one shows them.
        if !Self.open.allObjects.contains(where: { $0.notebookID == notebookID }) { store.dropWaitingPages(in: notebookID) }
        history(canvas)?.removeAllActions()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            toolPicker?.setVisible(false, forFirstResponder: canvas)
            // What is under the hand is lost with the window, and its touch may be gone by now; what lifted still lands.
            if let last = underHand ?? steps.coming.justTaken { keep(last) }
            slowDown()
            return
        }
        Showing.shared.offer(self)
        showTools()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        var now = opened == nil ? standing : nil
        let grown = bounds.height - canvas.frame.height, widened = bounds.width - canvas.frame.width
        canvas.frame = bounds
        things.frame = bounds
        drawing.frame = bounds
        if arc.map({ $0.frame.size != bounds.size }) == true { closeArc() } // its places are of the room there was
        lasso.frame = bounds
        ruler.frame = bounds
        hover.frame = bounds
        eraser.frame = bounds
        guard bounds.width > 0 else { return }
        // A page runs from one side of the screen to the other, with no desk around it. Fingers may
        // make it half as large, to see more of the notebook, and up to 8x larger for small writing.
        let layout = ledger.layout
        let isBoard = layout.isBoard
        let scale = isBoard ? Board.full : bounds.width / layout.contentSize.width
        // And room for what floats, over the first page and under the last.
        let room = ToolBarLayout.room(bars: bars, dock: bar, safe: (safeTop, safeAreaInsets.bottom))
        let window = handle?.writing.covered(safeBottom: safeAreaInsets.bottom) ?? 0
        let inset = UIEdgeInsets(top: room.top + searchRoom + (title == nil ? 0 : PageName.height), left: canvas.contentInset.left, bottom: max(room.bottom + window, things.covered), right: canvas.contentInset.right)
        let top = -canvas.contentInset.top
        if canvas.contentInset != inset { canvas.contentInset = inset }
        zoomPill.center = CGPoint(x: bounds.midX, y: 42 + room.top)
        let before = now?.seen.first { $0.size == bounds.size }?.sight, resized = grown != 0 || widened != 0
        if scale != fitScale {
            fitScale = scale
            settling = true
            canvas.minimumZoomScale = isBoard ? Board.least : least
            canvas.maximumZoomScale = scale * (isBoard ? 5 : 8)
            canvas.showsVerticalScrollIndicator = !isBoard
            canvas.showsHorizontalScrollIndicator = !isBoard
            applyPinch()
            if let sight = openOn, layout.origin(of: sight.page) != nil {
                (openAt, opened) = (nil, nil)
                now = Put(sight: sight, seen: [], opens: true)
                look(at: sight)
            } else if openAt == nil, let sight = before ?? now?.sight {
                // The screen turned or the window changed width: stay at the same place in the notebook.
                now?.sight = sight
                look(at: sight)
            } else {
                canvas.zoomScale = scale
                updateContentSize()
                canvas.contentOffset.x = 0
                if let page = openAt ?? opened {
                    (openAt, opened) = (nil, page)
                    place(page, animated: false)
                }
            }
            openOn = nil
            settling = false
        } else if grown != 0 || isBoard && widened != 0, let opened {
            // The screen is still finding its size after the notebook opened.
            place(opened, animated: false)
        } else if resized, let sight = before ?? (now?.opens == true ? now?.sight : nil) {
            now?.sight = sight
            look(at: sight)
        } else if isBoard, widened != 0 {
            // A board is not as wide as the screen: what was in the middle stays there.
            canvas.contentOffset = CGPoint(x: canvas.contentOffset.x - widened / 2, y: canvas.contentOffset.y - grown / 2)
            if let sight { now?.sight = sight }
        } else if grown != 0 {
            // Same width, another height: the bar above the canvas went away or came back, so
            // the canvas' top edge moved. The page stays where it is on the screen.
            let zoom = canvas.zoomScale, y = canvas.contentOffset.y - grown
            canvas.contentOffset.y = layout.clampedY(y / zoom, zoom: zoom, viewportHeight: bounds.height)
            // At the end of the notebook there is less to show, and the place is still the one before.
            if abs(canvas.contentOffset.y - y) < 1, let sight { now?.sight = sight }
        }
        if !isBoard { canvas.minimumZoomScale = least }
        goOn()
        // At the top of the notebook the first page starts under the room kept for a bar docked over it.
        // A page that was scrolled a little stays so: the line being typed may need just that to be over the keyboard.
        let y = canvas.contentOffset.y, atTop = y == 0 || y <= max(top, -inset.top)
        if atTop, y <= 0, y != -inset.top, !canvas.isTracking, !resized || before == nil {
            canvas.contentOffset.y = -inset.top
        }
        // A layout is not the student: what it did to the place is not where they went.
        if opened == nil, let origin = now.flatMap({ ledger.layout.origin(of: $0.sight.page) }) {
            if resized, before == nil, let sight = now?.sight { now?.seen.append((bounds.size, sight)) }
            now?.origin = origin
            now?.offset = canvas.contentOffset
            now?.zoom = canvas.zoomScale
            put = now
        } else {
            put = nil
        }
        syncUnderlay()
        updateCurrentPage()
    }

    /// Where the student put the page: there still when only layouts moved it since, and else what is on the screen now.
    private var standing: Put? {
        if let put, put.offset == canvas.contentOffset, put.zoom == canvas.zoomScale,
           put.origin == ledger.layout.origin(of: put.sight.page) { return put }
        return sight.map { Put(sight: $0, seen: [(canvas.bounds.size, $0)]) }
    }

    /// What is on the screen now.
    private var sight: Sight? {
        let layout = ledger.layout, zoom = canvas.zoomScale, offset = canvas.contentOffset, size = canvas.bounds.size
        guard fitScale > 0, zoom > 0 else { return nil }
        let part = zoom / fitScale
        let place = CGPoint(x: (offset.x + size.width / 2) / zoom, y: (offset.y + size.height * down(at: part)) / zoom)
        guard let page = layout.nearestPage(to: place.y), let origin = layout.origin(of: page) else { return nil }
        return Sight(page: page, zoom: part, x: place.x - origin.x, y: place.y - origin.y)
    }

    /// How far down the screen the place is that stays: the middle, and of a page that is seen from side to side the top.
    private func down(at part: CGFloat) -> CGFloat { part > 1.001 || ledger.layout.isBoard ? 0.5 : 0 }

    /// Shows `sight` on the screen as it is now.
    private func look(at sight: Sight) {
        guard let origin = ledger.layout.origin(of: sight.page) else { return }
        show(CGPoint(x: origin.x + sight.x, y: origin.y + sight.y), down: down(at: sight.zoom), zoom: fitScale * sight.zoom)
    }

    /// Zooms, with `place` in the middle of the screen from side to side and `down` of the way from its top.
    private func show(_ place: CGPoint, down: CGFloat = 0.5, zoom: CGFloat) {
        let zoom = min(max(ledger.layout.isBoard ? Board.least : least, zoom), canvas.maximumZoomScale)
        canvas.zoomScale = zoom
        updateContentSize()
        let inset = canvas.contentInset
        let last = max(-inset.top, canvas.contentSize.height - canvas.bounds.height + inset.bottom)
        canvas.contentOffset = CGPoint(x: min(max(place.x * zoom - canvas.bounds.width / 2, sideways.lowerBound), sideways.upperBound),
                                       y: min(max(place.y * zoom - canvas.bounds.height * down, -inset.top), last))
    }

    /// The smallest zoom of the pages. On a screen that lies on its side a whole page is less than half as large.
    private var least: CGFloat { min(fitScale * Self.zooms[0], max(fitScale * 0.3, whole)) }

    /// What the screen keeps for itself at the top, as the bars over the page count it.
    private var safeTop: CGFloat { WhileOpen.isTopFree(on: window?.windowScene) ? 0 : safeAreaInsets.top }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    private func updateContentSize() {
        let size = ledger.layout.contentSize
        canvas.contentSize = CGSize(width: size.width * canvas.zoomScale, height: size.height * canvas.zoomScale)
        // Pages narrower than the screen stand in its middle.
        let side = max(0, (canvas.bounds.width - canvas.contentSize.width) / 2)
        guard abs(canvas.contentInset.left - side) > 0.1 else { return }
        (canvas.contentInset.left, canvas.contentInset.right) = (side, side)
    }

    /// The zoom at which all of the page the student is on is on the screen.
    private var whole: CGFloat {
        let page = (current.flatMap { ledger.layout.frame(of: $0) } ?? ledger.layout.slots.first?.frame)?.height ?? 0
        return page > 0 ? (canvas.bounds.height - canvas.contentInset.top - canvas.contentInset.bottom) / page : fitScale
    }

    /// The zoom that a pinch let go close to: the page as wide as the screen, or all of it on the
    /// screen. Nil when it is close to neither, and stays as the fingers left it.
    func caught(_ zoom: CGFloat) -> CGFloat? {
        [fitScale, whole].filter { $0 >= canvas.minimumZoomScale && abs(zoom / $0 - 1) < 0.07 }.min { abs($0 - zoom) < abs($1 - zoom) }
    }

    /// What shows how wide a line will be follows the page.
    private func tellZoom() {
        if let handle, handle.zoom != canvas.zoomScale { handle.zoom = canvas.zoomScale }
    }

    private func syncUnderlay() {
        hostUnderlay()
        underlay.sync(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale, fit: fitScale)
        title?.follow(canvas)
        things.follow(ledger.layout, offset: canvas.contentOffset, zoom: canvas.zoomScale)
        drawing.pageMoved(to: canvas.contentOffset, zoom: canvas.zoomScale)
        if !canvas.isZooming { tellZoom() }
        line.follow(canvas)
        held.show()
        wordMarks.show()
        words.show()
        lasso.follow()
        if ruler.isOn { ruler.follow(fit: fitScale) }
        veil?.follow(canvas, layout: ledger.layout, pages: pages)
        marks.sync(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        handle?.writing.follow()
        audience?.follow()
    }

    /// Keeps the paper inside the view the canvas zooms, under the ink, the size of the screen
    /// and over the part of the notebook that is on screen.
    ///
    /// The scroll view moves that view by itself when a pinch is let go past a zoom limit or
    /// past the page's edge: it animates the spring back and reports only where it ends. Paper
    /// moved from those reports alone was at the end at once, and the ink arrived a fifth of a
    /// second later. Inside the view, the paper is carried by the same animation as the ink.
    /// PencilKit does not name that view: it is the canvas' subview as large as the notebook.
    /// Where none is found the paper stays behind the canvas, as it was.
    /// ponytail: through the spring back from below the smallest zoom the paper covers what
    /// it will cover at the end, so pages at the rim of the screen show as desk for that
    /// moment; make the underlay larger than the screen if that is seen.
    private func hostUnderlay() {
        let zoom = canvas.zoomScale
        if underlay.superview?.superview !== canvas {
            let content = canvas.contentSize
            let zooming = zoom > 0 && content.width > 0 && content.height > 0 ? canvas.subviews.first {
                $0.frame.origin == .zero && abs($0.frame.width - content.width) < 1 && abs($0.frame.height - content.height) < 1
                    && abs($0.transform.a - zoom) < 0.001
            } : nil
            if let zooming {
                zooming.insertSubview(underlay, at: 0)
            } else if underlay.superview !== self {
                insertSubview(underlay, at: 0)
            }
        }
        // Not as part of the scroll view's animation, when this is called from inside one: the
        // view the paper is in already makes that move.
        UIView.performWithoutAnimation {
            guard let zooming = underlay.superview, zooming !== self, zoom > 0 else {
                underlay.transform = .identity
                underlay.frame = bounds
                return
            }
            if zooming.subviews.first !== underlay { zooming.sendSubviewToBack(underlay) } // paper over ink would hide it
            let screen = canvas.bounds
            underlay.bounds.size = screen.size
            underlay.transform = CGAffineTransform(scaleX: 1 / zoom, y: 1 / zoom)
            underlay.center = CGPoint(x: screen.midX / zoom, y: screen.midY / zoom)
        }
    }

    private func updateCurrentPage() {
        let zoom = canvas.zoomScale
        guard fitScale > 0, zoom > 0, !settling else { return }
        let visible = CGRect(x: canvas.contentOffset.x / zoom, y: canvas.contentOffset.y / zoom,
                             width: canvas.bounds.width / zoom, height: canvas.bounds.height / zoom)
        guard let page = ledger.layout.currentPage(visible: visible), page != current else { return }
        current = page
        applyStyle()
        tell(page)
    }

    /// Not from inside a layout pass: the listener changes SwiftUI state.
    private func tell(_ page: UUID) {
        Task { [weak self] in
            self?.onCurrentPageChange?(page)
        }
    }

    /// PencilKit has one appearance for the whole canvas, so it follows the page the student
    /// is on: on dark paper black ink reads as white. A notebook is dark or light as a whole
    /// (`NotebookStore.setPaper`), so every page's ink reads on its own paper.
    private func applyStyle() {
        let dark = pages.first { $0.id == current }?.paperColor.isDark ?? false
        let style: UIUserInterfaceStyle = dark ? .dark : .light
        guard canvas.overrideUserInterfaceStyle != style else { return }
        canvas.overrideUserInterfaceStyle = style
        toolPicker?.colorUserInterfaceStyle = style
        tellPaper()
    }

    /// The bar shows each colour as the ink of it looks on this paper.
    private func tellPaper() {
        // Not from inside a layout pass: SwiftUI follows the tools. What is told is the paper as it
        // is by then: it may turn dark and light again before, as when the app goes to the background.
        Task { [weak self] in
            guard let self, let tools else { return }
            let dark = canvas.overrideUserInterfaceStyle == .dark
            if tools.darkPaper != dark { tools.darkPaper = dark }
        }
    }

    private func rememberPage() {
        lookForContent()
        if let current { store.setLastPage(current, in: notebookID) }
    }

    // MARK: One page at a time

    /// The pages the canvas holds: all of them, or only the one on screen. Where that one was
    /// deleted, the page that stands in its place now.
    private func held(_ was: [Page]) -> [Page] {
        guard onePage, !live.isEmpty else { return live }
        if let page = live.first(where: { $0.id == current }) { return [page] }
        let all = store.notebook(notebookID)?.pages ?? [], stood = was.firstIndex { $0.id == current }
        // As many pages as there were: another page came in its place (it was cleared, or turned).
        // Else it went, and the page that closed up into its place is shown.
        let before = if let stood, was.count == live.count || !all.contains(where: { $0.id == current }) {
            stood
        } else {
            all.prefix { $0.id != current }.filter { $0.deletedAt == nil }.count
        }
        let page = live[min(before, live.count - 1)]
        current = page.id
        tell(page.id)
        return [page]
    }

    /// The page `step` places after the one on screen, or before it when `step` is negative.
    func neighbour(_ step: Int) -> Page? {
        guard let at = live.firstIndex(where: { $0.id == current }), live.indices.contains(at + step) else { return nil }
        return live[at + step]
    }

    /// Puts `page` on the canvas in the place of the page there, from its top. `landing` is the
    /// way the student went: a page wider than the screen starts at the side they read on from.
    func show(_ page: UUID, landing step: Int = 0) {
        guard mayTurn, let next = live.first(where: { $0.id == page }) else { return }
        guard !isBusy else { return later { $0.show(page, landing: step) } } // as `reload`, which this needs
        opened = nil
        things.letGo() // what is typed or cropped stays with the page it is on
        lasso.letGo()
        eraser.stop()
        current = page
        reload()
        tell(page)
        guard fitScale > 0 else {
            (openAt, openOn) = (page, nil)
            return
        }
        canvas.setContentOffset(step == 0 ? CGPoint(x: canvas.contentOffset.x, y: -canvas.contentInset.top) : landing(on: next, step), animated: false)
        rememberPage()
    }

    /// A page is not turned under a stroke.
    var mayTurn: Bool { onePage && !penDown }

    var turnsAnimated: Bool {
        InputSettings.isOn(InputSettings.turnAnimation, in: settings) && !UIAccessibility.isReduceMotionEnabled
    }

    /// How far the page can be scrolled sideways at the zoom of now.
    var sideways: ClosedRange<CGFloat> {
        let inset = canvas.contentInset
        return -inset.left ... max(-inset.left, canvas.contentSize.width - canvas.bounds.width + inset.right)
    }

    func landing(on page: Page, _ step: Int) -> CGPoint {
        CGPoint(x: step > 0 ? sideways.upperBound : sideways.lowerBound, y: -canvas.contentInset.top)
    }

    /// The pages beside this one are drawn ahead, so that they come in as they are.
    private func prepareTurns() {
        guard onePage, fitScale > 0 else { return }
        turning.prepare([1, -1].compactMap { neighbour($0) }.map { page in
            PagePainter.Job(page: page, width: page.size.width * fitScale, scale: max(1, traitCollection.displayScale),
                            files: store.files(notebook: notebookID, page: page.id), media: store.mediaFolder(notebookID),
                            source: page.background.map { store.sourceURL(notebook: notebookID, source: $0.source) })
        })
    }

    // MARK: Moving through the notebook

    /// The next page, or the one before: turned to, or scrolled to.
    func turn(_ step: Int) {
        if onePage {
            turning.turn(step)
        } else if let page = neighbour(step) {
            scroll(to: page.id, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    /// One screen on, or back, with a little of what was read left in sight. With one page at a
    /// time, from the end of the page to the next.
    func screen(_ step: Int) {
        let height = canvas.bounds.inset(by: canvas.contentInset).height
        if !move(by: CGFloat(step) * height * 0.9), onePage { turning.turn(step) }
    }

    /// Scrolls up or down by so many points of the screen; false when there is no further to go.
    @discardableResult func move(by points: CGFloat) -> Bool {
        let inset = canvas.contentInset
        let last = max(-inset.top, canvas.contentSize.height - canvas.bounds.height + inset.bottom)
        let y = min(max(-inset.top, canvas.contentOffset.y + points), last)
        guard !penDown, abs(y - canvas.contentOffset.y) > 0.5 else { return false }
        opened = nil
        canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: y), animated: !UIAccessibility.isReduceMotionEnabled)
        return true
    }

    /// The start of the notebook, or its end.
    func jump(toEnd: Bool) {
        if layout.isBoard {
            showAll()
            return
        }
        // The end is the student's last page, not the empty one after it.
        guard let page = toEnd ? store.notebook(notebookID)?.ownPages.last ?? live.last : live.first else { return }
        if toEnd, !onePage, page.id != live.last?.id { return scroll(to: page.id, animated: !UIAccessibility.isReduceMotionEnabled) }
        if onePage { show(page.id) }
        move(by: toEnd ? .greatestFiniteMagnitude : -.greatestFiniteMagnitude)
    }

    /// The zooms of the menu and the keys, where 1 is the page filling the width.
    static let zooms: [CGFloat] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    /// Zooms to `part` with the middle of the screen staying where it is.
    func zoom(to part: CGFloat) {
        guard fitScale > 0, !penDown else { return }
        opened = nil
        let (old, new) = (canvas.zoomScale, min(max(canvas.minimumZoomScale, fitScale * part), canvas.maximumZoomScale))
        guard old != new else { return }
        let middle = CGPoint(x: canvas.bounds.midX / old, y: canvas.bounds.midY / old)
        settling = true // the places in between are not where the student is
        show(middle, zoom: new)
        settling = false
        syncUnderlay()
        updateCurrentPage()
    }

    /// The next zoom of the list, up or down from the one of now.
    func zoom(up: Bool) {
        guard fitScale > 0 else { return }
        let now = canvas.zoomScale / fitScale, zooms = layout.isBoard ? Board.zooms : Self.zooms
        if let next = up ? zooms.first(where: { $0 > now + 0.01 }) : zooms.last(where: { $0 < now - 0.01 }) { zoom(to: next) }
    }

    /// A box that is being typed in keeps its keys, and Space is the player's while it is open.
    override var keyCommands: [UIKeyCommand]? {
        guard canvas.isFirstResponder else { return super.keyCommands }
        return (veil == nil ? Self.pageKeys : Self.pageKeys.filter { $0.input != " " }) + (hasChosen ? Self.chosenKeys : [])
    }

    // MARK: PKCanvasViewDelegate

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        steps.inkChanged(at: rest.steps.first?.place)
        dirty = true
        inkChanges += 1
        eraser.inkChanged()
        hover.inkChanged()
        reportStrokes()
        store.inkChanged()
        let now = now()
        let since = unsavedSince ?? now
        unsavedSince = since
        save(after: SaveTiming.wait(alreadyWaited: now - since))
        veil?.refresh()
        if penStroke {
            added = true
            if let step = rest.steps.last, let page = ledger.layout.nearestPage(to: step.place.y) { underlay.fill(page) }
        }
        finishStroke()
        reportHistory()
        handle?.writing.inkChanged()
        audience?.inkChanged()
    }

    // A stroke of a pen is finished once, when the pencil has lifted from it and it is in the
    // drawing, whichever PencilKit tells of first. Only then: a change that comes from undo,
    // from redo or from the app putting strokes in the drawing is never a stroke to finish.

    /// How much before the canvas tells that a stroke began the stroke may say it was made:
    /// PencilKit dates a stroke by the pencil's coming down, and tells of it a moment later.
    static let early: TimeInterval = 0.1

    // The strokes of the drawing are not read when the pencil comes down, nor when it lifts
    // from a stroke that stays as drawn: reading them takes longer the more there are.

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        if !ours { began() }
    }

    func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
        // Ink that turns is on its way again: the line that just lifted lies over it a little longer.
        if (canvasView as? InkCanvas)?.rendered(writing: isBusy) != true { line.rendered() }
    }

    /// A stroke is under way. `own`: the pen with which the app writes it; nil when PencilKit does.
    private func began(with own: Nib? = nil) {
        opened = nil
        closeArc()
        penDown = true
        rest.strokeBegan()
        steps.began(pencil: rest.pencilDown, byApp: own != nil)
        things.penCameDown()
        turning.stop()
        // The pen stroke before this one lifted, and nothing was told of it: PencilKit cancelled
        // it, or tells of it only now that the pencil is down again.
        let owed = penStroke && lifted && !added
        (penStroke, lifted, added) = (false, false, false)
        rubbing = !systemTools && canvas.tool is PKEraserTool
        erasing = rubbing && (canvas.tool as? PKEraserTool)?.eraserType == .vector
        if rubbing { eraser.canvasBegan() }
        press = own
        fine = own == nil ? pressurePen.flatMap { $0.isFine ? $0 : nil } : nil
        line.drop()
        if own == nil { line.clear() } // what lies there may go under this tool
        guard !systemTools, let tools, canvas.tool is PKInkingTool else { return }
        penStroke = true
        strokeStyle = tools.style
        strokeSince = own == nil ? Date().addingTimeInterval(-Self.early) : Date()
        // It was begun before it lifted, and this one after.
        if owed { strokeSince = max(strokeSince, liftedAt) }
        // Nor is a stroke that is in the drawing already this one, however shortly before it was made.
        else if own == nil, Date().timeIntervalSince(liftedAt) < Self.early, let there = canvas.drawing.strokes.last {
            strokeSince = max(strokeSince, there.path.creationDate)
        }
        ruler.penBegan(at: rest.steps.first)
        if tools.tool == .highlighter, tools.style.followsText { wordMarks.watch { [weak self] in self?.rest.steps ?? [] } }
        watchForFill()
        if let hold = tools.hold {
            held.watch(hold: hold, rested: { [weak self] in self?.restedAtLift() ?? 0 }, steps: { [weak self] in self?.rest.steps ?? [] },
                       pages: ledger.layout.slots.map(\.frame))
        }
        pressed()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        guard !ours else { return }
        if penStroke, rest.isPencil, pressurePen != nil { pencilWrote(rest.steps) }
        penDown = false
        steps.lifted(rest.lift, copy: rest.isInk ? underHand : nil)
        held.stopWatching()
        wordMarks.stopWatching()
        filling?.cancel()
        things.penLifted()
        erasing = false
        if rubbing { eraser.canvasLifted(rest.steps.map(\.place)) { [weak self] in self?.writing ?? true } }
        rubbing = false
        backToPen()
        (lifted, liftedAt) = (true, Date())
        finishStroke()
        keepLate()
    }

    /// After erasing, the pen comes back to hand when the student set it so.
    private func backToPen() { liftedAfterErasing(at: rest.steps.last?.place) }

    /// What the pen's choices make of the stroke the pencil just lifted from is put in its
    /// place (`finishLastStroke`), and reaches the page's file as any ink does.
    private func finishStroke() {
        guard penStroke, lifted, added, let tools else { return }
        let (rested, hold) = (restedAtLift(), tools.hold)
        if scribbled() { return line.clear() }
        let onDots = InputSettings.isOn(InputSettings.inkToDots, in: settings) && layout.isBoard && pages.first?.paper == .dotted
        guard strokeStyle.changesStrokes || fine != nil || onDots || hold.map({ rested >= $0 }) ?? false else {
            penStroke = false // it stays as PencilKit drew it
            return
        }
        // What was told of is another stroke: this one is still to come.
        guard var last = canvas.drawing.strokes.last, last.path.creationDate > strokeSince else {
            added = false
            return
        }
        penStroke = false
        // What is made of it is made of the line as it was seen, and that is the line that undo brings back.
        let thinned = fine.flatMap { PenPressure.shaped(last, pen: $0.width) }
        last = thinned ?? last
        // If the swap has to wait and the pencil is down again by then, the stroke stays as
        // drawn: the drawing is never set under a stroke that is being written.
        let pages = ledger.layout.slots.map(\.frame)
        if let hold, rested >= hold, StrokeProcessor.snapped(last, zoom: canvas.zoomScale, pages: pages) != nil,
           let add = ShapeRecognizer.recognize(last, zoom: canvas.zoomScale).flatMap({ thing($0, like: last) }) {
            canvas.swapStroke(at: canvas.drawing.strokes.count - 1, as: last, for: [], undoManager: history(canvas), unless: { [weak self] in self?.writing ?? true }, and: add)
            return
        }
        if onDots, let set = StrokeProcessor.onDots(last, from: Board.middle) {
            canvas.swapStroke(at: canvas.drawing.strokes.count - 1, as: last, for: StrokeProcessor.dashed(set, line: strokeStyle.line) ?? [set], joined: true,
                              undoManager: history(canvas)) { [weak self] in self?.writing ?? true }
            return
        }
        let done = canvas.finishLastStroke(last, style: strokeStyle, rested: rested, hold: hold, pages: pages,
                                           undoManager: history(canvas)) { [weak self] in self?.writing ?? true }
        guard !done, let thinned else { return }
        canvas.swapStroke(at: canvas.drawing.strokes.count - 1, for: [thinned], joined: true, undoManager: history(canvas)) { [weak self] in self?.writing ?? true }
    }

    /// A pen that went back and forth over what is written takes it off the page, with itself, in
    /// one step. False when it is a stroke like any other.
    private func scribbled() -> Bool {
        let zoom = canvas.zoomScale
        guard InputSettings.isOn(InputSettings.scribbleErases, in: settings), tools?.tool != .highlighter, Scribble.isOne(rest.steps.map(\.place), zoom: zoom) else { return false }
        guard let last = canvas.drawing.strokes.last, last.path.creationDate > strokeSince, scribble(out: last) else { return false }
        penStroke = false
        return true
    }

    /// Takes what `last`, the stroke that was just drawn, goes over off the page, and `last` with it
    /// when it `landed` in the drawing.
    func scribble(out last: PKStroke, landed: Bool = true) -> Bool {
        let (zoom, strokes) = (canvas.zoomScale, canvas.drawing.strokes)
        let way = last.path.map { $0.location.applying(last.transform) }
        guard Scribble.isOne(way, zoom: zoom) else { return false }
        let width = Space.s4 / zoom, box = last.renderBounds.insetBy(dx: -width, dy: -width)
        let under = strokes.indices.dropLast(landed ? 1 : 0).filter { InkPick.near(strokes[$0], box) && strokes[$0].renderBounds.intersects(box) && Scribble.covered(by: way, width: width, places: InkPick.places(of: strokes[$0])) }
        let gone = InkErase.lines(of: under, in: strokes) { ledger.layout.page(of: $0) }, figures = things.under(way, width: width)
        guard !gone.isEmpty || !figures.isEmpty else { return false }
        let change = InkChange.recut(gone.reduce(into: [:]) { $0[$1] = [] }, of: strokes.dropLast(landed ? 1 : 0)), more = things.leaving(figures)
        func take() {
            canvas.change(change, undoManager: history(canvas), and: more)
            tools?.scribbled()
            drawing.feeler.made(at: CGPoint(x: box.midX * zoom, y: box.midY * zoom))
        }
        guard landed else {
            take()
            return true
        }
        return canvas.swapStroke(at: strokes.count - 1, for: [], joined: true, undoManager: history(canvas), unless: { [weak self] in self?.writing ?? true }, and: take)
    }

    /// The pencil lifted from a figure it had made by resting (`HeldFigure`).
    private func put(_ figure: PKStroke, of shape: RecognizedShape, for drawn: PKStroke) {
        let mayBeKept = !ours
        dropLine()
        strokeOver()
        // A thing on the page, as one from the figures' tool. A highlighter's stays ink, which lies under the writing.
        let add = thing(shape, like: drawn)
        let new = add == nil ? StrokeProcessor.dashed(figure, line: strokeStyle.line) ?? [figure] : []
        let strokes = canvas.drawing.strokes
        // PencilKit was told to let go of the stroke. When it kept it all the same, that is the one.
        if mayBeKept, let last = strokes.last, last.path.creationDate > strokeSince {
            canvas.swapStroke(at: strokes.count - 1, as: fine.flatMap { PenPressure.shaped(last, pen: $0.width) }, for: new, undoManager: history(canvas), and: add)
        } else {
            canvas.add(drawn, as: new, undoManager: history(canvas), and: add)
        }
    }

    /// The file's page that lies under a place of the canvas.
    private func slide(at place: CGPoint) -> (page: PDFPage, way: CGAffineTransform)? {
        guard let slot = ledger.layout.slots.first(where: { $0.frame.contains(place) }), let background = live.first(where: { $0.id == slot.id })?.background,
              let page = store.sourceDocument(notebook: notebookID, source: background.source)?.page(at: background.pageIndex),
              let way = background.placing(of: page) else { return nil }
        return (page, page.transform(for: .cropBox).concatenating(way).concatenating(CGAffineTransform(translationX: slot.origin.x, y: slot.origin.y)))
    }

    /// The highlighter lifted from the words it went along: its marks are on the page, in one step.
    private func mark(_ marks: [PKStroke]) { putInPlace(marks.flatMap { StrokeProcessor.dashed($0, line: strokeStyle.line) ?? [$0] }) }

    /// While a mark along words is held at the top or the bottom of the screen the page goes on
    /// under it, faster the closer it is to the edge. `go` is told the place the page brought there.
    private func scrollAtEdge(_ place: CGPoint, go: @escaping (CGPoint) -> Void) {
        edgeScroll?.cancel()
        let inset = canvas.contentInset
        let step = Self.edgeStep(at: place.y, from: inset.top, to: bounds.height - inset.bottom)
        guard step != 0 else { return }
        edgeScroll = Task { [weak self] in
            while !Task.isCancelled, let self {
                let last = max(-inset.top, canvas.contentSize.height - canvas.bounds.height + inset.bottom)
                let y = min(max(-inset.top, canvas.contentOffset.y + step), last)
                guard y != canvas.contentOffset.y else { return }
                canvas.contentOffset.y = y
                go(CGPoint(x: (place.x + canvas.contentOffset.x) / canvas.zoomScale, y: (place.y + y) / canvas.zoomScale))
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// How far the page goes each time for a hand at `y`, in points; none away from the edges.
    static func edgeStep(at y: CGFloat, from top: CGFloat, to bottom: CGFloat) -> CGFloat {
        let near: CGFloat = 56
        if y < top + near { return -min(1, (top + near - y) / near) * 9 }
        if y > bottom - near { return min(1, (y - bottom + near) / near) * 9 }
        return 0
    }

    /// Words that a finger chose, marked as the highlighter is set, in one step.
    private func mark(_ lines: [CGRect], upright: Bool) {
        guard let style = tools?.style(of: .highlighter), let tool = ToolState.canvasTool(.highlighter, style) as? PKInkingTool else { return }
        let marks = lines.compactMap { TextMarks.mark($0, tool: tool, upright: upright) }.flatMap { StrokeProcessor.dashed($0, line: style.line) ?? [$0] }
        let end = canvas.drawing.strokes.count
        let change = InkChange(out: [], put: marks.enumerated().map { (end + $0, $1) })
        if !change.isEmpty { canvas.change(change, undoManager: history(canvas)) }
    }

    /// The writing window, at a place of a page.
    private func openWindow(at spot: ElementLayer.Spot) {
        guard let window = handle?.writing, let origin = ledger.layout.origin(of: spot.page) else { return }
        window.open(on: self)
        window.move(to: CGPoint(x: origin.x + spot.at.x, y: origin.y + spot.at.y))
    }

    /// The pencil that PencilKit was told to let go of lifted: `new` takes the place of its stroke,
    /// and the pen writes again.
    private func putInPlace(_ new: [PKStroke]) {
        let mayBeKept = !ours
        dropLine()
        filled = false
        strokeOver()
        let strokes = canvas.drawing.strokes
        // When it kept the stroke all the same, that goes.
        let kept = mayBeKept && strokes.last.map { $0.path.creationDate > strokeSince } ?? false
        let at = strokes.count - (kept ? 1 : 0)
        let change = InkChange(out: kept ? [(at, strokes[at])] : [], put: new.enumerated().map { (at + $0, $1) })
        if !change.isEmpty { canvas.change(change, undoManager: history(canvas)) }
    }

    /// A finger that came in from the edge of `stack` pulls a screen in, and does not write: what it
    /// began on the page is taken back. A pencil that is down writes on.
    static func letGoOfFingers(in stack: UIView) {
        for page in open.allObjects where page.isDescendant(of: stack) && !page.rest.pencilDown { page.letGoOfFinger() }
    }

    private func letGoOfFinger() {
        let began = penDown && penStroke
        if began { penStroke = false } // what PencilKit tells of its end is no stroke to finish
        for touch in [drawing.touch, lasso.touch, eraser.touch, canvas.drawingGestureRecognizer] where touch.isEnabled {
            touch.isEnabled = false // which ends the touch it has
            touch.isEnabled = true
        }
        guard began else { return }
        held.stopWatching()
        wordMarks.stopWatching()
        filling?.cancel()
        putInPlace([])
    }

    /// The stroke that is not PencilKit's to finish lifted: whatever writes next may.
    private func strokeOver() {
        penStroke = false
        keep() // the drawing may be set now, and those before this one are lost by that
        steps.gaveUp()
        if penDown {
            penDown = false
            things.penLifted()
        }
        ours = false
        heldGestures.forEach { $0.isEnabled = true }
        heldGestures = []
        things.gate()
    }

    // MARK: The pen's line under the force of the hand (`PenPressure`)

    // The app writes this stroke itself, from the pencil's touch: PencilKit's own line has another width
    // under the same hand, and would be seen to change when the pencil lifts. Drawn here (`PressureLine`)
    // is what the stroke will be, and at the lift that stroke is put in the drawing, in one step.
    // Every other tool, a finger, and a pencil that tells no force write through PencilKit.

    /// The pen in hand, when it is one whose line answers the hand's force: the ballpoint, whole, in dashes
    /// or in dots, that nothing is seen through.
    var pressurePen: Nib? {
        guard !systemTools, !canvas.isRulerActive, let tools, tools.tool == .ballPen,
              let pen = tools.canvasTool as? PKInkingTool, pen.inkType == .pen, pen.color.cgColor.alpha > 0.99 else { return nil }
        return Nib(pen, width: tools.style.width(of: .ballPen), line: tools.style.line)
    }

    /// The same, when a pencil's strokes with it are the app's to write. A pencil that has yet to show
    /// whether it tells its force is taken to; and nothing but the app writes a pen this fine, or dashes that lie under the pencil as they stay.
    var ownPen: Nib? {
        guard let pen = pressurePen, pen.isFine || pen.line != .solid || settings.object(forKey: InputSettings.pencilPresses) as? Bool != false else { return nil }
        return pen
    }

    /// A pencil came down on the page: with a pen of the app's the stroke is the app's.
    private func takePencil(_ touch: UITouch) {
        if ours { liftOwn() } // the lift of the one before was never told: its stroke stays
        guard ownPen != nil else { return things.gate() }
        switch things.pencilUse(at: touch.location(in: things)) {
        case .ink: writes()
        case .tape: waits = true
        case .handle, .nothing: break
        }
    }

    private func writes() {
        waits = false
        guard !ours, let pen = ownPen else { return }
        // A line of another tool is still on its way: the app's stroke would be put in the drawing before
        // it, and that may lose it. PencilKit writes this one too, after that one.
        if steps.isLineLanding, canvas.drawingGestureRecognizer.isEnabled { return }
        if penDown { canvasViewDidEndUsingTool(canvas) } // the stroke before, whose end is still to be told
        (ours, cut) = (true, false)
        things.gate()
        // The page lies still under the pencil, also one that was still gliding.
        heldGestures = [canvas.panGestureRecognizer, canvas.pinchGestureRecognizer].compactMap { $0 }.filter(\.isEnabled) + canvas.ownGestures
        heldGestures.forEach { $0.isEnabled = false }
        canvas.setContentOffset(canvas.contentOffset, animated: false)
        began(with: pen)
    }

    /// The pencil lifted from a stroke of the app's own: it is in the drawing before this returns. One
    /// whose touch was taken away stays too, as it was written.
    private func liftOwn() {
        guard ours, let pen = press ?? pressurePen ?? (canvas.tool as? PKInkingTool).map({ Nib($0) }) else { return strokeOver() }
        let steps = rest.written, rested = restedAtLift(), wasCut = cut
        line.go(steps, with: pen, smoothing: strokeStyle.smoothing, on: canvas)
        let drawn = PenPressure.stroke(steps, pen: pen, zoom: canvas.zoomScale, smoothing: strokeStyle.smoothing, begun: strokeSince)
        (press, cut) = (nil, false)
        held.stopWatching()
        filling?.cancel()
        strokeOver()
        liftedAt = Date()
        pencilWrote(rest.steps)
        guard let drawn else { return line.drop() }
        penStroke = true // what the canvas tells of now is this stroke
        if land(drawn, by: pen, rested: rested, asIs: wasCut) { line.lift() } else { line.drop() }
        penStroke = false
        if wasCut { flush() }
    }

    /// Puts the stroke in the drawing, or what the pen's choices make of it. False when it is not what
    /// was seen under the pencil.
    private func land(_ drawn: PKStroke, by pen: Nib, rested: TimeInterval, asIs: Bool) -> Bool {
        let pages = ledger.layout.slots.map(\.frame)
        func put(_ stroke: PKStroke) { canvas.change(InkChange(put: pen.cut(stroke).map { (Int.max, $0) }), undoManager: history(canvas)) } // on top of all
        if !asIs {
            if InputSettings.isOn(InputSettings.scribbleErases, in: settings), scribble(out: drawn, landed: false) { return false }
            var style = strokeStyle
            style.smoothing = .off // the line had it from the start
            if let hold = tools?.hold, let made = StrokeProcessor.finish(drawn, style: style, rested: rested, hold: hold, zoom: canvas.zoomScale, pages: pages), made.held {
                let add = ShapeRecognizer.recognize(drawn, zoom: canvas.zoomScale).flatMap { thing($0, like: drawn) }
                canvas.add(drawn, as: add == nil ? made.strokes : [], undoManager: history(canvas), and: add)
                return false
            }
            if InputSettings.isOn(InputSettings.inkToDots, in: settings), layout.isBoard, self.pages.first?.paper == .dotted,
               let set = StrokeProcessor.onDots(drawn, from: Board.middle) {
                put(set)
                return false
            }
        }
        put(drawn)
        return true
    }

    /// Whether the pencil tells its force, as its last stroke shows. A touch too short for that says nothing.
    func pencilWrote(_ steps: [HeldFigure.Step]) {
        guard let first = steps.first else { return }
        let presses = steps.contains { abs($0.force - first.force) > 0.005 }
        guard presses || steps.count > 12, presses != settings.object(forKey: InputSettings.pencilPresses) as? Bool else { return }
        settings.set(presses, forKey: InputSettings.pencilPresses)
        Self.whoWritesChanged()
    }

    /// Who writes for the pencil, PencilKit or the app, may be another from here on.
    static func whoWritesChanged() {
        for page in open.allObjects {
            page.things.gate()
            page.handle?.writing.toolChanged()
        }
    }

    private func pressed() {
        guard penDown, ours, let press else { return }
        if held.isOn || filled || ruler.isDrawing { return dropLine() }
        line.go(rest.written, with: press, smoothing: strokeStyle.smoothing, on: canvas)
        quick.count(in: self)
    }

    /// The stroke under the pencil has no line of ours: it was taken away, or is something else now.
    private func dropLine() {
        press = nil
        line.drop()
    }

    // MARK: Filling a closed place

    /// How long a pen rests where it came down before it fills the place around it.
    private static let fillAfter: Duration = .milliseconds(600)

    private func watchForFill() {
        filling?.cancel()
        guard InputSettings.isOn(InputSettings.inkFills, in: settings) else { return }
        filling = Task { [weak self] in
            try? await Task.sleep(for: Self.fillAfter)
            guard !Task.isCancelled, let self, penDown, !held.isOn, !wordMarks.isOn, let first = rest.steps.first?.place,
                  rest.steps.allSatisfy({ hypot($0.place.x - first.x, $0.place.y - first.y) * canvas.zoomScale <= 2 * Rest.slack }), fill(at: first) else { return }
            filled = true
            dropLine()
            held.stopWatching()
            // PencilKit lets go of the dot, and takes no other stroke until the pencil has lifted.
            canvas.drawingGestureRecognizer.isEnabled = false
        }
    }

    /// The closed place around `place` takes the colour in the hand, in one step: the figure or the
    /// fill that is there already, or a new fill under the ink. False where nothing is closed.
    func fill(at place: CGPoint) -> Bool {
        guard let tools, tools.tool.inkType != nil, let slot = ledger.layout.slots.first(where: { $0.frame.contains(place) }) else { return false }
        let at = CGPoint(x: place.x - slot.origin.x, y: place.y - slot.origin.y), colour = tools.style.ink(of: tools.tool)
        // The place is looked for on the page, and on a board, which has no edge, on the screen.
        let part = slot.origin == slot.frame.origin ? slot.frame : visible.intersection(slot.frame).integral
        var shift = CGAffineTransform(translationX: slot.origin.x - part.minX, y: slot.origin.y - part.minY)
        // As they lie on each other, the lowest first.
        var all = PageElements.pile(things.elements(on: slot.id))
        let drawn = all.flatMap(InkFill.walls(of:)).map { InkFill.Wall(way: $0.way.copy(using: &shift) ?? $0.way, width: $0.width) }
        let around = InkFill.outline(around: at.applying(shift), on: part.size, walls: walls(on: part) + drawn)?.map { $0.applying(shift.inverted()) }
        let new = around.flatMap { InkFill.element($0, colour: colour) }
        // One that is there: what fills all of the place, or, where the ink around it is open, what is already filled.
        let there = all.lastIndex { thing in
            guard let shape = thing.shape, !shape.isLine, !thing.locked, ElementGeometry.touches(at, thing, slack: 0, inside: true) else { return false }
            return new.map { InkFill.isSame(ElementGeometry.bounds(of: thing), $0.frame, width: shape.width) } ?? (shape.fill != nil)
        }
        if let there, var shape = all[there].shape {
            shape.fill = colour
            all[there].kind = .shape(shape)
        } else if let new {
            // Over the pictures and the notes it was drawn on, and under all that stands in it.
            let below = all.lastIndex { $0.text?.note != nil || $0.pictureFile != nil ? ElementGeometry.touches(at, $0, slack: 0, inside: true) : false }
            all.insert(new, at: below.map { $0 + 1 } ?? 0)
            for i in all.indices { all[i].z = i }
        } else { return false }
        things.set(all, on: slot.id)
        drawing.feeler.made(at: CGPoint(x: place.x * canvas.zoomScale, y: place.y * canvas.zoomScale))
        return true
    }

    /// The ink of a page as walls, on the page. The dashes of one line are one wall.
    private func walls(on page: CGRect) -> [InkFill.Wall] {
        var walls: [InkFill.Wall] = [], before: (date: Date, end: CGPoint)?
        for stroke in canvas.drawing.strokes where InkPick.near(stroke, page) && stroke.renderBounds.intersects(page) {
            let way = CGMutablePath()
            let date = stroke.path.creationDate
            var last = before.flatMap { $0.date == date && stroke.mask == nil ? $0.end : nil }
            if let last { way.move(to: last) }
            _ = InkPick.seen(of: stroke) { spot in
                let place = CGPoint(x: spot.x - page.minX, y: spot.y - page.minY)
                // What an eraser took is a gap.
                if let last, stroke.mask == nil || hypot(place.x - last.x, place.y - last.y) <= 2 * InkPick.spacing { way.addLine(to: place) } else { way.move(to: place); way.addLine(to: place) }
                last = place
                return false
            }
            before = last.map { (date, $0) }
            walls.append(InkFill.Wall(way: way, width: InkPick.width(of: stroke)))
        }
        return walls
    }

    /// Puts the figure a stroke was meant as on its page, as the thing it is, and chooses it.
    /// Nil when it stays ink.
    private func thing(_ shape: RecognizedShape, like stroke: PKStroke) -> (@MainActor () -> Void)? {
        guard stroke.ink.inkType != .marker, let kind = tools?.tool, kind.inkType != nil, var element = shape.element(style: strokeStyle, of: kind),
              let slot = ledger.layout.slots.first(where: { $0.frame.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) }) else { return nil }
        element.frame.origin.x -= slot.origin.x
        element.frame.origin.y -= slot.origin.y
        return { [weak self] in self?.things.put([element], on: slot.id) }
    }

    /// The pencil is on the page: the canvas told that it draws, or its touch was seen, which
    /// is a moment earlier.
    private var writing: Bool { penDown || rest.pencilDown || held.isOn || wordMarks.isOn || ruler.isDrawing || filled }
    var pencilDown: Bool { penDown || rest.pencilDown }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateContentSize()
        syncUnderlay()
        updateCurrentPage()
        // The zoom is said only while the student pinches.
        guard scrollView.isZooming else { return }
        let words = Words.zoom(scrollView.zoomScale, fit: fitScale)
        if zoomPill.text != words {
            zoomPill.text = words
            zoomPill.bounds.size = CGSize(width: zoomPill.intrinsicContentSize.width + 32, height: Size.control)
        }
        zoomPill.layer.removeAllAnimations()
        zoomPill.alpha = 1
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        UIView.animate(withDuration: 0.25, delay: 0.6, options: .beginFromCurrentState) { self.zoomPill.alpha = 0 }
        lookForContent()
        tellZoom()
        guard !layout.isBoard, let zoom = caught(scale), abs(zoom - scale) > 0.0005 else { return }
        zoomPill.text = Words.zoom(zoom, fit: fitScale)
        canvas.setZoomScale(zoom, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        syncUnderlay()
        updateCurrentPage()
        goOn()
    }

    // The page to open on next time is written when scrolling comes to rest, not on every
    // page that passes by: each write is the whole index.
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        rememberPage()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        opened = nil
        closeArc()
        if canvas.drawingPolicy == .pencilOnly, scrollView.panGestureRecognizer.numberOfTouches == 1, !isReading, tools?.tool.inkType != nil,
           InputSettings.asksWhatWrites(in: settings) { handle?.asksWhatWrites = true }
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        opened = nil
        closeArc()
    }

    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        opened = nil
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { rememberPage() }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        rememberPage()
    }
}

// MARK: The writing window

/// What the writing window (`WritingWindow`) needs of the canvas it writes for.
extension NotebookCanvasView {
    var paper: PKCanvasView { canvas }
    var behind: PageUnderlay { underlay }
    var livePages: [Page] { pages }
    var layout: NotebookLayout { ledger.layout }
    var currentPage: UUID? { current }
    var fit: CGFloat { fitScale }
    var keptSettings: UserDefaults { settings }

    /// The pages, with where writing starts on the paper of each.
    var sheets: [WritingWindowFrame.Sheet] {
        if layout.isBoard, let board = pages.first {
            // A line on a board starts at the sides of what is in view: it has none of its own.
            let here = visible, frame = CGRect(x: 0, y: 0, width: Board.side, height: Board.side)
            let row = board.rows ?? 0
            let line = row > 0 ? Board.middle.y.truncatingRemainder(dividingBy: row) + 8 * row : 0 // as the lines are drawn
            return [WritingWindowFrame.Sheet(id: board.id, frame: frame, firstLine: line, spacing: board.rows,
                                             right: Board.side - here.maxX + Space.s6, left: here.minX + Space.s6)]
        }
        return pages.compactMap { page in
            guard let frame = layout.frame(of: page.id) else { return nil }
            return WritingWindowFrame.Sheet(id: page.id, frame: frame, firstLine: page.topMargin, spacing: page.rows,
                         right: page.printedMargin.map { $0 + Space.s2 } ?? Space.s6, left: Space.s6)
        }
    }

    /// The part of the canvas that nothing covers.
    private var clearPart: CGRect { canvas.bounds.inset(by: canvas.contentInset) }

    /// What is in view of the notebook, in its own space.
    var visible: CGRect {
        guard canvas.zoomScale > 0 else { return .zero }
        return clearPart.applying(CGAffineTransform(scaleX: 1 / canvas.zoomScale, y: 1 / canvas.zoomScale))
    }

    /// Scrolls no more than it takes for `rect` to be in view, with some of the page around it.
    func reveal(_ rect: CGRect) {
        layoutIfNeeded()
        let zoom = canvas.zoomScale
        let place = rect.applying(CGAffineTransform(scaleX: zoom, y: zoom)).insetBy(dx: -Space.s4, dy: -Space.s6)
        let clear = clearPart
        func shift(_ low: CGFloat, _ high: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
            low < from ? low - from : max(0, min(high - to, low - from))
        }
        let by = CGPoint(x: shift(place.minX, place.maxX, clear.minX, clear.maxX), y: shift(place.minY, place.maxY, clear.minY, clear.maxY))
        guard by != .zero else { return }
        let (offset, inset) = (canvas.contentOffset, canvas.contentInset)
        // Never past the page's edge: the room around the rect is not worth that.
        func within(_ value: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat { max(from, min(value, max(from, to))) }
        let next = CGPoint(x: within(offset.x + by.x, -inset.left, canvas.contentSize.width + inset.right - canvas.bounds.width),
                           y: within(offset.y + by.y, -inset.top, canvas.contentSize.height + inset.bottom - canvas.bounds.height))
        guard next != offset else { return }
        canvas.setContentOffset(next, animated: window != nil && !UIAccessibility.isReduceMotionEnabled)
    }

    /// While the window is open the page itself is not written on or zoomed: a tap moves the
    /// window there, and a pinch changes how much of the page it shows.
    func lend(_ on: Bool) {
        penStroke = false // a stroke that was cancelled here is not the one that comes from the window
        if on {
            things.letGo()
            lasso.letGo()
            eraser.stop()
        }
        things.isLent = on
        heldGestures.removeAll { $0 === canvas.pinchGestureRecognizer } // no lift gives it back to the page
        if on { canvas.pinchGestureRecognizer?.isEnabled = false } else { applyPinch() }
        setNeedsLayout()
    }

    /// The last pen, when what is in hand does not write.
    func takePen() {
        guard let tools, !tools.tool.worksInWindow else { return }
        tools.tap(tools.before.inkType == nil ? .ballPen : tools.before)
        followTools()
    }

    /// The pencil lifted from erasing, on the page or in the window: the pen comes back when it was
    /// set so, and the hand feels that it did. `place` is on the page.
    func liftedAfterErasing(at place: CGPoint? = nil) {
        guard !systemTools, tools?.liftedAfterErasing() != nil else { return }
        tookTool(at: place.map { convert(CGPoint(x: $0.x * canvas.zoomScale, y: $0.y * canvas.zoomScale), from: canvas) })
    }

    /// Fingers tapped the window as they do the page.
    func tapped(fingers: Int) {
        if fingers == 2 { twoFingerTap() } else { threeFingerTap() }
    }
}

extension PKContentVersion {
    /// The newest ink this build was tried with: from the angle of a pencil rolled between the
    /// fingers to the flat nib. A later system may know newer inks: raise this only after a try.
    @available(iOS 17.5, *)
    static var ours: PKContentVersion {
        if #available(iOS 26, *) { .version4 } else { .version3 }
    }
}
