import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import Testing
import UniformTypeIdentifiers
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

    // MARK: Many files, each a notebook

    private func coming(_ url: URL, from original: URL? = nil, password: String? = nil, isLocked: Bool = false, in folders: [String] = ["סטטיסטיקה"]) -> ComingFile {
        ComingFile(url: original ?? url, pdf: url, password: password, isLocked: isLocked, name: url.deletingPathExtension().lastPathComponent, folders: folders)
    }

    private func bring(_ files: [ComingFile], to store: NotebookStore, under subject: UUID? = nil, out: [ImportNote] = [], defaults: UserDefaults? = nil,
                       began: (Int) throws -> Void = { _ in }) async -> ImportEnd {
        await store.importEach(files, options: options(), under: subject, out: out, defaults: defaults, began: began)
    }

    @Test func aFolderThatComesAgainBringsOnlyWhatIsNew() async throws {
        let store = NotebookStore(directory: dir)
        let one = try pdf([300, 310], name: "א.pdf"), two = try pdf([500], name: "ב.pdf")
        let first = await bring([coming(one), coming(two)], to: store)
        #expect(first.made.count == 2 && first.subjects.count == 1 && first.here.isEmpty && first.out.isEmpty && !first.isStopped)

        // Each is named as it is called here, also after another name was given to it.
        var given = try #require(store.notebook(first.made[1]))
        given.title = "תרגול 1"
        store.update(given)
        let again = await bring([coming(one), coming(two)], to: store)
        #expect(again == ImportEnd(here: [ImportNote("א", ""), ImportNote("תרגול 1", "")]))

        // Known by what is in it: the name can be another, and a new file of a known name comes in.
        let renamed = files.appending(path: "שם אחר.pdf"), other = files.appending(path: "אחרת")
        try FileManager.default.copyItem(at: one, to: renamed)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let new = try pdf([700], name: "אחרת/א.pdf")
        let third = await bring([coming(renamed), coming(two), coming(new)], to: store)
        #expect(third.made.count == 1 && third.here.map(\.name) == ["א", "תרגול 1"] && third.subjects == first.subjects)
        #expect(store.liveNotebooks.count == 3 && store.subjects.count == 1)
    }

    @Test func theSameFileTwiceInAFolderComesInOnce() async throws {
        let store = NotebookStore(directory: dir)
        let one = try pdf([300], name: "א.pdf"), copy = files.appending(path: "א עותק.pdf")
        try FileManager.default.copyItem(at: one, to: copy)
        let end = await bring([coming(one), coming(copy)], to: store)
        #expect(end.made.count == 1 && end.here == [ImportNote("א", Words.pickedTwice)])
    }

    @Test func whatIsInTheTrashOrMissesAPageComesInAgain() async throws {
        let store = NotebookStore(directory: dir)
        let one = try pdf([300], name: "א.pdf"), two = try pdf([400, 410], name: "ב.pdf")
        let made = await bring([coming(one), coming(two)], to: store).made
        store.trashNotebook(made[0])
        store.trashPages([try #require(store.notebook(made[1])?.livePages.first?.id)], in: made[1])
        let end = await bring([coming(one), coming(two)], to: store)
        #expect(end.made.count == 2 && end.here.isEmpty)
    }

    @Test func oneFileNeverStopsTheOthers() async throws {
        let store = NotebookStore(directory: dir)
        let garbage = files.appending(path: "פגום.pdf")
        try Data("not a PDF".utf8).write(to: garbage)
        let locked = try pdf([300], name: "נעול.pdf", password: "1234")
        let end = await bring([coming(try pdf([300], name: "א.pdf")), coming(garbage, in: ["לבד"]), coming(locked, isLocked: true, in: ["לבד"]), coming(try pdf([310], name: "ב.pdf"))],
                              to: store, out: [ImportNote("סרט.mp4", ImportError.notTaken)])
        #expect(end.made.count == 2 && !end.isStopped)
        #expect(end.out.map(\.name) == ["סרט.mp4", "פגום.pdf", "נעול.pdf"])
        #expect(end.out.last == ImportNote("נעול.pdf", ImportError.locked))
        #expect(store.liveNotebooks.map(\.title).sorted() == ["א", "ב"])
        #expect(store.subjects.map(\.name) == ["סטטיסטיקה"]) // none is left for files that stayed out
        #expect(store.lastError == nil) // it is said once
    }

    /// A document and a file with a password come in as pages made from them, never the same twice.
    @Test func whatWasMadeFromAFileIsKnownByTheFile() async throws {
        let store = NotebookStore(directory: dir)
        let document = files.appending(path: "סיכום.docx")
        try Data("a document".utf8).write(to: document)
        let locked = try pdf([300], name: "נעול.pdf", password: "1234")
        let first = await bring([coming(try pdf([500], name: "דפים 1.pdf"), from: document), coming(locked, password: "1234")], to: store)
        #expect(first.made.count == 2)
        // Also after the app was closed, and in a copy of the notebook when the first one is gone.
        let later = NotebookStore(directory: dir)
        #expect(later.notebook(first.made[0])?.originals?.count == 1)
        let made = try #require(later.notebook(first.made[0]))
        #expect(made.under(UUID(), pages: [:]).originals == made.originals) // as it comes back from a copy
        let copy = try #require(later.duplicateNotebook(first.made[0])), name = try #require(later.notebook(copy)).title
        later.trashNotebook(first.made[0])
        let again = await bring([coming(try pdf([501], name: "דפים 2.pdf"), from: document), coming(locked, isLocked: true)], to: later)
        #expect(again == ImportEnd(here: [ImportNote(name, ""), ImportNote("נעול", "")]))
    }

    @Test func aNotebookIsInItsPlaceFromItsFirstMoment() async throws {
        let store = NotebookStore(directory: dir)
        let term = store.createSubject(name: "סמסטר א"), there = store.createSubject(name: "Micro 101 מיקרו", in: term.id)
        var seen: [[String]] = []
        // As each file begins, what is written on the disk is what an app that was closed here finds.
        let end = await bring([coming(try pdf([300], name: "א.pdf"), in: ["Micro 101 מיקרו"]), coming(try pdf([310], name: "ב.pdf"), in: ["Micro 101 מיקרו", "תרגולים"]),
                               coming(try pdf([320], name: "ג.pdf"), in: [])], to: store, under: term.id) { _ in
            let disk = NotebookStore(directory: dir)
            seen = disk.liveNotebooks.map { disk.chain(to: $0.subject).map(\.name) }
        }
        #expect(seen == [["סמסטר א", "Micro 101 מיקרו"], ["סמסטר א", "Micro 101 מיקרו", "תרגולים"]])
        #expect(store.notebook(end.made[0])?.subject == there.id && store.notebook(end.made[2])?.subject == term.id)
        #expect(end.subjects.count == 2)
    }

    @Test func closingInTheMiddleKeepsWhatCameIn() async throws {
        let store = NotebookStore(directory: dir)
        let each = [coming(try pdf([300, 310, 320], name: "א.pdf")), coming(try pdf([400], name: "ב.pdf")), coming(try pdf([500], name: "ג.pdf"))]
        let end = await Task { await bring(each, to: store) { if $0 == 2 { withUnsafeCurrentTask { $0?.cancel() } } } }.value
        #expect(end.isStopped && end.made.count == 1)
        #expect(end.out == [ImportNote("ב.pdf", ImportError.stopped), ImportNote("ג.pdf", ImportError.stopped)])
        #expect(store.notebook(end.made[0])?.livePages.count == 3 && store.notebook(end.made[0])?.subject != nil)
        // The rest comes in by bringing the folder again.
        let again = await bring(each, to: store)
        #expect(again.made.count == 2 && again.here == [ImportNote("א", "")])
    }

    @Test func aFileThatIsStillComingInIsNotBroughtTwice() async throws {
        let store = NotebookStore(directory: dir), file = try pdf((0..<40).map { CGFloat(300 + $0) }, name: "א.pdf")
        let id = try store.importPDF(at: file, options: options()).notebookID
        #expect(store.notebook(id).map { $0.livePages.count < 40 } == true)
        let end = await bring([coming(file)], to: store)
        #expect(end == ImportEnd(here: [ImportNote("מצגת", "")]))
        #expect(store.liveNotebooks.count == 1 && store.notebook(id)?.livePages.compactMap(\.background?.pageIndex) == Array(0..<40))
    }

    @Test func theFileThatWasCutInTheMiddleComesInWhole() async throws {
        let file = try pdf([300, 310, 320, 330], name: "א.pdf"), before = NotebookStore(directory: dir)
        let made = await bring([coming(file)], to: before).made, id = try #require(made.first)
        var notebook = try #require(before.notebook(id))
        let source = try #require(notebook.pages[0].background?.source)
        notebook.pages.removeLast(2)
        before.update(notebook)
        try PDFImportJob.Marker(source: source, options: options(), nextIndex: 2, before: nil).write(to: before.importMarker(id))

        let store = NotebookStore(directory: dir)
        #expect(store.importWaits(in: id))
        let end = await bring([coming(file)], to: store)
        #expect(end == ImportEnd(here: [ImportNote("א", "")]))
        #expect(store.notebook(id)?.livePages.compactMap(\.background?.pageIndex) == [0, 1, 2, 3])
        #expect(!store.importWaits(in: id) && store.liveNotebooks.count == 1)
    }

    @Test func noSpaceInTheMiddleEndsItAndSaysWhatIsIn() async throws {
        let store = NotebookStore(directory: dir)
        let each = [coming(try pdf([300], name: "א.pdf")), coming(try pdf([400], name: "ב.pdf")), coming(try pdf([500], name: "ג.pdf"))]
        let end = await bring(each, to: store) { if $0 == 2 { throw CocoaError(.fileWriteOutOfSpace) } }
        #expect(end.isStopped && end.made.count == 1 && end.hasNews(after: 0))
        #expect(end.out == [ImportNote("ב.pdf", NotebookStore.noSpace), ImportNote("ג.pdf", NotebookStore.noSpace)])
        #expect(store.liveNotebooks.map(\.title) == ["א"] && store.subjects.count == 1)
    }

    /// Closing it at once closes the sheet, unless a file stayed out for a reason that was not said yet.
    @Test func whatFailedBeforeItWasClosedIsSaid() async throws {
        let store = NotebookStore(directory: dir), garbage = files.appending(path: "פגום.pdf")
        try Data("not a PDF".utf8).write(to: garbage)
        let good = coming(try pdf([300], name: "א.pdf")), known = [ImportNote("סרט.mp4", ImportError.notTaken)]
        let atOnce = await Task { await bring([good], to: store, out: known) { if $0 == 1 { withUnsafeCurrentTask { $0?.cancel() } } } }.value
        #expect(atOnce.isStopped && atOnce.out.count == 2 && !atOnce.hasNews(after: 1))
        let later = await Task { await bring([coming(garbage), good], to: store, out: known) { if $0 == 2 { withUnsafeCurrentTask { $0?.cancel() } } } }.value
        #expect(later.isStopped && later.made.isEmpty && later.hasNews(after: 1))
        #expect(later.out.map(\.name) == ["סרט.mp4", "פגום.pdf", "א.pdf"] && later.out[1].why != later.out[2].why)
        #expect(ImportEnd(here: [ImportNote("א", "")], isStopped: true).hasNews(after: 0))
    }

    /// The app may be closed at any moment: how far it got is on the disk as each file begins, and
    /// is said once, by the next opening.
    @Test func anImportThatWasCutIsSaidOnceWhenTheAppOpens() async throws {
        let name = "import-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: dir), one = coming(try pdf([300], name: "א.pdf")), two = coming(try pdf([400], name: "ב.pdf"))
        _ = await bring([one], to: store)
        var written: [[Int]] = []
        _ = await bring([one, two, coming(try pdf([500], name: "ג.pdf"))], to: store, defaults: defaults) { _ in
            written.append(defaults.array(forKey: CutImport.key) as? [Int] ?? [])
            #expect(CutImport.take(from: defaults) == nil) // another window opens meanwhile
        }
        #expect(written == [[0, 3], [1, 3], [2, 3]])
        #expect(CutImport.take(from: defaults) == nil) // it came to its end, and that was said in the sheet

        defaults.set([12, 44], forKey: CutImport.key)
        #expect(CutImport.take(from: defaults) == Words.wasCut(12, of: 44))
        #expect(CutImport.take(from: defaults) == nil)
        #expect([0, 1, 12].map { Words.wasCut($0, of: 44).components(separatedBy: ". ")[1] }
            == ["מתוך 44 קבצים עוד לא נכנס אף אחד", "מתוך 44 קבצים, אחד כבר כאן", "מתוך 44 קבצים, 12 כבר כאן"])
    }

    @Test func aListFromBeforeReadsAndNothingIsAddedToIt() throws {
        let notebook = NotebookStore(directory: dir).create(title: "סטטיסטיקה א")
        let data = try JSONEncoder().encode(notebook)
        #expect(!String(decoding: data, as: UTF8.self).contains("originals"))
        #expect(try JSONDecoder().decode(Notebook.self, from: data).originals == nil)
    }

    @Test func theEndIsSaidByHowMany() {
        #expect([1, 2, 44].map(Words.cameIn) == ["מחברת אחת נכנסה", "שתי מחברות נכנסו", "44 מחברות נכנסו"])
        #expect([1, 2, 5].map(Words.inSubjects) == ["בנושא אחד, לפי התיקייה.", "בשני נושאים, לפי התיקיות.", "ב־5 נושאים, לפי התיקיות."])
        #expect([1, 3].map { "\(Words.wereHere($0)). \(Words.notAgain($0))" } == ["מחברת אחת כבר הייתה כאן. לא נכנסה פעם שנייה.", "3 כבר היו כאן. לא נכנסו פעם שנייה."])
        #expect([1, 2].map(Words.stayedOut) == ["קובץ אחד לא נכנס", "2 לא נכנסו"])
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
        #expect(picked.reasons.count == 1 && picked.reasons[0].hasPrefix("\u{2068}garbage.pdf\u{2069}: הקובץ לא נפתח. "))
        // Copies that another app handed over do not stay behind.
        picked.files.forEach { $0.release() }
        #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: garbage.path(percentEncoded: false)))
    }

    /// An office file that is closed with a password, as far as it is looked at: the header of the
    /// old form, and in its list of streams the one that holds the closed file.
    private func locked(_ name: String) throws -> URL {
        let url = files.appending(path: name)
        var data = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data(count: 504)
        for stream in ["Root Entry", "EncryptionInfo", "EncryptedPackage"] {
            let name = Data(stream.utf16.flatMap { [UInt8($0), 0] })
            data += name + Data(count: 128 - name.count)
        }
        try data.write(to: url)
        return url
    }

    /// A file of this size that takes no room on the disk.
    private func empty(_ name: String, bytes: UInt64) throws -> URL {
        let url = files.appending(path: name)
        try Data().write(to: url)
        let file = try FileHandle(forWritingTo: url)
        try file.truncate(atOffset: bytes)
        try file.close()
        return url
    }

    private func why(_ url: URL) async -> ImportError? {
        do {
            try await PickedFile.open(url).release()
            return nil
        } catch { return error as? ImportError }
    }

    @Test func aFileThatStaysOutSaysWhy() async throws {
        #expect(try await why(locked("מבחן 2025 final.docx")) == .locked)
        #expect(try await why(locked("ישן.doc")) == .locked) // a new file under an old ending
        #expect(try await why(empty("ספר.pptx", bytes: UInt64(OfficeFile.mostBytes) + 1)) == .tooLarge)
        #expect(try await why(empty("בגבול.pptx", bytes: UInt64(OfficeFile.mostBytes))) == .unreadable) // not too large, and nothing in it
        #expect(try await why(empty("ריק.docx", bytes: 0)) == .unreadable)
        #expect(try await why(empty("ריק.pdf", bytes: 0)) == .unreadable)
        #expect(try await why(empty("הרצאה.mp4", bytes: 10)) == .notTaken)

        let one = try await PickedFiles.open([locked("א.docx")], ours: false)
        #expect(one.files.isEmpty && one.refusal == ImportError.locked.localizedDescription)

        // Beside a notebook that came in, the one that did not is named.
        let summary = files.appending(path: "סיכום.md")
        try Data("# סיכום\n\nשורה".utf8).write(to: summary)
        let beside = try await PickedFiles.open([summary, locked("א.docx")], ours: false)
        #expect(beside.hasNotebooks && beside.refusal == "\u{2068}א.docx\u{2069}: \(ImportError.locked.localizedDescription)")
        _ = await beside.bring(into: NotebookStore(directory: dir))
    }

    @Test func aFolderWithNothingInItSaysSo() async throws {
        let inner = files.appending(path: "ריקה/גם ריקה")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        let picked = await PickedFiles.open([inner.deletingLastPathComponent()], ours: false)
        #expect(picked.files.isEmpty && picked.refusal == ImportError.emptyFolder.localizedDescription)
    }

    /// A copy that was refused is gone, and its reason stays when another file comes after it.
    @Test func aFileThatComesAfterARefusedOneLeavesItsReason() async throws {
        let refused = try locked("א.docx"), good = try pdf([300], name: "ב.pdf"), notebook = UUID()
        let first = await PickedFiles.open([refused], ours: true)
        let both = await PickedFiles.open([good], ours: true, from: notebook, after: first)
        #expect(both.files.map(\.name) == ["ב"] && both.from == notebook)
        #expect(both.reasons == ["\u{2068}א.docx\u{2069}: \(ImportError.locked.localizedDescription)"])
        both.files.forEach { $0.release() }
        for copy in [refused, good] { #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false))) }
    }

    @Test func aMixInAFolderBringsTheGoodFilesAndALineForEachReason() async throws {
        for name in ["א.pdf", "ב.pdf", "ג.pdf"] { _ = try pdf([300], name: name) }
        for name in ["מבחן 2024 final.docx", "נוסחאות.xlsx"] { _ = try locked(name) }
        _ = try empty("ספר הקורס.pptx", bytes: UInt64(OfficeFile.mostBytes) + 1)
        _ = try empty("Lecture 3.mp4", bytes: 10)
        let picked = await PickedFiles.open([files], ours: false)
        #expect(picked.files.map(\.name) == ["א", "ב", "ג"])
        #expect(picked.unread == 4 && picked.reasons.count == 3)
        #expect(picked.reasons.contains("\u{2068}מבחן 2024 final.docx\u{2069}, \u{2068}נוסחאות.xlsx\u{2069}: \(ImportError.locked.localizedDescription)"), "\(picked.reasons)")
        #expect(picked.reasons.contains("\u{2068}ספר הקורס.pptx\u{2069}: \(ImportError.tooLarge.localizedDescription)"))
        #expect(picked.reasons.contains("\u{2068}Lecture 3.mp4\u{2069}: \(ImportError.notTaken.localizedDescription)"))
        picked.files.forEach { $0.release() }

        // More than three of a reason are counted, and with no good file the message says it all.
        let none = try await PickedFiles.open([locked("1.docx"), locked("2.docx"), locked("3.docx"), locked("4.docx"), empty("5.zip", bytes: 10)], ours: false)
        #expect(none.files.isEmpty && none.refusal == "5 קבצים לא נפתחו.\n4 קבצים: \(ImportError.locked.localizedDescription)\n\u{2068}5.zip\u{2069}: \(ImportError.notTaken.localizedDescription)")
    }

    /// A dropped file that did not arrive, because there was no room for it or for a reason not known.
    @Test func whatIsDroppedAndDoesNotArriveSaysWhy() async throws {
        let errors: [(String, any Error)] = [("הרצאה 4", POSIXError(.ENOSPC)), ("הרצאה 5", CocoaError(.fileReadUnknown))]
        let failing = errors.map { name, error in
            let provider = NSItemProvider()
            provider.suggestedName = name
            provider.registerFileRepresentation(for: .pdf) { @Sendable done in
                done(nil, false, error)
                return nil
            }
            return provider
        }
        let page = try #require(NSItemProvider(contentsOf: try pdf([300], name: "א.pdf")))
        let picked = await PickedFiles.dropped(failing + [page])
        #expect(picked.files.count == 1 && picked.reasons.count == 2, "\(picked.reasons)")
        #expect(picked.reasons.first == "\u{2068}הרצאה 4\u{2069}: \(NotebookStore.noSpace)")
        #expect(picked.reasons.last?.hasPrefix("\u{2068}הרצאה 5\u{2069}: הקובץ לא נפתח. ") == true)
        picked.files.forEach { $0.release() }
        #expect(await PickedFiles.dropped([]).refusal == nil)
    }
    #endif
}
