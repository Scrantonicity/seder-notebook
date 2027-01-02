import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// An assignment from its card to the student's own mark: which cards are one, the notebook of
/// each, and where it stands against the file that went out.
@MainActor struct HandInTests {
    private let iPad: StudentIPad
    /// The assignment of the saved answer: due in two days, with a file.
    private let key = "a:316eff72-1303-429c-8586-e57d9b375d69"
    private let sheet = UUID(uuidString: "3f35bbc6-6086-4eca-afd1-5f372493ae39")!
    init() throws { iPad = try StudentIPad() }

    private var calls: [String] { iPad.campus.platform.calls }
    private func due(_ key: String = "b", _ title: String = "מטלה 4", day: String = "2026-12-27", file: UUID? = nil) -> PenToday.Due {
        PenToday.Due(key: key, course: Campus.statistics, title: title, due: nil, day: day, material: file)
    }
    private func assignment(_ key: String) throws -> CourseDate { try #require(iPad.desk.dates(past: DateAhead.stays).first { $0.id == key }) }
    private func open(_ key: String) async throws -> UUID? { await iPad.desk.open(assignment: try assignment(key)) }

    /// The course has the assignment's file, and this is in it.
    private func gives(_ pdf: Data) {
        let file = PenFile(id: sheet, course: Campus.statistics, title: "תרגיל 5", kind: .assignment, lesson: nil, pages: nil, addedAt: .now)
        iPad.campus.says.withLock { ($0.files[Campus.statistics], $0.pdfs[file.id]) = ([file], pdf) }
    }

    /// A notebook of one written page that answers an assignment, on a clock of its own.
    private func solved(_ now: @escaping () -> Date = Date.init) throws -> (store: NotebookStore, id: UUID, page: UUID) {
        let store = NotebookStore(directory: tempDirectory(), now: now)
        let notebook = store.create(title: "מטלה 4"), page = notebook.pages[0].id
        store.save(testInk(), notebook: notebook.id, page: page)
        store.setHandIn(HandIn(key: "b"), in: notebook.id)
        return (store, notebook.id, page)
    }
    private func send(_ id: UUID, _ store: NotebookStore, name: String? = nil) { store.wentOut(id, pages: store.notebook(id)?.stamps ?? [], name: name) }
    private func state(_ id: UUID, _ store: NotebookStore) -> HandIn.State? { store.notebook(id)?.handInState }

    // MARK: Opening

    @Test func aCardOpensANotebookOfItsOwnInItsCourseWithNoWritingRoom() async throws {
        let pdf = try testPDF(3)
        gives(pdf)
        // What the last import was given says nothing of an assignment.
        iPad.settings.set(Margin.right.rawValue, forKey: "import.room")
        try await iPad.connect()
        let opened = try #require(await open(key)), pages = await iPad.pages(opened)
        let notebook = try #require(iPad.store.notebook(opened))
        #expect(pages.count == 3 && notebook.title == "תרגיל 5" && notebook.subject == iPad.subject(Campus.statistics)?.id && notebook.handIn?.key == key)
        #expect(pages.allSatisfy { page in page.background.map { abs($0.slideRect.width - page.size.width) < 1 } ?? false }, "a slide fills its page")
        iPad.campus.platform.forget()
        #expect(try await open(key) == opened && calls.isEmpty && iPad.store.notebooks.count == 1)
    }

    @Test func squaredPaperWaitsAfterThePagesAndMoreComesAsItIsWrittenOn() async throws {
        let pdf = try testPDF(2)
        gives(pdf)
        try await iPad.connect()
        let id = try #require(await open(key)), store = iPad.store
        _ = await iPad.pages(id)
        store.addWaitingPage(to: id)
        let first = try #require(store.notebook(id)?.livePages.last)
        #expect(store.notebook(id)?.livePages.count == 3 && first.isWaiting && first.background == nil && first.paper == .grid)
        store.save(testInk(), notebook: id, page: first.id)
        store.addWaitingPage(to: id)
        let second = try #require(store.notebook(id)?.livePages.last)
        #expect(second.id != first.id && second.isWaiting && second.paper == .grid && store.notebook(id)?.livePages.count == 4)
    }

    @Test func twoAssignmentsWithOneFileHaveANotebookEach() async throws {
        let pdf = try testPDF(2)
        gives(pdf)
        iPad.campus.has(due: [due("b", "מטלה 4", file: sheet), due("c", "מטלה 5", file: sheet)])
        try await iPad.connect()
        let (four, five) = (try #require(await open("b")), try #require(await open("c")))
        #expect(four != five && iPad.store.notebook(four)?.title == "מטלה 4" && iPad.store.notebook(five)?.title == "מטלה 5")
        #expect(try await open("b") == four)
        #expect(try await open("c") == five)
    }

    @Test func aNotebookFromBeforeIsTakenOnlyWhenItIsTheFilesAlone() async throws {
        let pdf = try testPDF(2), other = try testPDF(1)
        gives(pdf)
        try await iPad.connect()
        // As the card opened it until now: by the file, and tied to nothing.
        let before = try #require(await iPad.desk.open(sheet, title: "תרגיל 5", of: Campus.statistics))
        _ = await iPad.pages(before)
        #expect(iPad.store.notebook(before)?.handIn == nil)
        #expect(try await open(key) == before && iPad.store.notebook(before)?.handIn?.key == key)

        // With the pages of another file in it, it is a notebook of more than the assignment.
        iPad.store.setHandIn(nil, in: before)
        let more = tempDirectory().appending(path: "x.pdf")
        try FileManager.default.createDirectory(at: more.deletingLastPathComponent(), withIntermediateDirectories: true)
        try other.write(to: more)
        let job = try iPad.store.importPDF(at: more, name: "x.pdf", joining: before, options: ImportOptions(title: "x", margin: .none, blankAfterEach: false))
        await job.task?.value
        #expect(try await open(key) != before && iPad.store.notebook(before)?.handIn == nil)
    }

    @Test func anAssignmentWithNoFileIsAnEmptySquaredNotebookThatStays() async throws {
        iPad.campus.has(due: [due()])
        try await iPad.connect()
        let id = try #require(await open("b")), notebook = try #require(iPad.store.notebook(id))
        #expect(notebook.title == "מטלה 4" && notebook.livePages.map(\.paper) == [.grid] && notebook.subject == iPad.subject(Campus.statistics)?.id)
        iPad.relaunch()
        #expect(iPad.store.notebook(answering: "b")?.id == id)
    }

    @Test func aFileThatDidNotComeIsSaidAndTriedAgain() async throws {
        let pdf = try testPDF(1)
        try await iPad.connect()
        gives(pdf)
        iPad.campus.says.withLock { $0.refuses = ("material", .noNetwork) }
        #expect(try await open(key) == nil && iPad.store.notebooks.isEmpty && iPad.desk.failed[sheet] != nil)
        iPad.campus.says.withLock { $0.refuses = nil }
        #expect(try await open(key) != nil)
    }

    @Test func aFileThatIsNotOnTheSiteIsSaidOnceAndThenThereIsPaper() async throws {
        try await iPad.connect()
        #expect(try await open(key) == nil && iPad.store.notebooks.isEmpty && iPad.desk.isWithoutFile(try assignment(key)))
        let id = try #require(await open(key))
        #expect(iPad.store.notebook(id)?.livePages.map(\.paper) == [.grid] && iPad.store.notebook(id)?.handIn?.key == key)
    }

    @Test func anAssignmentThatWasRenamedOrMovedKeepsItsNotebook() async throws {
        iPad.campus.has(due: [due()])
        try await iPad.connect()
        let id = try #require(await open("b"))
        #expect(iPad.store.handInName(of: try #require(iPad.store.notebook(id)), iPad.desk).hasSuffix(" - מטלה 4"))
        iPad.campus.has(due: [due("b", "מטלה 4 מתוקנת", day: "2026-12-30")])
        await iPad.front(anyway: true)
        #expect(try await open("b") == id)
        #expect(iPad.store.handInName(of: try #require(iPad.store.notebook(id)), iPad.desk).hasSuffix(" - מטלה 4 מתוקנת"))
        // And with no platform at all: by the notebook and its subject.
        let course = try #require(iPad.subject(Campus.statistics)?.name)
        #expect(iPad.store.handInName(of: try #require(iPad.store.notebook(id)), nil) == "\(course) - מטלה 4")
    }

    @Test func aNotebookInTheTrashAnswersNothing() async throws {
        iPad.campus.has(due: [due()])
        try await iPad.connect()
        let id = try #require(await open("b"))
        iPad.store.trashNotebook(id)
        #expect(iPad.store.notebook(answering: "b") == nil)
        #expect(try await open("b") != id)
    }

    // MARK: Cards

    private func ahead(_ title: String, _ id: String = UUID().uuidString, day: String = "2026-12-27", isExam: Bool = false) -> DateAhead {
        .course(CourseDate(id: id, date: OwnDate(title: title, course: "x", day: day), course: nil, file: nil, isExam: isExam, names: []))
    }

    @Test func anExamAQuizAndADateKeptByHandAreNotHandedIn() {
        #expect(ahead("מטלה 4").assignment != nil && ahead("Homework 2").assignment != nil && ahead("תרגיל חזרה למבחן").assignment != nil)
        #expect(ahead("מבחן, מועד א׳", isExam: true).assignment == nil && ahead("בוחן 2").assignment == nil && ahead("Quiz 3").assignment == nil)
        #expect(DateAhead.own(OwnDate(title: "מטלה 4", day: "2026-12-27")).assignment == nil)
    }

    @Test func theOneThatWasMarkedIsLastAndGoesWithItsDay() {
        func shown(_ days: Int, _ state: HandIn.State?) -> [String] {
            DateAhead.shown([ahead("מטלה 1", "a"), ahead("מטלה 2", "b"), ahead("מבחן", "c", isExam: true)], days: { $0.title == "מטלה 1" ? days : 5 },
                            state: { $0.id == "a" ? state : nil }).map(\.id)
        }
        #expect(shown(0, nil) == ["a", "b", "c"] && shown(0, .fresh) == ["a", "b", "c"] && shown(-1, .fresh) == ["b", "c"] && shown(-1, nil) == ["b", "c"])
        #expect(shown(1, .marked(.now)) == ["b", "c", "a"] && shown(0, .marked(.now)) == ["b", "c", "a"] && shown(-1, .marked(.now)) == ["b", "c"])
        for state in [HandIn.State.out(.now), .changed(.now)] {
            #expect(shown(0, state) == ["a", "b", "c"] && shown(-2, state) == ["a", "b", "c"] && shown(-3, state) == ["b", "c"])
        }
    }

    @Test func theOneThatWentOutIsStillKnownOfTwoDaysAfterItsDay() async throws {
        iPad.campus.has(due: [due("b", day: "2026-12-23"), due("c", day: "2026-12-22"), due("d", day: "2026-12-21"), due("e", day: "2026-12-24")])
        try await iPad.connect()
        #expect(iPad.desk.dates().map(\.id).filter { $0.count == 1 } == ["e"])
        #expect(Set(iPad.desk.dates(past: DateAhead.stays).map(\.id).filter { $0.count == 1 }) == ["b", "c", "e"])
    }

    // MARK: Against the file that went out

    @Test func whatIsWrittenAfterwardsIsSeen() throws {
        typealias Change = (String, (NotebookStore, UUID, UUID) throws -> Void)
        let changes: [Change] = [
            ("ink", { $0.save(testInk(at: 20, to: 90), notebook: $1, page: $2) }),
            ("typed text", { $0.save([PageElement(frame: CGRect(x: 1, y: 1, width: 90, height: 40), kind: .text(TextBody(string: "x")))], notebook: $1, page: $2) }),
            ("a picture", { $0.save([PageElement(frame: CGRect(x: 1, y: 1, width: 90, height: 40), kind: .picture(PictureBody(file: "a.jpg")))], notebook: $1, page: $2) }),
            ("a page more", { store, id, _ in _ = store.addPage(to: id) }),
            ("a page moved", { $0.movePages([$2], in: $1, toLiveIndex: 2) }),
            ("a page deleted", { $0.trashPages([$2], in: $1) })
        ]
        for (name, change) in changes {
            let (store, id, page) = try solved()
            let second = try #require(store.addPage(to: id))
            store.save(testInk(), notebook: id, page: second)
            send(id, store)
            guard case .out = state(id, store) else { Issue.record("\(name): it has just gone out"); continue }
            try change(store, id, page)
            #expect(state(id, store)?.isBehind == true, "\(name)")
        }
    }

    @Test func openingAndReadingChangeNothing() throws {
        let (store, id, page) = try solved()
        send(id, store)
        let was = state(id, store)
        store.addWaitingPage(to: id) // as opening it does
        store.setLastPage(page, in: id)
        store.setReadOnly(true, in: id)
        store.setBookmark(true, page: page, in: id)
        #expect(state(id, store) == was && was?.isBehind == false)
        #expect(NotebookStore(directory: store.directory).notebook(id)?.handInState?.isBehind == false)
    }

    @Test func theMarkIsOfTheFileAndIsTakenBack() throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_796_817_600))
        let (store, id, page) = try solved { clock.withLock { $0 } }
        #expect(state(id, store) == .fresh)
        send(id, store)
        let went = clock.withLock { $0 }
        #expect(state(id, store) == .out(went))
        clock.withLock { $0 += 60 }
        store.markHandedIn(true, in: id)
        #expect(state(id, store) == .marked(went + 60))
        // What is written after the mark was not in the file: that is said, and not the mark.
        store.save(testInk(at: 20, to: 90), notebook: id, page: page)
        #expect(state(id, store) == .changed(went))
        // The student says it anyway, and takes it back.
        store.markHandedIn(true, in: id)
        #expect(state(id, store) == .marked(went + 60))
        store.markHandedIn(false, in: id)
        #expect(state(id, store) == .changed(went))
        // A new file is one nothing was said of.
        store.markHandedIn(true, in: id)
        send(id, store)
        #expect(state(id, store) == .out(went + 60) && store.notebook(id)?.handIn?.out?.version == 2)
    }

    @Test func theSecondFileIsCalledSo() throws {
        let (store, id, page) = try solved()
        func version() -> Int? { store.notebook(id).flatMap { $0.handIn?.version($0.stamps) } }
        #expect(version() == 1 && HandIn.title("סטטיסטיקה א - מטלה 4", version: 1) == "סטטיסטיקה א - מטלה 4")
        send(id, store, name: "בשם אחר")
        #expect(version() == 1 && store.notebook(id)?.handIn?.name == "בשם אחר", "the same pages again are the same file")
        store.save(testInk(at: 20, to: 90), notebook: id, page: page)
        #expect(version() == 2 && HandIn.title("סטטיסטיקה א - מטלה 4", version: 2) == "סטטיסטיקה א - מטלה 4 גרסה 2")
        // What the student wrote is kept without the number the app gave it.
        #expect(HandIn.kept("123 - מטלה 4 גרסה 2", version: 2, usual: "מטלה 4") == "123 - מטלה 4")
        #expect(HandIn.kept("מטלה 4 גרסה 2", version: 2, usual: "מטלה 4") == nil && HandIn.kept("  ", version: 1, usual: "מטלה 4") == nil)
    }

    @Test func emptyPagesStayOutAndThePagesOfTheOriginalGo() async throws {
        let pdf = try testPDF(2)
        gives(pdf)
        try await iPad.connect()
        let id = try #require(await open(key)), store = iPad.store, original = await iPad.pages(id).map(\.id)
        let middle = try #require(store.addPage(to: id, after: original[0])), solved = try #require(store.addPage(to: id))
        store.save(testInk(), notebook: id, page: solved)
        store.addWaitingPage(to: id)
        let notebook = try #require(store.notebook(id))
        #expect(notebook.livePages.count == 5 && notebook.livePages[1].id == middle)
        #expect(store.pagesToHandIn(of: notebook) == [original[0], original[1], solved])
    }

    @Test func aCopyAndOneThatIsSentAnswerNothing() async throws {
        let (store, id, _) = try solved()
        send(id, store)
        let copy = try #require(store.duplicateNotebook(id))
        #expect(store.notebook(copy)?.handIn == nil && store.notebook(answering: "b")?.id == id)
        let file = tempDirectory().appending(path: "x.\(NotebookFile.ending)")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try NotebookFile.write(try #require(store.notebook(id)), from: store.folder(id), recordings: false, to: file)
        #expect(try await NotebookFile.open(file).record.notebook.handIn == nil)
    }

    // MARK: On disk

    @Test func anIndexOfAnEarlierBuildOpensAndNothingIsSaidOfIt() throws {
        let dir = tempDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(SchemaTests.v2Index.utf8).write(to: dir.appending(path: "notebooks.json"))
        let store = NotebookStore(directory: dir, now: { Date(timeIntervalSince1970: 1_796_817_600) })
        #expect(!store.notebooks.isEmpty && store.notebooks.allSatisfy { $0.handIn == nil && $0.handInState == nil })
    }

    /// What an earlier build reads of a notebook: all but the one field it does not know.
    private struct EarlierIndex: Codable {
        struct Notebook: Codable {
            let id: UUID
            var title: String
            var created, modified: Date
            var pages: [Page]
            var deletedAt: Date?
            var isSample = false
            var lastPage: UUID?
            var pinned: Bool?
            var subject: UUID?
            var onePage, night, readOnly, textOnly: Bool?
            var scale: Measure?
            var originals: [String: String]?
        }
        var schemaVersion: Int
        var notebooks: [Notebook]
    }

    @Test func anEarlierBuildOpensThisIndexAndThisOneOpensWhatThatWrites() throws {
        let (store, id, page) = try solved()
        send(id, store, name: "בשם אחר")
        store.markHandedIn(true, in: id)
        let index = store.directory.appending(path: "notebooks.json"), written = try Data(contentsOf: index)
        #expect(String(decoding: written, as: UTF8.self).contains("\"handIn\""))
        // This build, opened again.
        #expect(NotebookStore(directory: store.directory).notebook(id)?.handInState?.isMarked == true)
        // The earlier one: the same notebook, the same pages.
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        decoder.dateDecodingStrategy = .iso8601
        encoder.dateEncodingStrategy = .iso8601
        let earlier = try decoder.decode(EarlierIndex.self, from: written)
        #expect(earlier.schemaVersion == 2 && earlier.notebooks.map(\.id) == [id] && earlier.notebooks[0].title == "מטלה 4")
        #expect(earlier.notebooks[0].pages == store.notebook(id)?.pages)
        // And back, after it saved: the mark is gone, and nothing else.
        try encoder.encode(earlier).write(to: index)
        let again = NotebookStore(directory: store.directory)
        #expect(again.notebook(id)?.handIn == nil && again.notebook(id)?.pages == store.notebook(id)?.pages && again.isWritten(page, in: id))
    }

    // MARK: Words

    @Test func whereItStandsIsSaidAsTheStudentsOwnWord() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        func at(_ day: Int, _ hour: Int, _ minute: Int) throws -> Date { try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))) }
        let (now, today, yesterday, before, marked) = (try at(8, 18, 0), try at(8, 14, 20), try at(7, 14, 20), try at(3, 14, 20), try at(8, 11, 5))
        #expect(Words.handIn(.fresh, now: now) == nil)
        #expect(Words.handIn(.out(today), now: now) == "יצא היום, 14:20")
        #expect(Words.handIn(.out(yesterday), now: now) == "יצא אתמול, 14:20")
        #expect(Words.handIn(.out(before), now: now)?.hasPrefix("יצא ב־3 בינואר") == true)
        #expect(Words.handIn(.changed(today), now: now) == "השתנה מאז שיצא היום, 14:20")
        #expect(Words.handIn(.changed(today), now: now, brief: true) == "השתנה מאז שיצא")
        #expect(Words.handIn(.marked(marked), now: now) == "סימנת שהוגש, 11:05")
        #expect(Words.handIn(.marked(yesterday), now: now) == "סימנת שהוגש אתמול, 14:20")
        #expect([400, 215_300, 2_440_000].map(Words.size) == ["1 ק״ב", "215 ק״ב", "2.4 מ״ב"])
        #expect(Words.leftOut(0, atEnd: true) == nil && Words.leftOut(1, atEnd: true) == "דף ריק אחד שנוסף בסוף נשאר בחוץ." && Words.leftOut(3, atEnd: false) == "3 דפים ריקים נשארו בחוץ.")
    }
}
