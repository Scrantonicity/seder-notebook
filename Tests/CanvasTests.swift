#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The storage promise on the canvas itself: what the student draws reaches the file of the
/// page it is on, whatever happens to the pages around it. These run where UIKit does (CI).
@MainActor
struct CanvasTests {
    let dir = tempDirectory()
    let store: NotebookStore
    let notebook: UUID
    /// Three A4 pages; in the canvas they start at y 0, 1110 and 2220.
    let pages: [UUID]

    init() {
        let store = NotebookStore(directory: dir)
        let created = store.create(title: "סטטיסטיקה א")
        let pages = [created.pages[0].id] + (0..<2).compactMap { _ in store.addPage(to: created.id) }
        store.save(testInk(), notebook: created.id, page: pages[0])
        store.save(testInk(at: CGPoint(x: 400, y: 60)), notebook: created.id, page: pages[1])
        (self.store, notebook, self.pages) = (store, created.id, pages)
    }

    /// The notebook on a canvas the size of an iPad held sideways.
    private func open() throws -> (view: NotebookCanvasView, canvas: PKCanvasView) {
        let view = NotebookCanvasView(store: store, notebookID: notebook)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        return (view, try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first))
    }

    /// The student draws `ink` (canvas space) and lifts the pen.
    private func draw(_ ink: PKDrawing, on canvas: PKCanvasView, of view: NotebookCanvasView) {
        var drawing = canvas.drawing
        drawing.append(ink)
        canvas.drawing = drawing
        view.canvasViewDrawingDidChange(canvas)
    }

    private func revisions() -> [Int] { pages.map { id in store.notebook(notebook)?.pages.first { $0.id == id }?.revision ?? -1 } }
    private func strokesOnDisk(_ ids: [UUID]) -> [Int] {
        let fresh = NotebookStore(directory: dir)
        return ids.map { fresh.drawing(notebook: notebook, page: $0).strokes.count }
    }

    @Test func aStrokeReachesItsPagesFileAndNoOtherPageIsWritten() throws {
        let before = revisions()
        let (view, canvas) = try open()
        #expect(canvas.drawing.strokes.count == 2)
        #expect(abs(canvas.drawing.strokes[1].renderBounds.minY - (1110 + 60)) < 3) // page 2's ink, in page 2's place

        // Opening a notebook writes nothing.
        view.canvasViewDrawingDidChange(canvas)
        view.flush()
        #expect(revisions() == before)

        draw(testInk(at: CGPoint(x: 100, y: 2220 + 300)), on: canvas, of: view)
        view.flush()
        #expect(store.lastError == nil)
        #expect(revisions() == [before[0], before[1], before[2] + 1])
        #expect(strokesOnDisk(pages) == [1, 1, 1])
        let saved = try #require(store.drawing(notebook: notebook, page: pages[2]).strokes.first)
        #expect(abs(saved.renderBounds.minY - 300) < 3) // stored in the page's own space

        // A stroke from page 1 into page 2 is stored once, on the page under its centre.
        draw(testInk(at: CGPoint(x: 300, y: 1000), to: CGPoint(x: 500, y: 1400)), on: canvas, of: view)
        view.flush()
        #expect(strokesOnDisk(pages) == [1, 2, 1])
        #expect(revisions() == [before[0], before[1] + 1, before[2] + 1])
    }

    @Test func pagesAddedAndMovedKeepEveryStrokeOnItsPage() throws {
        let (view, canvas) = try open()
        draw(testInk(at: CGPoint(x: 100, y: 1110 + 500)), on: canvas, of: view) // on page 2, not saved yet

        // A page is added above the ink: the ink is written as it was drawn, then moves down with its page.
        let added = try #require(store.addPage(to: notebook, after: pages[0]))
        view.reload()
        #expect(strokesOnDisk([pages[0], added, pages[1], pages[2]]) == [1, 0, 2, 0])
        #expect(canvas.drawing.strokes.count == 3)
        #expect(abs(canvas.drawing.strokes[1].renderBounds.minY - (2220 + 60)) < 3)

        // Page 2 becomes the first page. Nothing is drawn, so nothing is written.
        let before = revisions()
        store.movePages([pages[1]], in: notebook, toLiveIndex: 0)
        view.reload()
        view.canvasViewDrawingDidChange(canvas)
        view.flush()
        #expect(abs(canvas.drawing.strokes[0].renderBounds.minY - 60) < 3)
        #expect(revisions() == before)

        // Drawn on what is now the first page: it lands in page 2's file.
        draw(testInk(at: CGPoint(x: 100, y: 800)), on: canvas, of: view)
        view.flush()
        #expect(strokesOnDisk([pages[0], added, pages[1], pages[2]]) == [1, 0, 3, 0])
    }

    @Test func aSaveThatFailsKeepsTheInkAndIsTriedAgain() throws {
        let (view, canvas) = try open()
        let folder = dir.appending(path: notebook.uuidString).path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }

        draw(testInk(at: CGPoint(x: 100, y: 500)), on: canvas, of: view)
        view.flush()
        #expect(store.lastError != nil)
        #expect(strokesOnDisk(pages) == [1, 1, 0])

        // The pages change while the ink is unsaved: the canvas keeps it, in the layout it was drawn in.
        // Laid out anew it would count as saved, and be gone when the app quits.
        store.movePages([pages[1]], in: notebook, toLiveIndex: 0)
        view.reload()
        #expect(canvas.drawing.strokes.count == 3)
        #expect(abs(canvas.drawing.strokes[1].renderBounds.minY - (1110 + 60)) < 3) // page 2 has not moved yet

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        view.flush()
        #expect(strokesOnDisk(pages) == [2, 1, 0])
        view.reload()
        #expect(canvas.drawing.strokes.count == 3)
        #expect(abs(canvas.drawing.strokes[0].renderBounds.minY - 60) < 3) // now page 2 is first
    }

    /// The canvas's own clock, in the test's hands: what time it is, and each wait it asked for.
    /// No test here waits on the real one, which a loaded machine does not keep.
    private final class Time {
        var now = ContinuousClock.now
        var asked: [Duration] = []

        /// A wait the canvas asked for, noted unless a newer change already took its place.
        func note(_ wait: Duration) throws {
            try Task.checkCancellation()
            asked.append(wait)
        }
    }

    /// Lets the save that waits come to its end, and any that took its place meanwhile.
    private func settle(_ view: NotebookCanvasView) async {
        var ended: Task<Void, Never>?
        while let task = view.saveTask, task != ended {
            await task.value
            ended = task
        }
    }

    /// The app is killed a second after the pen lifts. Nobody asked the canvas to save: the
    /// student did not leave the notebook, and the app was not told that it is going away.
    @Test func inkIsOnDiskASecondAfterThePenLiftsWithNoOneAskingForIt() async throws {
        let time = Time()
        do {
            // A store and a canvas of their own, to be dropped as a kill drops them.
            let running = NotebookStore(directory: dir)
            let view = NotebookCanvasView(store: running, notebookID: notebook)
            view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
            view.layoutIfNeeded()
            let canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
            view.flush() // the notebook is open and at rest; from here nobody asks the canvas for anything
            view.now = { time.now }
            view.wait = { try time.note($0) } // the wait it asks for is over at once
            draw(testInk(at: CGPoint(x: 100, y: 2220 + 300)), on: canvas, of: view)
            #expect(strokesOnDisk(pages) == [1, 1, 0]) // not yet: the pen may still be writing
            #expect(view.saveTask != nil)
            await settle(view)
        }
        // It waited by itself, for a pause in the writing and no longer: well inside the second.
        #expect(time.asked == [.milliseconds(400)])
        #expect(strokesOnDisk(pages) == [1, 1, 1])
        // The index went with it: the page's picture in the library is the one with the new ink.
        let page = NotebookStore(directory: dir).notebook(notebook)?.pages.first { $0.id == pages[2] }
        #expect(page?.revision == 1)
    }

    /// Someone who writes without a pause: a stroke every 300 ms, so the wait for a pause never
    /// ends. The ink must still go to disk while they write, and a kill then costs a word, not a page.
    @Test func inkGoesToDiskWhileTheStudentWritesWithoutAPause() async throws {
        let (view, canvas) = try open()
        view.flush() // the notebook is open and at rest
        let time = Time()
        let gap = Duration.milliseconds(300)
        view.now = { time.now }
        // A wait is over only when it ends before the next stroke. One that would end as the
        // stroke comes is cut short by it: the harder case for the ink.
        view.wait = { asked in
            try time.note(asked)
            if asked >= gap { throw CancellationError() }
        }
        var onDisk: [Int] = []
        for stroke in 0..<10 {
            draw(testInk(at: CGPoint(x: 100, y: 2220 + 100 + 40 * CGFloat(stroke))), on: canvas, of: view)
            if stroke == 5 { #expect(strokesOnDisk([pages[2]])[0] >= 1) } // a second and a half in
            await settle(view)
            onDisk.append(strokesOnDisk([pages[2]])[0])
            time.now += gap
        }
        // Nobody asked for a save and there was no pause of 400 ms. Each stroke waits for a
        // pause, then for what is left of the 600 ms, and the third is written with the two
        // before it: no stroke is off the disk for more than 600 ms.
        #expect(time.asked == [400, 300, 0, 400, 300, 0, 400, 300, 0, 400].map { Duration.milliseconds($0) })
        #expect(onDisk == [0, 0, 3, 3, 3, 6, 6, 6, 9, 9])
        #expect(strokesOnDisk([pages[2]])[0] >= 6)
    }

    /// The rule behind it: 400 ms after the last change, and never more than 600 ms after the first.
    @Test func aChangeWaitsForAPauseButNeverMoreThan600Milliseconds() {
        #expect(SaveTiming.wait(alreadyWaited: .zero) == .milliseconds(400))
        #expect(SaveTiming.wait(alreadyWaited: .milliseconds(100)) == .milliseconds(400))
        #expect(SaveTiming.wait(alreadyWaited: .milliseconds(200)) == .milliseconds(400))
        #expect(SaveTiming.wait(alreadyWaited: .milliseconds(300)) == .milliseconds(300))
        #expect(SaveTiming.wait(alreadyWaited: .milliseconds(550)) == .milliseconds(50))
        #expect(SaveTiming.wait(alreadyWaited: .milliseconds(600)) == .zero)
        #expect(SaveTiming.wait(alreadyWaited: .seconds(5)) == .zero)
        // Whatever the first change has waited, the whole wait ends within 600 ms of it.
        for waited in stride(from: 0, through: 700, by: 50).map({ Duration.milliseconds($0) }) {
            #expect(waited + SaveTiming.wait(alreadyWaited: waited) <= max(waited, .milliseconds(600)))
        }
    }

    @Test func aNotebookWithEveryPageInTheTrashOpensEmptyAndComesBack() throws {
        let (view, canvas) = try open()
        draw(testInk(at: CGPoint(x: 100, y: 500)), on: canvas, of: view)

        store.trashPages(pages, in: notebook)
        view.reload()
        view.layoutIfNeeded()
        #expect(canvas.drawing.strokes.isEmpty)
        #expect(canvas.contentSize.height == 0)
        #expect(strokesOnDisk(pages) == [2, 1, 0]) // written before the pages left the canvas

        let empty = NotebookCanvasView(store: store, notebookID: notebook)
        empty.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        empty.layoutIfNeeded()
        empty.leave()

        store.restorePage(pages[0], in: notebook)
        view.reload()
        #expect(canvas.drawing.strokes.count == 2)
    }

    @Test func opensOnTheLastPageAndRemembersTheOneTheStudentLeftOn() async throws {
        store.setLastPage(pages[1], in: notebook)
        let (view, canvas) = try open()
        var reported: [UUID] = []
        view.onCurrentPageChange = { reported.append($0) }

        // Page 2's top edge, with half the gap above it.
        #expect(abs(canvas.contentOffset.y - (1110 - 12) * canvas.zoomScale) < 2)

        view.scroll(to: pages[2], animated: false)
        try await Task.sleep(for: .milliseconds(100))
        #expect(reported == [pages[2]])
        view.leave()
        #expect(store.notebook(notebook)?.lastPage == pages[2])
    }

    @Test func thePageStaysWhereItIsOnScreenWhenTheBarAboveTheCanvasGoesAndComesBack() throws {
        let (view, canvas) = try open()
        view.scroll(to: pages[1], animated: false)
        let before = canvas.contentOffset.y
        #expect(before > 100)

        // The bar is put away: the canvas grows upwards by the bar's height.
        view.frame.size.height = 810
        view.layoutIfNeeded()
        #expect(abs(canvas.contentOffset.y - (before - 60)) < 0.5)

        // And it comes back.
        view.frame.size.height = 750
        view.layoutIfNeeded()
        #expect(abs(canvas.contentOffset.y - before) < 0.5)

        // At the top of the notebook there is nothing above the page to show instead.
        view.scroll(to: pages[0], animated: false)
        view.frame.size.height = 810
        view.layoutIfNeeded()
        #expect(canvas.contentOffset.y == 0)
    }

    /// What the scroll view moves by itself, the spring back after a pinch past a limit or past
    /// the page's edge, it moves by animating the view it zooms, and tells no one of the steps.
    /// The paper is inside that view, so it goes where the ink goes; at rest it covers the canvas.
    @Test func thePaperIsInsideTheViewTheCanvasZoomsAndCoversTheScreen() throws {
        let (view, canvas) = try open()
        func paperIsInPlace() throws {
            let paper = try #require(first(PageUnderlay.self, in: view))
            let zooming = try #require(paper.superview)
            #expect(zooming.superview === canvas)
            #expect(abs(zooming.transform.a - canvas.zoomScale) < 0.0001)
            #expect(zooming.subviews.first === paper) // under the ink
            let onScreen = paper.convert(paper.bounds, to: view)
            for (got, want) in zip([onScreen.minX, onScreen.minY, onScreen.width, onScreen.height], [0, 0, 1180, 750] as [CGFloat]) {
                #expect(abs(got - want) < 0.01)
            }
        }
        try paperIsInPlace()
        canvas.zoomScale = canvas.minimumZoomScale * 3
        canvas.contentOffset = CGPoint(x: 400, y: 2600)
        try paperIsInPlace()
        view.scroll(to: pages[0], animated: false)
        try paperIsInPlace()
        view.frame.size.height = 810
        view.layoutIfNeeded()
        let paper = try #require(first(PageUnderlay.self, in: view))
        #expect(abs(paper.convert(paper.bounds, to: view).height - 810) < 0.01)
        view.frame.size.height = 750
        view.layoutIfNeeded()

        // Pages come and go, and the ink is laid out again: the paper is still there, under it.
        let added = try #require(store.addPage(to: notebook, after: pages[0]))
        view.reload()
        try paperIsInPlace()
        store.trashPages([added, pages[2]], in: notebook)
        view.reload()
        try paperIsInPlace()
    }

    /// The canvas turns dark with dark paper, so that black ink reads as white. The desk around
    /// the page is not part of that: it keeps the look of the screen.
    @Test func theDeskKeepsTheScreensLookOnDarkPaper() throws {
        store.setPaper(.lined, color: .dark, pages: nil, in: notebook)
        let (view, canvas) = try open()
        let paper = try #require(first(PageUnderlay.self, in: view))
        #expect(canvas.overrideUserInterfaceStyle == .dark)
        #expect(paper.isDescendant(of: canvas))
        // Its own, so the canvas' is not handed down to it.
        #expect(paper.overrideUserInterfaceStyle != .unspecified)
        #expect(paper.overrideUserInterfaceStyle == view.traitCollection.userInterfaceStyle)
    }

    private func first<Wanted: UIView>(_ kind: Wanted.Type, in view: UIView) -> Wanted? {
        if let hit = view as? Wanted { return hit }
        for sub in view.subviews { if let hit = first(kind, in: sub) { return hit } }
        return nil
    }
}
#endif
