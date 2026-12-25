import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// Another sheet for a page that is there: nothing on it is cut or lost, and there is a way back.
@MainActor
struct PageSizeTests {
    let store = NotebookStore(directory: tempDirectory(), now: { Date(timeIntervalSince1970: 1_800_000_000) })

    private func notebook(pages count: Int = 1) -> (UUID, [UUID]) {
        let notebook = store.create(title: "מבוא לכלכלה", paper: .lined, paperColor: .white)
        return (notebook.id, [notebook.pages[0].id] + (1..<count).compactMap { _ in store.addPage(to: notebook.id) })
    }

    private func live(_ id: UUID) -> [Page] { store.notebook(id)?.livePages ?? [] }

    @Test func anEmptyPageChangesInItsPlace() {
        let (id, ids) = notebook(pages: 2)
        #expect(!store.resizeMoves([ids[0]], to: .legal, sideways: true, in: id))
        store.resizePages([ids[0]], to: .legal, sideways: true, in: id)
        #expect(live(id).map(\.id) == ids)
        #expect(live(id)[0].size == PaperSize.legal.points(sideways: true))
        #expect(live(id)[1].size == PageGeometry.size)
        store.undoTrash()
        #expect(live(id)[0].size == PageGeometry.size)
    }

    @Test func aSheetOfTheSameShapeLeavesTheInkAlone() {
        let (id, ids) = notebook()
        store.save(testInk(at: CGPoint(x: 100, y: 1000)), notebook: id, page: ids[0])
        #expect(!store.resizeMoves(ids, to: .a5, sideways: false, in: id))
        store.resizePages(ids, to: .a5, sideways: false, in: id)
        #expect(live(id).map(\.id) == ids)
        #expect(live(id)[0].style.size == .a5)
        #expect(store.drawing(notebook: id, page: ids[0]).bounds.minY > 990)
    }

    @Test func whatIsWrittenIsMadeSmallerAndNeverCut() throws {
        let (id, ids) = notebook()
        store.save(testInk(at: CGPoint(x: 600, y: 1000), to: CGPoint(x: 700, y: 1040)), notebook: id, page: ids[0])
        let typed = PageElement(frame: CGRect(x: 400, y: 900, width: 300, height: 40), kind: .text(TextBody(string: "שלום", size: 20)))
        store.save([typed], notebook: id, page: ids[0])
        #expect(store.resizeMoves(ids, to: .a4, sideways: true, in: id))

        store.resizePages(ids, to: .a4, sideways: true, in: id)
        let page = try #require(live(id).first)
        #expect(page.id != ids[0] && page.size == PaperSize.a4.points(sideways: true))
        let ink = store.drawing(notebook: id, page: page.id)
        #expect(ink.strokes.count == 1)
        #expect(ink.bounds.maxY <= page.size.height + 0.5)
        // It keeps to the side the lines begin at.
        #expect(ink.bounds.maxX > 700)
        let moved = try #require(store.elements(notebook: id, page: page.id).first)
        #expect(moved.frame.maxY < page.size.height)
        #expect(try #require(moved.text).size < 20)

        store.undoTrash()
        #expect(live(id).map(\.id) == ids)
        #expect(store.drawing(notebook: id, page: ids[0]).bounds.minY > 990)
        #expect(store.elements(notebook: id, page: ids[0]) == [typed])
    }

    @Test func inkThatFitsStaysWhereItIs() throws {
        let (id, ids) = notebook()
        store.save(testInk(), notebook: id, page: ids[0])
        let before = store.drawing(notebook: id, page: ids[0]).bounds
        store.resizePages(ids, to: .letter, sideways: false, in: id)
        let page = try #require(live(id).first)
        #expect(page.size == PaperSize.letter.points(sideways: false))
        #expect(store.drawing(notebook: id, page: page.id).bounds == before)
    }

    /// The way back to a shorter page would leave what was written since below its edge.
    @Test func aPageWrittenOnSinceKeepsItsNewSize() {
        let (id, ids) = notebook()
        store.resizePages(ids, to: .legal, sideways: false, in: id)
        store.save(testInk(at: CGPoint(x: 100, y: 1200)), notebook: id, page: ids[0])
        store.undoTrash()
        #expect(live(id)[0].size == PaperSize.legal.points(sideways: false))
        #expect(store.drawing(notebook: id, page: ids[0]).strokes.count == 1)
    }

    @Test func aPageOfAFileKeepsItsSize() throws {
        let (id, ids) = notebook()
        var record = try #require(store.notebook(id))
        record.pages[0].size = CGSize(width: 768, height: 432)
        record.pages[0].background = PageBackground(source: "ab12.pdf", pageIndex: 0, slideRect: CGRect(x: 0, y: 0, width: 768, height: 432))
        store.update(record)
        store.resizePages(ids, to: .a3, sideways: false, in: id)
        #expect(live(id)[0].size.height == 432 && live(id)[0].sheet == nil)
        #expect(store.lastTrashed == nil)
    }
}
