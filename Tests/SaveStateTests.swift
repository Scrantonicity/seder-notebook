import Foundation
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#endif

/// What the student is told about saving: saved and when, saving, or not saved. And the two
/// things behind it: a page file that cannot be read is never written over, and what went to
/// the trash a moment ago can be put back.
@MainActor
struct SaveStateTests {
    let dir = tempDirectory()

    private func folder(_ notebook: UUID) -> String { dir.appending(path: notebook.uuidString).path(percentEncoded: false) }
    private func lock(_ path: String) throws { try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: path) }
    private func unlock(_ path: String) { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }
    private func isFailed(_ state: SaveState) -> Bool { if case .failed = state { true } else { false } }

    @Test func aSaveSetsSavedWithItsTime() {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let store = NotebookStore(directory: dir, now: { clock })
        let notebook = store.create(title: "סטטיסטיקה א")
        #expect(store.saveState == .saved(clock)) // at launch everything is on disk

        clock += 90
        store.inkChanged()
        #expect(store.saveState == .saving)
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        #expect(store.saveState == .saved(clock))

        // A change that left nothing to write (a stroke drawn and undone) is not a save:
        // the time stays that of the last write.
        let written = clock
        clock += 90
        store.inkChanged()
        store.inkSettled()
        #expect(store.saveState == .saved(written))
    }

    @Test func aFailedSaveIsShownAndClearsOnTheNextSuccess() throws {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let store = NotebookStore(directory: dir, now: { clock })
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        store.save(testInk(), notebook: notebook.id, page: page)
        let saved = clock

        try lock(folder(notebook.id))
        defer { unlock(folder(notebook.id)) }
        var twoStrokes = testInk()
        twoStrokes.append(testInk(at: CGPoint(x: 100, y: 400)))
        clock += 60
        #expect(!store.save(twoStrokes, notebook: notebook.id, page: page))
        #expect(isFailed(store.saveState))
        #expect(store.saveState.label == "לא נשמר · ננסה שוב")
        #expect(store.lastSaved == saved) // what the student is told: the changes since then are not saved
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook.id, page: page).strokes.count == 1)

        // More writing does not hide the failure.
        store.inkChanged()
        #expect(isFailed(store.saveState))

        unlock(folder(notebook.id))
        clock += 60
        #expect(store.save(twoStrokes, notebook: notebook.id, page: page))
        #expect(store.saveState == .saved(clock))
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook.id, page: page).strokes.count == 2)
    }

    // MARK: A page file that is there and does not open

    private func text(_ string: String) -> PageElement { PageElement(frame: CGRect(x: 80, y: 120, width: 400, height: 60), kind: .text(TextBody(string: string))) }
    private func lefts(_ ink: PKDrawing) -> [Int] { ink.strokes.map { Int(($0.renderBounds.minX / 10).rounded()) * 10 } }

    /// A page with a stroke at 100 and a text, whose files do not open now.
    private func unopenedPage() throws -> (notebook: UUID, page: UUID, files: [URL], text: PageElement) {
        let store = NotebookStore(directory: dir), notebook = store.create(title: "סטטיסטיקה א"), page = notebook.pages[0].id, old = text("ממוצע")
        store.save(testInk(), notebook: notebook.id, page: page)
        store.save([old], notebook: notebook.id, page: page)
        let files = [PageFiles.Part.ink, .elements].map(store.files(notebook: notebook.id, page: page).url)
        try files.forEach(doesNotOpen)
        return (notebook.id, page, files, old)
    }

    /// What is written on the page meanwhile is on disk at once, beside the file, which nobody touches.
    /// When the file opens, in this run or in a later one, the page has both.
    @Test(arguments: [false, true]) func aPageThatDidNotOpenIsNeverWrittenOver(nextRun: Bool) throws {
        let (notebook, page, files, old) = try unopenedPage(), new = text("שונות")
        func sizes() throws -> [Int?] { try files.map { try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } }
        let before = try sizes()
        var store = NotebookStore(directory: dir, retryEvery: .seconds(600))
        #expect(store.drawing(notebook: notebook, page: page).strokes.isEmpty)
        #expect(store.lastError?.contains("לא נפתח כרגע") == true)
        #expect(store.elements(notebook: notebook, page: page).isEmpty)
        #expect(store.save(testInk(at: CGPoint(x: 300, y: 100)), notebook: notebook, page: page))
        #expect(store.save([new], notebook: notebook, page: page))
        #expect(lefts(store.drawing(notebook: notebook, page: page)) == [300])
        // A change of what was written meanwhile, with nobody having read it again.
        let two = testInk(at: CGPoint(x: 300, y: 100)).appending(testInk(at: CGPoint(x: 500, y: 100)))
        #expect(store.save(two, notebook: notebook, page: page))
        #expect(store.save(testInk(at: CGPoint(x: 500, y: 100)), notebook: notebook, page: page))
        #expect(lefts(store.drawing(notebook: notebook, page: page)) == [500]) // what was erased is erased
        #expect(try sizes() == before)
        #expect(!FileManager.default.subpaths(atPath: dir.path(percentEncoded: false))!.contains { $0.contains(".corrupt-") })
        if nextRun {
            store = NotebookStore(directory: dir, retryEvery: .seconds(600))
            #expect(lefts(store.drawing(notebook: notebook, page: page)) == [500])
            #expect(store.elements(notebook: notebook, page: page).map(\.id) == [new.id])
            store = NotebookStore(directory: dir, retryEvery: .seconds(600)) // and one in which nobody looked at the page
        }
        try files.forEach(opensAgain)
        if nextRun { store = NotebookStore(directory: dir, retryEvery: .seconds(600)) } else { store.retryFailedSaves() }
        #expect(lefts(store.drawing(notebook: notebook, page: page)) == [100, 500])
        #expect(PageElements.pile(store.elements(notebook: notebook, page: page)).map(\.id) == [old.id, new.id])
        // Once only: from here the page is what is written on it, in its own two files.
        #expect(store.save(testInk(at: CGPoint(x: 500, y: 100)), notebook: notebook, page: page))
        let fresh = NotebookStore(directory: dir)
        #expect(lefts(fresh.drawing(notebook: notebook, page: page)) == [500])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder(notebook)).sorted() == files.map(\.lastPathComponent).sorted())
    }

    /// Nobody has to write or to open the page again for it.
    @Test func aPageThatDidNotOpenComesBackByItself() async throws {
        let (notebook, page, files, old) = try unopenedPage()
        let store = NotebookStore(directory: dir, retryEvery: .milliseconds(20)), revision = store.notebook(notebook)?.pages[0].revision
        var came: (ink: PKDrawing?, things: [PageElement]?)
        store.inkOpened = { _, _, now in came.ink = now }
        store.elementsOpened = { _, _, _, now in came.things = now }
        _ = (store.drawing(notebook: notebook, page: page), store.elements(notebook: notebook, page: page))
        try await Task.sleep(for: .milliseconds(100))
        #expect(came.ink == nil && came.things == nil)
        try files.forEach(opensAgain)
        try await until { came.ink != nil && came.things != nil }
        #expect(came.ink.map(lefts) == [100] && came.things == [old])
        #expect(store.notebook(notebook)?.pages[0].revision != revision) // its small picture is drawn again
    }

    /// The file opens, and what it holds is damaged: it is set aside as any damaged file is, and what was written meanwhile is the page.
    @Test func whatWasWrittenBesideADamagedFileIsThePage() throws {
        let (notebook, page, files, _) = try unopenedPage(), store = NotebookStore(directory: dir, retryEvery: .seconds(600))
        _ = store.drawing(notebook: notebook, page: page)
        store.save(testInk(at: CGPoint(x: 300, y: 100)), notebook: notebook, page: page)
        try opensAgain(files[0])
        try Data("no ink at all".utf8).write(to: files[0])
        store.retryFailedSaves()
        #expect(lefts(store.drawing(notebook: notebook, page: page)) == [300])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder(notebook)).contains { $0.hasPrefix(files[0].lastPathComponent + ".corrupt-") })
    }

    /// The file opens after something was written beside it, and the page is copied before anyone asked for it again.
    @Test func aPageThatDidNotOpenIsCopiedWithWhatWasWrittenBesideIt() throws {
        let (notebook, page, files, _) = try unopenedPage(), store = NotebookStore(directory: dir, retryEvery: .seconds(600))
        _ = store.drawing(notebook: notebook, page: page)
        store.save(testInk(at: CGPoint(x: 300, y: 100)), notebook: notebook, page: page)
        try files.forEach(opensAgain)
        store.duplicatePages([page], in: notebook)
        let copy = try #require(store.notebook(notebook)?.livePages.last { $0.id != page }?.id)
        #expect(lefts(store.drawing(notebook: notebook, page: copy)) == [100, 300])
        #expect(lefts(store.drawing(notebook: notebook, page: page)) == [100, 300])
    }

    @Test func theChipSaysItInWordsWithTheTime() throws {
        let time = try #require(Calendar.current.date(bySettingHour: 9, minute: 5, second: 30, of: .now))
        #expect(SaveState.saved(time).label == "נשמר · 09:05")
        #expect(SaveState.saved(time.addingTimeInterval(12 * 3600)).label == "נשמר · 21:05") // 24 hours
        #expect(SaveState.saving.label == "שומר…")
        #expect(SaveState.failed(NotebookStore.noSpace).label == "לא נשמר · ננסה שוב")
    }

    // MARK: A page file that cannot be read

    @Test func anUnreadablePageFileIsSetAsideBeforeAnythingIsWrittenInItsPlace() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        store.save(testInk(), notebook: notebook.id, page: page)
        let file = dir.appending(path: "\(notebook.id.uuidString)/\(page.uuidString).drawing")
        let damaged = Data(count: 4096) // what a bad shutdown can leave: the file's length, all zeros
        try damaged.write(to: file)

        // A relaunch: the page opens empty, the student is told, and the file has not moved.
        let reopened = NotebookStore(directory: dir)
        #expect(reopened.drawing(notebook: notebook.id, page: page).strokes.isEmpty)
        #expect(reopened.lastError != nil)
        #expect(try Data(contentsOf: file) == damaged)

        // The student writes on that page. What was there is kept beside the new ink.
        #expect(reopened.save(testInk(), notebook: notebook.id, page: page))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder(notebook.id))
        let aside = try #require(names.first { $0.hasPrefix("\(page.uuidString).drawing.corrupt-") })
        #expect(try Data(contentsOf: dir.appending(path: "\(notebook.id.uuidString)/\(aside)")) == damaged)
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook.id, page: page).strokes.count == 1)

        // Once only: the next save of the page sets nothing aside.
        #expect(reopened.save(testInk(), notebook: notebook.id, page: page))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder(notebook.id)).count == names.count)
    }

    @Test func aSaveChecksAFileItHasNotReadBeforeWritingOverIt() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        try FileManager.default.createDirectory(atPath: folder(notebook.id), withIntermediateDirectories: true)
        let file = dir.appending(path: "\(notebook.id.uuidString)/\(page.uuidString).drawing")
        let damaged = Data(count: 4096) // what a bad shutdown can leave: the file's length, all zeros
        try damaged.write(to: file)

        // No one read the page first: the save itself finds the file unreadable.
        #expect(store.save(testInk(), notebook: notebook.id, page: page))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder(notebook.id))
        let aside = try #require(names.first { $0.contains(".drawing.corrupt-") })
        #expect(try Data(contentsOf: dir.appending(path: "\(notebook.id.uuidString)/\(aside)")) == damaged)
    }

    @Test func whenAnUnreadableFileCannotBeSetAsideNothingIsWrittenAndTheStudentSeesIt() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        store.save(testInk(), notebook: notebook.id, page: page)
        let file = dir.appending(path: "\(notebook.id.uuidString)/\(page.uuidString).drawing")
        let damaged = Data(count: 4096) // what a bad shutdown can leave: the file's length, all zeros
        try damaged.write(to: file)
        let reopened = NotebookStore(directory: dir)
        _ = reopened.drawing(notebook: notebook.id, page: page)

        try lock(folder(notebook.id))
        defer { unlock(folder(notebook.id)) }
        #expect(!reopened.save(testInk(), notebook: notebook.id, page: page))
        #expect(isFailed(reopened.saveState))
        #expect(try Data(contentsOf: file) == damaged)

        unlock(folder(notebook.id))
        #expect(reopened.save(testInk(), notebook: notebook.id, page: page))
        #expect(!isFailed(reopened.saveState))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder(notebook.id)).contains { $0.contains(".drawing.corrupt-") })
    }

    @Test func aPageThatWasWrittenOnAndThenEmptiedIsAnEmptyPage() throws {
        // Every way there is to take all the ink off a drawing.
        var removed = PKDrawing(strokes: (0..<200).flatMap { testInk(at: CGPoint(x: 10, y: CGFloat($0) * 5)).strokes })
        removed.strokes.removeAll()
        var assigned = testInk()
        assigned.strokes = []
        var reread = try PKDrawing(data: testInk().dataRepresentation())
        reread.strokes.removeLast()
        var appended = PKDrawing()
        appended.append(testInk())
        appended.strokes.removeAll()

        for emptied in [removed, assigned, reread, appended] {
            // What is left is as small as a drawing that never held ink.
            #expect(emptied.dataRepresentation().count == PKDrawing().dataRepresentation().count)

            let dir = tempDirectory()
            let store = NotebookStore(directory: dir)
            let notebook = store.create(title: "סטטיסטיקה א")
            let page = notebook.pages[0].id
            #expect(store.save(testInk(), notebook: notebook.id, page: page))
            #expect(store.save(emptied, notebook: notebook.id, page: page))

            // A relaunch: an empty page, nothing to tell the student, and nothing set aside
            // when they write on it again.
            let reopened = NotebookStore(directory: dir)
            #expect(reopened.drawing(notebook: notebook.id, page: page).strokes.isEmpty)
            #expect(reopened.lastError == nil)
            #expect(reopened.save(testInk(), notebook: notebook.id, page: page))
            let names = try FileManager.default.contentsOfDirectory(atPath: dir.appending(path: notebook.id.uuidString).path(percentEncoded: false))
            #expect(!names.contains { $0.contains(".corrupt-") })
        }
    }

    @Test func aFileThatReadsAsADrawingWithNoInkIsNotCalledUnreadableAndIsStillNeverWrittenOver() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        try FileManager.default.createDirectory(atPath: folder(notebook.id), withIntermediateDirectories: true)
        let file = dir.appending(path: "\(notebook.id.uuidString)/\(page.uuidString).drawing")
        // A drawing by its first bytes, which reads without an error and shows no ink, yet is
        // larger than an empty drawing: a page that was emptied, or one read only in part.
        let odd = PKDrawing().dataRepresentation() + Data(count: 200)
        #expect(try PKDrawing(data: odd).strokes.isEmpty)
        try odd.write(to: file)

        // The page opens empty and the student is not told that a page could not be read.
        #expect(store.drawing(notebook: notebook.id, page: page).strokes.isEmpty)
        #expect(store.lastError == nil)
        #expect(try Data(contentsOf: file) == odd)

        // But whatever those bytes held is kept when the student writes there.
        #expect(store.save(testInk(), notebook: notebook.id, page: page))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder(notebook.id))
        let aside = try #require(names.first { $0.hasPrefix("\(page.uuidString).drawing.corrupt-") })
        #expect(try Data(contentsOf: dir.appending(path: "\(notebook.id.uuidString)/\(aside)")) == odd)
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook.id, page: page).strokes.count == 1)
        #expect(store.lastError == nil)
    }

    /// A page with this ink whose file is then damaged as a disk does it: the bytes change, the file stays.
    /// `marked` false is a file of an earlier version, which carries nothing to tell it by.
    private func damagedPage(_ ink: PKDrawing, marked: Bool, _ damage: (inout Data) -> Void) throws -> (notebook: UUID, page: UUID, file: URL, bytes: Data) {
        let store = NotebookStore(directory: dir), notebook = store.create(title: "סטטיסטיקה א"), page = notebook.pages[0].id
        #expect(store.save(ink, notebook: notebook.id, page: page))
        let file = store.pageURL(notebook: notebook.id, page: page)
        var bytes = try Data(contentsOf: file)
        if !marked { try bytes.write(to: file, options: .atomic) } // another file in its place
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook.id, page: page).strokes.count == ink.strokes.count)
        damage(&bytes)
        let open = try FileHandle(forWritingTo: file)
        try open.write(contentsOf: bytes)
        try open.close()
        return (notebook.id, page, file, bytes)
    }

    private func isToldOfAndKept(_ made: (notebook: UUID, page: UUID, file: URL, bytes: Data)) throws {
        let store = NotebookStore(directory: dir)
        #expect(store.drawing(notebook: made.notebook, page: made.page).strokes.isEmpty)
        #expect(store.lastError == "דף אחד לא נקרא. הקובץ שלו נשאר במקומו.")
        #expect(try Data(contentsOf: made.file) == made.bytes)

        // Writing there does not take its place either.
        #expect(store.save(testInk(), notebook: made.notebook, page: made.page))
        let aside = try #require(try FileManager.default.contentsOfDirectory(atPath: folder(made.notebook)).first { $0.contains(".drawing.corrupt-") })
        #expect(try Data(contentsOf: URL(filePath: folder(made.notebook)).appending(path: aside)) == made.bytes)
        #expect(NotebookStore(directory: dir).drawing(notebook: made.notebook, page: made.page).strokes.count == 1)
    }

    /// One wrong bit in its seventh byte, from which PencilKit throws what Swift cannot catch.
    @Test(arguments: [true, false]) func aPageFileThatWouldCloseTheAppIsToldOfAndStaysInItsPlace(marked: Bool) throws {
        try isToldOfAndKept(damagedPage(testInk(), marked: marked) { $0[6] ^= 2 })
    }

    /// From some wrong bits PencilKit reads the page with strokes missing, or with others, and says nothing.
    @Test func aPageFileWithAnyWrongByteIsNeverShownAsIfItWereWhole() throws {
        let made = try damagedPage(testInk(), marked: true) { _ in }
        let store = NotebookStore(directory: dir)
        for at in stride(from: 0, to: made.bytes.count, by: 7) {
            var bytes = made.bytes
            bytes[at] ^= 16
            let open = try FileHandle(forWritingTo: made.file)
            try open.write(contentsOf: bytes)
            try open.close()
            store.lastError = nil
            #expect(store.drawing(notebook: made.notebook, page: made.page).strokes.isEmpty)
            #expect(store.lastError != nil)
        }
    }

    // MARK: Ink that did not reach disk

    @Test func inkThatFailedToSaveIsKeptAndWrittenAsSoonAsItCanBe() async throws {
        let store = NotebookStore(directory: dir, retryEvery: .milliseconds(20))
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        store.save(testInk(), notebook: notebook.id, page: page)

        try lock(folder(notebook.id))
        defer { unlock(folder(notebook.id)) }
        var twoStrokes = testInk()
        twoStrokes.append(testInk(at: CGPoint(x: 100, y: 400)))
        #expect(!store.save(twoStrokes, notebook: notebook.id, page: page))
        // No canvas holds this ink. The store does: whoever opens the page gets what the
        // student wrote, not the older file.
        #expect(store.drawing(notebook: notebook.id, page: page).strokes.count == 2)
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook.id, page: page).strokes.count == 1)
        // Nothing a canvas reports, here or in another notebook, makes it read as saved.
        try await Task.sleep(for: .milliseconds(60)) // tried again meanwhile, and failed again
        store.inkChanged()
        store.inkSettled()
        #expect(store.saveState.label == "לא נשמר · ננסה שוב")

        // The folder can be written again. No one asks: the store tries by itself.
        unlock(folder(notebook.id))
        try await until { store.saveState == .saved(store.lastSaved) }
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook.id, page: page).strokes.count == 2)
    }

    @Test func whatWaitsIsWrittenInTheOrderItWasSaved() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let first = notebook.pages[0].id
        let second = try #require(store.addPage(to: notebook.id))
        let other = store.create(title: "מאקרו")
        let fm = FileManager.default
        func file(_ page: UUID) -> URL { dir.appending(path: "\(notebook.id.uuidString)/\(page.uuidString).drawing") }

        // The first page cannot be written: a folder sits where its file goes.
        _ = store.drawing(notebook: notebook.id, page: first)
        try fm.createDirectory(at: file(first), withIntermediateDirectories: true)
        try Data().write(to: file(first).appending(path: "in the way"))
        #expect(!store.save(testInk(), notebook: notebook.id, page: first))

        // A stroke that moved from the second page to the first is on disk in the first before
        // it leaves the second. So the second page waits behind the first, though it could be written.
        #expect(!store.save(testInk(), notebook: notebook.id, page: second))
        #expect(!fm.fileExists(atPath: file(second).path(percentEncoded: false)))
        #expect(store.drawing(notebook: notebook.id, page: second).strokes.count == 1)
        // Another notebook is not held up, and its save does not hide what still waits.
        #expect(store.save(testInk(), notebook: other.id, page: other.pages[0].id))
        #expect(isFailed(store.saveState))

        try fm.removeItem(at: file(first))
        store.retryFailedSaves()
        #expect(store.saveState == .saved(store.lastSaved))
        let fresh = NotebookStore(directory: dir)
        #expect([first, second].map { fresh.drawing(notebook: notebook.id, page: $0).strokes.count } == [1, 1])
    }

    /// While saves fail, a page that is saved again and again is in the line once, also when
    /// its ink and its text are saved in turn: the line does not grow with every stroke.
    @Test func aFileThatIsSavedAgainWhileItWaitsIsInTheLineOnce() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        let folder = dir.appending(path: notebook.id.uuidString)
        func text(_ string: String) -> [PageElement] {
            [PageElement(frame: CGRect(x: 80, y: 120, width: 400, height: 60), kind: .text(TextBody(string: string)))]
        }
        func lines(_ count: Int) -> PKDrawing {
            var ink = PKDrawing()
            for line in 0..<count { ink.append(testInk(at: CGPoint(x: 100, y: 100 + 40 * CGFloat(line)))) }
            return ink
        }
        store.save(lines(1), notebook: notebook.id, page: page)
        let before = try #require(store.notebook(notebook.id)?.pages[0].revision)

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path(percentEncoded: false))
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path(percentEncoded: false)) }
        for round in 2...6 {
            #expect(!store.save(lines(round), notebook: notebook.id, page: page))
            #expect(!store.save(text("גרסה \(round)"), notebook: notebook.id, page: page))
        }
        // What the page shows is the last of each.
        #expect(store.drawing(notebook: notebook.id, page: page).strokes.count == 6)
        #expect(store.elements(notebook: notebook.id, page: page) .map(\.kind) == text("גרסה 6").map(\.kind))

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path(percentEncoded: false))
        store.retryFailedSaves()
        #expect(!store.hasUnsaved(in: notebook.id))
        // Two files were written, once each: ten saves did not become ten writes.
        #expect(store.notebook(notebook.id)?.pages[0].revision == before + 2)
        let fresh = NotebookStore(directory: dir)
        #expect(fresh.drawing(notebook: notebook.id, page: page).strokes.count == 6)
        #expect(fresh.elements(notebook: notebook.id, page: page).map(\.kind) == text("גרסה 6").map(\.kind))
    }

    /// The order of the line is what keeps a stroke on disk while it moves between pages, so a
    /// page saved again does not jump the line: with another page of its notebook saved in
    /// between, both of its saves are written, each in its place.
    @Test func aPageSavedAgainBehindAnotherKeepsItsPlaceInTheLine() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let first = notebook.pages[0].id
        let second = try #require(store.addPage(to: notebook.id))
        let fm = FileManager.default
        func file(_ page: UUID) -> URL { dir.appending(path: "\(notebook.id.uuidString)/\(page.uuidString).drawing") }
        func revisions() -> [Int] { store.notebook(notebook.id)?.pages.map(\.revision) ?? [] }

        // The second page cannot be written: a folder sits where its file goes.
        _ = store.drawing(notebook: notebook.id, page: second)
        try fm.createDirectory(at: file(second), withIntermediateDirectories: true)
        try Data().write(to: file(second).appending(path: "in the way"))
        // A stroke moves from the first page to the second: the second is saved with it, then the first without.
        #expect(!store.save(testInk(), notebook: notebook.id, page: second))
        #expect(!store.save(PKDrawing(), notebook: notebook.id, page: first))
        // The second page is saved again. Were this save to take the place of the older one at the end of
        // the line, the first page would be written before it, and the stroke would be on disk nowhere.
        var more = testInk()
        more.append(testInk(at: CGPoint(x: 100, y: 300)))
        #expect(!store.save(more, notebook: notebook.id, page: second))
        #expect(!fm.fileExists(atPath: file(first).path(percentEncoded: false))) // still behind the second

        try fm.removeItem(at: file(second))
        store.retryFailedSaves()
        #expect(!store.hasUnsaved(in: notebook.id))
        #expect(revisions() == [1, 2]) // the second page twice, the first once
        let fresh = NotebookStore(directory: dir)
        #expect([first, second].map { fresh.drawing(notebook: notebook.id, page: $0).strokes.count } == [0, 2])
    }

    // MARK: A list that did not reach disk

    /// The list of the notebooks and their pages is tried again like ink, and until it is on
    /// disk nothing reads as saved: ink is written meanwhile, so that it is not lost either.
    @Test func aListThatFailedToSaveIsWrittenAsSoonAsItCanBe() async throws {
        let store = NotebookStore(directory: dir, retryEvery: .milliseconds(20))
        let notebook = store.create(title: "סטטיסטיקה א")
        let first = notebook.pages[0].id
        #expect(store.save(testInk(), notebook: notebook.id, page: first))
        let folder = dir.path(percentEncoded: false)
        try lock(folder)
        defer { unlock(folder) }

        // A page is added and written on. The ink is on disk, the list that names the page is not.
        let added = try #require(store.addPage(to: notebook.id))
        #expect(isFailed(store.saveState))
        #expect(store.lastError != nil)
        store.lastError = nil
        #expect(store.save(testInk(), notebook: notebook.id, page: added))
        #expect(FileManager.default.fileExists(atPath: store.pageURL(notebook: notebook.id, page: added).path(percentEncoded: false)))
        store.inkChanged()
        store.inkSettled()
        try await Task.sleep(for: .milliseconds(60)) // tried again meanwhile, and failed again
        #expect(store.saveState.label == "לא נשמר · ננסה שוב")
        #expect(store.lastError == nil) // it was said once

        // Closed now, the page would still come back at the next start, with its ink.
        // (On a copy: the store that is open goes on.)
        let copy = tempDirectory()
        try FileManager.default.copyItem(at: dir, to: copy)
        unlock(copy.path(percentEncoded: false))
        let killed = NotebookStore(directory: copy)
        #expect(killed.notebook(notebook.id)?.pages.map(\.id) == [first, added])
        #expect(killed.drawing(notebook: notebook.id, page: added).strokes.count == 1)

        // The list can be written again. No one asks: the store tries by itself.
        unlock(folder)
        try await until { store.saveState == .saved(store.lastSaved) }
        let fresh = NotebookStore(directory: dir)
        #expect(fresh.notebook(notebook.id)?.pages.map(\.id) == [first, added])
        #expect(fresh.notebook(notebook.id)?.pages.map(\.revision) == [1, 1])
    }

    // MARK: The list, once a second

    /// The list as it is on disk now, read without a store: one that starts may write it.
    private func list() throws -> [Notebook] {
        struct List: Decodable { let notebooks: [Notebook] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(List.self, from: Data(contentsOf: dir.appending(path: "notebooks.json"))).notebooks
    }

    /// The list holds every page of every notebook, and each save of a page changes a number in
    /// it. While the student goes on writing it is written once a second, not with every save.
    @Test func whileTheStudentWritesTheListIsWrittenOnceASecond() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א"), first = notebook.pages[0].id
        let second = try #require(store.addPage(to: notebook.id))
        func revisions() throws -> [Int] { try list()[0].pages.map(\.revision) }
        func write(_ page: UUID) { #expect(store.save(testInk(), notebook: notebook.id, page: page, later: true)) }

        write(first)
        #expect(try revisions() == [1, 0]) // that a page has ink is on the list at once
        write(first)
        #expect(try revisions() == [2, 0]) // and so is a change after a quiet while
        for _ in 0..<5 { write(first) }
        #expect(try revisions() == [2, 0])
        #expect(store.notebook(notebook.id)?.pages[0].revision == 7)
        try await until { (try? revisions()) == [7, 0] } // by itself, when the second is over

        // The first ink on the next page does not wait, and takes with it what does.
        write(first)
        write(second)
        #expect(try revisions() == [8, 1])
        // Nor does the first text, by which it is found that a page has any.
        #expect(try list()[0].pages[0].elementsRevision == nil)
        store.save([PageElement(frame: CGRect(x: 60, y: 60, width: 200, height: 40), kind: .text(TextBody(string: "ממוצע")))], notebook: notebook.id, page: first, later: true)
        #expect(try list()[0].pages[0].elementsRevision == 1)
    }

    /// Whatever says "now" (a save that is not in the middle of writing, a try again, any other
    /// change to a notebook) writes a list that waits for its second.
    @Test func aListThatWaitsIsWrittenWithWhateverIsWrittenNow() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א"), page = notebook.pages[0].id
        func revision() throws -> Int { try list()[0].pages[0].revision }
        func write(later: Bool = true) { store.save(testInk(), notebook: notebook.id, page: page, later: later) }

        for _ in 0..<4 { write() }
        #expect(try revision() == 2)
        store.retryFailedSaves()
        #expect(try revision() == 4)
        write()
        #expect(try revision() == 4)
        write(later: false)
        #expect(try revision() == 6)
        write()
        store.setPinned(true, notebook: notebook.id)
        #expect(try revision() == 7)
    }

    /// A list of very many pages is put into bytes away from the main thread. What is written
    /// meanwhile is newer, and the older list never lands on top of it.
    @Test func aLongListIsNeverWrittenOverByAnOlderOne() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א"), page = notebook.pages[0].id
        for _ in 0..<320 { store.addPage(to: notebook.id) }
        store.save(testInk(), notebook: notebook.id, page: page)
        func revision() throws -> Int { try list()[0].pages[0].revision }
        func bookmarks() throws -> Int { try list()[0].pages.count { $0.isBookmarked } }

        for round in 1...3 {
            store.save(testInk(), notebook: notebook.id, page: page, later: true)
            for _ in 0..<round { await Task.yield() }
            store.setBookmark(true, page: store.notebook(notebook.id)!.pages[round].id, in: notebook.id)
            #expect(try bookmarks() == round)
            try await Task.sleep(for: .milliseconds(1100)) // the second is over, and the older one was let go
            #expect(try bookmarks() == round)
        }
        store.save(testInk(), notebook: notebook.id, page: page, later: true)
        try await until { (try? revision()) == 5 }
        #expect(try bookmarks() == 3)
        #expect(store.saveState == .saved(store.lastSaved))
    }

    /// The first stroke on a page does not wait for a list of very many pages: its ink is on disk at
    /// once and the list follows. An app that stopped in between has the page and its ink all the same.
    @Test func theFirstStrokeOnAPageDoesNotWaitForALongList() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        for _ in 0..<320 { store.addPage(to: notebook.id) }
        #expect(store.addWaitingPage(to: notebook.id))
        let page = try #require(store.notebook(notebook.id)?.pages.last?.id)
        store.save(testInk(), notebook: notebook.id, page: page, later: true)
        #expect(try list()[0].pages.last?.id != page) // it is on its way

        let stopped = dir.deletingLastPathComponent().appending(path: "stopped-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: dir, to: stopped)
        defer { try? FileManager.default.removeItem(at: stopped) }
        let next = NotebookStore(directory: stopped)
        #expect(next.notebook(notebook.id)?.livePages.last?.id == page)
        #expect(next.drawing(notebook: notebook.id, page: page).strokes.count == testInk().strokes.count)

        try await until { (try? list()[0].pages.last)?.id == page }
        #expect(try list()[0].pages.last?.revision == 1 && store.saveState == .saved(store.lastSaved))
        // A save that is the last before the app goes away has the list with it.
        #expect(store.addWaitingPage(to: notebook.id))
        let last = try #require(store.notebook(notebook.id)?.pages.last?.id)
        store.save(testInk(), notebook: notebook.id, page: last)
        #expect(try list()[0].pages.last?.id == last)
    }

    /// A change that writes the list goes through before the next try: that settles it too.
    @Test func theNextChangeThatIsWrittenSettlesAListThatWaited() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let folder = dir.path(percentEncoded: false)
        try lock(folder)
        defer { unlock(folder) }
        store.trashNotebook(notebook.id)
        #expect(isFailed(store.saveState))
        unlock(folder)
        store.restoreNotebook(notebook.id)
        #expect(store.saveState == .saved(store.lastSaved))
        #expect(NotebookStore(directory: dir).liveNotebooks.map(\.id) == [notebook.id])
    }

    // MARK: Undo after trash

    @Test func whatJustWentToTheTrashCanBePutBack() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let second = try #require(store.addPage(to: notebook.id))
        let third = try #require(store.addPage(to: notebook.id))
        #expect(store.lastTrashed == nil)

        store.trashPages([second], in: notebook.id)
        #expect(store.lastTrashed?.message == "הדף הועבר לסל")
        // The undo is for the pages this call sent to the trash, not for one already there.
        store.trashPages([second, third], in: notebook.id)
        #expect(store.lastTrashed == .pages([third], in: notebook.id))
        store.undoTrash()
        #expect(store.notebook(notebook.id)?.livePages.map(\.id) == [notebook.pages[0].id, third])
        #expect(store.lastTrashed == nil)

        store.trashNotebook(notebook.id)
        #expect(store.lastTrashed?.message == "המחברת הועברה לסל")
        store.undoTrash()
        #expect(store.liveNotebooks.map(\.id) == [notebook.id])
        #expect(store.lastTrashed == nil)

        // Trashing what is already in the trash offers nothing.
        store.trashPages([second], in: notebook.id)
        #expect(store.lastTrashed == nil)
    }

    #if canImport(UIKit)
    // MARK: What the chip says

    /// The store goes on trying to write a page. A picture it could not take in, or a page's
    /// text and pictures it could not keep, it does not try again: no words promise that.
    @Test func whatIsNotTriedAgainIsNotSaidToBe() throws {
        #expect(SaveState.saving.byHand == nil && SaveState.saved(.now).byHand == nil)
        #expect(SaveState.failed(NotebookStore.noSpace).byHand == nil)
        #expect(SaveState.failed("השמירה לא הצליחה.").byHand == nil)
        for reason in [NotebookStore.notKept, NotebookStore.pictureNotAdded, "\(NotebookStore.pictureNotAdded) \(NotebookStore.noSpace)"] {
            let state = SaveState.failed(reason)
            let words = try #require(state.byHand)
            #expect(!words.contains("ננסה") && !state.label.contains("ננסה"), "\(reason)")
            #expect(words.contains(NotebookStore.noSpace) == reason.hasSuffix(NotebookStore.noSpace))
        }
    }

    // MARK: The canvas

    /// A notebook of one page on a canvas the size of an iPad held sideways.
    private func open(retryEvery: Duration = .seconds(5)) throws -> (store: NotebookStore, notebook: UUID, page: UUID, view: NotebookCanvasView, canvas: PKCanvasView) {
        let store = NotebookStore(directory: dir, retryEvery: retryEvery)
        let notebook = store.create(title: "סטטיסטיקה א")
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        let view = NotebookCanvasView(store: store, notebookID: notebook.id)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        return (store, notebook.id, notebook.pages[0].id, view, try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first))
    }

    private func draw(_ ink: PKDrawing, on canvas: PKCanvasView, of view: NotebookCanvasView) {
        var drawing = canvas.drawing
        drawing.append(ink)
        canvas.drawing = drawing
        view.canvasViewDrawingDidChange(canvas)
    }

    @Test func writingShowsSavingUntilItIsOnDisk() throws {
        let (store, _, _, view, canvas) = try open()
        view.flush()
        #expect(store.saveState == .saved(store.lastSaved)) // opening a notebook leaves nothing to save

        draw(testInk(at: CGPoint(x: 100, y: 500)), on: canvas, of: view)
        #expect(store.saveState == .saving)
        view.flush()
        #expect(store.saveState == .saved(store.lastSaved))

        // The canvas reports a change that changed no stroke: nothing is written, and the
        // chip goes back to the time of the last write.
        let written = store.saveState
        view.canvasViewDrawingDidChange(canvas)
        #expect(store.saveState == .saving)
        view.flush()
        #expect(store.saveState == written)
    }

    @Test func tryingAgainWritesWhatTheCanvasStillHolds() throws {
        let (store, notebook, page, view, canvas) = try open()
        try lock(folder(notebook))
        defer { unlock(folder(notebook)) }

        draw(testInk(at: CGPoint(x: 100, y: 500)), on: canvas, of: view)
        view.flush()
        #expect(isFailed(store.saveState))
        #expect(canvas.drawing.strokes.count == 2) // the ink stays on screen
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook, page: page).strokes.count == 1)

        // Still no room: trying again changes nothing.
        store.retryFailedSaves()
        #expect(isFailed(store.saveState))

        unlock(folder(notebook))
        store.retryFailedSaves()
        #expect(store.saveState == .saved(store.lastSaved))
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook, page: page).strokes.count == 2)
    }

    /// Where the student was a moment before they left is on the list, though it changed twice
    /// within a second, and so are the words typed last.
    @Test func leavingWritesTheListAtOnce() throws {
        let (store, notebook, page, view, _) = try open()
        view.flush()
        let next = try #require(store.addPage(to: notebook))
        let words = PageElement(frame: CGRect(x: 60, y: 60, width: 200, height: 40), kind: .text(TextBody(string: "ממוצע")))
        store.save([words], notebook: notebook, page: page, later: true)
        store.setLastPage(next, in: notebook)
        store.setLastPage(page, in: notebook)
        store.save([words], notebook: notebook, page: page, later: true)
        #expect(try list()[0].lastPage == next)
        view.leave()
        let kept = try list()[0]
        #expect(kept.pages == store.notebook(notebook)?.pages)
        #expect(kept.lastPage == page)
        #expect(kept.pages[0].elementsRevision == 2)
    }

    @Test func inkThatDidNotSaveSurvivesLeavingTheNotebook() async throws {
        var (store, notebook, page, view, canvas): (NotebookStore, UUID, UUID, NotebookCanvasView?, PKCanvasView?) = try open(retryEvery: .milliseconds(20))
        try lock(folder(notebook))
        defer { unlock(folder(notebook)) }
        draw(testInk(at: CGPoint(x: 100, y: 500)), on: try #require(canvas), of: try #require(view))

        // Back to the library while the save is failing: the canvas goes away.
        view?.leave()
        weak let gone = view
        (view, canvas) = (nil, nil)
        try await until { gone == nil } // what was asked of it for the next moment may hold it until then
        #expect(store.saveState.label == "לא נשמר · ננסה שוב") // said in the library too
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook, page: page).strokes.count == 1)

        // Opened again before the ink is on disk: the student sees what they wrote.
        do {
            let again = NotebookCanvasView(store: store, notebookID: notebook)
            #expect(again.subviews.compactMap { $0 as? PKCanvasView }.first?.drawing.strokes.count == 2)
            again.leave()
        }
        #expect(store.saveState.label == "לא נשמר · ננסה שוב")

        // With no canvas left, the store goes on trying until the ink is written.
        unlock(folder(notebook))
        try await until { store.saveState == .saved(store.lastSaved) }
        #expect(NotebookStore(directory: dir).drawing(notebook: notebook, page: page).strokes.count == 2)
    }
    #endif
}
