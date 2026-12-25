import PencilKit
import UIKit

/// The ruler that lies on the page. It moves and grows with the page, a finger moves it and two
/// turn it (`RulerHand`), and a pen that starts beside it draws along its edge.
///
/// It is a view of the app's own over the canvas. A line that starts away from it is PencilKit's
/// alone: all that is asked of it is where it began.
final class RulerLayer: UIView, UIGestureRecognizerDelegate {
    private let canvas: PKCanvasView
    private let things: ElementLayer
    private let settings: UserDefaults
    private let feeler: Feeler
    private let face = RulerFace()
    private let compass = RulerCompass()
    private let preview = CAShapeLayer()
    private var touch: RulerTouch!
    private var hand = RulerHand()
    private var resting: Task<Void, Never>?
    private var fit: CGFloat = 1

    /// Where it lies on the notebook, whatever the page is shown at. Nil while it is put away.
    private(set) var ruler: Ruler?
    /// Where it was put away from.
    private var last: Ruler?
    /// An angle is being measured with it.
    private(set) var angle: RulerAngle?
    /// The line a pen draws along it: which edge, whether PencilKit has let go of the stroke, and
    /// the pen, which may be out of the hand before the pencil lifts.
    private var line: (side: CGFloat, taken: Bool, steps: [HeldFigure.Step], pen: Nib)?

    /// It was put away with the fingers.
    var onClose: () -> Void = {}
    /// The line between its triangles is to go on the page, drawn by the pen in hand.
    var pen: () -> Nib? = { nil }
    var onStamp: (PKStroke) -> Void = { _ in }
    /// A pen draws along it from here on: nothing else is made of its stroke.
    var onBegan: () -> Void = {}
    /// A pen lifted from a line along it: whoever is told lets PencilKit draw again.
    var onMade: ([PKStroke]) -> Void = { _ in }
    /// How many metres wide the page in view is when it is printed.
    var paperWidth: () -> Double = { 0.21 }
    /// What else its menu offers.
    var moreChoices: () -> [UIMenuElement] = { [] }

    init(things: ElementLayer, canvas: PKCanvasView, feeler: Feeler, settings: UserDefaults) {
        (self.things, self.canvas, self.feeler, self.settings) = (things, canvas, feeler, settings)
        super.init(frame: .zero)
        isHidden = true
        semanticContentAttribute = .forceLeftToRight
        preview.fillColor = nil
        preview.lineCap = .round
        preview.isHidden = true
        preview.actions = ["path": NSNull(), "hidden": NSNull(), "lineWidth": NSNull(), "strokeColor": NSNull()]
        layer.addSublayer(preview)
        addSubview(face)
        addSubview(compass)
        face.choices.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] in $0(self?.choices() ?? []) }])
        face.accessibilityIdentifier = "ruler"
        face.onTurn = { [weak self] in self?.turn(by: $0) }
        touch = RulerTouch(layer: self, drawing: canvas.drawingGestureRecognizer, canvas: canvas)
        touch.delegate = self
        canvas.addGestureRecognizer(touch)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    var isOn: Bool { ruler != nil }
    /// A pen draws along it, and PencilKit has let go of the stroke.
    var isDrawing: Bool { line?.taken ?? false }
    /// A pen came down beside it, and it hears where the pen goes.
    var follows: Bool { line != nil }

    /// The page under it takes every touch; only its menu's key is a control.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isOn, face.choices.bounds.contains(face.choices.convert(point, from: self)) else { return nil }
        return face.choices
    }

    // MARK: On the page and off it

    func show(_ on: Bool) {
        guard on != isOn else { return }
        stopTouches()
        if on {
            ruler = last ?? {
                let reach = PageGeometry.size.width / 2, seen = room.width / max(canvas.zoomScale, 0.01)
                let end = min(reach, seen / 2) / 2
                return Ruler(middle: onPage(CGPoint(x: room.midX, y: room.midY)), reach: reach, half: 0, from: -end, to: end)
            }()
        } else {
            penLifted() // a line under way along it is on the page
            (last, ruler, angle) = (ruler, nil, nil)
            preview.isHidden = true
        }
        isHidden = !on
        face.accessibilityCustomActions = actions()
        follow(fit: fit)
        if on, window != nil { UIAccessibility.post(notification: .layoutChanged, argument: face) }
    }

    /// The part of the screen the ruler's middle stays in.
    private var room: CGRect { bounds.inset(by: UIEdgeInsets(top: canvas.contentInset.top, left: 0, bottom: canvas.contentInset.bottom, right: 0)) }

    private func onPage(_ place: CGPoint) -> CGPoint {
        CGPoint(x: (place.x + canvas.contentOffset.x) / canvas.zoomScale, y: (place.y + canvas.contentOffset.y) / canvas.zoomScale)
    }

    /// The ruler as it is seen now.
    var shown: Ruler? { ruler?.shown(zoom: canvas.zoomScale, offset: canvas.contentOffset) }

    /// The page moved, or was made larger: the ruler with it. It does not leave the screen with
    /// the page: at the edge it stays, and the page goes on under it.
    func follow(fit: CGFloat) {
        self.fit = fit
        guard var ruler, canvas.zoomScale > 0, bounds.width > 0 else { return }
        ruler.half = RulerLook.breadth(canvas.zoomScale / max(fit, 0.01)) / 2 / canvas.zoomScale
        if !hand.isOn {
            let (low, high) = (onPage(room.origin), onPage(CGPoint(x: room.maxX, y: room.maxY)))
            ruler.middle = CGPoint(x: min(max(ruler.middle.x, low.x), high.x), y: min(max(ruler.middle.y, low.y), high.y))
        }
        self.ruler = ruler
        draw()
    }

    /// The screen's words for it as they are now, and where it is.
    private func draw() {
        guard let shown else { return }
        let metric = RulerUnits.chosen(in: settings).isMetric(), scale = RulerScale.chosen(in: settings)
        let paper = paperWidth() / PageGeometry.size.width / canvas.zoomScale
        let turned = angle?.degrees(at: shown.turn) ?? shown.degrees
        UIView.performWithoutAnimation {
            face.show(shown, metres: paper * scale, paper: paper, metric: metric, scale: scale, dark: isOnDark)
            compass.show(shown, degrees: turned, angle: angle, dark: isOnDark)
        }
        face.accessibilityLabel = ToolWords.ruler
        face.accessibilityValue = RulerWords.degrees(turned)
        showLine()
    }

    /// PencilKit shows its ink as on the page in view.
    private var isOnDark: Bool { canvas.overrideUserInterfaceStyle == .dark }

    /// The line that would be stamped, while a triangle is held; and the one a pen draws.
    private func showLine() {
        guard let ruler, let tool = line?.taken == true ? line?.pen : pen(), hand.showsLine || isDrawing else {
            preview.isHidden = true
            return
        }
        let ends: (CGPoint, CGPoint)
        if let line, line.taken {
            let along = line.steps.map { ruler.read($0.place).x }
            ends = ruler.line(along.min() ?? 0, along.max() ?? 0, side: line.side, width: tool.width)
        } else {
            ends = ruler.stamp(width: tool.width)
        }
        let path = CGMutablePath(), zoom = canvas.zoomScale, offset = canvas.contentOffset
        path.addLines(between: [ends.0, ends.1], transform: CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: -offset.x, ty: -offset.y))
        preview.path = path
        preview.lineWidth = tool.width * zoom
        preview.lineCap = tool.inkType == .marker ? .butt : .round
        preview.strokeColor = (isOnDark ? PKInkingTool.convertColor(tool.color, from: .light, to: .dark) : tool.color).cgColor
        preview.opacity = tool.inkType == .marker || !isDrawing ? 0.5 : 1
        preview.isHidden = false
    }

    // MARK: The fingers

    /// A finger on the ruler is the ruler's, and no other layer's.
    func has(_ touch: UITouch) -> Bool {
        touch.type == .direct && (self.touch.has(touch) || shown?.holds(touch.location(in: self)) ?? false)
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard isOn, touch.type == .direct, !things.rests(touch) else { return false }
        let place = touch.location(in: self)
        // The second finger may land beside it: the hand is wider than the ruler.
        return shown?.holds(place, slack: hand.isOn ? RulerLook.reach : 0) ?? false && hitTest(place, with: nil) == nil
    }

    fileprivate func down(_ touch: UITouch) {
        down(ObjectIdentifier(touch).hashValue, at: touch.location(in: self), time: touch.timestamp)
    }

    func down(_ id: Int, at place: CGPoint, time: TimeInterval) {
        guard let shown else { return }
        hand.down(id, on: RulerHand.part(of: shown, at: place, compass: RulerLook.compass / 2), at: place, time: time, ruler: shown)
        showLine()
        resting?.cancel()
        resting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(RulerHand.hold + 0.02))
            guard !Task.isCancelled else { return }
            self?.rested(until: time + RulerHand.hold + 0.01)
        }
    }

    func rested(until time: TimeInterval) {
        if !things.penIsDown, let act = hand.rested(until: time) { perform(act) }
    }

    /// The ruler is held where it is while the pencil draws.
    func move(_ id: Int, to place: CGPoint) {
        guard !things.penIsDown, var shown else { return }
        let was = shown
        let (act, round) = hand.move(id, to: place, ruler: &shown, reference: angle?.reference ?? 0)
        if let act { return perform(act) }
        guard shown != was else { return }
        feeler.snapped(round ? shown.degrees : nil, at: canvas.convert(shown.middle, from: self))
        ruler = shown.onPage(zoom: canvas.zoomScale, offset: canvas.contentOffset)
        draw()
    }

    func up(_ id: Int, time: TimeInterval) {
        guard let shown else { return }
        let act = hand.up(id, time: time, ruler: shown, room: room, measures: angle != nil)
        if !hand.isOn { resting?.cancel() }
        if let act { perform(act) } else { showLine() }
    }

    fileprivate func cancelled() { stopTouches() }

    private func stopTouches() {
        hand.stop()
        resting?.cancel()
        if isOn { follow(fit: fit) }
    }

    func perform(_ act: RulerHand.Act) {
        guard var ruler else { return }
        switch act {
        case .close:
            // Slid out of view it comes back to the middle of the page, and not to where nobody sees it.
            let seen = shown.map { room.contains($0.middle) } ?? false
            show(false)
            if !seen { last = nil }
            return onClose()
        case .stamp: stamp()
        case .measure:
            angle = angle == nil ? RulerAngle(reference: ruler.turn) : nil
            UIAccessibility.post(notification: .announcement, argument: angle == nil ? ToolWords.ruler : RulerWords.angleHint)
        case .complete: angle?.completes.toggle()
        case .reference: angle = RulerAngle(reference: ruler.turn)
        case .turn(let turn):
            ruler.turn = turn
            self.ruler = ruler
        }
        face.accessibilityCustomActions = actions()
        feeler.made(at: canvas.convert(shown?.middle ?? .zero, from: self))
        draw()
    }

    private func stamp() {
        guard let ruler, let tool = pen() else { return }
        let ends = ruler.stamp(width: tool.width)
        let steps = [HeldFigure.Step(place: ends.0, time: 0), HeldFigure.Step(place: ends.1, time: 0.2)]
        guard let drawn = HeldFigure.stroke(steps, tool: tool) else { return }
        onStamp(ShapeRecognizer.stroke(for: .line(ends.0, ends.1), like: drawn))
    }

    // MARK: A pen along its edge

    /// A pen came down on the page. On the ruler, its line is the edge's as it moves; beside it, when
    /// it goes along it: words are still written close to a ruler.
    func penBegan(at first: HeldFigure.Step?) {
        guard let ruler, let first, let drawn = canvas.tool as? PKInkingTool,
              let side = ruler.side(of: first.place, near: RulerLook.near / canvas.zoomScale) else { return }
        line = (side, false, [first], pen() ?? Nib(drawn))
    }

    /// The pen went on; `steps` are all of its stroke.
    func penWent(_ steps: [HeldFigure.Step]) {
        guard let ruler, let line, let first = steps.first, let now = steps.last else { return }
        self.line?.steps = steps
        if line.taken { return showLine() }
        if ruler.holds(first.place) { return take() }
        let (from, to) = (ruler.read(first.place), ruler.read(now.place))
        guard hypot(to.x - from.x, to.off - from.off) * canvas.zoomScale >= RulerLook.settles else { return }
        if abs(to.off - from.off) <= abs(to.x - from.x) * RulerLook.slant { take() } else { self.line = nil }
    }

    /// PencilKit lets go of the stroke, and takes no other until the pencil has lifted.
    private func take() {
        line?.taken = true
        onBegan()
        canvas.drawingGestureRecognizer.isEnabled = false
        showLine()
    }

    /// The pen lifted, or its touch was taken away: either way the line is on the page.
    func penLifted() {
        guard let line else { return }
        self.line = nil
        guard line.taken else { return }
        preview.isHidden = true
        guard let ruler else { return onMade([]) }
        let tool = line.pen
        let along = line.steps.map { step in
            var step = step
            step.place = ruler.line(ruler.read(step.place).x, 0, side: line.side, width: tool.width).0
            return step
        }
        onMade(HeldFigure.stroke(along, tool: tool).map { [$0] } ?? [])
    }

    /// A line the pencil held (`HeldFigure`) is put on the edge when it was drawn along the ruler.
    func settled(_ shape: RecognizedShape) -> RecognizedShape {
        guard case .line(let a, let b) = shape, let ruler, let tool = pen() ?? (canvas.tool as? PKInkingTool).map({ Nib($0) }),
              let edge = ruler.takes(a, b, near: RulerLook.far / canvas.zoomScale, width: tool.width) else { return shape }
        return .line(edge.0, edge.1)
    }

    // MARK: Its menu, and without a hand on the glass

    private func turn(by degrees: CGFloat) {
        guard let turn = ruler?.turn else { return }
        ruler?.turn = ((turn / Ruler.round).rounded() + degrees / Ruler.round) * Ruler.round
        draw()
    }

    private func actions() -> [UIAccessibilityCustomAction] {
        func action(_ name: String, _ act: RulerHand.Act) -> UIAccessibilityCustomAction {
            UIAccessibilityCustomAction(name: name) { [weak self] _ in self?.perform(act); return true }
        }
        return [action(RulerWords.stamp, .stamp), action(RulerWords.angle, .measure)]
            + (angle == nil ? [] : [action(RulerWords.complement, .complete), action(RulerWords.fromHere, .reference)]) + [action(RulerWords.close, .close)]
    }

    private func choices() -> [UIMenuElement] {
        let chosen = RulerUnits.chosen(in: settings), scale = RulerScale.chosen(in: settings)
        let units = RulerUnits.allCases.map { units in
            UIAction(title: RulerWords.name(of: units), state: units == chosen ? .on : .off) { [weak self] _ in
                self?.settings.set(units.rawValue, forKey: RulerUnits.key)
                self?.draw()
            }
        }
        var scales = RulerScale.offered.map { offered in
            UIAction(title: RulerScale.name(offered), state: offered == scale ? .on : .off) { [weak self] _ in self?.setScale(offered) }
        }
        let isOwn = !RulerScale.offered.contains(scale)
        scales.append(UIAction(title: isOwn ? RulerScale.name(scale) : RulerWords.otherScale, state: isOwn ? .on : .off) { [weak self] _ in self?.askForScale() })
        return moreChoices() + [
            UIAction(title: RulerWords.angle, image: UIImage.icon("angle"), state: angle == nil ? .off : .on) { [weak self] _ in self?.perform(.measure) },
            UIMenu(title: RulerWords.units, image: UIImage.icon("ruler"), options: .singleSelection, children: units),
            UIMenu(title: RulerWords.scale, image: UIImage.icon("arrow.up.left.and.arrow.down.right"), options: .singleSelection, children: scales),
            UIAction(title: RulerWords.close, image: UIImage.icon("xmark")) { [weak self] _ in self?.perform(.close) },
        ]
    }

    func setScale(_ scale: Double) {
        settings.set(scale, forKey: RulerScale.key)
        draw()
    }

    private func askForScale() {
        guard let screen = sequence(first: self as UIResponder, next: \.next).compactMap({ $0 as? UIViewController }).first else { return }
        let alert = UIAlertController(title: RulerWords.scale, message: RulerWords.otherScaleHint, preferredStyle: .alert)
        alert.addTextField { [settings] in
            $0.text = RulerScale.name(RulerScale.chosen(in: settings))
            $0.keyboardType = .numbersAndPunctuation
            $0.textAlignment = .center
            $0.accessibilityLabel = RulerWords.scale
        }
        alert.addAction(UIAlertAction(title: RulerWords.cancel, style: .cancel))
        alert.addAction(UIAlertAction(title: RulerWords.done, style: .default) { [weak self, weak alert] _ in
            if let scale = alert?.textFields?.first?.text.flatMap(RulerScale.read) { self?.setScale(scale) }
        })
        screen.present(alert, animated: true)
    }
}

/// The touches on the ruler. It takes a finger as soon as it is down, so the page under the ruler
/// does not scroll; the pencil is never its own.
private final class RulerTouch: UIGestureRecognizer {
    private weak var ruler: RulerLayer?
    private weak var drawing: UIGestureRecognizer?
    private weak var canvas: PKCanvasView?
    private var held: Set<UITouch> = []

    init(layer: RulerLayer, drawing: UIGestureRecognizer, canvas: PKCanvasView) {
        (ruler, self.drawing, self.canvas) = (layer, drawing, canvas)
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    func has(_ touch: UITouch) -> Bool { held.contains(touch) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            held.insert(touch)
            ruler?.down(touch)
        }
        if state == .possible { state = .began }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { ruler?.move(ObjectIdentifier(touch).hashValue, to: touch.location(in: ruler)) }
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            held.remove(touch)
            ruler?.up(ObjectIdentifier(touch).hashValue, time: touch.timestamp)
        }
        if held.isEmpty { state = .ended }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        held.removeAll()
        ruler?.cancelled()
        state = .cancelled
    }

    override func reset() {
        super.reset()
        held.removeAll()
    }

    /// One hand holds the ruler while the pencil draws along it. Where fingers draw too, the
    /// finger that holds the ruler does not.
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { other !== drawing || canvas?.drawingPolicy == .anyInput }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}
