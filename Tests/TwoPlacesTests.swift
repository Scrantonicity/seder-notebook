import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// The same notebook open in two places: whatever is written in one and in the other is kept.
@MainActor
struct TwoLedgersTests {
    let page = Page(id: UUID(), size: CGSize(width: 768, height: 1086), paper: .lined, paperColor: .white)
    let other = Page(id: UUID(), size: CGSize(width: 768, height: 1086), paper: .lined, paperColor: .white)

    private func at(_ x: CGFloat, _ y: CGFloat = 1210) -> PKStroke { testInk(at: CGPoint(x: x, y: y)).strokes[0] }
    private func places(_ drawing: PKDrawing) -> [Int] { drawing.strokes.map { Int($0.renderBounds.minX.rounded()) } }

    /// What both read from the disk: the same strokes, and not two that look alike.
    private let first = testInk(), second = testInk(at: CGPoint(x: 100, y: 100)).appending(testInk(at: CGPoint(x: 300, y: 100)))

    /// Two ledgers of a notebook whose second page holds strokes at x 100 and 300.
    private func two() -> (one: InkLedger, ink: PKDrawing) {
        let layout = NotebookLayout(pages: [page, other])
        let merged = StrokeSplitter.merge([page.id: first, other.id: second], layout: layout)
        return (InkLedger([page.id: first, other.id: second], layout: layout, canvas: merged), merged)
    }

    @Test func whatEachAddedAndErasedIsInBoth() throws {
        var (one, inkOne) = two(), (two, inkTwo) = two()
        let before = places(inkOne)
        // One adds a stroke and erases the one at 100; the other adds one and erases the one at 300.
        inkOne.strokes.remove(at: 1)
        inkOne.strokes.append(at(500))
        inkTwo.strokes.remove(at: 2)
        inkTwo.strokes.append(at(620))
        let saved = try #require(one.changed(in: inkOne).first)
        one.didSave(saved)
        #expect(one.changed(in: inkOne).isEmpty)

        let joined = try #require(two.join(saved.drawing, on: other.id, into: inkTwo))
        inkTwo = joined.drawing
        two.took(joined, canvas: inkTwo)
        #expect(places(inkTwo).count == 3) // the first page's, and the two that were added
        let next = two.changed(in: inkTwo)
        #expect(next.map(\.page) == [other.id])
        two.didSave(next[0])

        let back = try #require(one.join(next[0].drawing, on: other.id, into: inkOne))
        one.took(back, canvas: back.drawing)
        #expect(Set(places(back.drawing)) == Set(places(inkTwo)))
        #expect(places(back.drawing)[0] == before[0]) // the other page's ink was not touched
        // Neither has anything left to write: they do not go on telling each other.
        #expect(one.changed(in: back.drawing).isEmpty && two.changed(in: inkTwo).isEmpty)
    }

    /// The other place wrote while a stroke was under the pencil here, and this one saves first.
    @Test func aSaveBeforeTheOthersInkIsShownHoldsBoth() throws {
        var (one, inkOne) = two(), (two, inkTwo) = two()
        inkOne.strokes.remove(at: 1)
        inkOne.strokes.append(at(500))
        inkTwo.strokes.append(at(620))
        let theirs = try #require(one.changed(in: inkOne).first).drawing
        let mine = try #require(two.changed(in: inkTwo).first)
        let whole = two.whole(mine, with: theirs)
        two.didSave(mine)
        #expect(whole.strokes.count == 3) // 300, 500, 620: what was erased there does not come back
        let joined = try #require(two.join(whole, on: other.id, into: inkTwo))
        two.took(joined, canvas: joined.drawing)
        #expect(joined.drawing.strokes.count == 4)
        #expect(two.changed(in: joined.drawing).isEmpty)
    }

    @Test func aStepBackTakesOnlyItsOwnThing() {
        func text(_ x: CGFloat) -> PageElement { PageElement(frame: CGRect(x: x, y: 0, width: 10, height: 10), kind: .text(TextBody(string: "א"))) }
        let (a, b, c) = (text(0), text(1), text(2))
        var moved = b
        moved.frame.origin.y = 50
        // Nothing else happened: exactly the list that was there.
        #expect(PageElements.changed([b, a], from: [b, a], to: [a, b]) == [a, b])
        // `a` was added here, `c` came from the other place, and `b` was moved there.
        #expect(PageElements.changed([a, moved, c], from: [a, b], to: [b]) == [moved, c])
        #expect(PageElements.changed([moved, c], from: [b], to: [a, b]) == [a, moved, c])
        // It was moved here, and then deleted there: it comes back rather than vanishes.
        #expect(PageElements.changed([a], from: [a, moved], to: [a, b]) == [a, b])
    }
}

#if canImport(UIKit)
import UIKit

@MainActor
struct TwoPlacesTests {
    let dir = tempDirectory()
    let store: NotebookStore
    let notebook: UUID
    /// Two A4 pages; in the canvas they start at y 0 and 1110.
    let pages: [UUID]

    init() {
        let store = NotebookStore(directory: dir)
        let created = store.create(title: "סטטיסטיקה א")
        pages = [created.pages[0].id, store.addPage(to: created.id)].compactMap(\.self)
        store.save(testInk(), notebook: created.id, page: pages[0])
        (self.store, notebook) = (store, created.id)
    }

    private struct Place {
        let view: NotebookCanvasView
        let canvas: PKCanvasView
        let steps = UndoManager()

        /// PencilKit adds the stroke to the drawing once the hand has lifted, and registers the step that takes it away.
        func write(_ x: CGFloat, _ y: CGFloat = 1300) {
            let (canvas, steps) = (canvas, steps)
            view.canvasViewDidBeginUsingTool(canvas)
            let stroke = testInk(at: CGPoint(x: x, y: y)).strokes[0]
            view.canvasViewDidEndUsingTool(canvas)
            canvas.drawing.strokes.append(stroke)
            steps.registerUndo(withTarget: canvas) { canvas in
                canvas.drawing.strokes.removeAll { hypot($0.renderBounds.minX - stroke.renderBounds.minX, $0.renderBounds.minY - stroke.renderBounds.minY) < 1 }
            }
            view.canvasViewDrawingDidChange(canvas)
        }

        func erase(_ x: CGFloat) {
            let at = testInk(at: CGPoint(x: x, y: 0)).strokes[0].renderBounds.minX
            canvas.drawing.strokes.removeAll { abs($0.renderBounds.minX - at) < 1 }
            view.canvasViewDrawingDidChange(canvas)
        }

        var count: Int { canvas.drawing.strokes.count }
    }

    private func open(in other: NotebookStore? = nil) throws -> Place {
        let view = NotebookCanvasView(store: other ?? store, notebookID: notebook)
        view.frame = CGRect(x: 0, y: 0, width: 590, height: 750)
        view.layoutIfNeeded()
        let place = Place(view: view, canvas: try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first))
        view.history = { [steps = place.steps] _ in steps }
        return place
    }

    private var onDisk: [Int] {
        let fresh = NotebookStore(directory: dir)
        return pages.map { fresh.drawing(notebook: notebook, page: $0).strokes.count }
    }

    @Test func aPageOfAnotherNotebookIsCopiedAndOneOfItsOwnMoves() throws {
        let other = store.create(title: "כלכלה")
        store.save(testInk(at: CGPoint(x: 50, y: 50)), notebook: other.id, page: other.pages[0].id)
        store.copyPages([pages[0]], in: notebook) // what the student copied before stays copied
        let kept = store.clipboard?.pages
        store.bringPages([other.pages[0].id], from: other.id, after: pages[0], in: notebook)
        let now = try #require(store.notebook(notebook)?.livePages.map(\.id))
        #expect(now.count == 3 && now[0] == pages[0] && now[2] == pages[1])
        #expect(store.drawing(notebook: notebook, page: now[1]).strokes.count == 1)
        #expect(store.drawing(notebook: other.id, page: other.pages[0].id).strokes.count == 1)
        #expect(store.clipboard?.pages == kept)
        store.bringPages([now[1]], from: notebook, after: pages[1], in: notebook)
        #expect(store.notebook(notebook)?.livePages.map(\.id) == [pages[0], pages[1], now[1]])
    }

    @Test func strokesOfBothPlacesReachTheFileInAnyOrder() throws {
        let (one, two) = (try open(), try open())
        one.write(100)
        two.write(200)
        one.write(300)
        two.write(400, 300)
        two.view.flush()
        #expect(onDisk == [2, 3])
        #expect(one.count == 5 && two.count == 5) // each shows what was written in the other
        one.erase(200)
        two.write(500)
        one.view.flush()
        #expect(onDisk == [2, 3])
        #expect(one.count == 5 && two.count == 5)
        // Nothing is left to write, and the two do not go on telling each other.
        let revisions = store.notebook(notebook)?.pages.map(\.revision)
        one.view.flush()
        two.view.flush()
        #expect(store.notebook(notebook)?.pages.map(\.revision) == revisions)
    }

    /// A second place opens on what was drawn in the first, also what was not written yet; and
    /// what is on the screen of a place that closes is the other's too.
    @Test func openingAndClosingLoseNothing() throws {
        let one = try open()
        one.write(100)
        let two = try open()
        #expect(two.count == 2)
        two.write(200)
        one.write(300)
        two.view.close()
        #expect(one.count == 4)
        #expect(onDisk == [1, 3])
        one.write(400)
        one.view.close()
        #expect(onDisk == [1, 4])
        #expect(two.count == 4) // it is closed: nothing is told to it
    }

    /// The drawing is never exchanged under a stroke that is being drawn.
    @Test func aStrokeInTheMiddleOfAnotherPlacesSaveIsLeftAlone() async throws {
        let (one, two) = (try open(), try open())
        two.view.canvasViewDidBeginUsingTool(two.canvas)
        one.write(100)
        one.view.flush()
        #expect(two.count == 1 && !two.view.waiting.isEmpty)
        // It is saved in the middle of it all: the file holds the other's stroke too.
        two.canvas.drawing.strokes.append(testInk(at: CGPoint(x: 200, y: 1300)).strokes[0])
        two.view.canvasViewDrawingDidChange(two.canvas)
        two.view.flush()
        #expect(onDisk == [1, 2])
        two.view.canvasViewDidEndUsingTool(two.canvas)
        for _ in 0..<100 where two.count < 3 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(two.count == 3 && one.count == 3)
        #expect(two.view.waiting.isEmpty)
        two.view.flush()
        #expect(onDisk == [1, 2])
    }

    @Test func undoInOnePlaceIsOfThatPlace() throws {
        let (one, two) = (try open(), try open())
        one.write(100)
        two.write(200)
        two.view.flush()
        one.steps.undo()
        one.view.canvasViewDrawingDidChange(one.canvas)
        one.view.flush()
        #expect(one.count == 2 && two.count == 2)
        #expect(two.steps.canUndo)
        #expect(onDisk == [1, 1])
        // Each canvas has its own steps, also where both are in one window.
        let (three, four) = (NotebookCanvasView(store: store, notebookID: notebook), NotebookCanvasView(store: store, notebookID: notebook))
        #expect(three.undoManager != nil && three.undoManager !== four.undoManager)
        let canvas = try #require(three.subviews.compactMap { $0 as? PKCanvasView }.first)
        #expect(canvas.undoManager === three.undoManager)
    }

    /// What the app does for each stroke, alone and with another place open beside it. What is
    /// added is held to a hundredth of the time between two pictures on the fastest screen.
    @Test func writingInOneOfTwoCostsWhatItCostsAlone() throws {
        let one = try open()
        let clock = ContinuousClock()
        var row = 0.0
        /// The quickest of several rounds, in seconds for a stroke.
        func each() -> Double {
            (0..<6).map { _ in
                var spent = Duration.zero
                for i in 0..<40 {
                    row += 1
                    var drawing = one.canvas.drawing
                    drawing.strokes.append(testInk(at: CGPoint(x: 80 + Double(i), y: 100 + row.truncatingRemainder(dividingBy: 800))).strokes[0])
                    one.canvas.drawing = drawing
                    spent += clock.measure { one.view.canvasViewDrawingDidChange(one.canvas) }
                }
                return spent / .seconds(1) / 40
            }.min() ?? .infinity
        }
        _ = each() // the first strokes pay for what is read once
        let alone = each()
        let other = NotebookCanvasView(store: store, notebookID: store.create(title: "כלכלה").id)
        let besideAnother = each()
        let same = try open()
        let besideItself = each()
        let after = max(alone, each()) // the drawing grew: what that costs is not the other place's
        print("a stroke: \(alone * 1e6) µs alone, \(besideAnother * 1e6) beside another notebook, \(besideItself * 1e6) beside itself, \(after * 1e6) at the end")
        #expect(besideAnother - after < 1.0 / 12_000)
        #expect(besideItself - after < 1.0 / 12_000)
        withExtendedLifetime((other, same)) {}
    }

    @Test func thingsPutOnThePageInBothPlacesStay() throws {
        let (one, two) = (try open(), try open())
        func text(_ x: CGFloat) -> PageElement { PageElement(frame: CGRect(x: x, y: 40, width: 80, height: 30), kind: .text(TextBody(string: "אבג"))) }
        let (a, b) = (text(40), text(200))
        one.view.things.set(one.view.things.elements(on: pages[0]) + [a], on: pages[0])
        two.view.things.set(two.view.things.elements(on: pages[0]) + [b], on: pages[0])
        #expect(store.elements(notebook: notebook, page: pages[0]).map(\.id) == [a.id, b.id])
        one.steps.undo()
        #expect(store.elements(notebook: notebook, page: pages[0]).map(\.id) == [b.id])
        one.steps.redo()
        two.steps.undo()
        #expect(store.elements(notebook: notebook, page: pages[0]).map(\.id) == [a.id])
    }

    /// The page's file does not open. What is drawn there meanwhile, in two places, is kept, and when the
    /// file opens its ink is in both of them and in the file, with nobody having done anything for it.
    @Test func inkThatDidNotOpenComesBackInEveryPlace() async throws {
        let file = store.pageURL(notebook: notebook, page: pages[0])
        try doesNotOpen(file)
        let late = NotebookStore(directory: dir, retryEvery: .milliseconds(20))
        let (one, two) = (try open(in: late), try open(in: late))
        #expect(one.count == 0)
        one.write(300, 500)
        one.view.flush()
        #expect(two.count == 1)
        two.write(200, 700) // and this is not saved when the file opens
        try opensAgain(file)
        try await until { one.count >= 2 && two.count == 3 }
        two.view.flush()
        #expect(onDisk == [3, 0] && one.count == 3)
        // It is ink like any other from here.
        one.erase(100)
        one.view.flush()
        #expect(onDisk == [2, 0] && two.count == 2)
    }

    /// The same of what lies on a page: it is under what was put there meanwhile, and a step back takes only that.
    @Test func thingsThatDidNotOpenAreUnderWhatWasPutMeanwhile() throws {
        func text(_ x: CGFloat) -> PageElement { PageElement(frame: CGRect(x: x, y: 40, width: 80, height: 30), kind: .text(TextBody(string: "אבג"))) }
        let (a, b) = (text(40), text(60)), file = store.files(notebook: notebook, page: pages[0]).url(.elements)
        store.save([a], notebook: notebook, page: pages[0])
        try doesNotOpen(file)
        let late = NotebookStore(directory: dir, retryEvery: .seconds(600)), one = try open(in: late)
        #expect(one.view.things.elements(on: pages[0]).isEmpty)
        one.view.things.set([b], on: pages[0])
        try opensAgain(file)
        late.retryFailedSaves()
        #expect(PageElements.pile(one.view.things.elements(on: pages[0])).map(\.id) == [a.id, b.id])
        one.steps.undo()
        #expect(one.view.things.elements(on: pages[0]).map(\.id) == [a.id])
        #expect(NotebookStore(directory: dir).elements(notebook: notebook, page: pages[0]).map(\.id) == [a.id])
    }
}
#endif
