#if canImport(UIKit)
import Foundation
import PDFKit
import PencilKit
import Testing
@testable import SederNotebook

/// The first launch: a library that starts empty gets one notebook to try the pen in, once.
/// A library that already holds notebooks gets nothing it did not ask for.
@MainActor
struct SampleTests {
    let dir = tempDirectory()
    /// What this iPad remembers, for this test alone.
    let defaults: UserDefaults

    init() throws {
        let name = "sample-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    @Test func sampleIsCreatedOnceAndFlagged() throws {
        let store = NotebookStore(directory: dir)
        let id = try #require(SampleNotebook.firstLaunch(store, defaults: defaults))
        let sample = try #require(store.notebook(id))
        #expect(sample.isSample)
        #expect(sample.title == "מתחילים כאן")
        // The page that says what to try, as large as any page, and a page of lined paper after it.
        #expect(sample.livePages.count == 2)
        #expect(sample.pages[0].size == PageGeometry.size)
        #expect(sample.pages[0].background?.slideRect == CGRect(origin: .zero, size: PageGeometry.size))
        #expect(sample.pages[1].background == nil)
        #expect(sample.pages[1].paper == .lined)
        // Whole from the first moment: nothing is still on its way in.
        #expect(store.imports[id] == nil)
        #expect(!store.importWaits(in: id))
        #expect(store.lastError == nil)

        // Asked again, now and at every later launch, it makes nothing.
        #expect(SampleNotebook.firstLaunch(store, defaults: defaults) == nil)
        let relaunched = NotebookStore(directory: dir)
        #expect(SampleNotebook.firstLaunch(relaunched, defaults: defaults) == nil)
        #expect(relaunched.notebooks.map(\.id) == [id])
        #expect(relaunched.notebooks[0].isSample)
    }

    @Test func deletingTheSampleDoesNotRecreateIt() throws {
        let store = NotebookStore(directory: dir)
        let id = try #require(SampleNotebook.firstLaunch(store, defaults: defaults))
        store.trashNotebook(id)
        #expect(SampleNotebook.firstLaunch(store, defaults: defaults) == nil)
        store.deleteForever(notebook: id)
        #expect(store.notebooks.isEmpty)

        // The library is empty again, and stays so.
        #expect(SampleNotebook.firstLaunch(store, defaults: defaults) == nil)
        let relaunched = NotebookStore(directory: dir)
        #expect(SampleNotebook.firstLaunch(relaunched, defaults: defaults) == nil)
        #expect(relaunched.notebooks.isEmpty)
    }

    /// A tester who wrote in an earlier build opens this one for the first time.
    @Test func aLibraryThatAlreadyHoldsNotebooksGetsNoSample() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let index = dir.appending(path: "notebooks.json")
        try Data(SchemaTests.v1Index.utf8).write(to: index)
        let store = NotebookStore(directory: dir)
        let before = store.notebooks
        #expect(before.count == 2)

        #expect(SampleNotebook.firstLaunch(store, defaults: defaults) == nil)
        #expect(store.notebooks == before)
        #expect(try Data(contentsOf: index) == Data(SchemaTests.v1Index.utf8)) // nothing was written

        // Not later either, when they have deleted every notebook of their own.
        for notebook in before {
            store.trashNotebook(notebook.id)
            store.deleteForever(notebook: notebook.id)
        }
        #expect(store.notebooks.isEmpty)
        #expect(SampleNotebook.firstLaunch(NotebookStore(directory: dir), defaults: defaults) == nil)
        #expect(NotebookStore(directory: dir).notebooks.isEmpty)
    }

    /// A tester whose notebooks no index lists: they are found on disk, and found notebooks are
    /// notebooks someone made here.
    @Test func aLibraryWhoseNotebooksWereRecoveredGetsNoSampleAndNoCard() throws {
        let (lost, page) = (UUID(), UUID())
        let folder = dir.appending(path: lost.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try testInk().dataRepresentation().write(to: folder.appending(path: "\(page.uuidString).drawing"))

        let store = NotebookStore(directory: dir)
        #expect(store.notebooks.map(\.id) == [lost])
        // Nil is also what keeps the card away: the library shows it for the notebook this returns.
        #expect(SampleNotebook.firstLaunch(store, defaults: defaults) == nil)
        #expect(store.notebooks.map(\.title) == [NotebookStore.recoveredTitle])
        #expect(store.notebooks.map(\.isSample) == [false])
        #expect(SampleNotebook.firstLaunch(NotebookStore(directory: dir), defaults: defaults) == nil)
        #expect(NotebookStore(directory: dir).notebooks.map(\.id) == [lost])
    }

    /// Notebooks that are all in the trash are still notebooks someone made here.
    @Test func aLibraryWithOnlyTrashGetsNoSample() {
        let store = NotebookStore(directory: dir)
        store.trashNotebook(store.create(title: "טיוטה").id)
        #expect(SampleNotebook.firstLaunch(store, defaults: defaults) == nil)
        #expect(store.notebooks.count == 1)
    }

    @Test func theSamplesFileIsOnePageOfThePagesOwnSize() throws {
        let url = try SampleNotebook.pdf()
        let document = try #require(PDFDocument(url: url))
        #expect(document.pageCount == 1)
        #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == PageGeometry.size)
    }
}
#endif
