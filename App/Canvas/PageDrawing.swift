import PencilKit
import UIKit

/// The tools that draw on a page without ink: figures and lines, strips of tape, and the laser,
/// which leaves nothing. Lies over the page and shows what is being drawn until it lifts; then
/// a figure or a strip is on its page (`ElementLayer.put`) and the laser fades.
final class PageDrawing: UIView, UIGestureRecognizerDelegate {
    private let things: ElementLayer
    private let canvas: PKCanvasView
    private let media: URL?
    let feeler: Feeler
    weak var tools: ToolState?
    let touch = PageTouch()
    /// Opens the panel of the tool in hand.
    var showOptions: () -> Void = {}

    /// What is being drawn: on which page, from where, and the places it went through.
    private var stroke: (page: UUID, places: [CGPoint])?
    private var preview: LiftedElement?
    private var draft: PageElement?
    /// The figure that takes every choice made in the shapes tool: the one just drawn, or the one
    /// whose look the student asked to change.
    private(set) var styled: UUID?
    /// The scale of the notebook, that a new measurement is told by.
    var scale: () -> Measure? = { nil }
    /// The line along the known length was drawn: how long it is on the page. It stays in sight
    /// until its true length is told (`forgetKnown`), and then there is none.
    var onKnown: (CGFloat?) -> Void = { _ in }
    private var known: (page: UUID, line: PageElement)?
    private var trails: [CAShapeLayer] = []
    private var fading: Task<Void, Never>?
    private let dot = CALayer()
    private var seen: (offset: CGPoint, zoom: CGFloat) = (.zero, 1)

    /// How large a figure is when the page is only tapped.
    static let ownSize: CGFloat = 120
    /// The laser's trail stays this long after it lifts, and is gone this long after that.
    static let stays: TimeInterval = 1.2
    static let fades: TimeInterval = 0.5

    init(things: ElementLayer, canvas: PKCanvasView, media: URL?, settings: UserDefaults) {
        (self.things, self.canvas, self.media) = (things, canvas, media)
        feeler = Feeler(view: canvas, settings: settings)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        dot.isHidden = true
        layer.addSublayer(dot)
        touch.addTarget(self, action: #selector(touched))
        touch.delegate = self
        canvas.addGestureRecognizer(touch)
        things.toolTakes = { [weak self] in self?.takes($0) ?? false }
        things.onStyle = { [weak self] in
            self?.style($0)
            self?.showOptions()
        }
        things.onSnap = { [weak self] what, place in
            guard let self else { return }
            feeler.snapped(what, at: self.canvas.convert(place, from: self.things))
        }
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    private var kind: ToolKind { tools?.tool ?? .ballPen }
    /// The look things are drawn in: the tool's, or what the measuring asks for.
    private var style: ToolStyle? { tools.map { $0.measuring?.style(over: $0.style) ?? $0.style } }
    private var draws: Bool { kind == .shapes || kind == .tape || kind == .laser }

    // MARK: Whose touch it is

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        takes(touch)
    }

    /// Whether the tool in hand draws with this touch.
    func takes(_ touch: UITouch) -> Bool {
        guard draws, things.isWriting else { return false }
        // The laser is for a finger as well; the rest is where the student writes with.
        if touch.type != .pencil, canvas.drawingPolicy != .anyInput && kind != .laser || things.isPalm(touch) { return false }
        // The chosen thing is moved and sized by what holds it, not drawn over; but a line that
        // holds on starts at its sides.
        let point = touch.location(in: things)
        return !things.holdsChosen(at: point) || kind == .shapes && tools?.style.figure == .connector && things.startsLine(at: point)
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other === canvas.panGestureRecognizer || canvas.isOwn(other)
    }

    @objc private func touched() {
        let places = touch.places
        switch touch.state {
        case .began:
            start(places)
        case .changed: go(on: places)
        case .ended: if touch.isTap { tap(at: places.last ?? .zero) } else { end(at: places) }
        case .cancelled, .failed: stop()
        default: break
        }
    }

    /// From the canvas's content to this view's own space.
    private func here(_ place: CGPoint) -> CGPoint { convert(place, from: canvas) }

    // MARK: Drawing

    func start(_ places: [CGPoint]) {
        things.gatherInk()
        if touch.isPencil { things.penCameDown() } else { things.letGo() }
        guard let first = places.first, let spot = things.spot(here(first)) else { return }
        if kind == .laser { return shine(places, isNew: true) }
        forgetKnown()
        stroke = (spot.page, places.map { things.point(here($0), on: spot.page) })
        show()
    }

    func go(on places: [CGPoint]) {
        if kind == .laser { return shine(places) }
        guard let page = stroke?.page, things.layout.frame(of: page) != nil else { return }
        stroke?.places += places.map { things.point(here($0), on: page) }
        show()
    }

    func end(at places: [CGPoint]) {
        go(on: places)
        if touch.isPencil { things.penLifted() }
        if kind == .laser { return fade() }
        guard let stroke, let draft else { return stop() }
        if let measuring = tools?.measuring {
            guard let shape = draft.shape, shape.extent(in: draft.frame) >= Measure.least else { return stop() }
            if measuring == .scale {
                self.stroke = nil
                known = (stroke.page, draft)
                return onKnown(shape.extent(in: draft.frame))
            }
        }
        stop()
        put(draft, on: stroke.page)
    }

    func stop() {
        if touch.isPencil { things.penLifted() }
        (stroke, draft) = (nil, nil)
        preview?.removeFromSuperview()
        preview = nil
        things.showHolds(nil)
        if !dot.isHidden || !trails.isEmpty { fade() }
    }

    /// The line along the known length has served.
    func forgetKnown() {
        guard known != nil else { return }
        (known, draft) = (nil, nil)
        preview?.removeFromSuperview()
        preview = nil
        onKnown(nil)
    }

    func tap(at place: CGPoint) {
        guard let spot = things.spot(here(place)) else { return }
        if things.toggleTape(at: spot) { return }
        guard kind == .shapes, let style else { return }
        if style.figure == .connector, addCopy(at: spot, style) { return }
        if things.addJoined(at: spot) { return }
        // A tap on a figure takes it; on the bare page it puts one there.
        if things.doing == .chosen { return things.letGo() }
        if let there = things.element(at: spot) { return things.choose(there, on: spot.page) }
        if tools?.measuring != nil { return } // a length is drawn from a place to another
        put(Self.figure(at: spot.at, style: style, on: things.size(of: spot.page)), on: spot.page)
    }

    /// A tap on a place a line can hold puts a copy of that thing beside it, joined to it. The
    /// copy is the chosen one, so that the next tap goes on from there.
    private func addCopy(at spot: ElementLayer.Spot, _ style: ToolStyle) -> Bool {
        let around = things.elements(on: spot.page), reach = Thing.handleReach / 2 / things.zoom
        guard let held = PageElements.hold(at: spot.at, in: around, reach: reach), hypot(held.at.x - spot.at.x, held.at.y - spot.at.y) <= reach,
              let thing = around.first(where: { $0.id == held.hold.id }) else { return false }
        let new = PageElements.joined(thing, by: held.hold, line: Self.body(style), page: things.size(of: spot.page))
        guard !new.isEmpty else { return false }
        things.put(new, on: spot.page)
        styled = nil
        feeler.made(at: touch.location(in: canvas))
        return true
    }

    private func put(_ element: PageElement, on page: UUID) {
        things.put([element], on: page, choosing: element.shape != nil)
        guard let shape = element.shape else { return }
        // A measurement has a look of its own: the figure the tool is on is not for it.
        styled = shape.measure == nil ? things.chosen?.element.id : nil
        if !shape.isLine || shape.start.hold != nil || shape.end.hold != nil { feeler.made(at: touch.location(in: canvas)) }
    }

    /// What was drawn so far, as it will be on the page.
    private func show() {
        guard let stroke, let style, let first = stroke.places.first, let last = stroke.places.last else { return }
        let zoom = things.zoom, size = things.size(of: stroke.page)
        if kind == .tape {
            let straight = style.alwaysStraight
            var track = straight ? [first, ElementGeometry.straightened(from: first, to: last)] : stroke.places
            if !size.isEndless { track = track.map { CGPoint(x: min(max($0.x, 0), size.width), y: min(max($0.y, 0), size.height)) } }
            draft = TapeBody.laid(along: track, width: style.width(of: .tape), colour: style.ink(of: .tape), pattern: style.pattern)
        } else {
            let around = things.elements(on: stroke.page)
            let drawn = Self.figure(from: first, to: last, style: style, among: around, reach: PageElements.holdReach / zoom)
            draft = drawn.element
            if var shape = drawn.element.shape, let measuring = tools?.measuring, measuring != .scale {
                shape.measure = scale()
                draft?.kind = .shape(shape)
            }
            feeler.snapped(drawn.snapped, at: touch.location(in: canvas))
            things.showHolds(style.figure == .connector ? stroke.page : nil, near: last)
        }
        guard let draft else { return }
        if let preview { preview.show(draft) } else {
            let view = LiftedElement(draft, paper: things.page(stroke.page)?.paperColor ?? .white, media: media)
            preview = view
            addSubview(view)
        }
        place(draft, on: stroke.page)
    }

    private func place(_ draft: PageElement, on page: UUID) {
        preview?.place(at: things.onScreen(ElementGeometry.centre(of: draft.frame), of: page), zoom: things.zoom, scale: max(1, traitCollection.displayScale))
    }

    // MARK: What a drag makes

    /// The body of a figure in the tool's own look.
    static func body(_ style: ToolStyle) -> ShapeBody {
        var body = ShapeBody(form: style.figure.form, sides: style.sides, colour: style.ink(of: .shapes), width: style.width(of: .shapes), line: style.line,
                             outlined: style.outlined, fill: style.figure.isLine ? nil : style.fill)
        if style.figure == .arrow || style.figure == .connector { (body.start.head, body.end.head) = (style.startHead, style.endHead) }
        if style.figure == .connector { body.route = style.route }
        return body
    }

    /// The figure from one place to another. A line near a level, an upright or a half-straight
    /// one is that, and a connector's ends hold what they are near; `snapped` says what it took.
    static func figure(from a: CGPoint, to b: CGPoint, style: ToolStyle, among elements: [PageElement] = [],
                       reach: CGFloat = PageElements.holdReach) -> (element: PageElement, snapped: AnyHashable?) {
        var body = body(style)
        guard body.isLine else {
            let frame = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: max(abs(a.x - b.x), 4), height: max(abs(a.y - b.y), 4))
            // Nearly as high as it is wide, it is exactly so.
            let even = frame.width > 24 && abs(frame.width - frame.height) < 6
            let side = max(frame.width, frame.height)
            let box = even ? CGRect(x: b.x < a.x ? a.x - side : a.x, y: b.y < a.y ? a.y - side : a.y, width: side, height: side) : frame
            return (PageElement(frame: box, kind: .shape(body)), even ? "even" : nil)
        }
        var (from, to, snapped) = (a, ElementGeometry.straightened(from: a, to: b), AnyHashable?.none)
        if style.figure == .connector {
            if let held = PageElements.hold(at: a, in: elements, reach: reach) { (body.start.hold, from) = (held.hold, held.at) }
            // The thing it left is not the one it comes to.
            if let held = PageElements.hold(at: b, in: elements, but: body.start.hold?.id, reach: reach) {
                (body.end.hold, to, snapped) = (held.hold, held.at, held.hold)
            } else { to = ElementGeometry.straightened(from: from, to: b) }
        }
        if snapped == nil, to != b { snapped = (atan2(to.y - from.y, to.x - from.x) * 4 / .pi).rounded() }
        let laid = body.laid(from: from, to: to)
        return (PageElement(frame: laid.frame, kind: .shape(laid.body)), snapped)
    }

    /// The figure a tap puts around a place, wholly on the page.
    static func figure(at centre: CGPoint, style: ToolStyle, on page: CGSize) -> PageElement {
        let half = ownSize / 2, line = style.figure.isLine
        let kept = ElementGeometry.onPage(CGRect(x: centre.x - half - 8, y: centre.y - half - 8, width: ownSize + 16, height: ownSize + 16), page: page)
        let x = kept.midX, y = kept.midY
        return figure(from: CGPoint(x: x - half, y: line ? y : y - half), to: CGPoint(x: x + half, y: line ? y : y + half), style: style).element
    }

    // MARK: A figure that is there already

    /// The chosen figure takes the tool's choices from now, and the tool the figure's.
    func style(_ element: PageElement) {
        guard let shape = element.shape, let tools else { return }
        tools.tap(.shapes)
        var style = tools.style
        style.figure = switch shape.form {
        case .line: shape.start.hold != nil || shape.end.hold != nil || shape.route != .straight ? .connector : shape.start.head == .none && shape.end.head == .none ? .line : .arrow
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .triangle: .triangle
        case .star: .star
        case .diamond: .diamond
        case .polygon: .polygon
        }
        (style.sides, style.line, style.outlined, style.fill) = (shape.sides, shape.line, shape.outlined, shape.fill)
        if style.figure == .arrow || style.figure == .connector { (style.startHead, style.endHead) = (shape.start.head, shape.end.head) }
        if style.figure == .connector { style.route = shape.route }
        style.customWidth = shape.width
        style.customColour = shape.colour
        tools.style = style
        styled = element.id
    }

    /// The tool's choices changed: the figure that takes them does.
    func toolChanged() {
        if kind != .laser, isLit { dark() }
        if !draws || kind == .laser, stroke != nil { stop() }
        if tools?.measuring != .scale { forgetKnown() }
        guard kind == .shapes, let style = tools?.style, let chosen = things.chosen, chosen.element.id == styled else { return styled = nil }
        guard let restyled = Self.restyled(chosen.element, style) else { return }
        things.restyle(restyled)
    }

    /// The element in the tool's look, or nil when it is so already. A line does not become a
    /// closed figure and a closed figure no line: the one has ends and the other a box.
    static func restyled(_ element: PageElement, _ style: ToolStyle) -> PageElement? {
        guard let old = element.shape, old.isLine == style.figure.isLine else { return nil }
        var new = body(style)
        var element = element
        (new.text, new.measure) = (old.text, old.measure) // what is written stays, and what it tells
        // So do the corners and the bend that are its own, as long as it is the same figure.
        if new.form == old.form { new.points = old.points }
        if new.route == old.route { new.bend = old.bend }
        if old.isLine {
            (new.start.hold, new.end.hold) = (old.start.hold, old.end.hold)
            let ends = old.ends(in: element.frame)
            let laid = new.laid(from: ends.start, to: ends.end)
            (element.frame, new) = (laid.frame, laid.body)
        }
        element.kind = .shape(new)
        if new.form != old.form, let lines = element.laidLetters() {
            element.frame.size.height = element.height(ofLines: lines.layout.height, least: element.frame.height)
        }
        return new == old ? nil : element
    }

    // MARK: The laser

    /// Told what is lit, each time it changes, while an audience watches.
    var onLight: (([CALayer]) -> Void)?

    private var light: UIColor {
        let ink = tools?.style.ink(of: .laser) ?? [1, 0, 0, 1]
        return UIColor(red: ink[0], green: ink[1], blue: ink[2], alpha: 1)
    }

    private func shine(_ places: [CGPoint], isNew: Bool = false) {
        guard let tools, let last = places.last else { return }
        defer { onLight?(trails + [dot]) }
        fading?.cancel()
        let width = tools.style.width(of: .laser)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if tools.style.dot {
            let side = width * 2.5, at = here(last)
            dot.frame = CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side)
            (dot.cornerRadius, dot.backgroundColor) = (side / 2, light.cgColor)
            (dot.shadowColor, dot.shadowOpacity, dot.shadowRadius, dot.shadowOffset) = (light.cgColor, 0.8, width, .zero)
            dot.isHidden = false
            return
        }
        // The lines before this one stay until it lifts, and go with it.
        for trail in trails { trail.removeAllAnimations() }
        if isNew || trails.isEmpty {
            let trail = CAShapeLayer()
            (trail.fillColor, trail.strokeColor, trail.lineWidth, trail.lineCap, trail.lineJoin) = (nil, light.cgColor, width, .round, .round)
            (trail.shadowColor, trail.shadowOpacity, trail.shadowRadius, trail.shadowOffset) = (light.cgColor, 0.8, width, .zero)
            let path = CGMutablePath()
            path.move(to: here(places[0]))
            trail.path = path
            layer.addSublayer(trail)
            trails.append(trail)
        }
        guard let trail = trails.last, let path = trail.path?.mutableCopy() else { return }
        for place in places { path.addLine(to: here(place)) }
        trail.path = path
    }

    private func fade() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.isHidden = true
        CATransaction.commit()
        onLight?(trails)
        guard !trails.isEmpty else { return }
        fading?.cancel()
        fading = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(Self.stays))) != nil, let self else { return }
            for trail in trails {
                let gone = CABasicAnimation(keyPath: "opacity")
                (gone.fromValue, gone.toValue, gone.duration) = (1, 0, Self.fades)
                (gone.fillMode, gone.isRemovedOnCompletion) = (.forwards, false)
                trail.add(gone, forKey: "fade")
            }
            guard (try? await Task.sleep(for: .seconds(Self.fades))) != nil else { return }
            self.dark()
        }
    }

    /// The laser is out at once: the page moved under it, or another tool is in hand.
    func dark() {
        fading?.cancel()
        for trail in trails { trail.removeFromSuperlayer() }
        trails = []
        dot.isHidden = true
        onLight?([])
    }

    /// The canvas scrolled or zoomed: what the laser showed is no longer where it was.
    func pageMoved(to offset: CGPoint, zoom: CGFloat) {
        // Its page went from under the hand: what was drawn so far stays with it (`end`), and is not
        // seen over another one.
        if let known, things.layout.frame(of: known.page) == nil { forgetKnown() }
        if let stroke, preview != nil, things.layout.frame(of: stroke.page) == nil {
            preview?.removeFromSuperview()
            preview = nil
            things.showHolds(nil)
        }
        guard seen.offset != offset || seen.zoom != zoom else { return }
        seen = (offset, zoom)
        if let known { place(known.line, on: known.page) }
        if isLit { dark() }
    }

    var isLit: Bool { !trails.isEmpty || !dot.isHidden }
}
