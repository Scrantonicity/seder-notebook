import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The arc around the pencil's tip: which tools stand in it, and where.
struct PencilArcTests {
    @Test func aPlaceTakesAnotherToolOrStaysEmpty() {
        var arc = PencilArc()
        #expect(arc.slots == [.ballPen, .pencil, .highlighter, .eraser, .lasso])
        arc.put(.shapes, at: 1)
        #expect(arc.slots == [.ballPen, .shapes, .highlighter, .eraser, .lasso])
        // One that stands elsewhere changes places with it: no tool twice, none lost.
        arc.put(.eraser, at: 0)
        #expect(arc.slots == [.eraser, .shapes, .highlighter, .ballPen, .lasso])
        arc.put(nil, at: 2)
        #expect(arc.slots == [.eraser, .shapes, nil, .ballPen, .lasso])
        arc.move(2, to: 4)
        #expect(arc.slots == [.eraser, .shapes, .lasso, .ballPen, nil])
        arc.put(.pencil, at: 9)
        #expect(arc.slots.count == 5)
    }

    @Test func itIsKeptAndReadFromOtherBuilds() {
        var arc = PencilArc()
        arc.put(nil, at: 3)
        arc.followsBar = true
        #expect(PencilArc(kept: arc.kept) == arc)
        #expect(PencilArc(kept: nil) == PencilArc())
        // A tool this build does not know, one that stands twice, and fewer places than there are.
        let read = PencilArc(kept: ["tools": ["ballPen", "laser of tomorrow", "ballPen"]])
        #expect(read.slots == [.ballPen, nil, nil, nil, nil] && !read.followsBar)
    }

    @Test func itFollowsTheBar() {
        var arc = PencilArc()
        arc.followsBar = true
        #expect(arc.shown(bar: [.lasso, .eraser]) == [.lasso, .eraser, nil, nil, nil])
        #expect(arc.shown(bar: [.fountainPen, .ballPen, .pencil, .eraser, .lasso, .shapes]) == [.fountainPen, .ballPen, .pencil, .eraser, .lasso])
    }

    @Test func everyKeyStandsOnThePageWhereverThePencilIs() {
        let room = CGRect(x: 0, y: 60, width: 590, height: 700)
        for x in stride(from: CGFloat(0), through: 590, by: 59) {
            for y in stride(from: CGFloat(60), through: 760, by: 70) {
                let plan = ArcPlan(count: 8, linesAfter: [0, 5], around: CGPoint(x: x, y: y), in: room)
                #expect(plan.keys.count == 8 && plan.lines.count == 2)
                #expect(plan.keys.allSatisfy { room.insetBy(dx: 22, dy: 22).contains($0) }, "\(x), \(y)")
                // No two keys lie on one another.
                #expect(zip(plan.keys, plan.keys.dropFirst()).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) >= 44 })
                #expect(room.contains(plan.panel(CGSize(width: 368, height: 148), in: room)))
            }
        }
    }

    @Test func itOpensOverThePencilFromRightToLeft() {
        let tip = CGPoint(x: 400, y: 500)
        let plan = ArcPlan(count: 8, linesAfter: [0, 5], around: tip, in: CGRect(x: 0, y: 0, width: 800, height: 1000))
        #expect(plan.keys.allSatisfy { abs(hypot($0.x - tip.x, $0.y - tip.y) - ArcPlan.radius) < 0.01 })
        // The key that takes back is at the right end, and stands further from its neighbour than the tools do.
        #expect(plan.keys[0].x > tip.x && plan.keys[7].x < tip.x && plan.keys[3].y < tip.y)
        let apart = zip(plan.keys, plan.keys.dropFirst()).map { hypot($0.x - $1.x, $0.y - $1.y) }
        #expect(apart[0] > apart[1] + 8 && apart[5] > apart[4] + 8)
        // The band takes a touch, between two keys too; at the tip and past the band the page is written on.
        #expect(plan.takes(plan.keys[2]) && plan.takes(plan.lines[0].at) && !plan.takes(tip))
        #expect(!plan.takes(CGPoint(x: tip.x, y: tip.y + ArcPlan.radius)) && !plan.takes(CGPoint(x: tip.x, y: tip.y - ArcPlan.radius - ArcPlan.band)))
        #expect(plan.centre == tip && plan.ends.from > plan.ends.to)
        // A tip that passes along the band is always over one key, and off the band over none.
        #expect(plan.keys.indices.allSatisfy { plan.key(at: plan.keys[$0]) == $0 })
        #expect(plan.key(at: CGPoint(x: plan.keys[2].x + 2, y: plan.keys[2].y)) == 2 && plan.key(at: plan.lines[0].at) != nil && plan.key(at: tip) == nil)
    }
}
