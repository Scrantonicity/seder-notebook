#if canImport(UIKit)
import Foundation
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The file that goes out of an assignment's notebook: what is in it, what is said of it, and when
/// it counts as sent.
@MainActor struct HandInFileTests {
    private let dir = tempDirectory()

    /// A notebook that answers an assignment, over a file of so many pages.
    private func assignment(_ pages: Int, in store: NotebookStore) async throws -> UUID {
        let file = tempDirectory().appending(path: "מטלה 4.pdf")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try testPDF(pages).write(to: file)
        let job = try store.importPDF(at: file, options: ImportOptions(title: "מטלה 4", margin: .none, blankAfterEach: false))
        await job.task?.value
        store.setHandIn(HandIn(key: "a"), in: job.notebookID)
        return job.notebookID
    }

    private func made(_ id: UUID, _ store: NotebookStore) async throws -> HandInFile {
        try await HandInFile.make(of: try #require(store.notebook(id)), store: store)
    }
    private func pages(_ file: HandInFile) throws -> Int {
        let url = try #require(file.url)
        return try #require(PDFDocument(url: url)).pageCount
    }

    @Test func everyPageOfTheOriginalIsInItAndEmptyOnesAreNot() async throws {
        let store = NotebookStore(directory: dir), id = try await assignment(3, in: store)
        let original = try #require(store.notebook(id)).livePages.map(\.id)
        store.save(testInk(), notebook: id, page: original[0]) // nothing is written on the second and the third
        let solved = try #require(store.addPage(to: id))
        store.save(testInk(), notebook: id, page: solved)
        store.addWaitingPage(to: id)
        var file = try await made(id, store)
        #expect(try pages(file) == 4 && file.pages == original + [solved] && file.left == 1 && file.leftAtEnd)
        #expect(file.weight > 0 && !file.taped && file.troubles.isEmpty)
        // An empty one in the middle is not in it either, and is not said to be at the end.
        store.addPage(to: id, after: original[0])
        file = try await made(id, store)
        #expect(try pages(file) == 4 && file.left == 2 && !file.leftAtEnd)
    }

    @Test func aNotebookWithNothingInItMakesNoFile() async throws {
        let store = NotebookStore(directory: dir), id = store.create(title: "מטלה 4").id
        store.setHandIn(HandIn(key: "a"), in: id)
        let file = try await made(id, store)
        #expect(file.url == nil && file.pages.isEmpty)
    }

    @Test func aPageThatCannotBeReadIsSaidByItsNumber() async throws {
        let store = NotebookStore(directory: dir), id = try await assignment(3, in: store)
        let page = try #require(store.notebook(id)).livePages[2].id, ink = store.files(notebook: id, page: page).url(.ink)
        store.save(testInk(), notebook: id, page: page)
        let damaged = Data(repeating: 7, count: 4000)
        try damaged.write(to: ink)
        let file = try await made(id, NotebookStore(directory: dir))
        #expect(file.troubles == ["עמוד 3 לא נקרא, והוא בקובץ בלי הכתב. במחברת לא השתנה כלום."])
        #expect(try pages(file) == 3 && (try Data(contentsOf: ink)) == damaged)
    }

    @Test func anOriginalThatCannotBeReadIsSaidByItsNumber() async throws {
        let store = NotebookStore(directory: dir), id = try await assignment(2, in: store)
        let source = try #require(store.notebook(id)?.livePages[1].background?.source)
        try Data("not a file of pages".utf8).write(to: store.folder(id).appending(path: "sources").appending(path: source))
        let file = try await made(id, NotebookStore(directory: dir))
        #expect(file.troubles == ["הדפים המקוריים של עמודים 1, 2 לא נקראו, ובקובץ יש רק את מה שנכתב עליהם."])
    }

    @Test func aStripOfTapeIsOpenInItAndThatIsSaid() async throws {
        let store = NotebookStore(directory: dir), id = store.create(title: "מטלה 4", paper: .blank).id
        store.setHandIn(HandIn(key: "a"), in: id)
        let page = try #require(store.notebook(id)).livePages[0].id
        store.save(testInk(), notebook: id, page: page) // the test's ink runs by (200, 120)
        let strip = try #require(TapeBody.laid(along: [CGPoint(x: 120, y: 120), CGPoint(x: 320, y: 120)], width: 60, colour: [1, 0.9, 0.5, 1], pattern: .plain))
        store.save([strip], notebook: id, page: page)
        let file = try await made(id, store)
        #expect(file.taped)
        let url = try #require(file.url)
        let picture = try #require(PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: 768, height: 1086), for: .mediaBox).cgImage)
        let data = try #require(picture.dataProvider?.data as Data?), step = picture.bitsPerPixel / 8, scale = Double(picture.width) / 768
        let darkest = (195..<206).flatMap { x in (112..<129).map { y in
            let at = Int(Double(y) * scale) * picture.bytesPerRow + Int(Double(x) * scale) * step
            return (0..<3).map { Int(data[at + $0]) }.max() ?? 255
        } }.min()
        #expect((darkest ?? 255) < 120, "what is under the strip shows: \(darkest ?? -1)")
    }

    @Test func itIsAlwaysAPlainFileWhateverWasSentLast() {
        let options = HandInFile.options
        #expect(options.kind == .pdf && options.password.isEmpty && !options.recordings && options.lines && options.tapes == .open && options == ExportOptions(tapes: .open))
    }

    @Test func itGoesOutUnderTheNameTheStudentGaveIt() async throws {
        let store = NotebookStore(directory: dir), id = try await assignment(1, in: store), file = try await made(id, store)
        let named = try file.named("סטטיסטיקה א - מטלה 4 / 123456789")
        #expect(named.pathExtension == "pdf" && named.lastPathComponent.contains("123456789") && named.deletingLastPathComponent() == file.url?.deletingLastPathComponent())
        let url = try #require(file.url)
        #expect(try Data(contentsOf: named) == Data(contentsOf: url))
        #expect(try file.named("סטטיסטיקה א - מטלה 4 / 123456789") == named) // asked for again, after the list was closed
    }

    @Test func onlyAFileThatWasSentIsOut() {
        #expect(HandInFile.isOut(.airDrop, true) && HandInFile.isOut(UIActivity.ActivityType("com.apple.DocumentManagerUICore.SaveToFiles"), true) && HandInFile.isOut(nil, true))
        #expect(!HandInFile.isOut(nil, false) && !HandInFile.isOut(.airDrop, false)) // closed in the middle
        #expect(!HandInFile.isOut(.copyToPasteboard, true) && !HandInFile.isOut(.print, true))
    }

    @Test func whilePagesArriveThereIsNothingToHandIn() async throws {
        let store = NotebookStore(directory: dir), file = tempDirectory().appending(path: "מטלה 4.pdf")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try testPDF(12).write(to: file)
        let job = try store.importPDF(at: file, options: ImportOptions(title: "מטלה 4", margin: .none, blankAfterEach: false))
        #expect(store.isArriving(job.notebookID))
        await job.task?.value
        #expect(!store.isArriving(job.notebookID) && store.notebook(job.notebookID)?.livePages.count == 12)
        // The app was closed in the middle, and the rest waits.
        let source = try #require(store.notebook(job.notebookID)?.pages[0].background?.source)
        try Data("""
        {"nextIndex": 2, "source": "\(source)", "options": {"title": "מטלה 4", "margin": "none", "blankAfterEach": false, "isSample": false}}
        """.utf8).write(to: store.folder(job.notebookID).appending(path: "import.json"))
        #expect(NotebookStore(directory: dir).isArriving(job.notebookID))
    }

    @Test func aLockedNotebookGoesOutOnlyOfWhoeverOpenedIt() async throws {
        let store = NotebookStore(directory: dir), id = try await assignment(1, in: store)
        try store.locks.setPassword("1234", hint: "", face: false)
        try store.locks.lock(notebooks: [id])
        store.locks.closeAll()
        #expect(!store.closed(notebooks: [id], subjects: []).isEmpty && store.notebook(answering: "a")?.id == id)
        store.locks.open([id])
        #expect(store.closed(notebooks: [id], subjects: []).isEmpty)
    }

    /// A build with no platform: the notebook keeps its way to the file, by the names it has itself.
    @Test func withNoPlatformTheNameIsOfTheNotebookAndItsSubject() throws {
        let store = NotebookStore(directory: dir), notebook = store.create(title: "מטלה 4")
        #expect(store.handInName(of: notebook, nil) == "מטלה 4" && notebook.handInState == nil)
        store.setSubject(store.createSubject(name: "סטטיסטיקה א").id, notebooks: [notebook.id])
        #expect(store.handInName(of: try #require(store.notebook(notebook.id)), nil) == "סטטיסטיקה א - מטלה 4")
    }
}
#endif
