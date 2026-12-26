import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// The storage promise: a stroke the student wrote is never lost by the app.
@MainActor
struct NotebookStoreTests {
    let dir = tempDirectory()

    @Test func notebooksAndInkSurviveARelaunch() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "מבוא לכלכלה")
        let second = try #require(store.addPage(to: notebook.id))
        store.save(testInk(), notebook: notebook.id, page: second)

        let reopened = NotebookStore(directory: dir)
        #expect(reopened.lastError == nil)
        #expect(reopened.notebooks.map(\.title) == ["מבוא לכלכלה"])
        #expect(reopened.notebooks.first?.pages.map(\.id) == [notebook.pages[0].id, second])
        #expect(reopened.drawing(notebook: notebook.id, page: second).strokes.count == 1)
        #expect(reopened.drawing(notebook: notebook.id, page: notebook.pages[0].id).strokes.isEmpty)
    }

    /// The folder is asked once for all of them: written, never written, damaged, and written but not on disk yet.
    @Test func theInkOfManyPagesReadsAsThatOfEach() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = NotebookStore(directory: dir)
        let id = store.create(title: "Lecture").id
        for _ in 1..<4 { store.addPage(to: id) }
        let pages = store.notebook(id)!.livePages.map(\.id)
        store.save(testInk(), notebook: id, page: pages[0])
        try Data("not ink".utf8).write(to: store.pageURL(notebook: id, page: pages[2]))
        // A folder where the file should go: this ink waits.
        try FileManager.default.createDirectory(at: store.pageURL(notebook: id, page: pages[3]).appending(path: "in the way"), withIntermediateDirectories: true)
        store.save(testInk(), notebook: id, page: pages[3])

        let fresh = store.drawings(notebook: id, pages: pages)
        #expect(pages.map { fresh[$0]?.strokes.count } == [1, 0, 0, 1])
        #expect(pages.map { store.drawing(notebook: id, page: $0).strokes.count } == [1, 0, 0, 1])
        #expect(store.lastError != nil) // the damaged one is told of
        #expect(store.save(testInk(), notebook: id, page: pages[1]) || store.hasUnsaved(in: id))
        #expect(store.drawings(notebook: UUID(), pages: [pages[1]])[pages[1]]?.strokes.isEmpty == true) // no such folder
    }

    @Test func aPageIsInsertedAfterTheCurrentOne() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "א")
        let last = try #require(store.addPage(to: notebook.id))
        let middle = try #require(store.addPage(to: notebook.id, after: notebook.pages[0].id))
        #expect(store.notebook(notebook.id)?.pages.map(\.id) == [notebook.pages[0].id, middle, last])
    }

    @Test func aCorruptIndexIsSetAsideNotOverwritten() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: dir.appending(path: "notebooks.json"))

        let store = NotebookStore(directory: dir)
        #expect(store.notebooks.isEmpty)
        #expect(store.lastError != nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path(percentEncoded: false))
        #expect(files.contains { $0.hasPrefix("notebooks.json.corrupt") })
    }

    @Test func aTrashedNotebookKeepsItsInkUntilPurge() throws {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let store = NotebookStore(directory: dir, now: { clock })
        let notebook = store.create(title: "למחיקה")
        let page = notebook.pages[0].id
        store.save(testInk(), notebook: notebook.id, page: page)
        let inkFile = dir.appending(path: "\(notebook.id.uuidString)/\(page.uuidString).drawing")
        store.trashNotebook(notebook.id)

        // Out of the library, into the trash; the ink has not moved.
        #expect(store.liveNotebooks.isEmpty)
        #expect(store.trashedNotebooks.map(\.id) == [notebook.id])
        #expect(FileManager.default.fileExists(atPath: inkFile.path(percentEncoded: false)))
        #expect(store.drawing(notebook: notebook.id, page: page).strokes.count == 1)

        // Still there after 30 days less a minute and a relaunch, and a restore brings it back whole.
        clock += 30 * 24 * 3600 - 60
        let reopened = NotebookStore(directory: dir, now: { clock })
        #expect(reopened.trashedNotebooks.map(\.id) == [notebook.id])
        reopened.restoreNotebook(notebook.id)
        #expect(reopened.liveNotebooks.map(\.title) == ["למחיקה"])
        #expect(reopened.drawing(notebook: notebook.id, page: page).strokes.count == 1)

        // Purge is the one permitted loss: 30 days after it went to the trash.
        reopened.trashNotebook(notebook.id)
        clock += 30 * 24 * 3600 + 60
        reopened.purge()
        #expect(reopened.notebooks.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: inkFile.path(percentEncoded: false)))
        #expect(reopened.lastError == nil)
    }

    #if canImport(UIKit)
    @Test func pdfExportHasOnePagePerNotebookPage() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "ייצוא", paper: .grid, paperColor: .dark)
        store.addPage(to: notebook.id)
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)

        let url = try PDFExport.write(try #require(store.notebook(notebook.id)), store: store)
        let pdf = try #require(CGPDFDocument(url as CFURL))
        #expect(pdf.numberOfPages == 2)
    }
    #endif
}
