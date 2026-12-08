import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// Adding, copying, reordering and re-papering pages.
@MainActor
struct PageOpsTests {
    let store = NotebookStore(directory: tempDirectory(), now: { Date(timeIntervalSince1970: 1_800_000_000) })

    /// A notebook with `count` pages; returns its id and the page ids in order.
    private func notebook(pages count: Int, paper: Paper = .lined, color: PaperColor = .white) -> (UUID, [UUID]) {
        let notebook = store.create(title: "מבוא לכלכלה", paper: paper, paperColor: color)
        return (notebook.id, [notebook.pages[0].id] + (1..<count).compactMap { _ in store.addPage(to: notebook.id) })
    }

    private func pages(_ notebook: UUID) -> [Page] { store.notebook(notebook)?.pages ?? [] }
    private func page(_ id: UUID, in notebook: UUID) throws -> Page {
        try #require(pages(notebook).first { $0.id == id })
    }

    @Test func addPageCopiesThePaperOfThePageBefore() throws {
        let (id, ids) = notebook(pages: 2, paper: .grid, color: .dark)
        let (a, b) = (ids[0], ids[1])
        store.setPaper(.dotted, color: .cream, pages: [b], in: id)
        // A stands in for a slide page: the blank page after it takes its paper, not its slide or its height.
        var slides = try #require(store.notebook(id))
        slides.pages[0].size = CGSize(width: 768, height: 432)
        slides.pages[0].background = PageBackground(source: "ab12.pdf", pageIndex: 0,
                                                    slideRect: CGRect(x: 0, y: 0, width: 768, height: 432))
        store.update(slides)

        let afterA = try #require(store.addPage(to: id, after: a))
        #expect(pages(id).map(\.id) == [a, afterA, b])
        #expect(try page(afterA, in: id) == Page(id: afterA, paper: .grid, paperColor: .dark))

        // With no page named, the new page goes to the end and copies the last page that is not in the trash.
        store.trashPages([b], in: id)
        let last = try #require(store.addPage(to: id))
        #expect(pages(id).map(\.id) == [a, afterA, b, last])
        #expect(try page(last, in: id) == Page(id: last, paper: .grid, paperColor: .dark))
    }

    @Test func blankPagesLandRightAfterEachChosenPage() throws {
        let (id, ids) = notebook(pages: 3)
        let (a, b, c) = (ids[0], ids[1], ids[2])
        store.setPaper(.grid, color: .yellow, pages: [c], in: id)

        let added = store.addBlankPages(to: id, after: [a, c])
        #expect(added.count == 2)
        #expect(pages(id).map(\.id) == [a, added[0], b, c, added[1]])
        #expect(try page(added[0], in: id).paper == .lined)
        #expect(try page(added[1], in: id) == Page(id: added[1], paper: .grid, paperColor: .yellow))
    }

    @Test func duplicateCopiesInkAndPaper() throws {
        let (id, ids) = notebook(pages: 2, paper: .grid, color: .dark)
        let (a, b) = (ids[0], ids[1])
        var slides = try #require(store.notebook(id))
        slides.pages[0].size = CGSize(width: 768, height: 432)
        slides.pages[0].background = PageBackground(source: "ab12.pdf", pageIndex: 2,
                                                    slideRect: CGRect(x: 0, y: 0, width: 768, height: 432))
        store.update(slides)
        store.save(testInk(), notebook: id, page: a)

        store.duplicatePages([a, b], in: id)
        #expect(store.lastError == nil)
        let after = pages(id)
        #expect(after.count == 4)
        #expect([after[0].id, after[2].id] == [a, b])
        let (copyA, copyB) = (after[1], after[3])
        #expect(Set(after.map(\.id)).count == 4)
        // Each copy sits right after its original, with its paper, size and slide, and with its ink.
        let original = after[0]
        #expect(copyA == Page(id: copyA.id, size: original.size, paper: .grid, paperColor: .dark,
                              background: original.background))
        #expect(copyB == Page(id: copyB.id, paper: .grid, paperColor: .dark))
        #expect(store.drawing(notebook: id, page: copyA.id).strokes.count == 1)
        #expect(store.drawing(notebook: id, page: copyB.id).strokes.isEmpty)
        #expect(store.drawing(notebook: id, page: a).strokes.count == 1)

        // The copy has its own ink file: writing on it leaves the original as it was.
        store.save(PKDrawing(), notebook: id, page: copyA.id)
        #expect(store.drawing(notebook: id, page: a).strokes.count == 1)
    }

    /// A copy is made from the page's files. While a save of the page waits, its files are
    /// older than the page the student sees, so no copy is made of it, and the student is told.
    @Test func aPageWhoseSaveStillWaitsIsNotCopied() throws {
        let (id, ids) = notebook(pages: 2)
        let (a, b) = (ids[0], ids[1])
        let fm = FileManager.default
        let file = store.pageURL(notebook: id, page: a)
        store.save(testInk(), notebook: id, page: a)
        store.save(testInk(), notebook: id, page: b)
        // The first page's next save cannot be written: a folder sits where its file goes.
        let older = try Data(contentsOf: file)
        try fm.removeItem(at: file)
        try fm.createDirectory(at: file, withIntermediateDirectories: true)
        try Data().write(to: file.appending(path: "in the way"))
        var more = testInk()
        more.append(testInk(at: CGPoint(x: 100, y: 300)))
        #expect(!store.save(more, notebook: id, page: a))
        store.lastError = nil

        store.duplicatePages([a, b], in: id)
        #expect(store.lastError == "הדף לא שוכפל: יש בו כתיבה שעדיין לא נשמרה.")
        var after = pages(id)
        #expect(after.count == 3)
        #expect(after.map(\.id).prefix(2) == [a, b]) // no copy after the first page
        #expect(store.drawing(notebook: id, page: after[2].id).strokes.count == 1) // the second was copied
        #expect(store.drawing(notebook: id, page: a).strokes.count == 2) // and nothing of the first was lost

        // Once it is written it is copied, as it is now.
        try fm.removeItem(at: file)
        try older.write(to: file)
        store.lastError = nil
        store.duplicatePages([a], in: id)
        #expect(store.lastError == nil)
        after = pages(id)
        #expect(after.count == 4 && after[0].id == a)
        #expect(store.drawing(notebook: id, page: after[1].id).strokes.count == 2)
    }

    @Test func moveReordersLivePagesAroundTrashedOnes() throws {
        let (id, ids) = notebook(pages: 4)
        let (a, b, c, d) = (ids[0], ids[1], ids[2], ids[3])
        store.trashPages([b], in: id)
        func live() -> [UUID] { store.notebook(id)?.livePages.map(\.id) ?? [] }
        #expect(live() == [a, c, d])

        // `toLiveIndex` counts the pages the student sees, before the move (as SwiftUI's onMove does).
        store.movePages([d], in: id, toLiveIndex: 0)
        #expect(live() == [d, a, c])
        // The page in the trash keeps its index, so a restore returns it as the second page.
        #expect(pages(id).map(\.id) == [d, b, a, c])

        store.movePages([d], in: id, toLiveIndex: 2)
        #expect(live() == [a, d, c])
        store.movePages([a, c], in: id, toLiveIndex: 2) // two pages, moved together in their order
        #expect(live() == [d, a, c])
        store.movePages([d], in: id, toLiveIndex: 3)
        #expect(live() == [a, c, d])
        store.movePages([c], in: id, toLiveIndex: 99)
        #expect(live() == [a, d, c])

        #expect(pages(id).map(\.id) == [a, b, d, c])
        #expect(try page(b, in: id).deletedAt != nil)
        store.restorePage(b, in: id)
        #expect(live() == [a, b, d, c])
    }

    @Test func setPaperOnOnePageLeavesTheOthers() throws {
        let (id, ids) = notebook(pages: 3)
        store.setPaper(.grid, color: .dark, pages: [ids[1]], in: id)
        #expect(pages(id).map(\.paper) == [.lined, .grid, .lined])
        #expect(pages(id).map(\.paperColor) == [.white, .dark, .white])
        // The page looks different now, so its thumbnail is stale: its revision moves, the others' do not.
        #expect(pages(id).map(\.revision) == [0, 1, 0])
    }

    @Test func aChoiceOfDarkOrLightPaperIsForTheWholeNotebook() throws {
        let (id, ids) = notebook(pages: 4)
        store.setPaper(.grid, color: .cream, pages: [ids[0]], in: id)
        store.trashPages([ids[3]], in: id)
        let before = pages(id).map(\.revision)

        // Dark paper for the second page: every page turns dark, or the writing on the light
        // ones could not be seen beside it. Each keeps its own ruling.
        store.setPaper(.dotted, color: .dark, pages: [ids[1]], in: id, oneFamily: true)
        #expect(pages(id).map(\.paper) == [.grid, .dotted, .lined, .lined])
        #expect(pages(id).map(\.paperColor) == [.dark, .dark, .dark, .dark]) // the page in the trash too
        #expect(pages(id).map(\.revision) == before.map { $0 + 1 })

        // And back to light paper, from any page.
        store.setPaper(.lined, color: .yellow, pages: [ids[2]], in: id, oneFamily: true)
        #expect(pages(id).map(\.paper) == [.grid, .dotted, .lined, .lined])
        #expect(pages(id).map(\.paperColor) == [.yellow, .yellow, .yellow, .yellow])

        // Between light colours a page is on its own, as before.
        let light = pages(id).map(\.revision)
        store.setPaper(.lined, color: .cream, pages: [ids[2]], in: id, oneFamily: true)
        #expect(pages(id).map(\.paperColor) == [.yellow, .yellow, .cream, .yellow])
        #expect(pages(id).map(\.revision) == [light[0], light[1], light[2] + 1, light[3]])
    }

    @Test func setPaperOnAllPages() throws {
        let (id, ids) = notebook(pages: 3)
        store.setPaper(.dotted, color: .cream, pages: [ids[0]], in: id)
        store.trashPages([ids[2]], in: id)

        store.setPaper(.dotted, color: .cream, pages: nil, in: id)
        // Every page, the one in the trash too: a restored page matches its notebook.
        #expect(pages(id).map(\.paper) == [.dotted, .dotted, .dotted])
        #expect(pages(id).map(\.paperColor) == [.cream, .cream, .cream])
        #expect(pages(id).map(\.revision) == [1, 1, 1]) // the first page already had this paper
    }

    @Test func theLastPageIsRememberedWithoutCountingAsAChange() throws {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let dir = tempDirectory()
        let store = NotebookStore(directory: dir, now: { clock })
        let notebook = store.create(title: "סטטיסטיקה א")
        let second = try #require(store.addPage(to: notebook.id))
        let modified = try #require(store.notebook(notebook.id)?.modified)

        clock += 3600
        store.setLastPage(second, in: notebook.id)
        let reopened = NotebookStore(directory: dir, now: { clock })
        #expect(reopened.notebook(notebook.id)?.lastPage == second)
        #expect(reopened.notebook(notebook.id)?.modified == modified)
    }
}
