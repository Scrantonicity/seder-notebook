import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// The storage promise: a stroke the student wrote is never lost by the app.
@MainActor
struct NotebookStoreTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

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
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path())
        #expect(files.contains { $0.hasPrefix("notebooks.json.corrupt") })
    }

    @Test func deletingMovesTheInkToTrash() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "למחיקה")
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        store.delete(notebook.id)

        #expect(store.notebooks.isEmpty)
        let trashed = try FileManager.default.contentsOfDirectory(atPath: dir.appending(path: ".trash").path())
        #expect(trashed.contains { $0.hasPrefix(notebook.id.uuidString) })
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
