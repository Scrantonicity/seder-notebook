import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// Everything as files for other apps: where each goes, and what is there when it does not end well.
@MainActor
struct TakeOutTests {
    private let place = tempDirectory()
    private let store = NotebookStore(directory: tempDirectory())
    private let defaults = UserDefaults(suiteName: "take-out-\(UUID().uuidString)")!

    init() throws { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }

    /// With files that are made up: a PDF is its notebook's title, a recording says how many sounds it has.
    private func takeOut() -> TakeOut {
        let out = TakeOut(store: store, defaults: defaults)
        out.pdf = { notebook, _ in .init(file: try Self.file(notebook.title)) }
        out.sound = { clips, _, to in
            try Data("\(clips.count)".utf8).write(to: to)
            return true
        }
        return out
    }

    private static func file(_ text: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "made-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "a.pdf")
        try Data(text.utf8).write(to: file)
        return file
    }

    @discardableResult private func notebook(_ title: String, in subject: UUID? = nil) -> UUID {
        let made = store.create(title: title, paper: .lined)
        if let subject { store.setSubject(subject, notebooks: [made.id]) }
        return made.id
    }

    private func record(_ titles: [String], in notebook: UUID) throws {
        let audio = store.audioFolder(notebook)
        try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
        var book = RecordingBook()
        for title in titles {
            let sound = UUID()
            book.sounds.append(.init(id: sound, file: "\(sound.uuidString).aac", seconds: 5))
            book.recordings.append(.init(title: title, made: .now, clips: [.init(sound: sound, from: 0, to: 5)]))
            try Data("sound".utf8).write(to: audio.appending(path: "\(sound.uuidString).aac"))
        }
        try JSONEncoder().encode(book).write(to: audio.appending(path: "recordings.json"))
    }

    private func run(_ out: TakeOut, locked: Int = 0) async throws -> TakeOut.Outcome {
        out.start(store.liveNotebooks, locked: locked, to: place)
        await out.finish()
        #expect(out.progress == nil)
        return try #require(out.outcome)
    }

    /// Every file under the folder that was picked, the hidden ones too, by its path in it.
    private func files() -> [String] {
        let all = FileManager.default.enumerator(atPath: place.path(percentEncoded: false))?.allObjects as? [String] ?? []
        return all.filter { !isFolder($0) }.map(\.precomposedStringWithCanonicalMapping).sorted()
    }

    private func isFolder(_ path: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: place.appending(path: path).path(percentEncoded: false))[.type] as? FileAttributeType) == .typeDirectory
    }

    private func names() -> [String] { TakeOutPlan(store.liveNotebooks, chain: store.chain(to:)).items.map(\.name) }

    // MARK: Where each goes

    @Test func aFolderForEachSubjectAPDFForEachNotebookAndItsRecordingsBesideIt() async throws {
        let algebra = store.createSubject(name: "אלגברה").id
        let drills = store.createSubject(name: "תרגולים", in: algebra).id
        _ = store.createSubject(name: "ריק")
        let lecture = notebook("הרצאה 1", in: algebra), drill = notebook("תרגול 1", in: drills)
        notebook("בלי נושא")
        let gone = notebook("נזרקה")
        store.trashNotebook(gone)
        try record(["ההרצאה"], in: lecture)
        try record(["חלק א", "חלק ב", "חלק א"], in: drill)

        let plan = TakeOutPlan(store.liveNotebooks, chain: store.chain(to:))
        #expect(plan.subjects == 2) // a subject with nothing in it gets no folder
        let end = try await run(takeOut())
        #expect(end == .init(end: .whole, folder: TakeOut.folderName(), saved: 3, of: 3))
        let root = TakeOut.folderName()
        #expect(files() == ["\(root)/אלגברה/הרצאה 1.m4a", "\(root)/אלגברה/הרצאה 1.pdf",
                            "\(root)/אלגברה/תרגולים/תרגול 1 - חלק א 2.m4a", "\(root)/אלגברה/תרגולים/תרגול 1 - חלק א.m4a",
                            "\(root)/אלגברה/תרגולים/תרגול 1 - חלק ב.m4a", "\(root)/אלגברה/תרגולים/תרגול 1.pdf",
                            "\(root)/בלי נושא.pdf"].sorted())
    }

    /// The same with a file to write in beside each PDF, which is its notebook's title too.
    private func takeOutToEdit() -> TakeOut {
        let out = takeOut()
        out.notebookFile = { try Self.file($0.title) }
        return out
    }

    @Test func aFileToWriteInLiesBesideEachPDF() async throws {
        let algebra = store.createSubject(name: "אלגברה").id
        try record(["ההרצאה"], in: notebook("הרצאה 1", in: algebra))
        for title in ["סיכום", "סיכום"] { notebook(title) }
        let end = try await run(takeOutToEdit()), root = TakeOut.folderName()
        #expect(end == .init(end: .whole, folder: root, saved: 3, of: 3))
        let names = ["אלגברה/הרצאה 1", "סיכום", "סיכום 2"].map { "\(root)/\($0)" }
        #expect(files() == (names.flatMap { ["\($0).pdf", "\($0).sedernotebook"] } + ["\(root)/אלגברה/הרצאה 1.m4a"]).sorted())
    }

    @Test func withoutTheFilesToWriteInOnlyThePDFsGoOut() async throws {
        notebook("הרצאה 1")
        let out = takeOutToEdit()
        out.start(store.liveNotebooks, editable: false, to: place)
        await out.finish()
        #expect(out.outcome == .init(end: .whole, folder: TakeOut.folderName(), saved: 1, of: 1))
        #expect(files() == ["\(TakeOut.folderName())/הרצאה 1.pdf"])
    }

    @Test func theFolderHasItsDay() throws {
        let day = try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 30)))
        #expect(TakeOut.folderName(day) == "המחברות שלי 30.12.2026")
    }

    @Test func aTitleIsANameOnEveryDisk() {
        func name(_ title: String) -> String { TakeOutPlan.name(title, else: "מחברת") }
        #expect(name("הרצאה 3/4: מבוא ל־SQL") == "הרצאה 3-4 מבוא ל־SQL")
        #expect(name("Q&A: what\\why? <1>") == "Q&A what-why 1")
        #expect(name("...הערות") == "הערות") // a dot first would hide it
        #expect(name("סוף.") == "סוף")
        #expect(name("שורה\nשנייה") == "שורה שנייה")
        for nothing in ["", "  ", "...", "??"] { #expect(name(nothing) == "מחברת") }
        // 255 bytes is the most a name may take, with a number, a recording's title and the ending after it.
        for letter in ["א", "a", "👩‍👩‍👧"] {
            #expect(name(String(repeating: letter, count: 200)).utf8.count <= 160)
            #expect(!name(String(repeating: letter, count: 200)).isEmpty)
        }
    }

    @Test func twoOfOneNameAreBothThere() async throws {
        let first = store.createSubject(name: "Stats").id, second = store.createSubject(name: "stats").id
        for title in ["Lecture", "lecture", "Lecture 2", "Lecture"] { notebook(title, in: first) }
        notebook("Lecture", in: second)
        #expect(names() == ["Lecture", "lecture 2", "Lecture 2 2", "Lecture 3", "Lecture"])
        let end = try await run(takeOut())
        #expect(end.saved == 5)
        #expect(files().count == 5)
        #expect(files().filter { $0.contains("/stats 2/") }.count == 1)
    }

    @Test func aLongTitleWithALongRecordingIsSaved() async throws {
        let long = String(repeating: "הרצאה ", count: 34)
        try record([long, long], in: notebook(long))
        notebook(long)
        let end = try await run(takeOut())
        #expect(end.notes == [] && end.saved == 2)
        #expect(files().count == 4)
    }

    @Test func aSecondTimeTheSameDayGetsAFolderOfItsOwn() async throws {
        notebook("הרצאה 1")
        let first = try await run(takeOut())
        let there = place.appending(path: "\(TakeOut.folderName())/הרצאה 1.pdf")
        try Data("mine".utf8).write(to: there) // changed in another app since
        let second = try await run(takeOut())
        #expect(first.folder == TakeOut.folderName() && second.folder == "\(TakeOut.folderName()) 2")
        #expect(try Data(contentsOf: there) == Data("mine".utf8))
        #expect(files().count == 2)
    }

    @Test func nothingIsWrittenOverWhatIsThere() async throws {
        let made = try Self.file("new"), there = place.appending(path: "a.pdf")
        try Data("old".utf8).write(to: there)
        await #expect(throws: (any Error).self) { try await Copier.shared.add(made, at: ["a.pdf"], in: place) }
        #expect(try Data(contentsOf: there) == Data("old".utf8))
        #expect(files() == ["a.pdf"])
    }

    // MARK: When it does not go well

    @Test func aStopInTheMiddleLeavesWholeFilesAndSaysHowFar() async throws {
        for i in 1...4 { notebook("הרצאה \(i)") }
        let out = takeOut()
        out.pdf = { [unowned out] notebook, _ in
            if notebook.title == "הרצאה 3" { out.stop() }
            try Task.checkCancellation()
            return .init(file: try Self.file(notebook.title))
        }
        let end = try await run(out)
        #expect(end == .init(end: .stopped, folder: TakeOut.folderName(), saved: 2, of: 4))
        #expect(files() == [1, 2].map { "\(TakeOut.folderName())/הרצאה \($0).pdf" })
        #expect(end.text.contains("נשמרו 2 מתוך 4"))
    }

    @Test func stoppedBeforeTheFirstThereIsNoFolder() async throws {
        notebook("הרצאה 1")
        let out = takeOut()
        out.pdf = { [unowned out] _, _ in
            out.stop()
            throw CancellationError()
        }
        let end = try await run(out)
        #expect(end.folder == nil && end.saved == 0 && end.end == .stopped)
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.path(percentEncoded: false)).isEmpty)
    }

    @Test func oneThatDoesNotReadIsNamedAndTheRestGoOut() async throws {
        for title in ["טובה", "חסרה", "שבורה", "ריקה"] { notebook(title) }
        let out = takeOut()
        out.pdf = { notebook, _ in
            switch notebook.title {
            case "שבורה": throw CocoaError(.fileReadCorruptFile)
            case "ריקה": nil
            default: .init(file: try Self.file(notebook.title), unread: notebook.title == "חסרה" ? [3, 7] : [])
            }
        }
        let end = try await run(out, locked: 2)
        #expect(end.end == .whole && end.saved == 2 && end.of == 4)
        #expect(files().count == 2)
        #expect(end.title == "נשמרו 2 מתוך 4 מחברות")
        #expect(end.left.count == 4)
        #expect(end.left[0].contains("2 מחברות נעולות"))
        for (title, line) in zip(["חסרה", "שבורה", "ריקה"], end.left.dropFirst()) { #expect(line.contains(title)) }
        #expect(end.left[1].contains("3, 7"))
    }

    @Test func aRecordingThatDoesNotReadIsNamedAndTheOthersGoOut() async throws {
        try record(["טובה", "שבורה", "חלקית"], in: notebook("הרצאה 1"))
        let other = notebook("הרצאה 2")
        try record([], in: other)
        try Data("no list".utf8).write(to: store.audioFolder(other).appending(path: "recordings.json"))
        let out = takeOut()
        var turn = 0
        out.sound = { _, _, to in
            turn += 1
            if turn == 2 { throw CocoaError(.fileReadCorruptFile) }
            try Data("sound".utf8).write(to: to)
            return turn != 3
        }
        let end = try await run(out)
        #expect(end.saved == 2 && files().count == 4)
        #expect(end.notes.count == 3)
        #expect(end.notes[0].contains("שבורה") && end.notes[1].contains("חלקית") && end.notes[2].contains("הרצאה 2"))
    }

    /// Each of the two files goes out also when the other cannot be made, and the student is told which is not there.
    @Test func oneOfTheTwoFilesThatFailsKeepsNotTheOther() async throws {
        for title in ["בלי PDF", "בלי עריכה", "בלי כלום", "ריקה", "טובה"] { notebook(title) }
        let out = takeOutToEdit()
        out.pdf = { notebook, _ in
            if ["בלי PDF", "בלי כלום"].contains(notebook.title) { throw CocoaError(.fileReadCorruptFile) }
            return notebook.title == "ריקה" ? nil : .init(file: try Self.file(notebook.title))
        }
        out.notebookFile = { notebook in
            if ["בלי עריכה", "בלי כלום"].contains(notebook.title) { throw CocoaError(.fileReadUnknown) }
            return try Self.file(notebook.title)
        }
        let end = try await run(out)
        #expect(end.end == .whole && end.saved == 2 && end.of == 5)
        #expect(files() == ["בלי PDF.sedernotebook", "בלי עריכה.pdf", "טובה.pdf", "טובה.sedernotebook"].map { "\(TakeOut.folderName())/\($0)" }.sorted())
        #expect(end.notes == ["ה־PDF של „בלי PDF” לא נשמר. הקובץ לעריכה שלה נשמר.", "הקובץ לעריכה של „בלי עריכה” לא נשמר.",
                              "המחברת „בלי כלום” לא נשמרה.", "אין עמודים במחברת „ריקה”, ולכן אין לה קובץ."])
    }

    @Test func noRoomForTheFileToWriteInEndsItAndIsSaid() async throws {
        for i in 1...2 { notebook("הרצאה \(i)") }
        let out = takeOutToEdit(), add = out.add
        var made: [URL] = []
        out.notebookFile = { notebook in
            made.append(try Self.file(notebook.title))
            return made.last
        }
        out.add = { file, path, root in
            if path[0].hasSuffix(NotebookFile.ending) { throw CocoaError(.fileWriteOutOfSpace) }
            try await add(file, path, root)
        }
        let end = try await run(out)
        #expect(end == .init(end: .noRoomThere, folder: TakeOut.folderName(), saved: 0, of: 2, notes: ["הקובץ לעריכה של „הרצאה 1” לא נשמר."]))
        #expect(files() == ["\(TakeOut.folderName())/הרצאה 1.pdf"])
        // Nothing of it stays on the iPad.
        #expect(made.count == 1 && !FileManager.default.fileExists(atPath: made[0].path(percentEncoded: false)))
    }

    @Test func noRoomLeftEndsItAndIsSaid() async throws {
        for i in 1...3 { notebook("הרצאה \(i)") }
        let out = takeOut()
        out.pdf = { notebook, _ in
            if notebook.title == "הרצאה 2" { throw CocoaError(.fileWriteOutOfSpace) }
            return .init(file: try Self.file(notebook.title))
        }
        let end = try await run(out)
        #expect(end.end == .noRoomHere && end.saved == 1 && files().count == 1)
    }

    @Test func noRoomInTheFolderEndsItAndIsSaid() async throws {
        for i in 1...3 { notebook("הרצאה \(i)") }
        let out = takeOut(), add = out.add
        var asked: [String] = []
        out.add = { made, path, root in
            asked.append(path[0])
            if asked.count == 2 { throw CocoaError(.fileWriteOutOfSpace) }
            try await add(made, path, root)
        }
        let end = try await run(out)
        #expect(end == .init(end: .noRoomThere, folder: TakeOut.folderName(), saved: 1, of: 3))
        #expect(asked == ["הרצאה 1.pdf", "הרצאה 2.pdf"])
        #expect(files() == ["\(TakeOut.folderName())/הרצאה 1.pdf"])
        #expect(out.brief == "לא הושלם")
    }

    @Test func aFolderThatMayNotBeWrittenInEndsIt() async throws {
        for i in 1...3 { notebook("הרצאה \(i)") }
        let root = place.appending(path: TakeOut.folderName()).path(percentEncoded: false), fm = FileManager.default
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root) }
        let out = takeOut()
        out.pdf = { notebook, _ in
            if notebook.title == "הרצאה 2" { try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root) }
            return .init(file: try Self.file(notebook.title))
        }
        let end = try await run(out)
        #expect(end == .init(end: .refused, folder: TakeOut.folderName(), saved: 1, of: 3))
        #expect(files() == ["\(TakeOut.folderName())/הרצאה 1.pdf"])
    }

    @Test func aPlaceThatMayNotBeWrittenInGetsNothing() async throws {
        notebook("הרצאה 1")
        let path = place.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }
        let end = try await run(takeOut())
        #expect(end == .init(end: .refused, of: 1))
    }

    @Test func oneFileThatIsRefusedIsNamedAndTheRestGoOut() async throws {
        for i in 1...3 { notebook("הרצאה \(i)") }
        try record(["חלק א", "חלק ב"], in: try #require(store.liveNotebooks.first { $0.title == "הרצאה 3" }).id)
        let out = takeOut(), add = out.add
        var briefs: [String?] = []
        out.add = { made, path, root in
            briefs.append(out.brief)
            if ["הרצאה 2.pdf", "הרצאה 3 - חלק א.m4a"].contains(path[0]) { throw CocoaError(.fileWriteFileExists) }
            try await add(made, path, root)
        }
        let end = try await run(out)
        #expect(end.end == .whole && end.saved == 2 && end.of == 3)
        #expect(end.notes == ["המחברת „הרצאה 2” לא נשמרה.", "„חלק א” של „הרצאה 3” לא נשמרה."])
        #expect(files() == ["הרצאה 1.pdf", "הרצאה 3 - חלק ב.m4a", "הרצאה 3.pdf"].map { "\(TakeOut.folderName())/\($0)" }.sorted())
        // One that failed is not counted with those that are there, not on the way and not at the end.
        #expect(briefs.prefix(3) == ["0 מתוך 3", "1 מתוך 3", "1 מתוך 3"])
        #expect(out.brief == "לא הכול נשמר")
    }

    @Test func theSettingsSaySavedOnlyWhenNothingStayedOut() async throws {
        notebook("הרצאה 1")
        let out = takeOut()
        #expect(out.brief == nil)
        _ = try await run(out)
        #expect(out.brief == "נשמר")
        _ = try await run(out, locked: 1)
        #expect(out.brief == "לא הכול נשמר")
    }

    // MARK: What is still on its way

    @Test func pagesThatStillComeInAreWaitedFor() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        try testPDF(40).write(to: file)
        let id = try store.importPDF(at: file, options: ImportOptions(title: "מצגת", margin: .side, blankAfterEach: false)).notebookID
        #expect(store.notebook(id).map { $0.pageCount < 40 } == true)
        let out = takeOut()
        var pages: [Int] = []
        out.pdf = { notebook, _ in
            pages.append(notebook.pageCount)
            return .init(file: try Self.file(notebook.title))
        }
        let end = try await run(out)
        #expect(pages == [40])
        #expect(end.saved == 1 && end.notes == [])
    }

    @Test func pagesThatDidNotComeInAreSaidToBeMissing() async throws {
        let cut = notebook("מצגת")
        notebook("הרצאה 1")
        try FileManager.default.createDirectory(at: store.folder(cut), withIntermediateDirectories: true)
        try PDFImportJob.Marker(source: "a.pdf", options: ImportOptions(title: "מצגת", margin: .side, blankAfterEach: false), nextIndex: 2, before: nil).write(to: store.importMarker(cut))
        let out = takeOut(), end = try await run(out)
        #expect(end.saved == 2 && end.notes == ["חלק מהעמודים של „מצגת” עוד לא נכנסו לאפליקציה, והם חסרים בקובץ."])
        #expect(out.brief == "לא הכול נשמר")
    }

    /// An open notebook gives what it has not saved yet before its file is made.
    @Test func theLastStrokesAreThereBeforeEachIsMade() async throws {
        for i in 1...2 { notebook("הרצאה \(i)") }
        let out = takeOut()
        var turns: [String] = []
        out.settle = { turns.append("settle") }
        out.pdf = { notebook, _ in
            turns.append(notebook.title)
            return .init(file: try Self.file(notebook.title))
        }
        _ = try await run(out)
        #expect(turns == ["settle", "הרצאה 1", "settle", "הרצאה 2"])
    }

    @Test func aFolderThatWentIsNotMadeAgain() async throws {
        for i in 1...3 { notebook("הרצאה \(i)") }
        let out = takeOut(), root = place.appending(path: TakeOut.folderName())
        out.pdf = { notebook, _ in
            if notebook.title == "הרצאה 2" { try FileManager.default.removeItem(at: root) }
            return .init(file: try Self.file(notebook.title))
        }
        let end = try await run(out)
        #expect(end.end == .noFolder)
        #expect(files().isEmpty)
    }

    @Test func whatIsMadeOnTheIPadIsClearedAfterEach() async throws {
        for i in 1...3 { notebook("הרצאה \(i)") }
        let out = takeOut()
        var made: [URL] = []
        out.pdf = { notebook, _ in
            #expect(made.allSatisfy { !FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) })
            made.append(try Self.file(notebook.title))
            return .init(file: made.last!)
        }
        _ = try await run(out)
        #expect(made.count == 3)
        #expect(made.allSatisfy { !FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) })
    }

    @Test func anAppThatWasClosedInTheMiddleSaysSoTheNextTime() async throws {
        for i in 1...2 { notebook("הרצאה \(i)") }
        let out = takeOut()
        var midway: TakeOut.Outcome?
        out.pdf = { [store, defaults] notebook, _ in
            // As the app finds it when it opens again.
            if notebook.title == "הרצאה 2" { midway = TakeOut(store: store, defaults: defaults).outcome }
            return .init(file: try Self.file(notebook.title))
        }
        _ = try await run(out)
        #expect(midway == .init(end: .cut, folder: TakeOut.folderName(), saved: 1, of: 2))
        #expect(TakeOut(store: store, defaults: defaults).outcome == nil) // and not after it ended
    }
}

#if canImport(UIKit)
import PDFKit

/// The same with the files the app really makes.
@MainActor
struct TakeOutFilesTests {
    @Test func thePDFsOpenAndADamagedPageIsNamed() async throws {
        let store = NotebookStore(directory: tempDirectory()), place = tempDirectory()
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let whole = store.create(title: "הרצאה 1", paper: .lined), hurt = store.create(title: "הרצאה 2", paper: .lined)
        let sideways = try #require(store.addPage(to: whole.id, size: (.a4, true)))
        for page in [whole.pages[0].id, sideways] { store.save(testInk(), notebook: whole.id, page: page) }
        store.save([PageElement(frame: CGRect(x: 100, y: 500, width: 400, height: 40), kind: .text(TextBody(string: "Central limit theorem")))],
                   notebook: whole.id, page: whole.pages[0].id)
        store.save(testInk(), notebook: hurt.id, page: hurt.pages[0].id)
        try Data(repeating: 7, count: 4000).write(to: store.files(notebook: hurt.id, page: hurt.pages[0].id).url(.ink))

        let out = TakeOut(store: store, defaults: UserDefaults(suiteName: "take-out-\(UUID().uuidString)")!)
        out.pdf = { try await KeepsCopy.pdf(of: $0, in: store, wrote: $1) }
        out.start(store.liveNotebooks, to: place)
        await out.finish()
        let end = try #require(out.outcome), root = place.appending(path: try #require(end.folder))
        #expect(end.end == .whole && end.saved == 2)
        #expect(end.notes.count == 1 && end.notes[0].contains("הרצאה 2") && end.notes[0].contains("עמוד 1"))
        let made = try #require(PDFDocument(url: root.appending(path: "הרצאה 1.pdf")))
        #expect(made.pageCount == 2 && PDFDocument(url: root.appending(path: "הרצאה 2.pdf"))?.pageCount == 1)
        let last = try #require(made.page(at: 1)).bounds(for: .mediaBox)
        #expect(last.width > last.height)
        if isInTheApp { #expect(made.string?.contains("Central limit theorem") == true) }
    }

    /// The file beside the PDF opens as a notebook to write in, with its ink and its recordings, and what is here stays.
    @Test func theFileBesideThePDFOpensAsANotebook() async throws {
        let store = NotebookStore(directory: tempDirectory()), other = NotebookStore(directory: tempDirectory()), place = tempDirectory()
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let sent = store.create(title: "הרצאה 3/4: מבוא", paper: .lined), page = sent.pages[0].id
        store.save(testInk(), notebook: sent.id, page: page)
        let sound = RecordingBook.Sound(id: UUID(), file: "a.m4a", seconds: 5), audio = store.audioFolder(sent.id)
        var book = RecordingBook()
        book.sounds = [sound]
        book.recordings = [.init(title: "שיעור", made: .now, clips: [.init(sound: sound.id, from: 0, to: 5)])]
        try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
        try Data("sound".utf8).write(to: audio.appending(path: "a.m4a"))
        try JSONEncoder().encode(book).write(to: audio.appending(path: "recordings.json"))

        let out = TakeOut(store: store, defaults: UserDefaults(suiteName: "take-out-\(UUID().uuidString)")!)
        out.pdf = { try await KeepsCopy.pdf(of: $0, in: store, wrote: $1) }
        out.notebookFile = { try await KeepsCopy.notebookFile(of: $0, in: store) }
        out.sound = { _, _, to in try Data("sound".utf8).write(to: to); return true }
        out.start(store.liveNotebooks, to: place)
        await out.finish()
        #expect(out.outcome?.end == .whole && out.outcome?.notes == [])

        let root = place.appending(path: TakeOut.folderName()), name = "הרצאה 3-4 מבוא"
        #expect(PDFDocument(url: root.appending(path: "\(name).pdf"))?.pageCount == 1)
        let found = try await NotebookFile.open(root.appending(path: "\(name).sedernotebook"))
        let id = try await other.take(found, with: Copier()), made = try #require(other.notebook(id))
        #expect(made.title == sent.title)
        #expect(other.drawing(notebook: id, page: made.pages[0].id).strokes.count == testInk().strokes.count)
        #expect(RecordingBook.sent(from: other.audioFolder(id))?.recordings.map(\.title) == ["שיעור"])
        #expect(store.liveNotebooks.map(\.id) == [sent.id] && store.drawing(notebook: sent.id, page: page).strokes.count == testInk().strokes.count)
    }

    @Test func aHundredNotebooksGoOut() async throws {
        let store = NotebookStore(directory: tempDirectory()), place = tempDirectory()
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        for i in 1...100 {
            let made = store.create(title: "הרצאה \(i)", paper: .lined)
            store.save(testInk(), notebook: made.id, page: made.pages[0].id)
        }
        let out = TakeOut(store: store, defaults: UserDefaults(suiteName: "take-out-\(UUID().uuidString)")!)
        out.pdf = { try await KeepsCopy.pdf(of: $0, in: store, wrote: $1) }
        let began = ContinuousClock.now
        out.start(store.liveNotebooks, to: place)
        await out.finish()
        let took = ContinuousClock.now - began
        print("take out: 100 notebooks of one page in \(took)")
        #expect(out.outcome?.saved == 100 && out.outcome?.notes == [])
        #expect(took < .seconds(60 * pace))
    }
}
#endif
