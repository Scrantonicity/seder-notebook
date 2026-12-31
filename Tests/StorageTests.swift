import Foundation
import Testing
@testable import SederNotebook

/// What takes room on the iPad, and what a reset of the settings leaves alone.
struct StorageTests {
    private func write(_ bytes: Int, _ path: String, in root: URL) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: file)
    }

    @Test func everyFileIsCountedOnceAndByWhatItIs() throws {
        let store = NotebookStore(directory: tempDirectory())
        var notebook = store.create(title: "אלגברה")
        let gone = store.create(title: "נמחקה")
        _ = store.addPage(to: notebook.id)
        notebook = try #require(store.notebook(notebook.id))
        let pages = notebook.pages.map(\.id)
        store.trashPages([pages[1]], in: notebook.id)
        store.trashNotebook(gone.id)

        // A folder of files alone: what the store itself wrote would be in the sums.
        let root = tempDirectory(), book = notebook.id.uuidString
        try write(100, "\(book)/\(pages[0].uuidString).drawing", in: root)
        try write(20, "\(book)/\(pages[1].uuidString).drawing", in: root)
        try write(3, "\(book)/media/a.jpg", in: root)
        try write(4, "\(book)/sources/b.pdf", in: root)
        try write(5, "\(book)/audio/c.aac", in: root)
        try write(6, "\(book)/history/list.json", in: root)
        try write(7, "\(gone.id.uuidString)/media/d.jpg", in: root)
        try write(8, "\(UUID().uuidString)/media/e.jpg", in: root)
        try write(9, "library.json", in: root)

        let storage = Storage(of: store.notebooks.map(Storage.Book.init), in: root)
        #expect(storage.kinds == [.writing: 100, .pictures: 3, .slides: 4, .recordings: 5, .history: 6, .trash: 27, .other: 17])
        #expect(storage.total == 162)
        #expect(storage.notebooks == [notebook.id: 138])
        #expect(Storage.Kind.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test func littleRoomIsSaidAndAnUnknownAmountIsNot() async {
        #expect(Storage.isLow(Storage.low - 1))
        #expect(!Storage.isLow(Storage.low))
        #expect(!Storage.isLow(nil))
        #expect(Storage.low > History.room) // said before earlier versions stop being kept
        #expect(await Storage.room(at: FileManager.default.temporaryDirectory) ?? 1 > 0)
    }

    @Test func aResetTakesTheChoicesAndNothingOfTheStudents() throws {
        let name = "start-over-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let kept = ["copy.bookmark", "copy.last", "copy.locked", "lessons.on", "lessons.hidden", "lessons.remind",
                    "library.closedSubjects"] + OpeningAnswers.keys
        let cleared = [InputSettings.fingerDraws, InputSettings.pinchZoom, "told.text", ToolState.stylesKey, Favourites.key,
                       Library.sortKey, Library.layoutKey, "export.kind", "text.size", "playRate"]
        for key in kept + cleared { defaults.set("x", forKey: key) }
        StartOver.clear(defaults)
        #expect(kept.filter { defaults.object(forKey: $0) == nil }.isEmpty)
        #expect(cleared.filter { defaults.object(forKey: $0) != nil }.isEmpty)
    }

    @Test func theToolsInHandGoBackToo() throws {
        let name = "start-over-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let tools = ToolState(defaults: defaults)
        tools.tap(.highlighter)
        tools.style.opacity = 0.3
        StartOver.clear(defaults)
        tools.startOver()
        let new = ToolState(defaults: defaults)
        #expect(tools.tool == new.tool)
        #expect(tools.style(of: .highlighter) == new.style(of: .highlighter))
    }
}
