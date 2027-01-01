import PencilKit
import UIKit

/// What a pencil shows while it hovers over the page: the tip of the tool in hand at its true
/// width, how much the eraser rubs out, and the stroke or the thing the eraser or the lasso would
/// take. It is gone the moment the pencil touches, and does nothing while a line is drawn.
final class HoverLayer: UIView {
    private let things: ElementLayer
    private let canvas: PKCanvasView
    private let settings: UserDefaults
    private let mark = CAShapeLayer()
    /// Nil with Apple's tray, whose pens PencilKit shows as they write. Set again with every other tool in hand.
    weak var tools: ToolState? { didSet { quietCanvas() } }
    /// The pencil is on the page: what hovers then is not shown.
    var isBusy: () -> Bool = { false }

    /// The ink around `part` of the canvas as it was when the pencil came near, read once.
    private var near: (part: CGRect, strokes: [PKStroke])?
    /// Where what is taken was last looked for, on the screen, and what was found.
    private var looked: (at: CGPoint, path: CGPath?)?

    init(things: ElementLayer, canvas: PKCanvasView, settings: UserDefaults) {
        (self.things, self.canvas, self.settings) = (things, canvas, settings)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        clipsToBounds = true
        mark.actions = ["path": NSNull(), "hidden": NSNull(), "lineWidth": NSNull(), "strokeColor": NSNull(), "fillColor": NSNull()]
        mark.isHidden = true
        mark.lineCap = .round
        mark.lineJoin = .round
        layer.addSublayer(mark)
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered))
        hover.allowedTouchTypes = [UITouch.TouchType.pencil.rawValue as NSNumber]
        hover.cancelsTouchesInView = false
        canvas.addGestureRecognizer(hover)
        things.onMode = { [weak self] in self?.quietCanvas() }
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    /// What is shown now, on the screen.
    var shown: CGPath? { mark.isHidden ? nil : mark.path }

    func inkChanged() { (near, looked) = (nil, nil) }

    /// PencilKit shows a tip and a shadow of its own, as wide as its own pen: right for the tools that it writes itself,
    /// and wrong for the ballpoint, of whose finer widths and curve it knows nothing. There is no switch for it, but what
    /// it follows is a hover recogniser in the views inside the canvas. It makes that one when it likes, so it is looked
    /// for whenever a pencil comes near.
    private func quietCanvas() {
        let shows = tools.map { HoverMark.isCanvasOwn($0.tool) && things.mode == .ink && HoverChoice.chosen(in: settings) != .off } ?? true
        canvas.ownHovers.forEach { $0.isEnabled = shows }
    }

    @objc private func hovered(_ hover: UIHoverGestureRecognizer) {
        if hover.state == .began { quietCanvas() }
        guard hover.state == .began || hover.state == .changed else { return leave() }
        var roll: CGFloat = 0, iPad = true
        if #available(iOS 17.5, *) { (roll, iPad) = (hover.rollAngle, UIPencilInteraction.prefersHoverToolPreview) }
        show(at: hover.location(in: self), angle: HoverMark.angle(roll: roll, azimuth: hover.azimuthAngle(in: self)), asOnTheIPad: iPad)
    }

    func leave() {
        mark.isHidden = true
        inkChanged()
    }

    func show(at place: CGPoint, angle: CGFloat, asOnTheIPad iPad: Bool) {
        guard let tools, !isBusy(), things.mode == .ink, HoverChoice.chosen(in: settings).isOn(asOnTheIPad: iPad),
              let what = HoverMark.of(tools.tool, tools.style, canvasShows: iPad) else { return mark.isHidden = true }
        let quiet = UIColor.secondaryLabel.resolvedColor(with: traitCollection).cgColor
        switch what {
        case .tip(let width, let broad):
            let ink = tools.shown(tools.style.ink(of: tools.tool))
            mark.path = HoverMark.nib(max(width * things.zoom, 1), at: place, angle: broad ? angle : nil)
            (mark.fillColor, mark.strokeColor, mark.lineWidth) = (UIColor(red: ink[0], green: ink[1], blue: ink[2], alpha: ink[3]).cgColor, nil, 0)
        case .ring(let width):
            mark.path = HoverMark.nib(width, at: place, angle: nil)
            (mark.fillColor, mark.strokeColor, mark.lineWidth) = (nil, quiet, Thing.line)
        case .taken:
            if looked.map({ hypot($0.at.x - place.x, $0.at.y - place.y) > 2 }) ?? true { looked = (place, taken(at: place)) }
            mark.path = looked?.path
            (mark.fillColor, mark.strokeColor, mark.lineWidth) = (nil, UIColor.objectLine(dark: canvas.overrideUserInterfaceStyle == .dark).withAlphaComponent(0.45).cgColor, Space.s1)
        }
        mark.isHidden = mark.path == nil
    }

    /// Along the stroke that a touch here would take, or around the thing: the ink goes before
    /// what lies under it, as with a touch.
    private func taken(at place: CGPoint) -> CGPath? {
        guard let spot = things.spot(place), let page = things.layout.origin(of: spot.page), let tool = tools?.tool else { return nil }
        let zoom = things.zoom, at = CGPoint(x: spot.at.x + page.x, y: spot.at.y + page.y)
        if near?.part.contains(at) != true {
            let part = CGRect(origin: at, size: .zero).insetBy(dx: -PageGeometry.size.width, dy: -PageGeometry.size.height / 2)
            near = (part, canvas.drawing.strokes.filter { InkPick.near($0, part) })
        }
        let ink = near?.strokes ?? []
        let onlyMarker = tool == .eraser && tools?.style.onlyMarker == true
        var onScreen = CGAffineTransform(translationX: -things.offset.x, y: -things.offset.y).scaledBy(x: zoom, y: zoom)
        let path = CGMutablePath()
        if let index = InkPick.stroke(at: at, reach: (tool == .lasso ? LassoLayer.reach : Space.s1) / zoom, in: ink, when: { !onlyMarker || $0.ink.inkType == .marker }) {
            let places = InkPick.places(of: ink[index])
            guard places.count > 1 else { return places.first.map { HoverMark.nib(Space.s2, at: $0.applying(onScreen), angle: nil) } }
            path.addLines(between: places, transform: onScreen)
            return path
        }
        guard !onlyMarker, let thing = tool == .eraser ? things.rubbed(at: spot).last : things.element(at: spot) else { return nil }
        onScreen = CGAffineTransform(translationX: page.x, y: page.y).concatenating(onScreen)
        path.addLines(between: [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { ElementGeometry.place(x: $0.0, y: $0.1, of: thing) }, transform: onScreen)
        path.closeSubpath()
        return path
    }
}
