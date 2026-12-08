import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// The trash: deleting only marks the record, a restore returns it to its place with its ink,
/// and the one permitted loss is purge (30 days, or the student deleting for good).
@MainActor
struct TrashTests {
    let dir = tempDirectory()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 24 * 3600

    private func inkFile(_ notebook: UUID, _ page: UUID) -> Bool {
        FileManager.default.fileExists(atPath: dir.appending(path: "\(notebook.uuidString)/\(page.uuidString).drawing").path(percentEncoded: false))
    }

    private func folder(_ notebook: UUID) -> Bool {
        FileManager.default.fileExists(atPath: dir.appending(path: notebook.uuidString).path(percentEncoded: false))
    }

    /// A notebook with ink on each of its `count` pages.
    private func notebook(_ store: NotebookStore, title: String, pages count: Int) -> (UUID, [UUID]) {
        let notebook = store.create(title: title)
        let ids = [notebook.pages[0].id] + (1..<count).compactMap { _ in store.addPage(to: notebook.id) }
        for id in ids { store.save(testInk(), notebook: notebook.id, page: id) }
        return (notebook.id, ids)
    }

    @Test func aTrashedPageRestoresToItsPlace() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let (id, ids) = notebook(store, title: "סטטיסטיקה א", pages: 3)
        let (a, b, c) = (ids[0], ids[1], ids[2])

        store.trashPages([b], in: id)
        #expect(store.notebook(id)?.livePages.map(\.id) == [a, c])
        #expect(store.notebook(id)?.pages.map(\.id) == [a, b, c])
        #expect(store.notebook(id)?.pages[1].deletedAt == start)
        #expect(store.trashedPages.map(\.page.id) == [b])
        #expect(store.trashedPages.map(\.notebook.id) == [id])
        #expect(store.liveNotebooks.map(\.id) == [id])

        // In the trash across a relaunch, with its ink.
        let reopened = NotebookStore(directory: dir, now: { start })
        #expect(reopened.trashedPages.map(\.page.id) == [b])
        #expect(reopened.drawing(notebook: id, page: b).strokes.count == 1)

        // A page added meanwhile does not push it out of its place between A and C.
        let added = try #require(reopened.addPage(to: id, after: a))
        reopened.restorePage(b, in: id)
        #expect(reopened.notebook(id)?.livePages.map(\.id) == [a, added, b, c])
        #expect(reopened.trashedPages.isEmpty)
        #expect(reopened.drawing(notebook: id, page: b).strokes.count == 1)
        #expect(reopened.lastError == nil)
    }

    @Test func severalNotebooksGoToTheTrashAndComeBackTogether() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let (a, _) = notebook(store, title: "סטטיסטיקה א", pages: 1)
        let (b, pages) = notebook(store, title: "מבוא לכלכלה", pages: 2)
        let (c, _) = notebook(store, title: "הסתברות", pages: 1)

        store.trashNotebooks([a, b])
        #expect(store.liveNotebooks.map(\.id) == [c])
        #expect(store.trashedNotebooks.map(\.deletedAt) == [start, start])
        #expect(store.lastTrashed == .notebooks([a, b]))
        #expect(store.lastTrashed?.message == "2 מחברות הועברו לסל")
        #expect(folder(a) && inkFile(b, pages[1]))

        // One way back for both.
        store.undoTrash()
        #expect(store.liveNotebooks.map(\.id) == [a, b, c])
        #expect(store.lastTrashed == nil)

        // One notebook chosen is the plain case; one already in the trash, or unknown, is not counted.
        store.trashNotebook(a)
        store.trashNotebooks([a, c, UUID()])
        #expect(store.lastTrashed == .notebook(c))
        #expect(store.liveNotebooks.map(\.id) == [b])
        store.trashNotebooks([])
        #expect(store.lastTrashed == .notebook(c))
        #expect(store.lastError == nil)
    }

    @Test func trashingAgainDoesNotRestartThe30Days() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let (id, ids) = notebook(store, title: "סטטיסטיקה א", pages: 2)
        store.trashPages([ids[0]], in: id)
        clock += 10 * Self.day
        store.trashPages([ids[0], ids[1]], in: id)
        #expect(store.notebook(id)?.pages.map(\.deletedAt) == [start, start + 10 * Self.day])
    }

    @Test func purgeRemovesOnlyItemsOlderThan30Days() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let (old, _) = notebook(store, title: "שיטות מחקר", pages: 2)
        let (kept, pages) = notebook(store, title: "מבוא לכלכלה", pages: 3)
        let (recent, _) = notebook(store, title: "טיוטה", pages: 1)
        store.trashNotebook(old)
        store.trashPages([pages[1]], in: kept)
        clock = start + 20 * Self.day
        store.trashNotebook(recent)
        store.trashPages([pages[2]], in: kept)

        clock = start + 29 * Self.day
        store.purge()
        #expect(Set(store.trashedNotebooks.map(\.id)) == [old, recent])
        #expect(store.trashedPages.map(\.page.id) == [pages[1], pages[2]])
        #expect(folder(old) && inkFile(kept, pages[1]))

        // 31 days after the first two went to the trash; the next launch purges them and nothing else.
        clock = start + 31 * Self.day
        let relaunched = NotebookStore(directory: dir, now: { clock })
        #expect(relaunched.lastError == nil)
        #expect(relaunched.notebooks.map(\.id) == [kept, recent])
        #expect(relaunched.trashedNotebooks.map(\.id) == [recent])
        #expect(relaunched.notebook(kept)?.pages.map(\.id) == [pages[0], pages[2]])
        #expect(relaunched.trashedPages.map(\.page.id) == [pages[2]])
        #expect(!folder(old))
        #expect(!inkFile(kept, pages[1]))
        // What is live, and what has days left, keeps its ink.
        #expect(relaunched.drawing(notebook: kept, page: pages[0]).strokes.count == 1)
        #expect(relaunched.drawing(notebook: kept, page: pages[2]).strokes.count == 1)
        #expect(relaunched.drawing(notebook: recent, page: try #require(relaunched.notebook(recent)?.pages[0].id)).strokes.count == 1)
        // And the purge is on disk, not only in memory.
        #expect(NotebookStore(directory: dir, now: { clock }).notebooks == relaunched.notebooks)
    }

    @Test func emptyTrashRemovesFilesAndSharedSourceOnlyWhenUnused() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let (id, ids) = notebook(store, title: "מבוא לכלכלה", pages: 3)
        let (gone, _) = notebook(store, title: "טיוטה", pages: 1)
        // Two slide pages from one PDF (an import writes it; here a stand-in file), and a plain page.
        let source = dir.appending(path: "\(id.uuidString)/sources/ab12.pdf")
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("%PDF".utf8).write(to: source)
        var slides = try #require(store.notebook(id))
        for i in 0...1 {
            slides.pages[i].background = PageBackground(source: "ab12.pdf", pageIndex: i,
                                                        slideRect: CGRect(x: 0, y: 0, width: 768, height: 432))
        }
        store.update(slides)

        store.trashPages([ids[0]], in: id)
        store.trashNotebook(gone)
        store.emptyTrash()
        #expect(store.lastError == nil)
        #expect(store.notebooks.map(\.id) == [id])
        #expect(store.notebook(id)?.pages.map(\.id) == [ids[1], ids[2]])
        #expect(!inkFile(id, ids[0]))
        #expect(!folder(gone))
        #expect(FileManager.default.fileExists(atPath: source.path(percentEncoded: false))) // the second slide page still shows it
        #expect(store.drawing(notebook: id, page: ids[1]).strokes.count == 1)
        #expect(store.drawing(notebook: id, page: ids[2]).strokes.count == 1)

        store.trashPages([ids[1]], in: id)
        store.emptyTrash()
        #expect(store.notebook(id)?.pages.map(\.id) == [ids[2]])
        #expect(!FileManager.default.fileExists(atPath: source.path(percentEncoded: false)))
        #expect(store.trashedPages.isEmpty && store.trashedNotebooks.isEmpty)
        #expect(store.drawing(notebook: id, page: ids[2]).strokes.count == 1)
        #expect(NotebookStore(directory: dir, now: { start }).notebooks == store.notebooks)
    }

    /// "Delete for good" exists only in the trash: no single call destroys a page the student still sees.
    @Test func deleteForeverLeavesWhatIsNotInTheTrash() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let (id, ids) = notebook(store, title: "מבוא לכלכלה", pages: 2)
        store.deleteForever(page: ids[0], in: id)
        store.deleteForever(notebook: id)
        #expect(store.notebook(id)?.livePages.map(\.id) == ids)
        #expect(inkFile(id, ids[0]) && inkFile(id, ids[1]))

        store.trashPages([ids[0]], in: id)
        store.deleteForever(page: ids[0], in: id)
        #expect(store.notebook(id)?.pages.map(\.id) == [ids[1]])
        #expect(!inkFile(id, ids[0]) && inkFile(id, ids[1]))
        store.trashNotebook(id)
        store.deleteForever(notebook: id)
        #expect(store.notebooks.isEmpty)
        #expect(!folder(id))
    }
}
