import Foundation
import Testing
@testable import SederNotebook

/// A course's file that has no PDF: its pages are made on the iPad once, and from there on it is as
/// any other. What did not work says why, and leaves nothing half made.
@MainActor struct SederOriginalsTests {
    private let iPad: StudentIPad
    private let deck: PenFile
    private let word = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    init() throws {
        iPad = try StudentIPad()
        deck = try #require(iPad.campus.says.withLock { $0.today.lessons[0].material.first })
    }

    private var calls: [String] { iPad.campus.platform.calls }
    private var kept: [String] { iPad.desk.cache.map { files(under: $0.folder) }?.filter { $0 != "answers.json" } ?? [] }
    private var downloads: Int { calls.filter { $0.hasPrefix("GET /original") }.count }

    @discardableResult private func has(_ file: PenFile, as mime: String? = nil, _ text: String = UUID().uuidString) -> String {
        let data = Data(text.utf8)
        iPad.campus.says.withLock { $0.originals[file.id] = (mime ?? word, data) }
        return Campus.hash(of: data)
    }

    private func file(_ title: String) -> PenFile {
        let file = PenFile(id: UUID(), course: Campus.statistics, title: title, kind: .document, lesson: nil, pages: nil, addedAt: Date(timeIntervalSince1970: 1_798_000_000))
        iPad.campus.says.withLock { $0.files[Campus.statistics, default: []].append(file) }
        return file
    }

    private func open(_ file: PenFile) async -> UUID? { await iPad.desk.open(file.id, title: file.title, of: file.course) }
    private func openLesson() async throws -> UUID? { await iPad.desk.open(try #require(iPad.today.first), blank: PageStyle(paper: .grid)) }
    private func isGone(_ url: URL) -> Bool { !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

    // MARK: As any other file

    /// Brought ahead as it is, and made into pages only when the student asks: nothing heavy runs by itself.
    @Test func aLessonOpensOnThePagesMadeOfItsFile() async throws {
        let hash = has(deck)
        try await iPad.connect()
        #expect(kept == ["\(hash).docx"] && iPad.maker.asked.isEmpty && iPad.desk.failed.isEmpty)
        iPad.campus.says.withLock { $0.instead = .noNetwork }
        let opened = try #require(try await openLesson())
        let pages = await iPad.pages(opened)
        #expect(pages.count == 2 && pages.allSatisfy { $0.background?.source == "\(hash).pdf" })
        #expect(iPad.store.notebook(opened)?.title == "הרצאה 6, רווחי סמך לתוחלת" && iPad.store.notebook(opened)?.subject == iPad.subject(Campus.statistics)?.id)
        #expect(kept == ["\(hash).pdf"] && iPad.maker.made.allSatisfy(isGone))
        #expect(try await openLesson() == opened && iPad.maker.asked == ["\(hash).docx"])
    }

    /// Pages made twice of one file are not the same bytes. It is known by what they were made of.
    @Test func theSameFileIsTheSameNotebookAlways() async throws {
        let one = file("סיכום הרצאה 6"), hash = has(one, as: "text/markdown", "# סיכום")
        try await iPad.connect()
        let opened = try #require(await open(one))
        #expect(await iPad.pages(opened).count == 2)
        #expect(await open(one) == opened)
        iPad.relaunch()
        await iPad.front()
        #expect(await open(one) == opened)
        // Also once the file itself is no longer kept, and under another id.
        iPad.desk.cache?.clean(keeping: [], before: .distantFuture)
        #expect(await open(one) == opened)
        let again = file("סיכום הרצאה 6, שוב")
        has(again, as: "text/markdown", "# סיכום")
        #expect(await open(again) == opened)
        #expect(iPad.store.notebooks.count == 1 && iPad.maker.asked.allSatisfy { $0 == "\(hash).md" })
    }

    /// The other half: with the notebook thrown away the pages are here, and are not made again.
    @Test func thePagesAreMadeOnce() async throws {
        let one = file("סיכום")
        has(one)
        try await iPad.connect()
        let first = try #require(await open(one))
        _ = await iPad.pages(first)
        iPad.store.trashNotebook(first)
        let second = try #require(await open(one))
        #expect(second != first && iPad.maker.asked.count == 1 && downloads == 1)
        #expect(await iPad.pages(second).count == 2)
    }

    @Test func itIsAddedToANotebookThatIsAlreadyThereOnce() async throws {
        try await iPad.connect()
        let opened = try #require(try await openLesson())
        #expect(await iPad.pages(opened).count == 1)
        let hash = has(deck)
        iPad.wait(minutes: 11)
        await iPad.front()
        let lesson = try #require(iPad.today.first)
        let late = try #require(iPad.desk.late(lesson))
        await iPad.desk.add(late, to: opened)
        let pages = await iPad.pages(opened)
        #expect(pages.count == 3 && pages.dropFirst().allSatisfy { $0.background?.source == "\(hash).pdf" } && pages[0].background == nil)
        await iPad.desk.add(late, to: opened)
        #expect(await iPad.pages(opened).count == 3)
        #expect(iPad.desk.late(lesson) == nil)
    }

    /// The student began to record: that does not wait for pages to be made.
    @Test func aLessonThatCannotWaitOpensBlankAndIsOfferedTheFile() async throws {
        has(deck)
        try await iPad.connect()
        let lesson = try #require(iPad.today.first)
        let opened = await iPad.desk.open(lesson, blank: PageStyle(paper: .grid), waits: false)
        #expect(await iPad.pages(opened).first?.background == nil && iPad.maker.asked.isEmpty)
        #expect(iPad.desk.late(lesson)?.id == deck.id)
    }

    /// A platform that made a PDF of it by now: that one is opened.
    @Test func aPDFComesBeforeAnOriginal() async throws {
        has(deck)
        let pdf = try testPDF(3)
        iPad.campus.says.withLock { $0.pdfs[deck.id] = pdf }
        try await iPad.connect()
        #expect(await iPad.pages(try await openLesson()).count == 3)
        #expect(iPad.maker.asked.isEmpty && downloads == 0)
    }

    // MARK: What does not work

    @Test func withNoNetworkItSaysSoAndTheNextTapTriesAgain() async throws {
        let one = file("סיכום")
        has(one)
        try await iPad.connect()
        iPad.campus.says.withLock { $0.instead = .noNetwork }
        #expect(await open(one) == nil)
        #expect(iPad.desk.failed[one.id] == .offline && iPad.desk.reasons.isEmpty && iPad.desk.bare[one.id] == nil)
        iPad.campus.says.withLock { $0.instead = nil }
        #expect(await open(one) != nil && iPad.desk.failed.isEmpty)
    }

    /// Cut in the middle, or other bytes than were promised: no pages are made of it.
    @Test func aDownloadThatIsNotWholeIsNotKept() async throws {
        let one = file("סיכום")
        has(one)
        try await iPad.connect()
        let before = kept
        for answer in [StubPlatform.Answer.status(200, Data("half".utf8)), .noNetwork] {
            iPad.campus.says.withLock { $0.insteadOfOriginal = answer }
            #expect(await open(one) == nil && iPad.desk.failed[one.id] != nil)
        }
        #expect(kept == before && iPad.maker.asked.isEmpty && iPad.store.notebooks.isEmpty)
        iPad.campus.says.withLock { $0.insteadOfOriginal = nil }
        #expect(await open(one) != nil)
    }

    private nonisolated struct Shut: LocalizedError { var errorDescription: String? { "הקובץ נעול בסיסמה." } }
    private nonisolated struct Silent: Error {}

    @Test func aFileThatDoesNotOpenSaysWhyAndLeavesNothing() async throws {
        let one = file("סיכום")
        has(one)
        try await iPad.connect()
        let general = "הקובץ לא נפתח. אפשר לפתוח אותו ב-Seder במחשב."
        let said: [(any Error, String)] = [
            (Shut(), "הקובץ נעול בסיסמה."), (ImportError.unreadable, general), (Silent(), general),
            (MarkdownFile.Failure.tooLong, "הקובץ ארוך מדי לאייפד. אפשר לפתוח אותו ב-Seder במחשב."),
            (CocoaError(.fileWriteOutOfSpace), NotebookStore.noSpace), (ImportError.noSpace, NotebookStore.noSpace),
        ]
        for (error, line) in said {
            iPad.maker.fails = error
            #expect(await open(one) == nil)
            #expect(iPad.desk.failed[one.id] == .unreadable && iPad.desk.reasons[one.id] == line)
            #expect(iPad.desk.coming.isEmpty && iPad.desk.bare[one.id] == nil)
        }
        #expect(iPad.store.notebooks.isEmpty && !kept.contains { $0.hasSuffix(".pdf") })
        // It is downloaded once, and by the next tap there may be a PDF of it.
        #expect(downloads == 1)
        let pdf = try testPDF(3)
        iPad.campus.says.withLock { $0.pdfs[one.id] = pdf }
        #expect(await iPad.pages(await open(one)).count == 3)
        #expect(iPad.desk.reasons.isEmpty && iPad.desk.failed.isEmpty)
    }

    /// Bytes that are no PDF, and a PDF with no page in it.
    @Test(arguments: ["no pdf", "%PDF-1.4\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n2 0 obj << /Type /Pages /Kids [] /Count 0 >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF"])
    func pagesThatAreNoPDFAreNotKept(_ bytes: String) async throws {
        let one = file("סיכום")
        has(one)
        try await iPad.connect()
        iPad.maker.bytes = Data(bytes.utf8)
        #expect(await open(one) == nil && iPad.desk.reasons[one.id] != nil && iPad.store.notebooks.isEmpty)
        #expect(!kept.contains { $0.hasSuffix(".pdf") } && iPad.maker.made.count == 1 && iPad.maker.made.allSatisfy(isGone))
    }

    @Test func aKindThatIsNotKnownHereIsNotDownloaded() async throws {
        let one = file("ציונים")
        has(one, as: "application/vnd.ms-excel")
        try await iPad.connect()
        #expect(await open(one) == nil && iPad.desk.bare[one.id] != nil && iPad.desk.failed.isEmpty && downloads == 0)
        #expect(!iPad.desk.gone.contains(one.id))
        // It has something to open now, and what was said of it is no longer true.
        has(one)
        #expect(await open(one) != nil && iPad.desk.bare[one.id] == nil)
    }

    @Test func aFileThatWasDeletedIsNotSaidToHaveNoPages() async throws {
        let one = file("סיכום")
        try await iPad.connect()
        await iPad.desk.askFiles(of: Campus.statistics)
        iPad.campus.says.withLock { $0.files = [:] }
        #expect(await open(one) == nil && iPad.desk.gone == [one.id] && iPad.desk.failed.isEmpty)
        #expect(iPad.desk.files(of: Campus.statistics) == [one], "its row stays, to say why")
        // It came back.
        has(one)
        iPad.campus.says.withLock { $0.files[Campus.statistics] = [one] }
        #expect(await open(one) != nil && iPad.desk.gone.isEmpty)
    }

    // MARK: In the middle

    /// The pages are still being made: a second tap makes no second notebook of the file.
    @Test func aSecondTapWhileThePagesAreBeingMadeWaitsForThem() async throws {
        let one = file("סיכום")
        has(one)
        try await iPad.connect()
        var second: UUID?? = nil
        iPad.maker.meanwhile = { [iPad] in second = await iPad.desk.open(one.id, title: one.title, of: one.course) }
        let opened = await open(one)
        #expect(opened != nil && second == .some(nil) && iPad.maker.asked.count == 1 && iPad.store.notebooks.count == 1)
    }

    /// It came long ago, and the app comes to the front while its pages are being made.
    @Test func anOriginalInUseIsNotCleanedAway() async throws {
        let one = file("סיכום")
        let hash = has(one)
        try await iPad.connect()
        let long = Date(timeIntervalSince1970: 0)
        let other = try #require(iPad.desk.cache).folder.appending(path: "\(String(repeating: "0", count: 64)).pdf")
        var isThere = false
        iPad.maker.meanwhile = { [iPad] in
            guard let original = iPad.desk.cache?.original(hash) else { return }
            try? Data().write(to: other)
            for file in [original, other] { try? FileManager.default.setAttributes([.modificationDate: long], ofItemAtPath: file.path(percentEncoded: false)) }
            await iPad.front(anyway: true)
            isThere = iPad.desk.cache?.original(hash) != nil
        }
        #expect(await open(one) != nil && isThere)
        #expect(isGone(other), "the others were cleaned")
    }

    @Test func signingOutInTheMiddleMakesNoNotebook() async throws {
        let one = file("סיכום")
        has(one)
        try await iPad.connect()
        iPad.maker.meanwhile = { [iPad] in await iPad.desk.disconnect() }
        #expect(await open(one) == nil)
        #expect(iPad.store.notebooks.isEmpty && iPad.desk.failed.isEmpty && iPad.desk.reasons.isEmpty)
        #expect(iPad.maker.made.allSatisfy(isGone) && !files(under: iPad.library).contains { $0.hasSuffix(".pdf") || $0.hasSuffix(".docx") })
    }
}
