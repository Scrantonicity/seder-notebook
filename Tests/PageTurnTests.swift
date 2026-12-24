#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// One page on screen at a time: which way a finger turns, and that every page's ink is where
/// it was drawn however the pages are turned.
@MainActor
struct PageTurnTests {
    let dir = tempDirectory()
    let store: NotebookStore
    let notebook: UUID
    let pages: [UUID]

    init() {
        let store = NotebookStore(directory: dir)
        let created = store.create(title: "סטטיסטיקה א")
        let pages = [created.pages[0].id] + (0..<2).compactMap { _ in store.addPage(to: created.id) }
        store.save(testInk(), notebook: created.id, page: pages[0])
        store.setLastPage(pages[0], in: created.id)
        (self.store, notebook, self.pages) = (store, created.id, pages)
    }

    private func open(onePage: Bool = true) throws -> (view: NotebookCanvasView, canvas: PKCanvasView) {
        let view = NotebookCanvasView(store: store, notebookID: notebook)
        view.onePage = onePage
        view.frame = CGRect(x: 0, y: 0, width: 820, height: 1080)
        view.reload()
        view.layoutIfNeeded()
        return (view, try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first))
    }

    private func draw(_ ink: PKDrawing, on canvas: PKCanvasView, of view: NotebookCanvasView) {
        var drawing = canvas.drawing
        drawing.append(ink)
        canvas.drawing = drawing
        view.canvasViewDrawingDidChange(canvas)
    }

    private func onDisk() -> [Int] {
        let fresh = NotebookStore(directory: dir)
        return pages.map { fresh.drawing(notebook: notebook, page: $0).strokes.count }
    }

    @Test func aFingerThatMovesToTheRightBringsTheNextPage() {
        func step(_ x: CGFloat, _ y: CGFloat, at: CGFloat = 0) -> Int? {
            PageTurn.step(moving: CGPoint(x: x, y: y), x: at, left: 0, right: 0)
        }
        #expect(step(300, 20) == 1)
        #expect(step(-300, 20) == -1)
        #expect(step(100, 300) == nil) // up and down is a scroll
        // A page wider than the screen scrolls to its side first, and turns from there.
        #expect(PageTurn.step(moving: CGPoint(x: 300, y: 0), x: 200, left: 0, right: 400) == nil)
        #expect(PageTurn.step(moving: CGPoint(x: 300, y: 0), x: 0, left: 0, right: 400) == 1)
        #expect(PageTurn.step(moving: CGPoint(x: -300, y: 0), x: 0, left: 0, right: 400) == nil)
        #expect(PageTurn.step(moving: CGPoint(x: -300, y: 0), x: 400, left: 0, right: 400) == -1)
    }

    @Test func inkStaysOnItsPageHoweverThePagesAreTurned() throws {
        let (view, canvas) = try open()
        #expect(canvas.drawing.strokes.count == 1)
        draw(testInk(at: CGPoint(x: 100, y: 500)), on: canvas, of: view)
        view.turn(1) // not saved yet: the turn writes it
        #expect(view.current == pages[1])
        #expect(canvas.drawing.strokes.isEmpty)
        #expect(onDisk() == [2, 0, 0])

        // The first page's strokes cannot be taken back, or put back, on the second.
        #expect(canvas.undoManager?.canUndo != true)

        draw(testInk(at: CGPoint(x: 100, y: 200)), on: canvas, of: view)
        view.turn(1)
        view.turn(1) // there is no page after the third
        #expect(view.current == pages[2])
        view.turn(-1)
        #expect(canvas.drawing.strokes.count == 1)
        let stroke = try #require(canvas.drawing.strokes.first)
        #expect(abs(stroke.renderBounds.minY - 200) < 3) // in the page's own place, at the top
        view.turn(-1)
        #expect(canvas.drawing.strokes.count == 2)
        view.flush()
        #expect(onDisk() == [2, 1, 0])
        #expect(store.notebook(notebook)?.lastPage == pages[0])
    }

    @Test func fromOnePageToOneScrollAndBack() throws {
        let (view, canvas) = try open()
        view.turn(1)
        draw(testInk(at: CGPoint(x: 100, y: 200)), on: canvas, of: view)
        view.onePage = false
        view.reload()
        #expect(canvas.drawing.strokes.count == 2) // the whole notebook's
        #expect(view.current == pages[1])
        draw(testInk(at: CGPoint(x: 100, y: 1110 + 600)), on: canvas, of: view)
        view.onePage = true
        view.reload()
        #expect(canvas.drawing.strokes.count == 2) // the second page's
        #expect(onDisk() == [1, 2, 0])
    }

    @Test func aPageDeletedFromUnderTheStudentGivesItsPlaceToTheNext() throws {
        let (view, _) = try open()
        view.turn(1)
        store.trashPages([pages[1]], in: notebook)
        view.reload()
        #expect(view.current == pages[2])
        store.trashPages([pages[2]], in: notebook)
        view.reload()
        #expect(view.current == pages[0])
    }

    /// A disk that is full: the ink is with the store until it can be written, and turning
    /// pages meanwhile loses none of it.
    @Test func inkThatCouldNotBeSavedIsThereWhenItsPageComesBack() throws {
        let (view, canvas) = try open()
        let folder = dir.appending(path: notebook.uuidString).path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        draw(testInk(at: CGPoint(x: 100, y: 500)), on: canvas, of: view)
        view.turn(1)
        #expect(view.current == pages[1])
        #expect(canvas.drawing.strokes.isEmpty)
        view.turn(-1)
        #expect(canvas.drawing.strokes.count == 2)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        store.retryFailedSaves()
        #expect(onDisk() == [2, 0, 0])
    }

    @Test func aJumpGoesStraightToItsPage() throws {
        let (view, _) = try open()
        view.scroll(to: pages[2], animated: true)
        #expect(view.current == pages[2])
        view.jump(toEnd: false)
        #expect(view.current == pages[0])
        view.jump(toEnd: true)
        #expect(view.current == pages[2])
    }

    @Test func aClearedPageStaysOnScreenEmptyAndTheUndoBringsItsInkBack() throws {
        let (view, canvas) = try open()
        view.flush()
        store.clearPages([pages[0]], in: notebook)
        view.reload()
        let empty = try #require(store.notebook(notebook)?.livePages.first?.id)
        #expect(view.current == empty)
        #expect(canvas.drawing.strokes.isEmpty)
        store.undoTrash()
        view.reload()
        #expect(view.current == pages[0])
        #expect(canvas.drawing.strokes.count == 1)
    }

    @Test func theZoomOfTheMenuKeepsThePageAndItsLimits() throws {
        let (view, canvas) = try open(onePage: false)
        let fit = canvas.zoomScale
        view.zoom(up: true)
        #expect(abs(canvas.zoomScale / fit - 1.25) < 0.01)
        view.zoom(to: 3)
        #expect(abs(canvas.zoomScale / fit - 3) < 0.01)
        #expect(view.current == pages[0])
        view.zoom(to: 1)
        #expect(canvas.contentInset.left == 0)
        // Smaller than the screen, the page stands in its middle.
        view.zoom(up: false)
        #expect(abs(canvas.zoomScale / fit - 0.75) < 0.01)
        #expect(abs(canvas.contentInset.left - canvas.bounds.width / 8) < 1)
        #expect(abs(canvas.contentOffset.x + canvas.contentInset.left) < 1)
        view.zoom(to: 0.1)
        #expect(canvas.zoomScale == canvas.minimumZoomScale)
        // A pinch that ends close to the page's width takes it, and no other place.
        #expect(view.caught(fit * 1.05) == fit)
        #expect(view.caught(fit * 1.2) == nil)
    }

    @Test func thePageGoesOnOnlyUnderAHandAtItsEdge() {
        let steps = [70, 100, 400, 700, 740].map { NotebookCanvasView.edgeStep(at: $0, from: 60, to: 750) }
        #expect(steps[0] < steps[1] && steps[1] < 0 && steps[2] == 0 && steps[3] > 0 && steps[4] > steps[3])
        #expect(NotebookCanvasView.edgeStep(at: 900, from: 60, to: 750) == 9)
    }

    @Test func theChoiceIsTheNotebooksOwnAndACopyTakesIt() throws {
        store.setOnePage(true, in: notebook)
        #expect(NotebookStore(directory: dir).notebook(notebook)?.onePage == true)
        let copy = try #require(store.duplicateNotebook(notebook))
        #expect(store.notebook(copy)?.onePage == true)
    }

    /// What the student waits for on a turn is the canvas taking the next page's ink.
    @Test func aTurnTakesUpAPageFullOfWritingInTime() throws {
        for page in pages {
            let lines = (0..<400).map { (i: Int) -> PKDrawing in
                let left = CGFloat(i % 8 * 85), top = CGFloat(i / 8 * 20)
                return testInk(at: CGPoint(x: 40 + left, y: 20 + top), to: CGPoint(x: 100 + left, y: 30 + top))
            }
            store.save(lines.reduce(into: PKDrawing()) { $0.append($1) }, notebook: notebook, page: page)
        }
        let (view, canvas) = try open()
        let clock = ContinuousClock()
        let times = [1, 1, -1, -1].map { step in clock.measure { view.turn(step) } }
        #expect(canvas.drawing.strokes.count == 400)
        print("a turn to a page of 400 strokes:", times.map { $0.formatted(.units(allowed: [.milliseconds])) })
        #expect(times.allSatisfy { $0 < .milliseconds(400) * pace }) // a wide margin for a shared machine
    }
}
#endif
