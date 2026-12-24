#if canImport(UIKit)
import PencilKit
import SwiftUI

/// The frame on the page that shows what is in the writing window.
///
/// It is dragged to another place, and resized by the grip in the bottom corner where the line
/// goes on. A tap anywhere else on the page brings it there, and a pinch on the page makes it
/// larger or smaller. While it is on the page the pencil does not write there, only in the
/// window; one finger still scrolls.
final class WritingWindowTarget: UIView {
    weak var owner: WritingWindow?
    private let grip = UIView()
    private var zoom: CGFloat = 1
    private var leftward = true
    private var resizing = false
    /// The page's own recognisers while the window is open.
    private var onPage: [UIGestureRecognizer] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(Color.link).withAlphaComponent(0.06)
        layer.borderWidth = Size.ring
        layer.cornerRadius = Radius.small
        grip.backgroundColor = UIColor(Color.link)
        grip.bounds.size = CGSize(width: Space.s4, height: Space.s4)
        grip.layer.cornerRadius = Space.s4 / 2
        grip.isUserInteractionEnabled = false
        addSubview(grip)
        paint()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _: UITraitCollection) in self.paint() }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        isAccessibilityElement = true
        accessibilityLabel = WindowWords.target
        accessibilityHint = WindowWords.targetHint
        accessibilityIdentifier = "window.target"
        accessibilityTraits = .adjustable
        // What the grip and the pinch do, for who cannot drag.
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: WindowWords.larger) { [weak self] _ in self?.resize(by: 1.25) ?? false },
            UIAccessibilityCustomAction(name: WindowWords.smaller) { [weak self] _ in self?.resize(by: 0.8) ?? false },
        ]
    }

    private func resize(by factor: CGFloat) -> Bool {
        guard let owner else { return false }
        owner.grab()
        owner.resize(by: factor)
        owner.letGo()
        return true
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    private func paint() { layer.borderColor = UIColor(Color.link).resolvedColor(with: traitCollection).cgColor }

    /// Comes to lie on `page`, over its canvas.
    func lie(on page: NotebookCanvasView) {
        page.insertSubview(self, aboveSubview: page.paper)
        onPage = [UITapGestureRecognizer(target: self, action: #selector(tapped)),
                  UIPinchGestureRecognizer(target: self, action: #selector(pinched))]
        for recogniser in onPage { page.paper.addGestureRecognizer(recogniser) }
    }

    func leave() {
        for recogniser in onPage { recogniser.view?.removeGestureRecognizer(recogniser) }
        onPage = []
    }

    func show(_ frame: WritingWindowFrame, zoom: CGFloat, offset: CGPoint) {
        (self.zoom, leftward) = (zoom, frame.leftward)
        let rect = frame.rect
        self.frame = CGRect(x: rect.minX * zoom - offset.x, y: rect.minY * zoom - offset.y, width: rect.width * zoom, height: rect.height * zoom)
        grip.center = corner
    }

    private var corner: CGPoint { CGPoint(x: leftward ? 0 : bounds.maxX, y: bounds.maxY) }

    private func isOnGrip(_ point: CGPoint) -> Bool {
        abs(point.x - corner.x) <= Size.control / 2 && abs(point.y - corner.y) <= Size.control / 2
    }

    /// The grip is as easy to hold as any control, also where it is outside the frame.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || isOnGrip(point)
    }

    // MARK: The hand

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        let moved = pan.translation(in: superview)
        switch pan.state {
        case .began:
            // Where the finger came down, not where it is by now.
            let now = pan.location(in: self)
            resizing = isOnGrip(CGPoint(x: now.x - moved.x, y: now.y - moved.y))
            owner?.grab()
            fallthrough
        case .changed:
            if resizing {
                guard let width = owner?.heldWidth, width > 0, zoom > 0 else { return }
                let wider = (leftward ? -moved.x : moved.x) / zoom
                owner?.resize(by: max(width + wider, 1) / width)
            } else {
                owner?.drag(by: CGSize(width: moved.x / zoom, height: moved.y / zoom))
            }
        default:
            owner?.letGo()
        }
    }

    /// Two fingers apart on the page: a larger frame.
    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        switch pinch.state {
        case .began: owner?.grab()
        case .changed: owner?.resize(by: pinch.scale)
        default: owner?.letGo()
        }
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard let paper = tap.view as? PKCanvasView, paper.zoomScale > 0 else { return }
        let point = tap.location(in: paper) // in the scroll view's content, so with its offset
        owner?.move(to: CGPoint(x: point.x / paper.zoomScale, y: point.y / paper.zoomScale))
    }

    override func accessibilityIncrement() { owner?.advance() }
    override func accessibilityDecrement() { owner?.back() }
}
#endif
