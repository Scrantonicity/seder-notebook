import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// A notebook as one file: out of one library, and into another as a notebook of its own.
struct NotebookFileTests {
    private let place = tempDirectory()
    private var file: URL { place.appending(path: "חשבון.\(NotebookFile.ending)") }

    /// Two pages: ink, a text, a picture and a slide on the first, ink on the second. One recording
    /// with its words, and one in the trash.
    private func full(_ store: NotebookStore) throws -> Notebook {
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let made = store.create(title: "הרצאה 3/4: מבוא")
        store.addPage(to: made.id)
        var notebook = try #require(store.notebook(made.id))
        let first = notebook.pages[0].id, folder = store.folder(made.id)
        store.save(testInk(at: 40, to: 200), notebook: made.id, page: first)
        store.save(testInk(at: 40, to: 300), notebook: made.id, page: notebook.pages[1].id)
        store.save([PageElement(frame: CGRect(x: 10, y: 10, width: 90, height: 40), kind: .text(TextBody(string: "שלום"))),
                    PageElement(frame: CGRect(x: 10, y: 90, width: 90, height: 40), kind: .picture(PictureBody(file: "a.jpg")))],
                   notebook: made.id, page: first)
        let kept = RecordingBook.Sound(id: UUID(), file: "a.m4a", seconds: 5), thrown = RecordingBook.Sound(id: UUID(), file: "b.m4a", seconds: 5)
        var book = RecordingBook()
        book.sounds = [kept, thrown]
        book.recordings = [.init(title: "שיעור", made: .now, clips: [.init(sound: kept.id, from: 0, to: 5)]),
                           .init(title: "טעות", made: .now, clips: [.init(sound: thrown.id, from: 0, to: 5)], deleted: .now)]
        for (path, data) in ["media/a.jpg": Data("picture".utf8), "media/gone.jpg": Data("old".utf8), "sources/s.pdf": Data("slides".utf8),
                             "audio/a.m4a": Data("sound".utf8), "audio/a.words.json": Data("words".utf8), "audio/b.m4a": Data("mistake".utf8),
                             "audio/recordings.json": try JSONEncoder().encode(book)] {
            let to = folder.appending(path: path)
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: to)
        }
        notebook = try #require(store.notebook(made.id))
        notebook.pages[0].background = PageBackground(source: "s.pdf", pageIndex: 0, slideRect: CGRect(x: 0, y: 0, width: 768, height: 500))
        notebook.pages[0].bookmarked = true
        notebook.lastPage = notebook.pages[1].id
        store.update(notebook)
        store.setSubject(store.createSubject(name: "סטטיסטיקה").id, notebooks: [made.id])
        return try #require(store.notebook(made.id))
    }

    private func text(_ folder: URL, _ path: String) -> String? {
        (try? Data(contentsOf: folder.appending(path: path))).map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func aNotebookOpensOnAnotherIPadAsItWas() async throws {
        let store = NotebookStore(directory: tempDirectory()), other = NotebookStore(directory: tempDirectory())
        let sent = try full(store)
        try NotebookFile.write(sent, from: store.folder(sent.id), recordings: true, to: file)
        let found = try await NotebookFile.open(file)
        let id = try await other.take(found, with: Copier())

        let made = try #require(other.notebook(id)), folder = other.folder(id)
        #expect(id != sent.id && made.title == sent.title && made.subject == nil && made.pages.count == sent.pages.count)
        #expect(Set(made.pages.map(\.id)).isDisjoint(with: sent.pages.map(\.id)))
        #expect(zip(made.pages, sent.pages).allSatisfy { $0.under($1.id) == $1 })
        #expect(made.lastPage == made.pages[1].id)
        for (new, old) in zip(made.pages, sent.pages) {
            let ink = try Data(contentsOf: PageFiles(folder: folder, page: new.id).url(.ink))
            #expect(try ink == Data(contentsOf: PageFiles(folder: store.folder(sent.id), page: old.id).url(.ink)))
        }
        #expect(PageElements.read(PageFiles(folder: folder, page: made.pages[0].id).url(.elements)).count == 2)
        #expect(text(folder, "media/a.jpg") == "picture" && text(folder, "sources/s.pdf") == "slides")
        #expect(text(folder, "audio/a.m4a") == "sound" && text(folder, "audio/a.words.json") == "words")
        // What the student threw away stays home.
        #expect(text(folder, "media/gone.jpg") == nil && text(folder, "audio/b.m4a") == nil)
        #expect(RecordingBook.sent(from: folder.appending(path: "audio"))?.recordings.map(\.title) == ["שיעור"])

        // Once more, and on the iPad it came from: another notebook each time.
        let again = try await other.take(found, with: Copier()), home = try await store.take(found, with: Copier())
        #expect(Set([id, again, home, sent.id]).count == 4)
        #expect(store.notebook(sent.id) == sent)
    }

    /// A board's page has a width of its own, and that is no damage.
    @Test func aBoardIsABoardThereToo() async throws {
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let store = NotebookStore(directory: tempDirectory()), board = store.createBoard(title: "מפה"), page = try #require(board.pages.first?.id)
        store.save(testInk(at: CGPoint(x: -9000, y: -4000)), notebook: board.id, page: page)
        try NotebookFile.write(try #require(store.notebook(board.id)), from: store.folder(board.id), recordings: false, to: file)
        let found = try await NotebookFile.open(file)
        defer { try? FileManager.default.removeItem(at: found.folder) }
        let there = NotebookStore(directory: tempDirectory()), id = try await there.take(found, with: Copier())
        let made = try #require(there.notebook(id)), first = try #require(made.pages.first?.id)
        #expect(made.isBoard && there.drawing(notebook: id, page: first).strokes.count == 1)
    }

    @Test func recordingsAndOtherPagesStayHomeWhenAsked() async throws {
        let store = NotebookStore(directory: tempDirectory())
        var sent = try full(store)
        let first = sent.pages.removeFirst().id
        let ink = testInk(at: 40, to: 700).dataRepresentation(), name = PageFiles(folder: place, page: sent.pages[0].id).url(.ink).lastPathComponent
        try NotebookFile.write(sent, from: store.folder(sent.id), waiting: [name: ink], recordings: false, to: file)
        let found = try await NotebookFile.open(file)
        #expect(found.record.notebook.pages.map(\.id) == sent.pages.map(\.id))
        #expect(!found.record.files.keys.contains { $0.contains(first.uuidString) || $0.contains("/") })
        // Ink that is not saved yet goes out as it is on the page.
        #expect(try Data(contentsOf: found.folder.appending(path: name)) == ink)
    }

    @Test func aPageUnderAnotherIdKeepsAllThatItIs() throws {
        var page = Page(id: UUID(), paper: .grid, paperColor: .white)
        (page.night, page.bookmarked, page.revision) = (true, true, 7)
        let other = page.under(UUID())
        #expect(other.id != page.id && other.under(page.id) == page)
    }

    /// A file as `write` makes it, but with any record in it.
    private func raw(_ record: Data, _ bytes: Data = Data()) throws -> URL {
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try (Data("SEDERNB1".utf8) + (0..<8).map { UInt8(truncatingIfNeeded: record.count >> ($0 * 8)) } + record + bytes).write(to: file)
        return file
    }

    @Test func aFileThatIsNotSoundLeavesNothing() async throws {
        let store = NotebookStore(directory: tempDirectory())
        let sent = try full(store), page = sent.pages[0]
        try NotebookFile.write(sent, from: store.folder(sent.id), recordings: true, to: file)
        let whole = try Data(contentsOf: file)

        func refused(_ file: URL, _ why: NotebookFile.Failure = .damaged, _ line: Comment, at place: SourceLocation = #_sourceLocation) async {
            await #expect(throws: why, line, sourceLocation: place) { try await NotebookFile.open(file) }
        }
        for (cut, what) in [(whole.dropLast(), "cut short"), (whole + Data([0]), "too long"), (whole.prefix(40), "half a record"), (Data("%PDF".utf8), "another file"), (Data(), "empty")] {
            try Data(cut).write(to: file)
            await refused(file, .damaged, "\(what)")
        }

        func record(_ notebook: Notebook, _ files: [String: Int] = [:]) throws -> Data {
            try JSONEncoder().encode(CopyRecord(notebook: notebook, subjects: [], files: files.mapValues { .init(size: $0, date: .now) }))
        }
        await refused(try raw(Data(#"{"version": 99}"#.utf8)), .newer, "a later build")
        for path in ["../../index.json", "media/../../x", "/x", "media/a/b", "thumbs/a", "index.json", "media/.hidden", "audio/", "media/.."] {
            await refused(try raw(record(sent, [path: 1]), Data([1])), .damaged, "\(path)")
        }
        await refused(try raw(record(sent, ["media/a": -1, "media/b": 2]), Data([1])), .damaged, "less than nothing")
        await refused(try raw(record(sent, ["media/a": .max, "media/b": .max]), Data([1])), .damaged, "more than there is")
        var twice = sent, none = sent, wide = sent, far = sent
        twice.pages = [page, page]
        none.pages = []
        wide.pages[0].size.width = 5_000_000
        far.pages[0].background = PageBackground(source: "../s.pdf", pageIndex: 0, slideRect: .zero)
        for (notebook, what) in [(twice, "a page twice"), (none, "no pages"), (wide, "a page as wide as a road"), (far, "a slide of elsewhere")] {
            await refused(try raw(record(notebook)), .damaged, "\(what)")
        }
        // A picture that is named by a path, inside a page.
        let name = PageFiles(folder: place, page: page.id).url(.elements).lastPathComponent
        let things = try PageElements.encode([PageElement(frame: CGRect(x: 0, y: 0, width: 9, height: 9), kind: .picture(PictureBody(file: "../../x.jpg")))])
        await refused(try raw(record(sent, [name: things.count]), things), .damaged, "a picture of elsewhere")
        #expect(store.notebooks.count == 1)
    }
}
