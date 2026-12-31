import CoreGraphics
import Foundation

/// Which of the touches on the canvas is the one that writes, and how long it had rested when
/// it lifted (`Rest`). A pencil is the one that writes whenever there is one: a hand that lay
/// down on the screen before it, and stays there through a whole line, is not. With no pencil,
/// the first finger is.
nonisolated struct RestWatch<Touch: Hashable> {
    private var rest = Rest()
    private var writing: Touch?
    private var isPencil = false
    /// How long the touch that wrote had rested when it lifted; nil while one is down.
    private var rested: TimeInterval?

    /// The pencil is on the screen.
    var pencilDown: Bool { writing != nil && isPencil }

    /// A touch that writes is on the screen.
    var isDown: Bool { writing != nil }

    /// Whether this is the touch that writes.
    func isWriting(_ touch: Touch) -> Bool { touch == writing }

    /// A touch came down at `point`, in the screen's points, at `time` (a touch's `timestamp`).
    /// There is one pencil: one that comes down is the one that writes, also when the last
    /// one was never seen to lift.
    mutating func began(_ touch: Touch, pencil: Bool, at point: CGPoint, time: TimeInterval) {
        guard writing == nil || pencil else { return }
        (writing, isPencil, rest, rested) = (touch, pencil, Rest(), nil)
        rest.moved(to: point, at: time)
    }

    mutating func moved(_ touch: Touch, to point: CGPoint, time: TimeInterval) {
        if touch == writing { rest.moved(to: point, at: time) }
    }

    mutating func lifted(_ touch: Touch, time: TimeInterval) {
        guard touch == writing else { return }
        rested = rest.rested(until: time)
        writing = nil
    }

    /// The canvas tells that a stroke began. When no touch is followed, the touch that draws
    /// it was not seen, and nothing is known of how it rests: the stroke counts as not held.
    mutating func strokeBegan() {
        if writing == nil { rested = 0 }
    }

    /// How long the touch that wrote the last stroke had rested when it lifted. While it has
    /// not been seen to lift, how long it has rested by `now`.
    func restedAtLift(now: TimeInterval) -> TimeInterval {
        if let rested { return rested }
        guard writing != nil else { return 0 }
        var rest = rest
        return rest.rested(until: now)
    }
}
