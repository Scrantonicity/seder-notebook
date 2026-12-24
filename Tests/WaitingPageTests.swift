import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// The empty page that waits at the end of a notebook.
@MainActor
struct WaitingPageTests {
    let dir = tempDirectory()
    var store: NotebookStore { NotebookStore(directory: dir, now: { Date(timeIntervalSince1970: 1_800_000_000) }) }

    private func write(_ store: NotebookStore, _ page: UUID, in id: UUID) {
        store.save(testInk(), notebook: id, page: page)
    }

    /// A notebook whose one page is written on, and the page that waits after it.
    private func written() throws -> (store: NotebookStore, id: UUID, page: UUID, waiting: UUID) {
        let store = store
        var style = PageStyle()
        style.choose(Paper.grid)
        let id = store.create(title: "חשבון", style: style).id
        let page = try #require(store.notebook(id)?.livePages.first?.id)
        store.keepPageWaiting(in: id)
        #expect(store.notebook(id)?.pages.count == 1) // an empty last page is enough
        write(store, page, in: id)
        store.keepPageWaiting(in: id)
        let last = try #require(store.notebook(id)?.livePages.last)
        #expect(last.waiting == true && last.id != page && last.paper == .grid)
        return (store, id, page, last.id)
    }

    @Test func onePageWaitsAfterTheLastWrittenOneAndIsNotCounted() throws {
        let (store, id, _, waiting) = try written()
        store.keepPageWaiting(in: id)
        #expect(store.notebook(id)?.livePages.count == 2 && store.notebook(id)?.pageCount == 1)
        write(store, waiting, in: id)
        #expect(store.notebook(id)?.pageCount == 2)
        store.keepPageWaiting(in: id)
        let again = try #require(NotebookStore(directory: dir).notebook(id))
        #expect(again.livePages.map { $0.waiting == true } == [false, false, true])
    }

    @Test func itStaysLastWhateverIsAdded() throws {
        let (store, id, page, waiting) = try written()
        let added = try #require(store.addPage(to: id))
        let after = try #require(store.addPage(to: id, after: waiting))
        store.copyPages([page], in: id)
        let pasted = store.pastePages(in: id)
        #expect(store.notebook(id)?.livePages.map(\.id) == [page, added, after] + pasted + [waiting])
        store.movePages([waiting], in: id, toLiveIndex: 0)
        store.keepPageWaiting(in: id)
        #expect(store.notebook(id)?.livePages.last?.id == waiting)
    }

    @Test func itIsNotThrownOutUntilSomethingIsOnIt() throws {
        let (store, id, page, waiting) = try written()
        store.trashPages([page, waiting], in: id)
        #expect(store.notebook(id)?.livePages.map(\.id) == [waiting])
        write(store, waiting, in: id)
        store.trashPages([waiting], in: id)
        #expect(store.notebook(id)?.livePages.isEmpty == true)
    }

    @Test func itIsExportedOnlyWhenAskedForAlone() throws {
        let (store, id, page, waiting) = try written()
        let notebook = try #require(store.notebook(id))
        #expect(ExportJob([notebook], store: store).count == 1)
        #expect(ExportJob([notebook], pages: [page, waiting], store: store).count == 1)
        #expect(ExportJob([notebook], pages: [waiting], store: store).count == 1)
        write(store, waiting, in: id)
        #expect(ExportJob([try #require(store.notebook(id))], store: store).count == 2)
    }

    @Test func aCopyOfTheNotebookHasItsOwn() throws {
        let (store, id, _, _) = try written()
        let copy = try #require(store.duplicateNotebook(id))
        #expect(store.notebook(copy)?.livePages.map { $0.waiting == true } == [false, true])
    }

    @Test func anEmptyPageStandsBehindThePagesThatCameIn() throws {
        let store = store
        let id = store.create(title: "שקפים").id
        let empty = try #require(store.notebook(id)?.livePages.first?.id)
        store.letWait(empty, in: id)
        let slide = try #require(store.addPage(to: id))
        #expect(store.notebook(id)?.livePages.map(\.id) == [slide, empty])
    }
}
