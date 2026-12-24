import UIKit

/// The touch of a tool that does not write with ink: one pencil, or one finger. A second finger
/// lets go of it, so two fingers scroll and zoom as always.
final class PageTouch: UIGestureRecognizer {
    /// Every place since the last time it was told, the newest last, in `view`'s own space.
    private(set) var places: [CGPoint] = []
    /// It lifted where it came down.
    private(set) var isTap = false
    private var held: UITouch?
    private var start: CGPoint = .zero

    /// A pencil moves from its first step; a finger only once it is no tap and no second finger comes.
    private static let slack: (pencil: CGFloat, finger: CGFloat) = (3, 8)

    var isPencil: Bool { held?.type == .pencil }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let held {
            if held.type != .pencil, touches.contains(where: { $0.type != .pencil }) {
                state = state == .possible ? .failed : .cancelled
            } else {
                for touch in touches { ignore(touch, for: event) }
            }
            return
        }
        guard touches.count == 1, let touch = touches.first else { return state = .failed }
        (held, start, isTap) = (touch, touch.location(in: view), true)
        places = [start]
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let held, touches.contains(held) else { return }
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
        guard let held, touches.contains(held) else { return }
        places = [held.preciseLocation(in: view)]
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let held, touches.contains(held) else { return }
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        held = nil
        places = []
    }
}

/// What the hand feels when a line snaps or a stroke becomes a figure. The student turns it off
/// in the settings.
enum Feel {
    static let key = "tools.feel"

    static func isOn(_ settings: UserDefaults) -> Bool { settings.object(forKey: key) as? Bool ?? true }
}

final class Feeler {
    private let settings: UserDefaults
    private let onPage: UIFeedbackGenerator
    /// The last thing felt: the same line is felt once and not at every step along it.
    private var last: AnyHashable?

    init(view: UIView, settings: UserDefaults) {
        self.settings = settings
        // From 17.5 on the pencil that can be felt is the one that moves; before it, the iPad.
        onPage = if #available(iOS 17.5, *) { UICanvasFeedbackGenerator(view: view) } else { UISelectionFeedbackGenerator() }
    }

    /// Lies on a line, a side or an angle (`what`); nil when it left it.
    func snapped(_ what: AnyHashable?, at place: CGPoint) {
        defer { last = what }
        guard let what, what != last, Feel.isOn(settings) else { return }
        if #available(iOS 17.5, *), let onPage = onPage as? UICanvasFeedbackGenerator { onPage.alignmentOccurred(at: place) } else { (onPage as? UISelectionFeedbackGenerator)?.selectionChanged() }
    }

    /// A stroke became a figure, a figure was made, or the pencil took another tool.
    func made(at place: CGPoint) {
        guard Feel.isOn(settings) else { return }
        if #available(iOS 17.5, *), let onPage = onPage as? UICanvasFeedbackGenerator { onPage.pathCompleted(at: place) } else { (onPage as? UISelectionFeedbackGenerator)?.selectionChanged() }
    }
}
