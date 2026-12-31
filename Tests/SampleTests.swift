#if canImport(UIKit)
import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// The first launch: the opening comes once, on an iPad with nothing in the library. Whoever has
/// notebooks here already, one that an earlier build made for trying things out among them, is
/// asked nothing and gets nothing.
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

    private func isDue() -> Bool { OpeningAnswers.isDue(NotebookStore(directory: dir), defaults: defaults) }

    @Test func anEmptyLibraryIsAskedAndNothingIsMadeForIt() {
        #expect(isDue())
        #expect(isDue()) // closed in the middle: it is still to come
        #expect(NotebookStore(directory: dir).notebooks.isEmpty)
        OpeningAnswers().finish(in: defaults)
        #expect(!isDue())
    }

    /// The notebook to try things in, from an earlier build: it stays, with its word.
    @Test func aSampleThatIsHereStaysAndTheOpeningDoesNotCome() {
        let store = NotebookStore(directory: dir)
        let id = UUID()
        store.createEmpty(id: id, title: "מתחילים כאן", isSample: true)
        #expect(!isDue())
        #expect(NotebookStore(directory: dir).notebook(id)?.isSample == true)
        // Not when it is deleted either.
        store.trashNotebook(id)
        store.deleteForever(notebook: id)
        #expect(!isDue())
    }

    /// The iPad that had the first launch of an earlier build, and an empty library since.
    @Test func whoSawTheEarlierFirstLaunchIsNotNew() {
        defaults.set(true, forKey: "welcome.done")
        #expect(!isDue())
    }

    @Test func aLibraryThatAlreadyHoldsNotebooksIsLeftAsItIs() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let index = dir.appending(path: "notebooks.json")
        try Data(SchemaTests.v1Index.utf8).write(to: index)
        let store = NotebookStore(directory: dir)
        let before = store.notebooks
        #expect(before.count == 2)

        #expect(!OpeningAnswers.isDue(store, defaults: defaults))
        #expect(store.notebooks == before)
        #expect(try Data(contentsOf: index) == Data(SchemaTests.v1Index.utf8)) // nothing was written

        // Not later either, when they have deleted every notebook of their own.
        for notebook in before {
            store.trashNotebook(notebook.id)
            store.deleteForever(notebook: notebook.id)
        }
        #expect(!isDue())
        #expect(NotebookStore(directory: dir).notebooks.isEmpty)
    }

    /// Notebooks that no index lists are found on disk, and found notebooks are notebooks someone made here.
    @Test func aLibraryWhoseNotebooksWereRecoveredIsNotNew() throws {
        let (lost, page) = (UUID(), UUID())
        let folder = dir.appending(path: lost.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try testInk().dataRepresentation().write(to: folder.appending(path: "\(page.uuidString).drawing"))

        let store = NotebookStore(directory: dir)
        #expect(!OpeningAnswers.isDue(store, defaults: defaults))
        #expect(store.notebooks.map(\.id) == [lost])
        #expect(store.notebooks.map(\.title) == [NotebookStore.recoveredTitle])
    }

    /// Notebooks that are all in the trash are still notebooks someone made here.
    @Test func aLibraryWithOnlyTrashIsNotNew() {
        let store = NotebookStore(directory: dir)
        store.trashNotebook(store.create(title: "טיוטה").id)
        #expect(!isDue())
    }
}
#endif
