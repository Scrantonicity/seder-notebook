import PencilKit
import UIKit

/// The touch of a tool that does not write with ink: one pencil, or one finger. A second finger
/// lets go of it, so two fingers scroll and zoom as always, unless what the first one holds is held
/// with two (`joins`).
final class PageTouch: UIGestureRecognizer {
    /// Every place since the last time it was told, the newest last, in `view`'s own space.
    private(set) var places: [CGPoint] = []
    /// It lifted where it came down.
    private(set) var isTap = false
    private var held: UITouch?
    private var start: CGPoint = .zero
    /// Whether a second finger may take hold as well.
    var joins: () -> Bool = { false }
    private var other: UITouch?

    /// A pencil moves from its first step; a finger only once it is no tap and no second finger comes.
    static func slack(of touch: UITouch) -> CGFloat { touch.type == .pencil ? 3 : 8 }

    var isPencil: Bool { held?.type == .pencil }
    /// Where the touch came down that is under way.
    var cameDown: CGPoint? { held == nil ? nil : start }
    /// Where both fingers are, while two hold.
    var pair: (CGPoint, CGPoint)? {
        guard let held, let other else { return nil }
        return (held.location(in: view), other.location(in: view))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let held {
            if other == nil, held.type != .pencil, let second = touches.first(where: { $0.type != .pencil }), joins() {
                (other, isTap) = (second, false)
                state = state == .possible ? .began : .changed
                return
            }
            if held.type != .pencil, touches.contains(where: { $0.type != .pencil }) {
                state = state == .possible ? .failed : .cancelled
            } else {
                for touch in touches { ignore(touch, for: event) }
            }
            return
        }
        guard let touch = touches.first else { return state = .failed }
        (held, start, isTap) = (touch, touch.location(in: view), true)
        places = [start]
        guard touches.count > 1 else { return }
        guard touches.count == 2, let second = touches.first(where: { $0 !== touch }), touches.allSatisfy({ $0.type != .pencil }), joins() else { return state = .failed }
        (other, isTap) = (second, false)
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let held, touches.contains(held) || other.map(touches.contains) == true else { return }
        if other != nil {
            places = [held.preciseLocation(in: view)]
            return state = .changed
        }
        let new = (event.coalescedTouches(for: held) ?? [held]).map { $0.preciseLocation(in: view) }
        if state == .possible {
            places += new
            guard let at = new.last, hypot(at.x - start.x, at.y - start.y) > Self.slack(of: held) else { return }
            isTap = false
            state = .began
        } else {
            places = new
            state = .changed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let held, touches.contains(held) || other.map(touches.contains) == true else { return }
        if let two = other, !(touches.contains(held) && touches.contains(two)) {
            // The finger that stays goes on holding.
            (self.held, other) = (touches.contains(held) ? two : held, nil)
            places = [(self.held ?? held).preciseLocation(in: view)]
            return state = .changed
        }
        places = [held.preciseLocation(in: view)]
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let held, touches.contains(held) || other.map(touches.contains) == true else { return }
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        (held, other) = (nil, nil)
        places = []
    }
}

/// The pan that moves and sizes what is chosen. It begins as soon as `PageTouch` does: the
/// system's own waits until the touch is a good way from the corner it came down on.
final class HoldPan: UIPanGestureRecognizer {
    private weak var first: UITouch?
    private var start = CGPoint.zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if first == nil, let touch = touches.first { (first, start) = (touch, touch.location(in: view)) }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard state == .possible, let first, touches.contains(first) else { return }
        let at = first.location(in: view)
        if hypot(at.x - start.x, at.y - start.y) > PageTouch.slack(of: first) { state = .began }
    }

    override func reset() {
        super.reset()
        first = nil
    }
}

extension PKCanvasView {
    /// PencilKit's own recognisers lie in the views inside the canvas. While the app takes the touch
    /// itself the canvas holds the lasso, and its recognisers take the pencil for a loop or a choice
    /// of their own, also with `drawingGestureRecognizer` off: they are to wait for the app's.
    func isOwn(_ gesture: UIGestureRecognizer) -> Bool {
        guard let view = gesture.view else { return false }
        return view !== self && view.isDescendant(of: self)
    }

    /// Those of them that are on. They are switched off while the app writes a stroke itself, or a tool of
    /// its own is in the hand: a pencil that rests on ink, or dots it twice, would choose it.
    /// What it follows a hovering pencil with is not among them (`HoverLayer`).
    var ownGestures: [UIGestureRecognizer] {
        gesturesInside.filter { $0.isEnabled && $0 !== drawingGestureRecognizer && !($0 is UIHoverGestureRecognizer) }
    }

    /// What PencilKit shows its own tip under a hovering pencil by, on or off.
    var ownHovers: [UIGestureRecognizer] { gesturesInside.filter { $0 is UIHoverGestureRecognizer } }

    private var gesturesInside: [UIGestureRecognizer] {
        func inside(_ view: UIView) -> [UIGestureRecognizer] { view.subviews.flatMap { ($0.gestureRecognizers ?? []) + inside($0) } }
        return inside(self)
    }
}

/// What the hand feels when a line snaps, a stroke becomes a figure or the pencil takes another
/// tool. The student turns it off in the settings.
enum Feel {
    static let key = "tools.feel"

    static func isOn(_ settings: UserDefaults) -> Bool { settings.object(forKey: key) as? Bool ?? true }
}

final class Feeler {
    enum Tick { case snapped, made }

    private let settings: UserDefaults
    /// Gives one tick, at a place on the canvas.
    var give: (Tick, CGPoint) -> Void
    /// A tick may be close: the first one comes at once too.
    private(set) var prepare: () -> Void
    /// The last thing felt: the same line is felt once and not at every step along it.
    private var last: AnyHashable?

    init(view: UIView, settings: UserDefaults) {
        self.settings = settings
        // From 17.5 on the pencil that can be felt is the one that moves; before it, the iPad.
        if #available(iOS 17.5, *) {
            let onPage = UICanvasFeedbackGenerator(view: view)
            give = {
                $0 == .snapped ? onPage.alignmentOccurred(at: $1) : onPage.pathCompleted(at: $1)
                onPage.prepare()
            }
            prepare = { onPage.prepare() }
        } else {
            let onPage = UISelectionFeedbackGenerator()
            give = { _, _ in onPage.selectionChanged() }
            prepare = {}
        }
    }

    /// Lies on a line, a side or an angle (`what`); nil when it left it.
    func snapped(_ what: AnyHashable?, at place: CGPoint) {
        defer { last = what }
        guard let what, what != last, Feel.isOn(settings) else { return }
        give(.snapped, place)
    }

    /// A stroke became a figure or took what it went over off the page, a figure was made, or the
    /// pencil holds another tool.
    func made(at place: CGPoint) {
        guard Feel.isOn(settings) else { return }
        give(.made, place)
    }
}
