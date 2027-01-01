#if canImport(UIKit)
import PencilKit
import SwiftUI
import UIKit

/// The canvas of the strip. It keeps no steps of its own: PencilKit would register each stroke
/// with the window's undo manager, and the stroke would be there twice, once for the strip and
/// once for the page. The page's canvas registers the one step (`WritingWindowStrip.put`).
final class WritingWindowCanvas: InkCanvas {
    override var undoManager: UndoManager? { nil }
    /// The page's canvas stays the first responder: undo and Apple's tools reach the page through it.
    override var canBecomeFirstResponder: Bool { false }
}

/// The enlarged part of the page that the student writes on.
///
/// It is a second canvas with the whole drawing of the notebook in the notebook's own space, at
/// a larger zoom. So a stroke has the page's size and width from the moment it is drawn, and
/// nothing is scaled. The page's drawing is the only one that is saved and that undo knows; the
/// strip is a copy to write on:
///
/// - A stroke that lands here is put at the end of the page's drawing at once, as one step.
///   Nothing is set in the strip for that, so the next stroke can already be under way.
/// - What an eraser did is put in the page's drawing when it lifts, as one step.
/// - Anything else that changes the page's drawing (undo, redo, pages moved) is copied here,
///   and waits while the pencil is down or a stroke has lifted and not landed yet. So the
///   strip's drawing is never set under a stroke.
///
/// ponytail: both canvases hold every stroke of the notebook, and each stroke written here sets
/// the page's drawing once. If a long notebook is slow to write in here, give the strip only
/// the strokes of its own page.
final class WritingWindowStrip: UIView, PKCanvasViewDelegate {
    /// From the pencil's lift to moving on: long enough to go on with a letter or to dot it.
    static let pause: Duration = .milliseconds(450)

    let canvas = WritingWindowCanvas()
    private let underlay = PageUnderlay()
    private let zone = UIView()
    /// The paper and the ink, which move together.
    private let content = UIView()
    private let rest = RestWatcher(target: nil, action: nil)
    /// As on the page: the pen's line under the pencil, its pen while the stroke is the app's own, whether
    /// its touch was taken away, and the pen of a stroke that PencilKit writes too wide.
    let line = PressureLine()
    private var press: Nib?
    private var cut = false
    private var heldGestures: [UIGestureRecognizer] = []
    private var fine: Nib?
    /// The canvas of the page, which owns the ink.
    weak var page: NotebookCanvasView?
    /// The strip has another size.
    var onSize: ((CGSize) -> Void)?
    /// The student wrote in the zone, lifted the pencil and paused.
    var onZone: (() -> Void)?
    /// How long the pencil rested before it lifted. Tests answer for it.
    lazy var restedAtLift: @MainActor () -> TimeInterval = { [rest] in rest.restedAtLift }
    /// The pause after a lift. Tests end it themselves.
    var wait: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// The strokes of the strip that the page has, from the first. Those after it are new.
    private var count = 0
    /// The canvas told that a tool is on it.
    private var down = false
    /// The strokes PencilKit writes here that the page does not have yet, and when the last one lifted.
    private var coming = ComingInk()
    private var liftedAt = Date.distantPast
    /// The page's drawing changed otherwise than by what was written here.
    private var stale = false
    /// The page's drawing is being changed by what was written here.
    private var putting = false
    private var erasing = false
    private var erased = false
    /// Ink reached the zone, and the window did not move since.
    private var reached = false
    /// What is to happen once the stroke under way is in the drawing.
    private var after: [() -> Void] = []
    /// The choices of the pen when its last stroke began, and how long it rested at its end.
    private var style: ToolStyle?
    private var begun = Date()
    private var rested: TimeInterval = 0
    private(set) var pausing: Task<Void, Never>?
    private var shown: WritingWindowFrame?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .desk
        clipsToBounds = true
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.delegate = self
        canvas.isScrollEnabled = false // it moves by its keys and by the frame on the page, never by a hand
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        if #available(iOS 17.5, *) { canvas.maximumSupportedContentVersion = .ours }
        rest.follow(canvas)
        for (fingers, action) in [(2, #selector(twoFingerTap)), (3, #selector(threeFingerTap))] {
            let tap = UITapGestureRecognizer(target: self, action: action)
            tap.numberOfTouchesRequired = fingers
            tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            canvas.addGestureRecognizer(tap)
        }
        zone.backgroundColor = UIColor(Color.link).withAlphaComponent(0.1)
        zone.isUserInteractionEnabled = false
        content.addSubview(underlay)
        content.addSubview(canvas)
        content.addSubview(line)
        rest.isStroking = { [weak self] in self?.down ?? false }
        rest.onSteps = { [weak self] in self?.pressed() }
        rest.onPen = { [weak self] _ in self?.takePencil() }
        rest.onCancel = { [weak self] in self?.cut = true }
        rest.onLift = { [weak self] in
            guard let self else { return }
            liftOwn()
            // As on the page: PencilKit may not tell that it let go of a stroke when the tool was taken from it.
            if down, !canvas.drawingGestureRecognizer.isEnabled { canvasViewDidEndUsingTool(canvas) }
        }
        addSubview(content)
        addSubview(zone)
        isAccessibilityElement = false
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = WindowWords.strip
        canvas.accessibilityIdentifier = "window.strip"
        canvas.accessibilityTraits.insert(.allowsDirectInteraction)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    @objc private func twoFingerTap() { page?.tapped(fingers: 2) }
    @objc private func threeFingerTap() { page?.tapped(fingers: 3) }

    override func layoutSubviews() {
        super.layoutSubviews()
        for view in [content, underlay, canvas] { view.frame = bounds }
        if let shown { show(shown) }
        onSize?(bounds.size)
    }

    // MARK: What it shows

    /// The pencil is on the strip: the canvas told so, or its touch was seen, which is a moment
    /// earlier. The strip does not move and its drawing is not set.
    var writing: Bool { down || rest.pencilDown }
    /// A stroke is under way, or lifted and not in the drawing yet: its steps lie where the pages are now.
    var isBusy: Bool { writing || coming.isLanding }

    /// Opens on `page`, with its drawing, its pages and its tool.
    func begin(on page: NotebookCanvasView) {
        self.page = page
        (stale, reached, coming, erasing, erased) = (true, false, ComingInk(), false, false)
        let behind = page.behind
        (underlay.source, underlay.sourceURL, underlay.elements, underlay.media, underlay.plays) = (behind.source, behind.sourceURL, behind.elements, behind.media, false)
        takeTool()
        showPages()
        sync()
    }

    /// The window closed: the paper's pictures go, and the ink is the page's.
    func end() {
        liftOwn()
        keep()
        pausing?.cancel()
        page = nil
        shown = nil
        count = 0
        canvas.drawing = PKDrawing()
        underlay.show([], layout: NotebookLayout(pages: []))
    }

    func takeTool() {
        guard let page else { return }
        canvas.tool = page.paper.tool
        canvas.drawingPolicy = page.paper.drawingPolicy
        canvas.isRulerActive = page.paper.isRulerActive
        gate()
    }

    /// PencilKit writes only what the app does not.
    private func gate() {
        canvas.drawingGestureRecognizer.isEnabled = press == nil && !(canvas.drawingPolicy == .pencilOnly && page?.ownPen != nil)
    }

    func showPages() {
        guard let page else { return }
        underlay.show(page.livePages, layout: page.layout)
        canvas.overrideUserInterfaceStyle = page.paper.overrideUserInterfaceStyle // black ink reads white on dark paper
    }

    /// Shows the part of the page that `frame` is. The place is set at once, so that the pencil
    /// writes where it touches also when it comes down right after a move.
    func show(_ frame: WritingWindowFrame) {
        shown = frame
        guard let page, bounds.width > 0 else { return }
        if canvas.zoomScale != frame.zoom {
            canvas.minimumZoomScale = min(canvas.minimumZoomScale, frame.zoom)
            canvas.maximumZoomScale = max(canvas.maximumZoomScale, frame.zoom)
            canvas.zoomScale = frame.zoom
            canvas.minimumZoomScale = frame.zoom
            canvas.maximumZoomScale = frame.zoom
        }
        let size = page.layout.contentSize
        let content = CGSize(width: size.width * frame.zoom, height: size.height * frame.zoom)
        if canvas.contentSize != content { canvas.contentSize = content }
        canvas.contentOffset = CGPoint(x: frame.origin.x * frame.zoom, y: frame.origin.y * frame.zoom)
        underlay.sync(contentOffset: canvas.contentOffset, zoomScale: frame.zoom, fit: page.fit)
        line.follow(canvas)
        let width = bounds.width * frame.zone
        zone.frame = CGRect(x: frame.leftward ? 0 : bounds.width - width, y: 0, width: width, height: bounds.height)
    }

    /// The window moved: along a line, what it showed goes out and what it shows now comes in
    /// from the side the line goes to; to another line, the one takes the other's place. Only a
    /// picture of the move, gone the moment the pencil comes down.
    func slide(from old: CGPoint, to new: CGPoint) {
        guard old != new, window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let move = CATransition()
        move.type = old.y == new.y ? .push : .fade
        move.subtype = new.x < old.x ? .fromLeft : .fromRight
        move.duration = 0.2
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        content.layer.add(move, forKey: Self.slideKey)
    }

    private static let slideKey = "slide"

    // MARK: The ink

    /// Runs `step` when no stroke can be hurt by it: now, or once the stroke under way has
    /// lifted and is in the drawing.
    func whenClear(_ step: @escaping () -> Void) {
        guard isBusy else { return step() }
        after.append(step)
        if !down { settle() }
    }

    /// The page's drawing changed. When it was not by a stroke from here, the strip takes it.
    func inkChanged() {
        guard let page, !putting else { return }
        stale = true
        if let manager = page.history(page.paper), manager.isUndoing { reached = false } // what was undone moves nothing
        sync()
    }

    /// The strip takes the page's drawing, when no stroke is under way or about to land.
    private func sync() {
        guard stale, let page else { return }
        guard !isBusy else {
            if !down { settle() } // no lift will be told of: look again after the pause
            return
        }
        (stale, erasing, erased) = (false, false, false)
        let drawing = page.paper.drawing
        count = drawing.strokes.count // before the drawing is set: the canvas tells of it at once
        canvas.drawing = drawing
    }

    /// As on the page (`NotebookCanvasView.takePencil`): the app writes the pen's stroke, and at the lift it
    /// is in the page's drawing.
    private func takePencil() {
        liftOwn() // of a stroke whose lift was never told
        guard let page, let pen = page.ownPen else { return }
        if down { canvasViewDidEndUsingTool(canvas) } // the stroke before, whose end is still to be told
        (press, cut) = (pen, false)
        gate()
        heldGestures = canvas.ownGestures
        heldGestures.forEach { $0.isEnabled = false }
        began()
    }

    func liftOwn() {
        guard let page, let pen = press else { return }
        let steps = rest.written, smoothing = style?.smoothing ?? .off, wasCut = cut
        line.go(steps, with: pen, smoothing: smoothing, on: canvas)
        (press, down, cut) = (nil, false, false)
        heldGestures.forEach { $0.isEnabled = true }
        heldGestures = []
        gate()
        rested = wasCut ? 0 : restedAtLift()
        page.pencilWrote(rest.steps)
        if let drawn = PenPressure.stroke(steps, pen: pen, zoom: canvas.zoomScale, smoothing: smoothing, begun: begun) {
            style?.smoothing = .off // the line had it from the start
            put(drawn, by: pen, on: page)
            stale = true // it is in the page's drawing, and not in this one
        }
        line.lift()
        if wasCut { page.flush() }
        clear()
        settle()
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        if press == nil { began() }
    }

    func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
        if !canvas.rendered(writing: isBusy) { line.rendered() }
    }

    private func began() {
        pausing?.cancel()
        content.layer.removeAnimation(forKey: Self.slideKey)
        down = true
        rest.strokeBegan()
        (erasing, erased) = (canvas.tool is PKEraserTool, false)
        line.drop()
        guard !erasing, let page else { return line.clear() }
        if press == nil {
            line.clear()
            coming.began(after: liftedAt)
        } else {
            coming.beganByApp()
        }
        fine = press == nil ? page.pressurePen.flatMap { $0.isFine ? $0 : nil } : nil
        begun = Date()
        // The stroke before this one, when it is still to land, was drawn with the same pen.
        style = page.tools?.style
        pressed()
    }

    private func pressed() {
        guard down, let press else { return }
        line.go(rest.written, with: press, smoothing: style?.smoothing ?? .off, on: canvas)
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        if erasing {
            erased = true
            coming.giveUp(in: canvas.drawing.strokes) // all that is here goes to the page with it
            if !down { takeErased() }
        } else if !down || coming.isLanding {
            take()
            clear()
        }
        // Else it is the stroke under way, told of before its end is: `canvasViewDidEndUsingTool` takes it.
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        guard press == nil else { return }
        down = false
        rested = restedAtLift()
        if !erasing, rest.isPencil, page?.pressurePen != nil { page?.pencilWrote(rest.steps) }
        if erasing {
            takeErased()
            page?.liftedAfterErasing()
        } else {
            liftedAt = Date()
            coming.lifted(rest.lift, pencil: rest.isPencil, copy: rest.isInk ? underHand : nil)
            take()
        }
        clear()
        settle()
    }

    /// Puts what was written since the last time in the page's drawing.
    private func take() {
        guard let page else { return }
        var strokes = canvas.drawing.strokes
        let there = strokes.count
        guard there > count else {
            if there < count { stale = true } // strokes went, and no eraser took them
            return
        }
        while let late = coming.cameAfterAll(in: strokes) { strokes.remove(at: late.at) } // the page has its copy
        let new = Array(strokes.dropFirst(count))
        count = there
        if !new.isEmpty { _ = coming.landed { new } }
        for stroke in new { put(stroke, on: page) }
        if page.paper.drawing.strokes.count != count { stale = true }
    }

    /// One stroke, as its pen's choices make it: steadied, dashed, or a line or a figure when
    /// the pencil was held still at its end. That last is a second step, as on the page, so
    /// that one undo brings back the stroke as drawn.
    private func put(_ drawn: PKStroke, by pen: Nib? = nil, on page: NotebookCanvasView) {
        let own = fine.flatMap { PenPressure.shaped(drawn, pen: $0.width) }, stroke = own ?? drawn
        if own != nil { stale = true }
        let clean = style.flatMap {
            StrokeProcessor.finish(stroke, style: $0, rested: rested, hold: page.tools?.hold, zoom: canvas.zoomScale, pages: page.layout.slots.map(\.frame))
        }
        let strokes = clean?.held == true ? [stroke] : pen?.cut(stroke) ?? clean?.strokes ?? [stroke]
        let at = page.paper.drawing.strokes.count
        change([], for: strokes, at: at, on: page)
        if let clean {
            stale = true // the page's stroke is not the one drawn here
            if clean.held { page.paper.swapStroke(at: at, for: clean.strokes, undoManager: page.history(page.paper)) }
        }
        if let zone = shown?.zoneRect, stroke.renderBounds.intersects(zone) { reached = true }
    }

    /// The stroke under the hand as the app saw it, when it is PencilKit's to write.
    private var underHand: StrokeCopy? {
        guard press == nil, let page, let begun = coming.under, let tool = canvas.tool as? PKInkingTool else { return nil }
        return rest.seen(by: page.pressurePen ?? Nib(tool, line: style?.line ?? .solid), begun: begun)
    }

    /// The strokes that neither this drawing nor the page's has yet, for the file.
    var unlanded: [StrokeCopy] {
        var all = coming.copies
        if coming.isLeaving, let underHand { all.append(underHand) }
        return all
    }

    /// The app may lose the screen.
    func leave() {
        coming.isLeaving = underHand != nil && !rest.isFromEdge
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil, let last = underHand ?? coming.justTaken { keep(last) }
    }

    /// As on the page (`NotebookCanvasView.keep`): the app's copies of what PencilKit has not put here yet are on the page.
    func keep(_ last: StrokeCopy? = nil) {
        guard let page else { return }
        for copy in coming.take(and: last ?? underHand) {
            change([], for: copy.strokes, at: page.paper.drawing.strokes.count, on: page)
            stale = true
        }
    }

    /// What the eraser left is the page's drawing, as one step. If the page's drawing changed
    /// meanwhile (a tap with two fingers took back a stroke), that stands and the erasing goes.
    private func takeErased() {
        guard erased, !stale, let page else { return }
        erased = false
        let strokes = canvas.drawing.strokes
        count = strokes.count
        change(page.paper.drawing.strokes, for: strokes, at: 0, on: page)
    }

    /// Changes the page's drawing, with the step that takes it back. With no undo manager the
    /// ink is put there all the same.
    private func change(_ old: [PKStroke], for new: [PKStroke], at index: Int, on page: NotebookCanvasView) {
        putting = true
        defer { putting = false }
        if let manager = page.history(page.paper) {
            page.paper.exchange(old, for: new, at: index, manager: manager)
        } else {
            page.paper.drawing = PKDrawing(strokes: page.paper.drawing.strokes.prefix(index) + new)
        }
    }

    /// Nothing is under way: the strip takes what the page has, and what waited happens.
    private func clear() {
        guard !isBusy else { return }
        sync()
        let steps = after
        after = []
        for step in steps { step() }
    }

    /// After the pause: a stroke that lifted and never landed was cancelled, and is no longer
    /// waited for; and when the zone was written in, the window moves on. The pencil coming
    /// down again cancels it, and its lift starts it anew.
    private func settle() {
        pausing?.cancel()
        pausing = Task { [weak self, wait] in
            guard (try? await wait(Self.pause)) != nil, !Task.isCancelled else { return }
            self?.settled()
        }
    }

    private func settled() {
        guard !down else { return }
        if coming.isOverdue { keep() }
        guard !isBusy else { return settle() }
        clear()
        guard reached else { return }
        reached = false
        onZone?()
    }

    /// The window was moved by hand: what is in the zone moves nothing any more.
    func moved() { reached = false }
}
#endif
