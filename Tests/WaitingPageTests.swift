import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// The empty page that waits at the end of a notebook, among the things that are done to pages.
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
        write(store, page, in: id)
        store.addWaitingPage(to: id)
        let last = try #require(store.notebook(id)?.livePages.last)
        #expect(last.waiting == true && last.id != page && last.paper == .grid)
        return (store, id, page, last.id)
    }

    @Test func onePageWaitsAfterTheLastWrittenOneAndIsNotCounted() throws {
        let (store, id, _, waiting) = try written()
        #expect(store.notebook(id)?.livePages.count == 2 && store.notebook(id)?.pageCount == 1)
        write(store, waiting, in: id)
        #expect(store.notebook(id)?.pageCount == 2)
        // One that nothing was put on is not there the next time the app opens.
        store.addWaitingPage(to: id)
        store.setPinned(true, notebook: id)
        let again = try #require(NotebookStore(directory: dir).notebook(id))
        #expect(again.livePages.map(\.isWaiting) == [false, false])
    }

    @Test func itStaysLastWhateverIsAdded() throws {
        let (store, id, page, waiting) = try written()
        let sheet = try #require(store.addPage(to: id, size: (.a4, true)))
        store.copyPages([page], in: id)
        let pasted = store.pastePages(in: id)
        #expect(store.notebook(id)?.livePages.map(\.id) == [page, sheet] + pasted + [waiting])
        // A page that is asked for at the end is the one that waits there.
        #expect(store.addPage(to: id) == waiting && store.notebook(id)?.pageCount == 3 + pasted.count)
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

    @Test func aCopyOfTheNotebookGoesWithoutIt() throws {
        let (store, id, _, _) = try written()
        let copy = try #require(store.duplicateNotebook(id))
        #expect(store.notebook(copy)?.livePages.map(\.isWaiting) == [false])
    }

    @Test func anEmptyPageStandsBehindThePagesThatCameIn() throws {
        let store = store
        let id = store.create(title: "שקפים").id
        let empty = try #require(store.notebook(id)?.livePages.first?.id)
        store.letWait(empty, in: id)
        // Asked for again, it is the page itself; one of another size comes before it.
        let slide = try #require(store.addPage(to: id, size: (.a5, false)))
        #expect(store.notebook(id)?.livePages.map(\.id) == [slide, empty])
        #expect(store.addPage(to: id) == empty)
    }
}
