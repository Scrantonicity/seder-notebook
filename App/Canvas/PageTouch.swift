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
    private static let slack: (pencil: CGFloat, finger: CGFloat) = (3, 8)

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
            let slack = held.type == .pencil ? Self.slack.pencil : Self.slack.finger
            guard let at = new.last, hypot(at.x - start.x, at.y - start.y) > slack else { return }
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
    /// The last thing felt: the same line is felt once and not at every step along it.
    private var last: AnyHashable?

    init(view: UIView, settings: UserDefaults) {
        self.settings = settings
        // From 17.5 on the pencil that can be felt is the one that moves; before it, the iPad.
        if #available(iOS 17.5, *) {
            let onPage = UICanvasFeedbackGenerator(view: view)
            give = { $0 == .snapped ? onPage.alignmentOccurred(at: $1) : onPage.pathCompleted(at: $1) }
        } else {
            let onPage = UISelectionFeedbackGenerator()
            give = { _, _ in onPage.selectionChanged() }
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
