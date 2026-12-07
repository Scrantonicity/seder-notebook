import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// One canvas holds the whole notebook; on disk every page keeps its own ink.
@MainActor
struct SplitterTests {
    private func page(height: CGFloat = 1086) -> Page {
        Page(id: UUID(), size: CGSize(width: 768, height: height), paper: .lined, paperColor: .white)
    }

    private func bounds(_ drawing: PKDrawing?) -> [CGRect] { drawing?.strokes.map(\.renderBounds) ?? [] }

    private func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01
            && abs(a.width - b.width) < 0.01 && abs(a.height - b.height) < 0.01
    }

    @Test func mergeThenSplitRoundTripsStrokesPerPage() throws {
        let pages = [page(), page(height: 432), page(height: 432)]
        let layout = NotebookLayout(pages: pages)
        let first = testInk(at: CGPoint(x: 100, y: 100))
        var third = testInk(at: CGPoint(x: 300, y: 50))
        third.append(testInk(at: CGPoint(x: 40, y: 300)))

        let merged = StrokeSplitter.merge([pages[0].id: first, pages[2].id: third], layout: layout)
        #expect(merged.strokes.count == 3)
        // In the canvas, page 3's ink sits inside page 3's frame (it starts at y 1566).
        #expect(near(merged.strokes[1].renderBounds, bounds(third)[0].offsetBy(dx: 0, dy: 1566)))

        let split = StrokeSplitter.split(merged, layout: layout)
        #expect(Set(split.keys) == Set(pages.map(\.id))) // every live page has a key
        #expect(split[pages[1].id]?.strokes.isEmpty == true)
        for (id, original) in [(pages[0].id, first), (pages[2].id, third)] {
            let back = bounds(split[id])
            #expect(back.count == original.strokes.count)
            for (a, b) in zip(back, bounds(original)) { #expect(near(a, b)) }
        }
    }

    @Test func aStrokeAcrossTwoPagesIsStoredOnceUnderItsCentre() throws {
        let pages = [page(), page(), page()]
        let layout = NotebookLayout(pages: pages)
        // From near the bottom of page 1 well into page 2 (which starts at 1110): its centre is on page 2.
        let long = testInk(at: CGPoint(x: 100, y: 1000), to: CGPoint(x: 300, y: 1400))
        // Its centre is in the gap, 4 points under page 1 and 20 above page 2: the nearer page keeps it.
        let inGap = testInk(at: CGPoint(x: 100, y: 1070), to: CGPoint(x: 300, y: 1110))
        // Under the last page: the last page keeps it.
        let below = testInk(at: CGPoint(x: 100, y: 3400), to: CGPoint(x: 300, y: 3440))
        var canvas = long
        canvas.append(inGap)
        canvas.append(below)

        let split = StrokeSplitter.split(canvas, layout: layout)
        #expect(split.values.map(\.strokes.count).reduce(0, +) == 3) // nothing twice, nothing dropped
        #expect(split[pages[0].id]?.strokes.count == 1)
        #expect(split[pages[1].id]?.strokes.count == 1)
        #expect(split[pages[2].id]?.strokes.count == 1)
        // Stored in its page's own space: the long stroke starts 110 points above page 2's top.
        let (onFirst, onSecond) = (try #require(bounds(split[pages[0].id]).first), try #require(bounds(split[pages[1].id]).first))
        #expect(near(onSecond, bounds(long)[0].offsetBy(dx: 0, dy: -1110)))
        #expect(near(onFirst, bounds(inGap)[0]))

        // Merged again, each stroke is where the student drew it, once.
        let again = StrokeSplitter.merge(split, layout: layout)
        #expect(again.strokes.count == 3)
        for (a, b) in zip(bounds(again), [inGap, long, below].map { bounds($0)[0] }) { #expect(near(a, b)) }
    }

    @Test func insertingAPageMovesLaterStrokesWithTheirPage() throws {
        var pages = [page(), page(height: 432), page(height: 432)]
        let ink = testInk(at: CGPoint(x: 100, y: 100))
        let before = NotebookLayout(pages: pages)
        let split = StrokeSplitter.split(StrokeSplitter.merge([pages[2].id: ink], layout: before), layout: before)

        let third = pages[2].id
        pages.insert(page(), at: 1)
        let after = NotebookLayout(pages: pages)
        let merged = StrokeSplitter.merge(split, layout: after)

        let frame = try #require(after.frame(of: third))
        #expect(frame.minY == 2676) // 1566 + 1086 + 24
        let stroke = try #require(merged.strokes.first)
        #expect(merged.strokes.count == 1)
        #expect(frame.contains(stroke.renderBounds))
        #expect(near(stroke.renderBounds, bounds(ink)[0].offsetBy(dx: 0, dy: frame.minY)))
        #expect(StrokeSplitter.split(merged, layout: after)[third]?.strokes.count == 1)
    }

    /// The notebook as it is when opened: saved, read back from disk, merged onto the canvas.
    private func opened(_ inks: [PKDrawing]) throws -> (ids: [UUID], canvas: PKDrawing, ledger: InkLedger) {
        let dir = tempDirectory()
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let ids = [notebook.pages[0].id] + inks.dropFirst().compactMap { _ in store.addPage(to: notebook.id) }
        for (id, ink) in zip(ids, inks) where !ink.strokes.isEmpty { store.save(ink, notebook: notebook.id, page: id) }

        let reopened = NotebookStore(directory: dir)
        let layout = NotebookLayout(pages: try #require(reopened.notebook(notebook.id)).livePages)
        let onDisk = Dictionary(uniqueKeysWithValues: ids.map { ($0, reopened.drawing(notebook: notebook.id, page: $0)) })
        let canvas = StrokeSplitter.merge(onDisk, layout: layout)
        return (ids, canvas, InkLedger(onDisk, layout: layout, canvas: canvas))
    }

    /// A save writes the pages whose ink changed and no others: every write is a new revision,
    /// a new thumbnail, and a chance to fail.
    @Test func onlyPagesWhoseInkChangedAreWritten() throws {
        var (ids, canvas, ledger) = try opened([testInk(), PKDrawing(), testInk(at: CGPoint(x: 100, y: 500))])
        #expect(canvas.strokes.count == 2)
        #expect(ledger.changed(in: canvas).isEmpty) // nothing was drawn: nothing to write

        // A stroke on page 2 (it starts at y 1110): page 2 is written, pages 1 and 3 are not.
        canvas.append(testInk(at: CGPoint(x: 100, y: 1110 + 200)))
        var changed = ledger.changed(in: canvas)
        #expect(changed.map(\.page) == [ids[1]])
        let written = try #require(changed.first?.drawing.strokes.first)
        #expect(changed.first?.drawing.strokes.count == 1)
        #expect(near(written.renderBounds, bounds(testInk(at: CGPoint(x: 100, y: 200)))[0])) // in page 2's own space

        // The write failed: the page is still to be written. It succeeded: nothing is.
        #expect(ledger.changed(in: canvas).map(\.page) == [ids[1]])
        ledger.didSave(try #require(changed.first))
        #expect(ledger.changed(in: canvas).isEmpty)

        // Every kind of change the student can make to a stroke is seen, on its page only.
        canvas.strokes[0].ink = PKInk(.pen, color: .red) // lasso, new colour
        #expect(ledger.changed(in: canvas).map(\.page) == [ids[0]])
        canvas.strokes[1].transform = canvas.strokes[1].transform.translatedBy(x: 30, y: 0) // lasso, moved
        changed = ledger.changed(in: canvas)
        #expect(Set(changed.map(\.page)) == [ids[0], ids[2]])
        for change in changed { ledger.didSave(change) }
        canvas.strokes.remove(at: 2) // eraser
        changed = ledger.changed(in: canvas)
        #expect(changed.map(\.page) == [ids[1]])
        #expect(changed.first?.drawing.strokes.isEmpty == true)
    }

    /// A lasso drag carries a stroke from one page to another. The page that gains it is written
    /// first: if the second write fails, the stroke is on disk twice and not nowhere.
    @Test func aStrokeMovedToAnotherPageIsWrittenThereFirst() throws {
        var (ids, canvas, ledger) = try opened([testInk(), testInk(), PKDrawing()])

        canvas.strokes[0].transform = canvas.strokes[0].transform.translatedBy(x: 0, y: 2 * 1110) // page 1 → page 3
        let changed = ledger.changed(in: canvas)
        #expect(changed.map(\.page) == [ids[2], ids[0]])
        #expect(changed.map(\.drawing.strokes.count) == [1, 0])
        #expect(ledger.split(canvas).values.map(\.strokes.count).reduce(0, +) == 2)
    }

    /// One lasso drag carries strokes down a page from pages 1 and 2 together, so page 2 both
    /// gains and loses. Whichever write fails, every stroke is in the file of at least one page:
    /// twice maybe, never nowhere. And the next try finishes the job.
    @Test func strokesMovedAcrossThreePagesAreInSomeFileWhicheverWriteFails() throws {
        let xs: [CGFloat] = [100, 300, 400, 500] // one stroke on page 1, three on page 2
        var second = testInk(at: CGPoint(x: 300, y: 100))
        second.append(testInk(at: CGPoint(x: 400, y: 300)))
        second.append(testInk(at: CGPoint(x: 500, y: 500)))
        func holds(_ files: [UUID: PKDrawing], _ x: CGFloat) -> Int {
            files.values.flatMap(\.strokes).filter { abs($0.renderBounds.minX - x) < 3 }.count
        }

        var failAt = 0
        while true {
            var (ids, canvas, ledger) = try opened([testInk(), second, PKDrawing()])
            var files = ledger.split(canvas) // what is on disk
            for i in canvas.strokes.indices { canvas.strokes[i].transform = canvas.strokes[i].transform.translatedBy(x: 0, y: 1110) }

            let writes = ledger.changed(in: canvas)
            for write in writes.prefix(failAt) {
                files[write.page] = write.drawing
                ledger.didSave(write)
            }
            for x in xs { #expect(holds(files, x) >= 1, "the write at \(failAt) of \(writes.count) failed, stroke at x \(x)") }

            // The next save writes what is left, and every stroke is then on its page, once.
            for write in ledger.changed(in: canvas) {
                files[write.page] = write.drawing
                ledger.didSave(write)
            }
            #expect(ids.map { files[$0]?.strokes.count } == [0, 1, 3])
            for x in xs { #expect(holds(files, x) == 1) }
            #expect(ledger.changed(in: canvas).isEmpty)
            if failAt == writes.count { break }
            failAt += 1
        }
    }

    /// Two pages trade a stroke before either is saved. No order of two writes keeps both strokes
    /// on disk, so the first write keeps what the page held, and only the last takes it out.
    @Test func twoPagesThatTradeStrokesLoseNeitherWhenAWriteFails() throws {
        func holds(_ files: [UUID: PKDrawing], _ x: CGFloat) -> Int {
            files.values.flatMap(\.strokes).filter { abs($0.renderBounds.minX - x) < 3 }.count
        }
        var failAt = 0
        while true {
            var (ids, canvas, ledger) = try opened([testInk(at: CGPoint(x: 100, y: 100)), testInk(at: CGPoint(x: 400, y: 100))])
            var files = ledger.split(canvas)
            canvas.strokes[0].transform = canvas.strokes[0].transform.translatedBy(x: 0, y: 1110)
            canvas.strokes[1].transform = canvas.strokes[1].transform.translatedBy(x: 0, y: -1110)

            let writes = ledger.changed(in: canvas)
            for write in writes.prefix(failAt) {
                files[write.page] = write.drawing
                ledger.didSave(write)
            }
            #expect(holds(files, 100) >= 1 && holds(files, 400) >= 1, "the write at \(failAt) of \(writes.count) failed")

            for write in ledger.changed(in: canvas) {
                files[write.page] = write.drawing
                ledger.didSave(write)
            }
            #expect(ids.map { files[$0]?.strokes.count } == [1, 1])
            #expect(holds(files, 100) == 1 && holds(files, 400) == 1)
            if failAt == writes.count { break }
            failAt += 1
        }
    }

    /// A stroke that was saved on a page stays on it while nothing touches it, even when its
    /// centre is nearer to a neighbour: a stroke does not change files behind the student's back.
    @Test func aStrokeNothingTouchedStaysOnItsPage() throws {
        // Saved on page 1, 30 points under its bottom edge (v0.1 let a stroke run off the page).
        var (ids, canvas, ledger) = try opened([testInk(at: CGPoint(x: 100, y: 1086 + 10)), PKDrawing()])
        #expect(ledger.changed(in: canvas).isEmpty)
        #expect(ledger.split(canvas)[ids[0]]?.strokes.count == 1)

        // Pages added at the end leave the canvas as it is; a page moved above the ink does not.
        let third = Page(id: UUID(), paper: .lined, paperColor: .white)
        let pages = ledger.layout.slots.map { Page(id: $0.id, size: $0.frame.size, paper: .lined, paperColor: .white) }
        #expect(ledger.fits(NotebookLayout(pages: pages + [third])))
        #expect(!ledger.fits(NotebookLayout(pages: [third] + pages)))
        #expect(!ledger.fits(NotebookLayout(pages: [pages[1]])))
        ledger.move(to: NotebookLayout(pages: pages + [third]))
        canvas.append(testInk(at: CGPoint(x: 100, y: 2 * 1110 + 50)))
        #expect(ledger.changed(in: canvas).map(\.page) == [third.id])
    }

    @Test func aNotebookWithNoLivePagesMergesAndSplitsToNothing() throws {
        let empty = NotebookLayout(pages: [])
        #expect(StrokeSplitter.merge([UUID(): testInk()], layout: empty).strokes.isEmpty)
        #expect(StrokeSplitter.split(PKDrawing(), layout: empty).isEmpty)
        #expect(StrokeSplitter.split(testInk(), layout: empty).isEmpty)
        var ledger = InkLedger([:], layout: empty, canvas: PKDrawing())
        #expect(ledger.changed(in: PKDrawing()).isEmpty)
        #expect(ledger.fits(empty))
    }

    /// If the canvas does not hold what it was given, nothing on disk is taken as known:
    /// every page with ink is written from the canvas, and the canvas is not reused as it is.
    @Test func aCanvasThatIsNotTheMergeCountsAsUnsaved() throws {
        let pages = [page(), page()]
        let layout = NotebookLayout(pages: pages)
        let onDisk = [pages[0].id: testInk(), pages[1].id: testInk()]
        var canvas = StrokeSplitter.merge(onDisk, layout: layout)
        canvas.strokes.removeFirst()

        var ledger = InkLedger(onDisk, layout: layout, canvas: canvas)
        #expect(!ledger.fits(layout))
        #expect(ledger.changed(in: canvas).map(\.page) == [pages[1].id])
    }
}
