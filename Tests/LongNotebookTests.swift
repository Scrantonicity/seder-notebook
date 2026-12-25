#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// A notebook for a whole term. Its ink is compared away from the main thread, so the pen does
/// not wait for a save; and whatever the student does meanwhile, every page's file ends up
/// holding exactly what is on the page.
@MainActor
struct LongNotebookTests {
    let dir = tempDirectory()
    let store: NotebookStore
    let notebook: UUID

    /// Twelve pages of a hundred strokes: more than are compared on the main thread.
    init() {
        store = NotebookStore(directory: dir)
        let created = store.create(title: "אנליזה")
        for _ in 0..<11 { store.addPage(to: created.id) }
        notebook = created.id
        for page in store.notebook(notebook)!.pages { store.save(Self.fullPage(100), notebook: notebook, page: page.id) }
    }

    private static func fullPage(_ count: Int) -> PKDrawing {
        PKDrawing(strokes: (0..<count).map { (i: Int) -> PKStroke in
            let from = CGPoint(x: CGFloat(60 + i % 10 * 40), y: CGFloat(60 + i / 10 * 28))
            return testInk(at: from, to: CGPoint(x: from.x + 20, y: from.y + 6)).strokes[0]
        })
    }

    private var pages: [Page] { store.notebook(notebook)?.livePages ?? [] }

    private func open() throws -> (view: NotebookCanvasView, canvas: PKCanvasView) {
        let view = NotebookCanvasView(store: store, notebookID: notebook)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.flush()
        view.wait = { _ in } // the pause after a stroke is over at once
        return (view, try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first))
    }

    private func change(_ canvas: PKCanvasView, of view: NotebookCanvasView, _ change: (inout PKDrawing) -> Void) {
        var drawing = canvas.drawing
        change(&drawing)
        canvas.drawing = drawing
        view.canvasViewDrawingDidChange(canvas)
    }

    private func line(_ x: CGFloat, _ y: CGFloat, on page: Int) -> PKDrawing { testInk(at: CGPoint(x: x, y: 1110 * CGFloat(page) + y)) }

    /// A stroke, told by where it is on its page and what drew it.
    private func name(_ stroke: PKStroke, from top: CGFloat = 0) -> String {
        "\(Int(stroke.renderBounds.minX.rounded())) \(Int((stroke.renderBounds.minY - top).rounded())) \(stroke.ink.inkType.rawValue)"
    }
    /// Every page's strokes as the canvas shows them.
    private func shown(_ canvas: PKCanvasView) -> [[String]] {
        pages.indices.map { page in
            let top = 1110 * CGFloat(page)
            return canvas.drawing.strokes.filter { $0.renderBounds.midY > top - 12 && $0.renderBounds.midY <= top + 1098 }.map { name($0, from: top) }.sorted()
        }
    }
    /// And as an app that starts now would read them.
    private func onDisk() -> [[String]] {
        let fresh = NotebookStore(directory: dir)
        return pages.map { fresh.drawing(notebook: notebook, page: $0.id).strokes.map { name($0) }.sorted() }
    }

    /// Holds each comparison, once made, until the test lets it go.
    private final class Gate {
        private(set) var held = 0
        var open = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func hold() async {
            held += 1
            if open { return }
            await withCheckedContinuation { waiting.append($0) }
        }
        func letGo() { waiting.removeFirst().resume() }
    }
    private func gate(_ view: NotebookCanvasView) -> Gate {
        let gate = Gate()
        view.compare = { ledger, ink in
            let found = await ledger.found(in: ink)
            await gate.hold()
            return found
        }
        return gate
    }

    @Test func aChangeOnAnyPageReachesItsFileWithNoOneAskingForIt() async throws {
        let (view, canvas) = try open()
        var aside = 0
        view.compare = { aside += 1; return await $0.found(in: $1) }
        var earlier: [PKDrawing] = []
        func step(_ make: (inout PKDrawing) -> Void) async throws {
            earlier.append(canvas.drawing)
            change(canvas, of: view, make)
            let now = shown(canvas)
            try await until { store.saveState != .saving }
            let kept = onDisk()
            // An empty page may have come after the last one meanwhile, and nothing else.
            #expect(kept.count >= now.count && kept.dropFirst(now.count).allSatisfy(\.isEmpty), "step \(earlier.count)")
            if kept.count != now.count { print("MEASURE step \(earlier.count): \(kept.count) pages on disk, \(now.count) shown before") }
            for page in now.indices where kept[page] != now[page] {
                let (more, less) = (Set(kept[page]).subtracting(now[page]), Set(now[page]).subtracting(kept[page]))
                Issue.record("step \(earlier.count), page \(page): \(kept[page].count) on disk and \(now[page].count) shown; only on disk \(more.prefix(4)), only shown \(less.prefix(4))")
            }
        }
        for page in pages.indices { try await step { $0.append(line(500, 700, on: page)) } }
        #expect(aside >= 12) // none of them on the main thread
        // Rubbed out on three pages in one go, and one page wholly.
        try await step { drawing in drawing.strokes.removeAll { [2, 5, 9].contains(Int($0.renderBounds.midY / 1110)) && $0.renderBounds.minX < 200 } }
        try await step { drawing in drawing.strokes.removeAll { $0.renderBounds.midY < 1098 } }
        // Taken from one page to the next, on two pages at once.
        try await step { drawing in
            for i in drawing.strokes.indices where [3, 7].contains(Int(drawing.strokes[i].renderBounds.midY / 1110)) && drawing.strokes[i].renderBounds.minX < 150 {
                drawing.strokes[i].transform = drawing.strokes[i].transform.concatenating(CGAffineTransform(translationX: 0, y: 1110 + 400))
            }
        }
        // Many strokes put on one page, and the ink of another changed where it lies.
        try await step { drawing in for i in 0..<60 { drawing.append(line(100, 500 + 8 * CGFloat(i), on: 6)) } }
        try await step { drawing in
            for i in drawing.strokes.indices where Int(drawing.strokes[i].renderBounds.midY / 1110) == 10 { drawing.strokes[i].ink = PKInk(.marker, color: .yellow) }
        }
        // Taken back, all of it, and one step put back.
        for drawing in earlier.suffix(6).reversed() + [earlier[14]] { try await step { $0 = drawing } }
        #expect(store.lastError == nil)
    }

    @Test func whatIsDrawnWhileTheInkIsComparedIsSavedAfterIt() async throws {
        let (view, canvas) = try open()
        let gate = gate(view), before = onDisk()
        change(canvas, of: view) { $0.append(line(500, 700, on: 11)) }
        let first = shown(canvas)
        try await until { gate.held == 1 }
        change(canvas, of: view) { drawing in
            drawing.append(line(500, 700, on: 0))
            drawing.strokes.removeAll { Int($0.renderBounds.midY / 1110) == 5 }
        }
        change(canvas, of: view) { $0.append(line(500, 800, on: 11)) }
        #expect(onDisk() == before && store.saveState == .saving)
        gate.letGo()
        try await until { gate.held == 2 } // it begins the next by itself
        #expect(onDisk() == first)
        #expect(store.saveState == .saving) // and nobody was told that all is saved
        gate.letGo()
        let second = shown(canvas)
        try await until { store.saveState != .saving }
        #expect(onDisk() == second)
        #expect(gate.held == 2)
    }

    /// The student leaves, or the app is about to go: nothing waits for the comparison, and what
    /// it found, when it comes, is not taken for what is on the page now.
    @Test func whoAsksForASaveDoesNotWaitForTheComparison() async throws {
        let (view, canvas) = try open()
        let gate = gate(view)
        change(canvas, of: view) { $0.append(line(500, 700, on: 11)) }
        try await until { gate.held == 1 }
        change(canvas, of: view) { drawing in
            drawing.strokes.removeLast()
            drawing.append(line(300, 800, on: 4))
        }
        view.flush()
        let left = shown(canvas)
        #expect(onDisk() == left)
        gate.letGo()
        for _ in 0..<20 { await Task {}.value }
        #expect(onDisk() == left)
        #expect(gate.held == 1)

        // With no change since the comparison began, it is still not on disk: a save writes it.
        change(canvas, of: view) { $0.append(line(500, 900, on: 2)) }
        try await until { gate.held == 2 }
        view.leave()
        #expect(onDisk() == shown(canvas))
        gate.letGo()
    }

    /// The empty page that comes as the student writes near the end does not make the pen wait.
    @Test func aPageAddedAtTheEndDoesNotHoldThePenAndLosesNothing() async throws {
        let (view, canvas) = try open()
        let gate = gate(view), before = onDisk()
        change(canvas, of: view) { $0.append(line(500, 700, on: 11)) }
        try await until { gate.held == 1 }
        store.addPage(to: notebook)
        view.reload()
        #expect(onDisk() == before + [[]]) // the ink was not compared for it
        change(canvas, of: view) { $0.append(line(500, 700, on: 12)) }
        gate.letGo()
        try await until { gate.held == 2 }
        gate.letGo()
        let now = shown(canvas)
        try await until { store.saveState != .saving }
        #expect(onDisk() == now && now[12].count == 1)

        // A page that comes between others moves ink: that is written first, as it was drawn.
        change(canvas, of: view) { $0.append(line(500, 800, on: 3)) }
        let count = canvas.drawing.strokes.count
        store.addPage(to: notebook, after: pages[0].id)
        view.reload()
        #expect(canvas.drawing.strokes.count == count)
        #expect(onDisk() == shown(canvas))
    }

    @Test func openInTwoPlacesBothKeepWhatEachWrote() async throws {
        let (one, canvas) = try open(), (two, other) = try open()
        let gate = gate(one)
        change(canvas, of: one) { $0.append(line(500, 700, on: 11)) }
        try await until { gate.held == 1 }
        change(other, of: two) { $0.append(line(500, 800, on: 11)) }
        try await until { canvas.drawing.strokes.count == 1202 && other.drawing.strokes.count == 1202 }
        gate.open = true
        gate.letGo()
        try await until { store.saveState != .saving }
        #expect(onDisk() == shown(canvas) && shown(canvas) == shown(other))
    }

    /// What the main thread does in a save, beside what is now done away from it.
    @Test func aSaveOfALongNotebookDoesNotHoldTheHand() async throws {
        let ink = Self.fullPage(300), clock = ContinuousClock()
        for count in [30, 100, 300] {
            let all = (0..<count).map { _ in Page(id: UUID(), size: CGSize(width: 768, height: 1086), paper: .lined, paperColor: .white) }
            let layout = NotebookLayout(pages: all), drawings = Dictionary(uniqueKeysWithValues: all.map { ($0.id, ink) })
            var canvas = StrokeSplitter.merge(drawings, layout: layout)
            var ledger = InkLedger(drawings, layout: layout, canvas: canvas), same = ledger
            canvas.append(line(500, 900, on: count - 1))
            #expect(ledger.isLong)
            var found: InkLedger.Found!
            let whole = await clock.measure { found = await ledger.found(in: canvas) } / .milliseconds(1)
            let held = clock.measure {
                ledger.take(found)
                for change in found.changes { ledger.didSave(change) }
            } / .milliseconds(1)
            print("MEASURE a save of \(count) pages of 300 strokes: compared in \(whole) ms, the main thread held for \(held) ms")
            #expect(held < 8 * pace)
            #expect(found.changes.map(\.page) == [all[count - 1].id] && found.changes[0].drawing.strokes.count == 301)
            #expect(same.changed(in: canvas).map(\.page) == found.changes.map(\.page)) // the same as on the main thread
            #expect(ledger.changed(in: canvas).isEmpty)
        }
    }
}
#endif
