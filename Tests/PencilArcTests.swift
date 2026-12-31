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

    /// The pen in use stands in the place of the pen, whichever it is, and never twice.
    @Test func thePlaceOfThePenIsThatOfThePenInUse() {
        var arc = PencilArc()
        #expect(arc.shown(bar: [], pen: .fountainPen) == [.fountainPen, .pencil, .highlighter, .eraser, .lasso])
        #expect(arc.shown(bar: [], pen: .ballPen) == PencilArc.own)
        arc.put(.fountainPen, at: 4)
        #expect(arc.shown(bar: [], pen: .fountainPen) == [.ballPen, .pencil, .highlighter, .eraser, .fountainPen])
        arc.followsBar = true
        #expect(arc.shown(bar: [.eraser, .ballPen], pen: .calligraphy) == [.eraser, .calligraphy, nil, nil, nil])
        #expect(arc.shown(bar: [.eraser], pen: .calligraphy) == [.eraser, nil, nil, nil, nil])
    }

    /// Each tool shows what is its own, and a tool without choices shows none.
    @Test func eachToolHasItsOwnChoices() {
        let pen = ArcKey.choices(of: .ballPen, ToolStyle())
        #expect(pen.count == 9 && pen.first == .width(0) && pen[3] == .colour(0) && pen.last == .moreColours && ArcKey.lines(in: pen) == [2])
        #expect(ArcKey.choices(of: .eraser, ToolStyle()) == [.eraser(.whole), .eraser(.part), .width(0), .width(1), .width(2)])
        #expect(ArcKey.choices(of: .lasso, ToolStyle()) == [.boxed(false), .boxed(true)] && ArcKey.choices(of: .hand, ToolStyle()).isEmpty)
        #expect(ArcKey.kinds(of: .pencil).isEmpty && ArcKey.kinds(of: .eraser).isEmpty)
        #expect(ArcKey.kinds(of: .highlighter) == [.line(.pressed), .line(.dashed), .line(.dotted)])
        #expect(ArcKey.kinds(of: .ballPen).contains(.pen(.fountainPen)) && ArcKey.kinds(of: .ballPen).contains(.line(.even)))
        #expect(!ArcKey.kinds(of: .fountainPen).contains(.line(.even)))
        for kind in ToolKind.allCases {
            var full = ToolStyle()
            full.row = kind.colours.isEmpty ? nil : ToolKind.penColours
            for row in [ArcKey.choices(of: kind, full), ArcKey.kinds(of: kind), ArcKey.colours(of: kind, full)] {
                #expect(row.count <= ArcPlan.most && Set(row).count == row.count, "\(kind)")
            }
        }
    }

    @Test func everyKeyStandsOnThePageWhereverThePencilIs() {
        let room = CGRect(x: 0, y: 60, width: 590, height: 700)
        for x in stride(from: CGFloat(0), through: 590, by: 59) {
            for y in stride(from: CGFloat(60), through: 760, by: 70) {
                let plan = ArcPlan(count: 7, linesAfter: [0, 5], around: CGPoint(x: x, y: y), in: room)
                #expect(plan.keys.count == 7 && plan.lines.count == 2)
                #expect(plan.keys.allSatisfy { room.insetBy(dx: 22, dy: 22).contains($0) }, "\(x), \(y)")
                // No two keys lie on one another.
                #expect(zip(plan.keys, plan.keys.dropFirst()).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) >= 44 })
                #expect(room.contains(plan.panel(CGSize(width: 368, height: 280), in: room)))
                // What the tool has to choose has its room too, around the same middle: the tools do not move for it.
                for (count, lines) in [(9, [2]), (9, []), (5, [1]), (7, [2]), (2, [])] as [(Int, Set<Int>)] {
                    let outer = plan.outer(count: count, linesAfter: lines)
                    #expect(outer.centre == plan.centre && outer.keys.count == count)
                    #expect(outer.keys.allSatisfy { room.insetBy(dx: 20, dy: 20).contains($0) }, "\(count) at \(x), \(y)")
                    #expect(zip(outer.keys, outer.keys.dropFirst()).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) >= 39 })
                    #expect(outer.keys.allSatisfy { !plan.takes($0) } && plan.keys.allSatisfy { !outer.takes($0) })
                }
            }
        }
    }

    @Test func itOpensOverThePencilFromRightToLeft() {
        let tip = CGPoint(x: 400, y: 500)
        let plan = ArcPlan(count: 7, linesAfter: [0, 5], around: tip, in: CGRect(x: 0, y: 0, width: 800, height: 1000))
        #expect(plan.keys.allSatisfy { abs(hypot($0.x - tip.x, $0.y - tip.y) - ArcPlan.tools.radius) < 0.01 })
        // The key that takes back is at the right end, and stands further from its neighbour than the tools do.
        #expect(plan.keys[0].x > tip.x && plan.keys[6].x < tip.x && plan.keys[3].y < tip.y)
        let apart = zip(plan.keys, plan.keys.dropFirst()).map { hypot($0.x - $1.x, $0.y - $1.y) }
        #expect(apart[0] > apart[1] + 8 && apart[5] > apart[4] + 8)
        // The band takes a touch, between two keys too; at the tip and past the band the page is written on.
        #expect(plan.takes(plan.keys[2]) && plan.takes(plan.lines[0].at) && !plan.takes(tip))
        #expect(!plan.takes(CGPoint(x: tip.x, y: tip.y + ArcPlan.tools.radius)) && !plan.takes(CGPoint(x: tip.x, y: tip.y - ArcPlan.tools.radius - ArcPlan.tools.band)))
        #expect(plan.centre == tip && plan.from > plan.to)
        // A tip that passes along the band is always over one key, and off the band over none.
        #expect(plan.keys.indices.allSatisfy { plan.key(at: plan.keys[$0]) == $0 })
        #expect(plan.key(at: CGPoint(x: plan.keys[2].x + 2, y: plan.keys[2].y)) == 2 && plan.key(at: plan.lines[0].at) != nil && plan.key(at: tip) == nil)
    }

    /// The outer arc begins where the inner one ends, and as a slider it goes from the thin end at the right to the thick one.
    @Test func theOuterArcIsTakenUpToTheInnerOneAndSlides() {
        let tip = CGPoint(x: 400, y: 500)
        let plan = ArcPlan(count: 7, linesAfter: [0, 5], around: tip, in: CGRect(x: 0, y: 0, width: 800, height: 1000)), outer = plan.outer(count: 9)
        for away in stride(from: CGFloat(69), through: 167, by: 1) {
            #expect(plan.takes(CGPoint(x: tip.x, y: tip.y - away)) || outer.takes(CGPoint(x: tip.x, y: tip.y - away)), "\(away)")
        }
        #expect(!outer.takes(CGPoint(x: tip.x, y: tip.y - 170)) && !outer.takes(CGPoint(x: tip.x, y: tip.y + 146)))
        #expect(hypot(outer.place(at: 0).x - outer.keys[0].x, outer.place(at: 0).y - outer.keys[0].y) < 0.01 && outer.place(at: 0).x > outer.place(at: 1).x)
        for share in [0, 0.25, 0.5, 1] { #expect(abs(outer.share(at: outer.place(at: share)) - share) < 0.001) }
        // Past an end it stays at that end.
        #expect(outer.share(at: CGPoint(x: tip.x + 146, y: tip.y + 20)) == 0 && outer.share(at: CGPoint(x: tip.x - 146, y: tip.y + 20)) == 1)
        // To the left of the pencil the slider runs across the turn of the angles.
        let left = ArcPlan(count: 7, linesAfter: [0, 5], around: CGPoint(x: 780, y: 120), in: CGRect(x: 0, y: 0, width: 800, height: 260)).outer(count: 9)
        for share in [0, 0.4, 0.6, 1] { #expect(abs(left.share(at: left.place(at: share)) - share) < 0.001) }
    }
}
