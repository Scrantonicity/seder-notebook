import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// Clearing, turning, copying, cutting, pasting and moving pages: each has a way back, and what
/// was written is never gone with it.
@MainActor
struct PageChangeTests {
    let dir = tempDirectory()
    let store: NotebookStore

    init() { store = NotebookStore(directory: dir) }

    private func notebook(pages count: Int, color: PaperColor = .white) -> (UUID, [UUID]) {
        let notebook = store.create(title: "מבוא לכלכלה", paperColor: color)
        return (notebook.id, [notebook.pages[0].id] + (1..<count).compactMap { _ in store.addPage(to: notebook.id) })
    }

    private func live(_ id: UUID) -> [UUID] { store.notebook(id)?.livePages.map(\.id) ?? [] }
    private func trash(_ id: UUID) -> [UUID] { store.notebook(id)?.pages.filter { $0.deletedAt != nil }.map(\.id) ?? [] }
    private func strokes(_ page: UUID, in id: UUID) -> Int { store.drawing(notebook: id, page: page).strokes.count }

    /// Gives the page a slide, as an import does.
    private func makeSlide(_ page: UUID, in id: UUID) throws {
        var record = try #require(store.notebook(id))
        let at = try #require(record.pages.firstIndex { $0.id == page })
        record.pages[at].size = CGSize(width: 768, height: 432)
        record.pages[at].background = PageBackground(source: "ab12.pdf", pageIndex: 0, slideRect: CGRect(x: 0, y: 0, width: 768, height: 432))
        store.update(record)
        let source = store.sourceURL(notebook: id, source: "ab12.pdf")
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("slides".utf8).write(to: source)
    }

    @Test func aClearedPageIsEmptyAndItsInkComesBack() throws {
        let (id, ids) = notebook(pages: 3)
        store.save(testInk(), notebook: id, page: ids[1])
        store.setBookmark(true, page: ids[1], in: id)
        store.setLastPage(ids[1], in: id)

        store.clearPages(ids, in: id) // the two empty pages stay as they are
        let empty = live(id)[1]
        #expect(live(id) == [ids[0], empty, ids[2]])
        #expect(empty != ids[1])
        #expect(strokes(empty, in: id) == 0)
        #expect(store.notebook(id)?.pages.first { $0.id == empty }?.isBookmarked == true)
        #expect(store.notebook(id)?.lastPage == empty)
        #expect(trash(id) == [ids[1]])

        store.undoTrash()
        #expect(live(id) == ids)
        #expect(trash(id).isEmpty)
        #expect(strokes(ids[1], in: id) == 1)
        #expect(store.notebook(id)?.lastPage == ids[1])
        // And so it is on disk.
        #expect(NotebookStore(directory: dir).drawing(notebook: id, page: ids[1]).strokes.count == 1)
    }

    @Test func whatWasWrittenAfterAClearIsInTheTrashAfterTheUndo() throws {
        let (id, ids) = notebook(pages: 1)
        store.save(testInk(), notebook: id, page: ids[0])
        store.clearPages(ids, in: id)
        let after = try #require(live(id).first)
        store.save(testInk(at: CGPoint(x: 50, y: 700)), notebook: id, page: after)
        store.undoTrash()
        #expect(live(id) == ids)
        #expect(trash(id) == [after])
        #expect(strokes(after, in: id) == 1)
    }

    @Test func anEmptyPageHasNothingToClear() {
        let (id, ids) = notebook(pages: 1)
        store.save(testInk(), notebook: id, page: ids[0])
        store.save(PKDrawing(), notebook: id, page: ids[0]) // written on, and emptied by hand
        #expect(!store.isWritten(ids[0], in: id))
        store.clearPages(ids, in: id)
        #expect(live(id) == ids)
        #expect(store.lastTrashed == nil)
    }

    @Test func aSlideTurnsWithWhatIsOnIt() throws {
        let (id, ids) = notebook(pages: 2)
        try makeSlide(ids[0], in: id)
        store.save(testInk(at: CGPoint(x: 0, y: 0), to: CGPoint(x: 100, y: 0)), notebook: id, page: ids[0])

        store.turnPages(ids, in: id) // the page of paper is left alone
        let turned = try #require(store.notebook(id)?.livePages.first)
        #expect(live(id) == [turned.id, ids[1]])
        #expect(abs(turned.size.height - 768 * 768 / 432) < 0.01)
        let slide = try #require(turned.background)
        #expect(slide.turn == 1)
        #expect(abs(slide.slideRect.minX) < 0.01 && abs(slide.slideRect.width - 768) < 0.01)
        #expect(abs(slide.slideRect.height - turned.size.height) < 0.01)
        // The top left corner is now the top right one, and what ran to the right runs down.
        let ink = store.drawing(notebook: id, page: turned.id)
        #expect(ink.strokes.count == 1)
        #expect(ink.bounds.maxX > 740 && ink.bounds.height > 150 && ink.bounds.width < 40)

        store.undoTrash()
        #expect(live(id) == ids)
        #expect(strokes(ids[0], in: id) == 1)
        #expect(trash(id).isEmpty)
    }

    @Test func aPageThatCannotBeReadIsNotTurned() throws {
        let (id, ids) = notebook(pages: 1)
        try makeSlide(ids[0], in: id)
        try Data("not ink".utf8).write(to: store.pageURL(notebook: id, page: ids[0]))
        store.turnPages(ids, in: id)
        #expect(live(id) == ids)
        #expect(store.lastError != nil)
    }

    @Test func aPagePastedInAnotherNotebookBringsEverythingItHas() throws {
        let (from, ids) = notebook(pages: 2)
        let (to, there) = notebook(pages: 2, color: .dark)
        try makeSlide(ids[0], in: from)
        store.save(testInk(), notebook: from, page: ids[0])
        store.save(testInk(at: CGPoint(x: 100, y: 500)), notebook: from, page: ids[1])

        store.copyPages([ids[1], ids[0]], in: from)
        let pasted = store.pastePages(after: there[0], in: to)
        #expect(live(to) == [there[0]] + pasted + [there[1]])
        #expect(pasted.count == 2)
        // In the order they had in their notebook, whatever order they were chosen in.
        #expect(store.notebook(to)?.livePages[1].background?.source == "ab12.pdf")
        #expect(FileManager.default.fileExists(atPath: store.sourceURL(notebook: to, source: "ab12.pdf").path(percentEncoded: false)))
        #expect(pasted.allSatisfy { strokes($0, in: to) == 1 })
        // The ink of a notebook is shown one way, so the pages take the side of those beside them.
        #expect(store.notebook(to)?.livePages.allSatisfy(\.paperColor.isDark) == true)
        // What was copied stays where it was, and can be pasted again.
        #expect(live(from) == ids)
        #expect(store.pastePages(in: to).count == 2)

        store.undoTrash()
        #expect(live(to) == [there[0]] + pasted + [there[1]])
        #expect(trash(to).isEmpty) // a copy nothing was done on is gone, not in the trash
    }

    @Test func aPageThatWasCutComesBackWithAPasteOrAnUndo() {
        let (id, ids) = notebook(pages: 3)
        store.save(testInk(), notebook: id, page: ids[0])
        store.cutPages([ids[0]], in: id)
        #expect(live(id) == [ids[1], ids[2]])
        let pasted = store.pastePages(after: ids[2], in: id)
        #expect(live(id) == [ids[1], ids[2]] + pasted)
        #expect(pasted.allSatisfy { strokes($0, in: id) == 1 })
        #expect(trash(id) == [ids[0]])

        store.cutPages([ids[1]], in: id)
        store.undoTrash()
        #expect(live(id) == [ids[1], ids[2]] + pasted)
    }

    @Test func movedAndDuplicatedPagesGoBack() {
        let (id, ids) = notebook(pages: 4)
        store.save(testInk(), notebook: id, page: ids[3])
        store.movePages([ids[3], ids[1]], in: id, toLiveIndex: 0)
        #expect(live(id) == [ids[1], ids[3], ids[0], ids[2]])
        store.undoTrash()
        #expect(live(id) == ids)

        store.duplicatePages([ids[3]], in: id)
        #expect(live(id).count == 5)
        store.undoTrash()
        #expect(live(id) == ids)
        #expect(strokes(ids[3], in: id) == 1)

        // Steps are taken back one at a time, the last one first (the page manager).
        store.movePages([ids[0]], in: id, toLiveIndex: 4)
        let first = store.lastTrashed
        store.movePages([ids[1]], in: id, toLiveIndex: 4)
        let second = store.lastTrashed
        if let second { store.takeBack(second) }
        if let first { store.takeBack(first) }
        #expect(live(id) == ids)
    }
}
