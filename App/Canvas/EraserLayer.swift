import PencilKit
import UIKit

/// What the eraser does beyond the canvas' own: a ring that shows its size, a marker that goes
/// before the ink under it or alone, a line of dashes that goes as one, a figure that loses the
/// part it went over, and a clean figure erased when the eraser rests.
///
/// Ink is rubbed out by the canvas' own eraser, which is as fast as writing. Where that would take
/// what has to stay, its step is taken back when the pencil lifts and the right one is put in its
/// place. When it comes down on a marker, or takes the marker alone, this layer holds the touch.
final class EraserLayer: UIView, UIGestureRecognizerDelegate {
    private let things: ElementLayer
    private let canvas: PKCanvasView
    private let feeler: Feeler
    weak var tools: ToolState?
    let touch = PageTouch()

    /// All of the notebook's ink while what the eraser touched is off the canvas; nil when the
    /// canvas has it all. Whoever writes a page to its file asks for this first.
    private(set) var whole: PKDrawing?

    /// A pass that this layer holds.
    private struct Pass {
        let all: PKDrawing
        let strokes: [PKStroke]
        /// The strokes the pass may come to, by their places, and the part of the canvas they were looked for around.
        var near: [Int] = [], part = CGRect.null
        var way: [CGPoint] = []
        var touched: Set<Int> = []
        var pieces: [Int: [PKStroke]] = [:]
    }

    private var pass: Pass?
    /// The ink before a pass of the canvas' own eraser.
    private var before: PKDrawing?
    /// The clean figure the eraser rested on.
    private var figure: [CGPoint]?
    private var resting: Task<Void, Never>?
    /// The markers on the canvas, found when the eraser first asks for them.
    private var markers: [PKStroke]?
    private let ring = CAShapeLayer()
    private let picture = UIImageView()

    /// An eraser of parts that rests this long makes the figure it drew a clean one.
    static let rests: Duration = .seconds(1)
    /// How long the canvas may take to tell of what its own eraser did.
    static let tells: Duration = .milliseconds(400)

    init(things: ElementLayer, canvas: PKCanvasView, feeler: Feeler) {
        (self.things, self.canvas, self.feeler) = (things, canvas, feeler)
        super.init(frame: .zero)
        clipsToBounds = true
        isUserInteractionEnabled = false
        addSubview(picture)
        ring.fillColor = nil
        ring.lineWidth = Thing.line
        ring.isHidden = true
        layer.addSublayer(ring)
        touch.addTarget(self, action: #selector(touched))
        touch.delegate = self
        canvas.addGestureRecognizer(touch)
        for name in [Notification.Name.NSUndoManagerWillUndoChange, .NSUndoManagerWillRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(willStep), name: name, object: nil)
        }
    }

    /// A step back is made on the whole of the ink.
    @objc private func willStep(_ note: Notification) {
        if pass != nil, note.object as? UndoManager === things.history() { stop() }
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    var isOn: Bool { tools?.tool == .eraser }
    /// Its own, also when another tool came to hand in the middle of a pass.
    private var style: ToolStyle { tools?.style(of: .eraser) ?? ToolStyle() }
    /// On the page: the canvas' own eraser is as wide on the screen at every zoom.
    private var width: CGFloat { style.width(of: .eraser) / canvas.zoomScale }
    /// How wide the way of an eraser of whole strokes is: it takes what it touches.
    private var reach: CGFloat { style.eraser == .part ? width : 2 * Space.s1 / things.zoom }

    func inkChanged() { markers = nil }

    // MARK: Whose touch it is

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard isOn, things.isWriting, touch.type == .pencil || canvas.drawingPolicy == .anyInput && !things.isPalm(touch) else { return false }
        return holds(at: touch.preciseLocation(in: canvas))
    }

    /// Whether the pass that begins at `place` of the canvas is this layer's.
    func holds(at place: CGPoint) -> Bool {
        guard isOn else { return false }
        if style.onlyMarker { return true }
        let at = CGPoint(x: place.x / canvas.zoomScale, y: place.y / canvas.zoomScale), half = reach / 2
        let all = markers ?? canvas.drawing.strokes.filter { $0.ink.inkType == .marker }
        markers = all
        return InkPick.stroke(at: at, reach: half, in: all) != nil
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other === canvas.panGestureRecognizer || other === canvas.pinchGestureRecognizer || other === canvas.drawingGestureRecognizer || canvas.isOwn(other)
    }

    @objc private func touched() {
        switch touch.state {
        case .began, .changed: go(on: touch.places)
        case .ended:
            go(on: touch.places)
            end()
        case .cancelled, .failed: stop()
        default: break
        }
    }

    // MARK: A pass of this layer

    /// The eraser is at `places` of the canvas, the newest last.
    func go(on places: [CGPoint]) {
        if pass == nil {
            things.gatherInk()
            let all = canvas.drawing, strokes = all.strokes
            pass = Pass(all: all, strokes: strokes)
            whole = all
        }
        guard var pass, let last = places.last else { return }
        pass.way += places.map { CGPoint(x: $0.x / canvas.zoomScale, y: $0.y / canvas.zoomScale) }
        follow(last)
        if !style.onlyMarker, style.eraser == .whole { places.forEach { things.erase(at: convert($0, from: canvas)) } }
        rub(&pass, figure.map { Track.swath($0, width: width) } ?? Track.swath(pass.way, width: reach))
        self.pass = pass
    }

    /// Takes what the eraser touched for the first time off the canvas, and shows what is left of it.
    private func rub(_ pass: inout Pass, _ gone: CGPath) {
        let box = gone.boundingBoxOfPath, only = style.onlyMarker
        let strokes = pass.strokes
        if !pass.part.contains(box) {
            // With some room, so that a pass that goes on looks again only now and then.
            let part = box.insetBy(dx: -PageGeometry.size.width, dy: -PageGeometry.size.height / 2)
            pass.part = part
            pass.near = strokes.indices.filter { InkPick.near(strokes[$0], part) && (!only || strokes[$0].ink.inkType == .marker) }
        }
        let near = pass.near.filter { strokes[$0].renderBounds.intersects(box) }
        pass.pieces = InkErase.pass(gone, over: strokes, at: near, whole: style.eraser == .whole) { things.layout.page(of: $0) }.pieces
        let touched = Set(pass.pieces.keys)
        if touched != pass.touched {
            pass.touched = touched
            canvas.drawing = PKDrawing(strokes: strokes.indices.filter { !touched.contains($0) }.map { strokes[$0] })
        }
        let left = PKDrawing(strokes: pass.pieces.keys.sorted().flatMap { pass.pieces[$0] ?? [] })
        picture.isHidden = left.strokes.isEmpty
        guard !picture.isHidden else { return }
        // Only what is on the screen is drawn. ponytail: over the ink, not under it, until the pencil lifts.
        let zoom = canvas.zoomScale
        let shown = CGRect(x: canvas.contentOffset.x / zoom, y: canvas.contentOffset.y / zoom, width: bounds.width / zoom, height: bounds.height / zoom)
        let part = left.bounds.intersection(shown)
        guard !part.isEmpty else { return picture.isHidden = true }
        canvas.traitCollection.performAsCurrent { picture.image = left.image(from: part, scale: zoom * traitCollection.displayScale) }
        picture.frame = convert(CGRect(x: part.minX * zoom, y: part.minY * zoom, width: part.width * zoom, height: part.height * zoom), from: canvas)
    }

    /// The eraser lifted from a pass of this layer: one step back for all of it.
    func end() {
        guard let pass else { return }
        let gone = figure ?? pass.way
        let cut = style.onlyMarker || style.eraser == .whole ? [:] : things.rubbed(along: gone, width: width)
        let more = things.leaving(cut)
        (self.pass, whole) = (nil, nil)
        if pass.pieces.isEmpty, more == nil {
            canvas.drawing = pass.all
        } else if !canvas.change(InkChange.recut(pass.pieces, of: pass.strokes), of: pass.all, undoManager: things.history(), and: more) {
            canvas.drawing = pass.all
        }
        clear()
        lifted?()
    }

    /// Nothing was erased: what was taken off is back on the canvas.
    func stop() {
        if let pass { canvas.drawing = pass.all }
        (pass, whole, before) = (nil, nil, nil)
        things.leaveErased()
        clear()
    }

    /// Told when a pass of this layer is over.
    var lifted: (() -> Void)?

    private func clear() {
        resting?.cancel()
        (resting, figure, picture.image) = (nil, nil, nil)
        (picture.isHidden, ring.isHidden) = (true, true)
    }

    // MARK: A pass of the canvas' own eraser

    func canvasBegan() { before = canvas.drawing }

    /// The canvas' own eraser moved to `place` of the canvas.
    func canvasWent(to place: CGPoint, steps: @escaping () -> [CGPoint]) {
        guard before != nil else { return }
        follow(place)
        self.steps = steps
    }

    private var steps: () -> [CGPoint] = { [] }

    /// The canvas' own eraser lifted, after it went along `way`. What it did stays when that is
    /// what the eraser is for; otherwise one step of the right kind comes in its place.
    func canvasLifted(_ way: [CGPoint], unless busy: @escaping () -> Bool) {
        guard let was = before else { return }
        before = nil
        let part = style.eraser == .part, gone = figure ?? way, held = figure != nil
        let swath = Track.swath(gone, width: reach)
        clear()
        let more = things.leaving(part ? things.rubbed(along: gone, width: width) : [:])
        let strokes = was.strokes, box = swath.boundingBoxOfPath
        let near = strokes.indices.filter { InkPick.near(strokes[$0], box) && strokes[$0].renderBounds.intersects(box) }
        let (pieces, own) = InkErase.pass(swath, over: strokes, at: near, whole: !part) { things.layout.page(of: $0) }
        // Its own work is right, or there was no ink: only the things on the page are left to do.
        guard own || held || (more != nil && !pieces.isEmpty) else { return more?() ?? () }
        settle(InkChange.recut(pieces, of: strokes), of: was, strokes, until: ContinuousClock.now + Self.tells, unless: busy, and: more)
    }

    /// Waits until the canvas has closed the step of its own eraser, takes that back, and makes `change`.
    /// A step that stays open for a second is not the eraser's: the ink stays as the canvas left it.
    private func settle(_ change: InkChange, of was: PKDrawing, _ strokes: [PKStroke], until: ContinuousClock.Instant, turns: Int = 66,
                        unless busy: @escaping () -> Bool, and more: (@MainActor () -> Void)?) {
        guard let manager = things.history() else { return more?() ?? () }
        // The pencil is down again: the ink stays as the canvas left it, and is not set under the pencil.
        guard !busy() else { return more?() ?? () }
        // A stroke that was late may have come after them meanwhile: that is no work of the eraser's.
        var isSame: Bool { InkErase.same(Array(canvas.drawing.strokes.prefix(strokes.count)), strokes) }
        let still = isSame
        if manager.groupingLevel > 0 && turns > 0 || still && ContinuousClock.now < until {
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(15))
                self?.settle(change, of: was, strokes, until: until, turns: turns - 1, unless: busy, and: more)
            }
            return
        }
        guard manager.groupingLevel == 0 else { return more?() ?? () }
        if !still {
            guard manager.canUndo, !manager.isUndoing, !manager.isRedoing else { return more?() ?? () }
            (manager as? InkSteps)?.leaveNewestToPencilKit()
            manager.undo()
            guard isSame else {
                // Another step was on top: it is put back, and everything stays as it was.
                if manager.canRedo { manager.redo() }
                return more?() ?? ()
            }
        }
        if !canvas.change(change, undoManager: manager, and: more) { more?() }
    }

    // MARK: The ring

    func follow(_ place: CGPoint) {
        guard style.eraser == .part else { return }
        let at = convert(place, from: canvas)
        if figure == nil {
            let size = width * canvas.zoomScale
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            ring.isHidden = false
            ring.strokeColor = UIColor.secondaryLabel.resolvedColor(with: traitCollection).cgColor
            ring.path = CGPath(ellipseIn: CGRect(x: at.x - size / 2, y: at.y - size / 2, width: size, height: size), transform: nil)
            CATransaction.commit()
        }
        // It rests from its last real step on.
        guard hypot(place.x - restsAt.x, place.y - restsAt.y) > Space.s1 || resting == nil else { return }
        restsAt = place
        resting?.cancel()
        resting = Task { [weak self] in
            try? await Task.sleep(for: Self.rests)
            guard !Task.isCancelled else { return }
            self?.rested()
        }
    }

    private var restsAt: CGPoint = .zero

    /// The eraser of parts rests: what it drew is erased as a clean line or figure.
    func rested() {
        let way = pass?.way ?? steps()
        guard isOn, style.eraser == .part, figure == nil, pass != nil || before != nil,
              let shape = ShapeRecognizer.recognize(way, zoom: canvas.zoomScale) else { return }
        let clean = ShapeRecognizer.outline(of: shape)
        figure = clean
        if var pass {
            rub(&pass, Track.swath(clean, width: width))
            self.pass = pass
        }
        feeler.snapped(AnyHashable(clean.count), at: restsAt)
        feeler.snapped(nil, at: restsAt)
        // The clean figure is shown by its line until the pencil lifts.
        var onScreen = CGAffineTransform(translationX: -canvas.contentOffset.x, y: -canvas.contentOffset.y).scaledBy(x: canvas.zoomScale, y: canvas.zoomScale)
        ring.path = Track.swath(clean, width: width).copy(using: &onScreen)
    }
}

extension ElementLayer {
    /// The figures an eraser of parts went over, page by page, as they are after it: open where it
    /// passed, and gone when nothing is left. A locked one stays. `way` is on the canvas, unzoomed.
    func rubbed(along way: [CGPoint], width: CGFloat) -> [UUID: [PageElement]] {
        guard let box = Track.bounds(way)?.insetBy(dx: -width, dy: -width) else { return [:] }
        var new: [UUID: [PageElement]] = [:]
        for slot in layout.slots where slot.frame.intersects(box) {
            let old = elements(on: slot.id)
            let here = box.offsetBy(dx: -slot.origin.x, dy: -slot.origin.y)
            let left = old.compactMap { element -> PageElement? in
                guard !element.locked, let shape = element.shape, ElementGeometry.bounds(of: element).insetBy(dx: -width, dy: -width).intersects(here) else { return element }
                let own = way.map { ElementGeometry.local(CGPoint(x: $0.x - slot.origin.x, y: $0.y - slot.origin.y), in: element) }
                guard let rest = shape.erased(along: own, width: width, in: element.frame) else { return nil }
                var element = element
                element.kind = .shape(rest)
                return element
            }
            if left != old { new[slot.id] = left }
        }
        return new
    }

    /// The pages without the figures that `way` goes over.
    func under(_ way: [CGPoint], width: CGFloat) -> [UUID: [PageElement]] {
        layout.slots.reduce(into: [:]) { new, slot in
            let old = elements(on: slot.id)
            let left = old.filter { element in
                guard !element.locked, let shape = element.shape else { return true }
                let own = way.map { ElementGeometry.local(CGPoint(x: $0.x - slot.origin.x, y: $0.y - slot.origin.y), in: element) }
                return !Scribble.covered(by: own, width: width, places: Track.dense(shape.traced(in: element.frame), spacing: InkPick.spacing))
            }
            if left != old { new[slot.id] = left }
        }
    }

    /// What puts the pages' things as the eraser left them: those it took whole, and those it cut.
    /// Nil when it went over none. Asked as soon as `cut` is made: what comes to a page from there until this is done stays.
    func leaving(_ cut: [UUID: [PageElement]]) -> (@MainActor () -> Void)? {
        guard !cut.isEmpty || !erased.isEmpty else { return nil }
        let pages = cut.map { (page: $0, was: elements(on: $0), left: $1) }
        return { [weak self] in
            guard let self else { return }
            for (page, was, left) in pages { set(PageElements.changed(elements(on: page), from: was, to: left), on: page) }
            eraserLifted()
            underlay.refresh()
        }
    }

    /// A pass that was given up: what it went over is there again.
    func leaveErased() {
        guard !erased.isEmpty else { return }
        erased = [:]
        arrangeTapes()
        underlay.refresh()
    }
}
