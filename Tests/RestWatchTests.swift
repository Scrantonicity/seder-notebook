import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// Which touch on the canvas writes, and how long it rested at the end of its stroke.
nonisolated struct RestWatchTests {
    let here = CGPoint(x: 300, y: 400)

    @Test func theTouchThatWritesIsWatchedFromWhereItCameToRest() {
        var watch = RestWatch<Int>()
        #expect(watch.restedAtLift(now: 100) == 0) // nothing was written yet
        watch.began(1, pencil: true, at: CGPoint(x: 100, y: 400), time: 10)
        watch.moved(1, to: CGPoint(x: 200, y: 400), time: 10.2)
        watch.moved(1, to: here, time: 10.4)
        watch.moved(1, to: CGPoint(x: 301, y: 400.5), time: 10.9) // a hand is never quite still
        // Still down: how long it has rested by now.
        #expect(abs(watch.restedAtLift(now: 11) - 0.6) < 0.001)
        watch.lifted(1, time: 11.1)
        #expect(abs(watch.restedAtLift(now: 50) - 0.7) < 0.001) // as it was at the lift, whenever it is asked
        // The next stroke is watched anew.
        watch.began(2, pencil: true, at: here, time: 20)
        watch.moved(2, to: CGPoint(x: 400, y: 400), time: 20.3)
        watch.lifted(2, time: 20.3)
        #expect(watch.restedAtLift(now: 50) == 0)
    }

    /// The hand lies down first and stays through the line; the pencil writes stroke after
    /// stroke. It is the pencil that is watched, each time.
    @Test func aHandThatRestsOnTheScreenIsNotThePencil() {
        var watch = RestWatch<Int>()
        watch.began(7, pencil: false, at: CGPoint(x: 600, y: 700), time: 0) // the hand
        watch.began(1, pencil: true, at: CGPoint(x: 100, y: 400), time: 5)
        watch.moved(7, to: CGPoint(x: 640, y: 700), time: 5.1) // the hand shifts: not the stroke
        watch.moved(1, to: here, time: 5.3)
        watch.lifted(1, time: 5.35)
        #expect(abs(watch.restedAtLift(now: 9) - 0.05) < 0.001) // not the five seconds the hand lay there
        // The hand is still down. The pencil writes again, and holds at the end.
        watch.began(2, pencil: true, at: CGPoint(x: 100, y: 450), time: 6)
        watch.moved(2, to: here, time: 6.2)
        watch.lifted(2, time: 7)
        #expect(abs(watch.restedAtLift(now: 9) - 0.8) < 0.001)
        watch.lifted(7, time: 8)
        #expect(abs(watch.restedAtLift(now: 9) - 0.8) < 0.001) // the hand's lift is no stroke's end
    }

    @Test func withNoPencilTheFirstFingerWritesAndASecondOneDoesNot() {
        var watch = RestWatch<Int>()
        watch.began(1, pencil: false, at: CGPoint(x: 100, y: 400), time: 1)
        watch.began(2, pencil: false, at: CGPoint(x: 500, y: 400), time: 1.1)
        watch.moved(1, to: here, time: 1.3)
        watch.moved(2, to: CGPoint(x: 700, y: 100), time: 1.9)
        watch.lifted(2, time: 2)
        watch.lifted(1, time: 2.3)
        #expect(abs(watch.restedAtLift(now: 9) - 1) < 0.001)
    }

    /// There is one pencil. When its last lift was never seen, the next time it comes down is
    /// what is watched, and the canvas is not taken for busy for good.
    @Test func aPencilWhoseLiftWasNotSeenGivesWayToItsNextTouch() {
        var watch = RestWatch<Int>()
        #expect(!watch.pencilDown)
        watch.began(9, pencil: false, at: here, time: 0)
        #expect(!watch.pencilDown) // a hand
        watch.began(1, pencil: true, at: CGPoint(x: 100, y: 400), time: 1)
        #expect(watch.pencilDown)
        watch.began(2, pencil: true, at: here, time: 5) // and 1 never lifted
        watch.began(8, pencil: false, at: CGPoint(x: 600, y: 700), time: 5.1)
        #expect(watch.pencilDown)
        watch.lifted(2, time: 5.6)
        #expect(!watch.pencilDown)
        #expect(abs(watch.restedAtLift(now: 9) - 0.6) < 0.001)
    }

    /// A stroke whose touch was never seen counts as not held, whatever was measured before it.
    @Test func aStrokeWhoseTouchWasNotSeenIsNotHeld() {
        var watch = RestWatch<Int>()
        watch.began(1, pencil: true, at: here, time: 1)
        watch.lifted(1, time: 3)
        #expect(watch.restedAtLift(now: 9) == 2)
        watch.strokeBegan() // the canvas tells of a stroke, and no touch is down
        #expect(watch.restedAtLift(now: 9) == 0)
        // Told while its touch is down: the touch is the stroke's.
        watch.began(2, pencil: true, at: here, time: 10)
        watch.strokeBegan()
        watch.lifted(2, time: 10.9)
        #expect(abs(watch.restedAtLift(now: 20) - 0.9) < 0.001)
    }
}
