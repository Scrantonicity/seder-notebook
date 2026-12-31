import PencilKit
import SwiftUI
import UIKit

/// The lasso: a loop around ink, text, pictures, figures and tape together, and the frame that
/// holds what it went around. The frame is moved, sized and turned as one thing, with one finger, the
/// pencil or two fingers, and never leaves its page. One thing alone is held by `ElementLayer`,
/// with the handles and the keys it has there.
///
/// While something is in the hand the canvas shows the ink without it, and a picture of it goes
/// with the hand. The page's ink is then `whole`: whoever writes the page to its file asks for
/// that, so an app that is stopped in the middle of a move has lost nothing.
final class LassoLayer: UIView, UIGestureRecognizerDelegate {
    let things: ElementLayer
    let canvas: PKCanvasView
    let feeler: Feeler
    let media: URL?
    private let underlay: PageUnderlay
    weak var tools: ToolState?
    let touch = PageTouch()
    let menu = LassoMenu()

    private(set) var selection: PageSelection?
    /// All of the notebook's ink while some of it is in the hand; nil when the canvas has it all.
    private(set) var whole: PKDrawing?

    private struct Loop {
        let page: UUID
        /// On the page.
        var places: [CGPoint]
        var boxed: Bool
        /// How far the hand went, on the screen, and which dash of the line was felt last, and when.
        var gone: CGFloat = 0, dash = 0, felt = 0.0

        /// The way around what is chosen. A box is named by the corner it began at and the one opposite.
        var way: [CGPoint] {
            guard boxed, let a = places.first, let b = places.last else { return places }
            return [a, CGPoint(x: b.x, y: a.y), b, CGPoint(x: a.x, y: b.y)]
        }
    }

    /// What is in the hand, from the moment it moved.
    private struct Carry {
        let grip: ElementGeometry.Grip
        /// The frame where it was taken up, and the ink and the things in it.
        let start: PageElement
        let ink: [PKStroke]
        let elements: [PageElement]
        let picture: UIImageView
        /// Where the picture lies on the page before it is moved.
        let bounds: CGRect
        /// The frame, and the places of the hand, since the hand last changed between one finger and two.
        var base: PageElement
        var from: CGPoint
        var pair: (CGPoint, CGPoint)?
    }

    private var loop: Loop?
    private var carry: Carry?
    /// When each of the chosen strokes was drawn, to find them again after a step back.
    private var moments: [Date] = []
    private var ready: (image: UIImage, bounds: CGRect)?
    private var preparing: Task<Void, Never>?
    private var leaving: (picture: UIView, task: Task<Void, Never>)?
    private var resting: Task<Void, Never>?
    var clock: () -> TimeInterval = CACurrentMediaTime

    private let line = CAShapeLayer()
    private let around = ElementFrame()
    private var bar: UIView?
    private let press = UILongPressGestureRecognizer()
    /// A finger's tap, where only the pencil draws the loop.
    private let tapping = UITapGestureRecognizer()
    private(set) lazy var pasting = UIEditMenuInteraction(delegate: self)
    var pastesAt: ElementLayer.Spot?
    /// The words of the file under the page, for the finger that rests on one.
    var words: WordPick?
    /// Where on the screen the finger is that chooses words; nil when it lifted.
    var wordsWent: (CGPoint?) -> Void = { _ in }
    /// Asked for the writing window, at the place the finger rests on.
    var onWindow: (ElementLayer.Spot) -> Void = { _ in }
    /// Asked for the tools around that place, as a squeeze of a pencil that has one does.
    var onTools: (CGPoint) -> Void = { _ in }
    /// It is asked for by the finger that rests, with no menu first.
    var restOpensWindow = false

    static let grips: [ElementGeometry.Grip] = ElementGeometry.corners + ElementGeometry.sides + [.turn]
    /// A loop that rests this long before it lifts becomes a box.
    static let rests: Duration = .milliseconds(500)
    /// How far from a stroke a tap still takes it, on the screen.
    static let reach: CGFloat = 12
    /// The picture of more strokes than this is made before the hand asks for it.
    static let many = 150
    /// How long the picture stays over the page after it is let go of: the canvas draws in its own time.
    static let settles: Duration = .milliseconds(150)

    init(things: ElementLayer, canvas: PKCanvasView, underlay: PageUnderlay, media: URL?, feeler: Feeler) {
        (self.things, self.canvas, self.underlay, self.media, self.feeler) = (things, canvas, underlay, media, feeler)
        super.init(frame: .zero)
        clipsToBounds = true
        line.fillColor = nil
        line.lineWidth = Thing.line
        line.lineDashPattern = Thing.loopDash.map { $0 as NSNumber }
        layer.addSublayer(line)
        around.isHidden = true
        addSubview(around)
        touch.addTarget(self, action: #selector(touched))
        press.addTarget(self, action: #selector(pressed))
        tapping.addTarget(self, action: #selector(tapped))
        for gesture in [touch, press, tapping] {
            gesture.delegate = self
            canvas.addGestureRecognizer(gesture)
        }
        canvas.addInteraction(pasting)
        touch.joins = { [weak self] in
            guard let self, let down = touch.cameDown else { return false }
            return grip(at: here(down)) != nil
        }
        menu.perform = { [weak self] in self?.perform($0) }
        menu.changed = { [weak self] in self?.arrange() }
        for (name, action) in [(Notification.Name.NSUndoManagerWillUndoChange, #selector(willStep)), (.NSUndoManagerWillRedoChange, #selector(willStep)),
                               (.NSUndoManagerDidUndoChange, #selector(didStep)), (.NSUndoManagerDidRedoChange, #selector(didStep))] {
            NotificationCenter.default.addObserver(self, selector: action, name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    var isOn: Bool { tools?.tool == .lasso }

    /// The canvas scrolled, zoomed, or has other pages.
    func follow() {
        if let selection, things.layout.frame(of: selection.page) == nil { letGo() } else { arrange() }
    }

    func toolChanged() {
        if !isOn { letGo() }
    }

    // MARK: Whose touch it is

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let point = touch.location(in: self)
        if gesture === press {
            // With the lasso, and with a finger wherever it does not write.
            guard isOn || touch.type != .pencil && canvas.drawingPolicy != .anyInput && things.mode == .ink, things.isWriting else { return false }
            return !(touch.type != .pencil && things.isPalm(touch)) && grip(at: point) == nil && !things.holdsChosen(at: point)
        }
        if gesture === tapping { return isOn && things.isWriting && touch.type != .pencil && !things.isPalm(touch) && !takes(touch) && !things.holdsChosen(at: point) }
        return takes(touch)
    }

    /// Whether the lasso draws, or moves what it holds, with this touch.
    func takes(_ touch: UITouch) -> Bool {
        guard isOn, things.isWriting else { return false }
        let point = touch.location(in: self)
        if touch.type != .pencil, things.isPalm(touch) { return false }
        if grip(at: point) != nil { return true }
        // The second finger may come down beside a small frame that the first one holds.
        if touch.type != .pencil, let down = self.touch.cameDown, grip(at: here(down)) != nil { return true }
        return !things.holdsChosen(at: point) && (touch.type == .pencil || canvas.drawingPolicy == .anyInput)
    }

    /// Whether what lies on the page is chosen by the lasso and not by a finger as with the pens.
    func keeps(_ touch: UITouch) -> Bool {
        isOn && things.isWriting && !things.holdsChosen(at: touch.location(in: things))
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gesture === touch && (other === canvas.panGestureRecognizer || other === canvas.pinchGestureRecognizer || canvas.isOwn(other))
    }

    /// Only the bar takes a touch; any other goes on to the canvas.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let bar, !bar.isHidden, bar.frame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }

    @objc private func touched() {
        switch touch.state {
        case .began: start(touch.places, pair: touch.pair)
        case .changed: go(on: touch.places, pair: touch.pair)
        case .ended: if touch.isTap { tap(at: touch.places.last ?? .zero) } else { end(at: touch.places) }
        case .cancelled, .failed: stop()
        default: break
        }
    }

    @objc private func tapped() { tap(at: tapping.location(in: canvas)) }

    @objc private func pressed() {
        let place = press.location(in: canvas), zoom = canvas.zoomScale
        switch press.state {
        case .began:
            if words?.begin(at: CGPoint(x: place.x / zoom, y: place.y / zoom)) != true { offer(at: place) }
        case .changed:
            guard let words, words.isOn else { return }
            words.go(to: CGPoint(x: place.x / zoom, y: place.y / zoom))
            wordsWent(press.location(in: self))
        case .ended:
            wordsWent(nil)
            guard let words, words.isOn, let first = words.lines.first else { return }
            pasting.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: first.midX * zoom, y: first.minY * zoom)))
        default:
            wordsWent(nil)
            words?.letGo()
        }
    }

    /// From the canvas's content to this view's own space.
    func here(_ place: CGPoint) -> CGPoint { convert(place, from: canvas) }

    /// What a touch at `point` of this view holds of the frame.
    func grip(at point: CGPoint) -> ElementGeometry.Grip? {
        guard let selection else { return nil }
        let at = things.point(point, on: selection.page)
        return ElementGeometry.grip(at: ElementGeometry.local(at, in: selection.box), of: selection.box.frame, among: Self.grips,
                                    reach: Thing.handleReach / 2 / things.zoom, stem: Thing.turnStem / things.zoom)
    }

    // MARK: The hand

    /// The places are in the canvas's content, as the touch gives them.
    func start(_ places: [CGPoint], pair: (CGPoint, CGPoint)? = nil) {
        guard let first = places.first else { return }
        things.gatherInk()
        if touch.isPencil { things.penCameDown() }
        if let grip = grip(at: here(first)) {
            pickUp(grip, at: here(first), pair: pair)
        } else {
            letGo()
            things.letGo()
            let at = here(first)
            guard let page = things.spot(at)?.page ?? things.layout.nearestPage(to: (at.y + things.offset.y) / things.zoom) else { return }
            loop = Loop(page: page, places: [], boxed: tools?.style.boxed ?? false)
            feeler.prepare()
        }
        go(on: places, pair: pair)
    }

    func go(on places: [CGPoint], pair: (CGPoint, CGPoint)? = nil) {
        if carry != nil { return places.last.map { hold(here($0), pair: pair.map { (here($0), here($1)) }) } ?? () }
        guard var loop else { return }
        let new = places.map { things.point(here($0), on: loop.page) }
        let last = loop.places.last
        loop.places += new
        for (a, b) in zip([last].compactMap(\.self) + new, new.dropFirst(last == nil ? 1 : 0)) { loop.gone += hypot(b.x - a.x, b.y - a.y) * things.zoom }
        // A dash comes out of the pencil and is felt at once.
        let dash = Int(loop.gone / Thing.loopDash.reduce(0, +)), time = clock()
        if dash > loop.dash, time - loop.felt >= Thing.loopTick, let at = places.last {
            (loop.dash, loop.felt) = (dash, time)
            feeler.snapped(dash, at: at)
        }
        self.loop = loop
        showLoop()
        guard !loop.boxed, let end = new.last, last.map({ hypot($0.x - end.x, $0.y - end.y) * things.zoom > 1 }) ?? true else { return }
        resting?.cancel()
        resting = Task { [weak self] in
            guard (try? await Task.sleep(for: Self.rests)) != nil else { return }
            self?.rested()
        }
    }

    func end(at places: [CGPoint]) {
        go(on: places)
        resting?.cancel()
        if touch.isPencil { things.penLifted() }
        if carry != nil { return drop() }
        guard let loop else { return }
        self.loop = nil
        showLoop()
        take(loop.way, on: loop.page)
        feeler.snapped(nil, at: .zero)
        // It took something: another tick than those of the line.
        if selection != nil || things.chosen != nil, let at = places.last { feeler.made(at: at) }
    }

    /// Something took the touch: what was in the hand is back where it was.
    func stop() {
        resting?.cancel()
        if touch.isPencil { things.penLifted() }
        loop = nil
        showLoop()
        putBack()
    }

    /// The pencil rests at the end of a loop: it is a box from here on, and the pencil has its corner.
    func rested() {
        guard var loop, !loop.boxed, loop.places.count > 2, let box = Track.bounds(loop.places), let at = loop.places.last,
              max(box.width, box.height) * things.zoom > Thing.handleReach else { return }
        let far = CGPoint(x: at.x < box.midX ? box.maxX : box.minX, y: at.y < box.midY ? box.maxY : box.minY)
        (loop.places, loop.boxed) = ([far, CGPoint(x: box.minX + box.maxX - far.x, y: box.minY + box.maxY - far.y)], true)
        self.loop = loop
        feeler.made(at: touch.location(in: canvas))
        showLoop()
    }

    /// A tap takes the one thing under it: ink, or what lies on the page. Beside everything it lets
    /// go. It never opens a text to be typed in.
    func tap(at place: CGPoint) {
        let at = here(place)
        guard grip(at: at) == nil else { return }
        things.gatherInk()
        letGo()
        guard let spot = things.spot(at) else { return things.letGo() }
        if things.toggleTape(at: spot) { return }
        things.letGo()
        let strokes = canvas.drawing.strokes, elements = things.elements(on: spot.page), origin = origin(of: spot.page)
        let on = CGPoint(x: spot.at.x + origin.x, y: spot.at.y + origin.y)
        if let stroke = InkPick.stroke(at: on, reach: Self.reach / things.zoom, in: strokes, when: { lies($0, on: spot.page) }) {
            let all = PageGroup.whole(ink: [stroke], things: [], among: strokes, on: elements) { lies($0, on: spot.page) }
            return choose(ink: all.ink, things: all.things, on: spot.page)
        }
        guard let hit = things.element(at: spot) else { return }
        if hit.locked { return things.choose(hit, on: spot.page) }
        let all = PageGroup.whole(ink: [], things: [hit.id], among: strokes, on: elements) { lies($0, on: spot.page) }
        choose(ink: all.ink, things: all.things, on: spot.page)
    }

    // MARK: Choosing

    func origin(of page: UUID) -> CGPoint { things.layout.origin(of: page) ?? .zero }

    private func lies(_ stroke: PKStroke, on page: UUID) -> Bool { things.layout.page(of: stroke) == page }

    /// Takes what a loop on a page goes around.
    func take(_ way: [CGPoint], on page: UUID) {
        let lines = things.loosen(way, on: page).map { Set([$0]) } ?? []
        let strokes = canvas.drawing.strokes, elements = things.elements(on: page), origin = origin(of: page)
        let ink = InkPick.touched(by: way.map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }, in: strokes) { lies($0, on: page) }
        let all = PageGroup.whole(ink: ink, things: lines.union(PageSelection.things(in: way, of: elements).map(\.id)), among: strokes, on: elements) { lies($0, on: page) }
        choose(ink: all.ink, things: all.things, on: page)
    }

    /// `box`: the frame when it is known, as after it was turned.
    func choose(ink: [Int], things chosen: Set<UUID>, on page: UUID, box: PageElement? = nil) {
        // The same choice after a change keeps its bar as it is.
        let stays = selection?.page == page
        if stays { putBack() } else { letGo() }
        let elements = things.elements(on: page).filter { chosen.contains($0.id) }
        // One thing alone has its own handles and keys. A strip of tape has none there.
        if ink.isEmpty, elements.count == 1, let one = elements.first, one.tape == nil {
            letGo()
            return things.choose(one, on: page)
        }
        let strokes = canvas.drawing.strokes, origin = origin(of: page)
        let boxes = ink.map { strokes[$0].renderBounds.offsetBy(dx: -origin.x, dy: -origin.y) } + elements.map(ElementGeometry.bounds)
        guard let box = box ?? PageSelection.frame(around: boxes) else { return letGo() }
        things.letGo()
        selection = PageSelection(page: page, ink: ink, things: Set(elements.map(\.id)), box: box)
        moments = ink.map { strokes[$0].path.creationDate }
        tell(strokes, elements)
        if bar == nil { makeBar() }
        prepare()
        arrange()
        if !stays { UIAccessibility.post(notification: .layoutChanged, argument: bar) }
    }

    /// Nothing is chosen any more. What was in the hand is back where it was.
    func letGo() {
        resting?.cancel()
        loop = nil
        showLoop()
        putBack()
        guard let selection else { return }
        things.tighten(selection.things)
        preparing?.cancel()
        (self.selection, moments, ready) = (nil, [], nil)
        menu.shown = .keys
        bar?.removeFromSuperview()
        bar = nil
        arrange()
    }

    /// The same choice after the page changed under it; what is not there any more is let go of.
    func refresh(box: PageElement? = nil) {
        guard let selection, carry == nil else { return }
        let strokes = canvas.drawing.strokes
        var ink = selection.ink
        if !zip(ink, moments).allSatisfy({ strokes.indices.contains($0) && strokes[$0].path.creationDate == $1 }) {
            let wanted = Set(moments)
            ink = strokes.indices.filter { wanted.contains(strokes[$0].path.creationDate) && lies(strokes[$0], on: selection.page) }
            guard Set(ink.map { strokes[$0].path.creationDate }) == wanted else { return letGo() }
        }
        guard selection.things.isSubset(of: things.elements(on: selection.page).map(\.id)) else { return letGo() }
        choose(ink: ink, things: selection.things, on: selection.page, box: box)
    }

    @objc private func willStep(_ note: Notification) {
        if note.object as AnyObject? === things.history() { putBack() }
    }

    @objc private func didStep(_ note: Notification) {
        if note.object as AnyObject? === things.history() { refresh() }
    }

    // MARK: In the hand

    private func pickUp(_ grip: ElementGeometry.Grip, at point: CGPoint, pair: (CGPoint, CGPoint)?) {
        guard let selection, carry == nil else { return }
        let page = selection.page, all = canvas.drawing, strokes = all.strokes
        let look = look(of: selection, strokes)
        let (image, bounds) = ready ?? (look.image(), look.bounds)
        dropPicture()
        let picture = UIImageView(image: image)
        picture.bounds.size = bounds.size
        insertSubview(picture, belowSubview: around)
        carry = Carry(grip: grip, start: selection.box, ink: selection.ink.map { strokes[$0] }, elements: look.things, picture: picture, bounds: bounds,
                      base: selection.box, from: things.point(point, on: page), pair: nil)
        if !selection.ink.isEmpty {
            whole = all
            let gone = Set(selection.ink)
            canvas.drawing = PKDrawing(strokes: strokes.indices.filter { !gone.contains($0) }.map { strokes[$0] })
        }
        if !selection.things.isEmpty {
            things.inHand = selection.things
            underlay.refresh()
        }
        arrange()
    }

    private func hold(_ point: CGPoint, pair: (CGPoint, CGPoint)?) {
        guard var carry, var selection else { return }
        let id = selection.page, page = things.size(of: id), at = things.point(point, on: id)
        let two = pair.map { (things.point($0, on: id), things.point($1, on: id)) }
        if (two == nil) != (carry.pair == nil) {
            // A finger came or went: from here on, from where it now lies.
            (carry.base, carry.from, carry.pair) = (selection.box, at, two)
            self.carry = carry
        }
        var (box, lines) = (carry.base, ElementGeometry.Guides())
        let by = CGPoint(x: at.x - carry.from.x, y: at.y - carry.from.y)
        if let two, let from = carry.pair {
            box = PageSelection.pinched(box, from: from, to: two)
        } else {
            // After two fingers, the one that stays moves it, whatever it came down on.
            switch carry.base == carry.start ? carry.grip : .body {
            case .edge(let x, let y): box = ElementGeometry.sized(box, edge: x, y, by: by, proportional: x != 0 && y != 0)
            case .turn: box = ElementGeometry.turned(box, from: carry.from, to: at)
            case .body, .end, .point:
                let others = things.elements(on: id).filter { !selection.things.contains($0.id) && $0.canBeHeld }.map(ElementGeometry.bounds)
                (box, lines) = ElementGeometry.moved(box, by: by, page: page, reach: Space.s1 / things.zoom, others: others, ruling: things.page(id)?.ruling ?? ([], []))
            }
        }
        box = PageSelection.kept(box, was: carry.start, page: page)
        selection.box = box
        self.selection = selection
        let turned = box.angle != carry.base.angle && box.angle.truncatingRemainder(dividingBy: 45) == 0
        feeler.snapped(turned ? AnyHashable(box.angle) : lines == ElementGeometry.Guides() ? nil : AnyHashable(lines), at: canvas.convert(point, from: self))
        things.showGuides(lines, on: id)
        arrange()
    }

    /// The hand let go: ink and things are on the page where they were left, in one step back.
    private func drop() {
        guard let carry, let selection else { return }
        guard selection.box != carry.start else { return putBack() }
        self.carry = nil
        feeler.snapped(nil, at: .zero)
        things.showGuides(ElementGeometry.Guides(), on: nil)
        move(FrameMove(from: carry.start, to: selection.box), to: selection.box)
        leave(carry.picture, over: selection.page)
    }

    /// Moves all that is chosen, and the frame with it.
    func move(_ way: FrameMove, to box: PageElement) {
        guard let selection else { return }
        let all = whole ?? canvas.drawing, strokes = all.strokes, origin = origin(of: selection.page)
        let new = selection.ink.map { way.stroke(strokes[$0], page: origin) }
        let elements = things.elements(on: selection.page).map { selection.things.contains($0.id) ? way.element($0) : $0 }
        let kept = whole
        (whole, things.inHand) = (nil, [])
        if !change(InkChange.swap(selection.ink, of: strokes, for: new), of: kept, elements, on: selection.page), let kept { canvas.drawing = kept }
        refresh(box: box)
    }

    /// One step back that changes ink, things, or both. `whole` as in `PKCanvasView.change`.
    @discardableResult
    func change(_ ink: InkChange, of whole: PKDrawing? = nil, _ elements: [PageElement]? = nil, on page: UUID) -> Bool {
        let same = elements == nil || elements == things.elements(on: page)
        guard !ink.isEmpty || !same else {
            underlay.refresh()
            return true
        }
        let done = canvas.change(ink, of: whole, undoManager: things.history(), and: same ? nil : { [things] in things.set(elements ?? [], on: page) })
        underlay.refresh()
        return done
    }

    /// What is in the hand goes back to where it was taken from, and nothing changed.
    func putBack() {
        if let whole { canvas.drawing = whole }
        whole = nil
        guard let carry else { return }
        self.carry = nil
        selection?.box = carry.start
        things.inHand = []
        things.showGuides(ElementGeometry.Guides(), on: nil)
        underlay.refresh()
        if let selection { leave(carry.picture, over: selection.page) } else { carry.picture.removeFromSuperview() }
        arrange()
    }

    /// The picture stays until the page under it has what it shows.
    private func leave(_ picture: UIView, over page: UUID) {
        dropPicture()
        leaving = (picture, Task { [weak self] in
            try? await Task.sleep(for: Self.settles)
            for _ in 0..<40 where !Task.isCancelled && self?.underlay.isCurrent(page) == false { try? await Task.sleep(for: .milliseconds(50)) }
            if !Task.isCancelled { self?.dropPicture() }
        })
    }

    private func dropPicture() {
        leaving?.task.cancel()
        leaving?.picture.removeFromSuperview()
        leaving = nil
    }

    // MARK: The picture of the choice

    /// All that a picture of chosen ink and things is made of; made away from the main actor when it is much.
    nonisolated struct Look: Sendable {
        let ink: PKDrawing
        let things: [PageElement]
        let paper: PaperColor
        let media: URL?
        let bounds: CGRect
        let scale: CGFloat
        let traits: UITraitCollection

        func image() -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            (format.scale, format.opaque) = (scale, false)
            return UIGraphicsImageRenderer(size: bounds.size, format: format).image { drawn in
                drawn.cgContext.translateBy(x: -bounds.minX, y: -bounds.minY)
                for thing in PageElements.pile(things) { PageImage.draw(thing, on: paper, media: media, in: drawn.cgContext) }
                guard !ink.strokes.isEmpty else { return }
                traits.performAsCurrent { ink.image(from: bounds, scale: scale).draw(in: bounds) }
            }
        }
    }

    func look(of selection: PageSelection, _ strokes: [PKStroke], scale: CGFloat? = nil) -> Look {
        let origin = origin(of: selection.page), page = things.page(selection.page)
        let ink = PKDrawing(strokes: selection.ink.map { strokes[$0] }).transformed(using: CGAffineTransform(translationX: -origin.x, y: -origin.y))
        let elements = things.elements(on: selection.page).filter { selection.things.contains($0.id) }
        // A line's heads and thickness reach out of its box.
        let boxes = elements.map { ElementGeometry.bounds(of: $0).insetBy(dx: -Thing.turnStem, dy: -Thing.turnStem) } + (ink.strokes.isEmpty ? [] : [ink.bounds.insetBy(dx: -2, dy: -2)])
        let bounds = boxes.dropFirst().reduce(boxes.first ?? .zero) { $0.union($1) }.integral
        let sharp = min(scale ?? things.zoom * max(1, traitCollection.displayScale), LiftedElement.longestSide / max(bounds.width, bounds.height, 1))
        return Look(ink: ink, things: elements, paper: page?.paperColor ?? .white, media: media, bounds: bounds, scale: sharp, traits: canvas.traitCollection)
    }

    /// The picture of a page full of writing takes longer than a hand waits: it is made as soon as
    /// the choice is.
    private func prepare() {
        preparing?.cancel()
        ready = nil
        guard let selection, selection.ink.count > Self.many else { return }
        let look = look(of: selection, canvas.drawing.strokes)
        preparing = Task { [weak self] in
            let image = await Self.draw(look)
            if !Task.isCancelled { self?.ready = (image, look.bounds) }
        }
    }

    @concurrent private static func draw(_ look: Look) async -> UIImage { look.image() }

    // MARK: On the screen

    private func showLoop() {
        guard let loop else { return line.path = nil }
        let path = UIBezierPath()
        for (i, place) in loop.way.enumerated() {
            let at = things.onScreen(place, of: loop.page)
            i == 0 ? path.move(to: at) : path.addLine(to: at)
        }
        if loop.boxed { path.close() }
        line.strokeColor = UIColor.objectLine(dark: things.isDark(loop.page)).cgColor
        line.path = path.cgPath
    }

    func arrange() {
        guard let selection else {
            around.isHidden = true
            bar?.isHidden = true
            return
        }
        let (box, zoom) = (selection.box, things.zoom)
        let turn = CGAffineTransform(rotationAngle: box.angle * .pi / 180)
        around.isHidden = false
        around.center = things.onScreen(ElementGeometry.centre(of: box.frame), of: selection.page)
        around.transform = turn
        let size = CGSize(width: box.frame.width * zoom, height: box.frame.height * zoom)
        around.show(CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height), whole: nil, grips: Self.grips, locked: true,
                    dark: things.isDark(selection.page))
        around.march(carry == nil && !UIAccessibility.isReduceMotionEnabled)
        if let carry {
            // ponytail: the picture is stretched with the frame, letters and lines too; they are laid out anew when it is let go of.
            let way = FrameMove(from: carry.start, to: box).way
            carry.picture.center = things.onScreen(ElementGeometry.centre(of: carry.bounds).applying(way), of: selection.page)
            carry.picture.transform = CGAffineTransform(a: way.a * zoom, b: way.b * zoom, c: way.c * zoom, d: way.d * zoom, tx: 0, ty: 0)
        }
        placeBar(around: selection)
    }

    private func makeBar() {
        bar?.removeFromSuperview()
        let made = UIHostingConfiguration { LassoBar(menu: menu) }.margins(.all, 0).makeContentView()
        made.backgroundColor = .clear
        addSubview(made)
        bar = made
    }

    private func placeBar(around selection: PageSelection) {
        guard let bar else { return }
        let top = things.onScreen(.zero, of: selection.page), bounds = ElementGeometry.bounds(of: selection.box), zoom = things.zoom
        var box = CGRect(x: top.x + bounds.minX * zoom, y: top.y + bounds.minY * zoom, width: bounds.width * zoom, height: bounds.height * zoom)
        bar.isHidden = carry != nil || !box.intersects(self.bounds)
        guard !bar.isHidden else { return }
        let stem = ElementGeometry.turned(CGPoint(x: 0, y: selection.box.frame.height / 2 * zoom + Thing.turnStem), by: selection.box.angle)
        box = box.union(CGRect(x: around.center.x + stem.x, y: around.center.y + stem.y, width: 0, height: 0).insetBy(dx: -Thing.handle, dy: -Thing.handle))
        let room = things.barRoom
        bar.frame = ElementLayer.barFrame(around: box, size: LassoBar.size(menu, room: room.width, traits: traitCollection), in: room)
        bringSubviewToFront(bar)
    }

    override var accessibilityElements: [Any]? {
        get { bar.map { $0.isHidden ? [] : [$0] } ?? [] }
        set { super.accessibilityElements = newValue }
    }
}
