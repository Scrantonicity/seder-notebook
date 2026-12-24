import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#endif

/// Files on their way in: some of a file's pages, several files as one, a file with a password,
/// and pages that join a notebook that is there already. What must hold: the pages come in the
/// order asked for, and a notebook that is joined loses nothing, also when the import fails.
@MainActor
struct FilesInTests {
    let dir = tempDirectory()
    let files = tempDirectory()

    init() throws {
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
    }

    /// A PDF with a page of each width, so that every page can be told from the others.
    private func pdf(_ widths: [CGFloat], name: String, password: String? = nil) throws -> URL {
        let url = files.appending(path: name)
        let lock = password.map { [kCGPDFContextUserPassword: $0, kCGPDFContextOwnerPassword: $0] as CFDictionary }
        var box = CGRect(x: 0, y: 0, width: widths[0], height: 400)
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, lock))
        for width in widths {
            var box = CGRect(x: 0, y: 0, width: width, height: 400)
            context.beginPDFPage([kCGPDFContextMediaBox: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary)
            context.fill(CGRect(x: 10, y: 10, width: 40, height: 40))
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }
    private func widths(_ url: URL) throws -> [CGFloat] {
        let document = try #require(PDFDocument(url: url))
        #expect(!document.isLocked)
        return (0..<document.pageCount).compactMap { document.page(at: $0)?.bounds(for: .mediaBox).width }
    }
    private func options(blank: Bool = false) -> ImportOptions { ImportOptions(title: "מצגת", margin: .side, blankAfterEach: blank) }

    /// Brings a file in after the last page of a notebook, and waits for all of it.
    private func join(_ file: URL, to notebook: UUID, in store: NotebookStore, blank: Bool = false) async throws {
        let job = try store.importPDF(at: file, joining: notebook, options: options(blank: blank))
        await job.task?.value
    }

    // MARK: Getting the file ready

    @Test func aWholeFileGoesInAsItIs() async throws {
        let file = try pdf([300, 310], name: "א.pdf")
        let whole = try await ImportPart.file(of: [ImportPart(url: file)])
        #expect(whole == file)
    }

    @Test func onlyTheWantedPagesGoIn() async throws {
        let file = try pdf([300, 310, 320, 330, 340], name: "א.pdf")
        let some = try await ImportPart.file(of: [ImportPart(url: file, places: [0, 2, 3])])
        #expect(some != file)
        #expect(try widths(some) == [300, 320, 330])
        #expect(try widths(file).count == 5) // the student's own file is not touched
    }

    @Test func severalFilesBecomeOneInTheirOrder() async throws {
        let one = try pdf([300, 310], name: "א.pdf"), two = try pdf([500], name: "ב.pdf"), three = try pdf([400, 410], name: "ג.pdf")
        let joined = try await ImportPart.file(of: [two, one, three].map { ImportPart(url: $0) })
        #expect(try widths(joined) == [500, 300, 310, 400, 410])
    }

    @Test func aLockedFileOpensWithItsPasswordOnly() async throws {
        let file = try pdf([300, 310], name: "נעול.pdf", password: "1234")
        #expect(try #require(PDFDocument(url: file)).isLocked)
        // What goes into the notebook opens for good, without asking again.
        let opened = try await ImportPart.file(of: [ImportPart(url: file, password: "1234")])
        #expect(try widths(opened) == [300, 310])
        await #expect(throws: ImportError.self) { try await ImportPart.file(of: [ImportPart(url: file, password: "4321")]) }
        await #expect(throws: ImportError.self) { try await ImportPart.file(of: [ImportPart(url: file, places: [0])]) }
    }

    // MARK: Pages that join a notebook

    @Test func pagesJoinAfterTheLastOneAndTheInkStays() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א", paper: .grid)
        let second = try #require(store.addPage(to: notebook.id))
        let had = [notebook.pages[0].id, second]
        store.save(testInk(), notebook: notebook.id, page: had[0])
        let ink = store.drawing(notebook: notebook.id, page: had[0]).dataRepresentation()

        let job = try store.importPDF(at: pdf([300, 310, 320], name: "א.pdf"), joining: notebook.id, options: options())
        #expect(job.notebookID == notebook.id)
        await job.task?.value
        let pages = try #require(store.notebook(notebook.id)).livePages
        #expect(pages.map(\.background?.pageIndex) == [nil, nil, 0, 1, 2])
        #expect(pages.prefix(2).map(\.id) == had)
        #expect(pages[0].paper == .grid)
        #expect(store.drawing(notebook: notebook.id, page: had[0]).dataRepresentation() == ink)
        #expect(store.notebook(notebook.id)?.title == "סטטיסטיקה א") // it keeps its name
        // The same after the app is opened again.
        #expect(NotebookStore(directory: dir).notebook(notebook.id)?.livePages.map(\.id) == pages.map(\.id))
    }

    /// From inside a notebook they follow the page on screen, with their blank pages, also when the
    /// app was closed in the middle; and the page that waits at the end stays there.
    @Test func pagesJoinAfterThePageOnScreen() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let first = notebook.pages[0].id
        store.save(testInk(), notebook: notebook.id, page: first)
        let second = try #require(store.addPage(to: notebook.id))
        func shown() -> [Int?]? { store.notebook(notebook.id)?.livePages.filter { !$0.isWaiting }.map(\.background?.pageIndex) }
        let job = try store.importPDF(at: pdf(Array(repeating: 300, count: 7), name: "א.pdf"), joining: notebook.id, after: first, options: options(blank: true))
        let marker = try #require(PDFImportJob.Marker(at: dir.appending(path: "\(notebook.id.uuidString)/import.json")))
        #expect(marker.after == first && marker.nextIndex == 1)
        await job.task?.value
        #expect(shown() == [nil] + (0..<7).flatMap { [$0, nil] } + [nil])
        #expect(store.notebook(notebook.id)?.livePages.filter { !$0.isWaiting }.last?.id == second)
        // A page that is gone meanwhile: at the end.
        let last = try store.importPDF(at: pdf([500], name: "ב.pdf"), joining: notebook.id, after: UUID(), options: options())
        await last.task?.value
        #expect(shown()?.last == 0)
        // A marker of an earlier build has no such page, and is read.
        let old = Data(#"{"source":"a.pdf","nextIndex":2,"options":{"title":"","margin":"none","blankAfterEach":false,"isSample":false}}"#.utf8)
        #expect(try JSONDecoder().decode(PDFImportJob.Marker.self, from: old).after == nil)
    }

    @Test func theSameFileCanComeInAgain() async throws {
        let store = NotebookStore(directory: dir)
        let file = try pdf([300, 310], name: "א.pdf")
        let first = try store.importPDF(at: file, options: options())
        await first.task?.value
        try await join(file, to: first.notebookID, in: store, blank: true)
        #expect(store.notebook(first.notebookID)?.livePages.map(\.background?.pageIndex) == [0, 1, 0, nil, 1, nil])
    }

    @Test func aFileWaitsForTheOneThatIsStillComingIn() async throws {
        let store = NotebookStore(directory: dir)
        let first = try store.importPDF(at: pdf(Array(repeating: 300, count: 12), name: "א.pdf"), options: options())
        let another = try pdf([500], name: "ב.pdf")
        #expect(throws: ImportError.busy) { try store.importPDF(at: another, joining: first.notebookID, options: options()) }
        await first.task?.value
        #expect(store.notebook(first.notebookID)?.livePages.count == 12)
        try await join(another, to: first.notebookID, in: store)
        #expect(store.notebook(first.notebookID)?.livePages.count == 13)
    }

    @Test func aFileThatCannotBeReadLeavesTheNotebookAsItWas() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        let garbage = files.appending(path: "garbage.pdf")
        try Data("not a PDF".utf8).write(to: garbage)
        let locked = try pdf([300], name: "נעול.pdf", password: "1234")
        for file in [garbage, locked] {
            #expect(throws: (any Error).self) { try store.importPDF(at: file, joining: notebook.id, options: options()) }
        }
        #expect(store.notebook(notebook.id)?.pages.map(\.id) == notebook.pages.map(\.id))
        #expect(store.drawing(notebook: notebook.id, page: notebook.pages[0].id).strokes.count == 1)
        #expect(throws: (any Error).self) { try store.importPDF(at: locked, joining: UUID(), options: options()) }
    }

    @Test func anImportIntoANotebookGoesOnAfterTheAppWasClosed() async throws {
        let file = try pdf([300, 310, 320, 330], name: "א.pdf")
        var store = NotebookStore(directory: dir)
        // The notebook shows the same file already, from before.
        let made = try store.importPDF(at: file, options: options())
        await made.task?.value
        let id = made.notebookID
        let before = try #require(store.notebook(id)).pages

        // Closed in the middle: two pages are in, and the marker still says where it was.
        try await join(file, to: id, in: store)
        var notebook = try #require(store.notebook(id))
        notebook.pages.removeLast(2)
        store.update(notebook)
        let source = try #require(before[0].background?.source)
        try PDFImportJob.Marker(source: source, options: options(), nextIndex: 2, before: Set(before.map(\.id))).write(to: store.importMarker(id))

        store = NotebookStore(directory: dir)
        store.resumeImports()
        await store.imports[id]?.task?.value
        let pages = try #require(store.notebook(id)).livePages
        #expect(pages.map(\.background?.pageIndex) == [0, 1, 2, 3, 0, 1, 2, 3])
        #expect(pages.prefix(4).map(\.id) == before.map(\.id))
    }

    #if canImport(UIKit)
    // MARK: What the sheet is given

    @Test func aPictureIsAFileOfOnePage() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 480), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
        }
        let url = files.appending(path: "לוח.jpg")
        try #require(picture.jpegData(compressionQuality: 0.9)).write(to: url)
        let file = try PickedFile(url)
        #expect(file.isPicture && !file.isLocked)
        #expect(file.name == "לוח")
        #expect(file.details.hasPrefix("תמונה · "))
        #expect(file.document.pageCount == 1)

        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: file.pdf, options: options())
        await job.task?.value
        #expect(store.notebook(job.notebookID)?.livePages.count == 1)
        // What was made for it goes with the sheet; the student's own picture stays.
        file.release()
        #expect(!FileManager.default.fileExists(atPath: file.pdf.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }

    @Test func aLockedFileWaitsForItsPassword() throws {
        var file = try PickedFile(pdf([300, 310], name: "נעול.pdf", password: "1234"))
        #expect(file.isLocked)
        #expect(file.details.contains("סיסמה"))
        let wrong = file.unlock("4321")
        #expect(!wrong && file.isLocked && file.password == nil)
        let right = file.unlock("1234")
        #expect(right)
        #expect(!file.isLocked && file.password == "1234")
        #expect(file.details.hasPrefix("קובץ PDF\u{200F} · 2 עמודים · "))
        #expect(file.previews.count == Margin.choices.count)
    }

    @Test func aFileThatCannotBeReadIsCountedAndTheOthersCome() async throws {
        let garbage = files.appending(path: "garbage.pdf")
        try Data("not a PDF".utf8).write(to: garbage)
        let copy = try pdf([300], name: "ב.pdf"), notebook = UUID()
        let picked = await PickedFiles.open([try pdf([300], name: "א.pdf"), garbage, copy], ours: true, from: notebook)
        #expect(picked.files.map(\.name) == ["א", "ב"])
        #expect(picked.unread == 1 && picked.from == notebook)
        // Copies that another app handed over do not stay behind.
        picked.files.forEach { $0.release() }
        #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: garbage.path(percentEncoded: false)))
    }
    #endif
}
