import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// A lesson's own notebook: made of its slides by one tap, found again however the platform's side
/// of it changes, and never touched by what comes later.
@MainActor struct SederLessonsTests {
    private let iPad: StudentIPad
    private let deck: PenFile
    init() throws {
        iPad = try StudentIPad()
        deck = try #require(iPad.campus.says.withLock { $0.today.lessons[0].material.first })
    }

    private var calls: [String] { iPad.campus.platform.calls }

    private func has(_ file: PenFile, slides: Int = 3) throws {
        let pdf = try testPDF(slides)
        iPad.campus.says.withLock { $0.pdfs[file.id] = pdf }
    }

    private func file(_ title: String, _ kind: PenFileKind, _ minute: Double = 0) -> PenFile {
        PenFile(id: UUID(), course: Campus.statistics, title: title, kind: kind, lesson: nil, pages: nil, addedAt: Date(timeIntervalSince1970: 1_798_000_000 + minute * 60))
    }

    /// The first lesson of the day, with something else about it.
    private func first(id: UUID?? = nil, starts: Date? = nil, topic: String?? = nil, material: [PenFile]? = nil) -> PenToday.Lesson {
        let known = iPad.campus.says.withLock { $0.today.lessons[0] }
        return .init(id: id ?? known.id, course: known.course, kind: known.kind, title: known.title, topic: topic ?? known.topic,
                     starts: starts ?? known.starts, ends: known.ends, room: known.room, material: material ?? known.material)
    }

    private func open(_ lesson: PenToday.Lesson?) async throws -> UUID? {
        await iPad.desk.open(try #require(lesson), blank: PageStyle(paper: .grid))
    }

    // MARK: One tap from writing on the slides

    @Test func aTapOpensTheLessonOnItsSlides() async throws {
        try has(deck)
        try await iPad.connect()
        let card = try #require(iPad.lessons.today.first)
        #expect(card.title == "סטטיסטיקה" && card.place == "אולם 3")
        let lesson = try #require(iPad.desk.lesson(card))
        #expect(Words.about(lesson) == "הרצאה 6, רווחי סמך לתוחלת" && iPad.desk.file(of: lesson) == deck)
        iPad.campus.platform.forget()
        let opened = try #require(try await open(lesson))
        let pages = await iPad.pages(opened)
        let notebook = try #require(iPad.store.notebook(opened))
        #expect(pages.count == 3 && pages.allSatisfy { $0.background != nil })
        #expect(notebook.title == "הרצאה 6, רווחי סמך לתוחלת" && notebook.subject == iPad.subject(Campus.statistics)?.id)
        #expect(calls.isEmpty, "the slides were there before the tap")
        #expect(try await open(lesson) == opened && iPad.store.notebooks.count == 1)
    }

    @Test func theSlidesAreThereWithNoNetworkInTheRoom() async throws {
        try has(deck)
        try await iPad.connect()
        iPad.campus.says.withLock { $0.instead = .noNetwork }
        iPad.relaunch()
        await iPad.front()
        #expect(await iPad.pages(try await open(iPad.today.first)).count == 3)
    }

    @Test func onlyTodayAndTomorrowAreBroughtAhead() async throws {
        let (tomorrow, later) = (file("מחר", .slides), file("בשבוע הבא", .slides))
        for file in [deck, tomorrow, later] { try has(file) }
        let day = 86_400.0, starts = first().starts
        iPad.campus.has(lessons: [first(), first(id: UUID(), starts: starts + day, material: [tomorrow]), first(id: UUID(), starts: starts + 7 * day, material: [later])])
        try await iPad.connect()
        #expect(calls.contains("GET material/\(deck.id.uuidString.lowercased())") && calls.contains("GET material/\(tomorrow.id.uuidString.lowercased())"))
        #expect(!calls.contains("GET material/\(later.id.uuidString.lowercased())"))
    }

    @Test func aLessonWithNothingToWriteOnOpensOnABlankPage() async throws {
        try await iPad.connect()
        let lesson = try #require(iPad.today.last)
        #expect(lesson.id == nil && lesson.course == Campus.economics && iPad.desk.file(of: lesson) == nil)
        let opened = try await open(lesson)
        let pages = await iPad.pages(opened)
        #expect(pages.count == 1 && pages[0].background == nil && pages[0].paper == .grid)
        // No number and no subject to tell it by: the day does.
        #expect(iPad.store.notebook(opened ?? UUID())?.title == "הרצאה, \(Day(of: lesson.starts).title)")
    }

    // MARK: Which file it opens

    @Test func theFileOfALessonIsTheFirstAddedOfItsBestKind() async throws {
        try await iPad.connect()
        let all = [file("סיכום", .summary), file("דף", .handout), file("מסמך", .document), file("הרצאה", .lecture), file("שקפים ב", .slides, 9), file("שקפים א", .slides, 1)]
        for (left, title) in [(6, "שקפים א"), (4, "הרצאה"), (3, "מסמך"), (2, "סיכום")] {
            #expect(iPad.desk.file(of: first(material: Array(all.prefix(left))))?.title == title)
        }
        let never = [file("מבחן", .pastExam), file("מטלה", .assignment), file("סילבוס", .syllabus), file("הודעה", .announcement), file("נוסחאות", .formulaSheet), file("אחר", .other)]
        #expect(iPad.desk.file(of: first(material: never)) == nil)
        #expect(iPad.desk.others(of: first(material: [all[0]] + never)) == never)
    }

    @Test func aFileThatHasNoPDFIsPassedOver() async throws {
        let document = file("מסמך", .document)
        try has(document, slides: 2)
        iPad.campus.has(lessons: [first(material: [deck, document])])
        try await iPad.connect()
        #expect(iPad.desk.file(of: first(material: [deck, document])) == document, "found out while bringing it ahead")
        #expect(await iPad.pages(try await open(iPad.today.first)).count == 2)
    }

    @Test func aFileThatDoesNotComeSaysSoAndTheNextTapOpensWithoutIt() async throws {
        iPad.campus.says.withLock { $0.instead = nil }
        try await iPad.connect()
        try has(deck)
        iPad.wait(minutes: 11) // that it had no PDF is no longer taken for granted
        iPad.campus.says.withLock { $0.instead = .noNetwork }
        let lesson = try #require(iPad.today.first)
        #expect(try await open(lesson) == nil && iPad.desk.failed[deck.id] == .offline && iPad.store.notebooks.isEmpty)
        let opened = try await open(lesson)
        #expect(await iPad.pages(opened).count == 1)
        iPad.campus.says.withLock { $0.instead = nil }
        await iPad.front()
        #expect(iPad.desk.failed.isEmpty && iPad.desk.late(lesson) == deck, "and it can still be added")
    }

    // MARK: One notebook a lesson

    @Test func aLessonThatGetsItsIdLaterKeepsItsNotebook() async throws {
        iPad.campus.has(lessons: [first(id: .some(nil), material: [])])
        try await iPad.connect()
        let opened = try await open(iPad.today.first)
        let id = UUID()
        iPad.campus.has(lessons: [first(id: id, material: [])])
        await iPad.front(anyway: true)
        #expect(try await open(iPad.today.first) == opened)
        // It is known by its id from now on, also at another hour.
        iPad.campus.has(lessons: [first(id: id, starts: first().starts + 7200, material: [])])
        await iPad.front(anyway: true)
        #expect(try await open(iPad.today.first) == opened && iPad.store.notebooks.count == 1)
    }

    @Test func twoLessonsOfOneHourAreTwoNotebooks() async throws {
        iPad.campus.has(lessons: [first(id: UUID(), material: []), first(id: UUID(), material: [])])
        try await iPad.connect()
        let lessons = iPad.today
        #expect(lessons.count == 2)
        let (one, two) = (try await open(lessons.first), try await open(lessons.last))
        #expect(one != two && one != nil && two != nil)
    }

    @Test func aNotebookInTheTrashIsNotOpenedAgain() async throws {
        try await iPad.connect()
        let opened = try #require(try await open(iPad.today.last))
        iPad.store.trashNotebook(opened)
        let again = try #require(try await open(iPad.today.last))
        #expect(again != opened && iPad.store.notebook(opened)?.deletedAt != nil)
    }

    @Test func aFileBroughtTwiceIsOneNotebook() async throws {
        let twin = file("אותו קובץ", .slides)
        let pdf = try testPDF(2)
        iPad.campus.says.withLock { ($0.pdfs[deck.id], $0.pdfs[twin.id]) = (pdf, pdf) }
        iPad.campus.has(lessons: [first(), first(id: UUID(), starts: first().starts + 86_400, material: [twin])])
        // The student had imported it already.
        let folder = tempDirectory(), own = folder.appending(path: "own.pdf")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try pdf.write(to: own)
        let mine = try iPad.store.importPDF(at: own, options: ImportOptions(title: "שלי", margin: .none, blankAfterEach: false)).notebookID
        _ = await iPad.pages(mine)
        try await iPad.connect()
        #expect(try await open(iPad.today.first) == mine)
        #expect(await iPad.desk.open(twin.id, title: twin.title, of: Campus.statistics) == mine)
        #expect(iPad.desk.notebooks(of: [deck, twin]) == [deck.id: mine, twin.id: mine])
        #expect(iPad.store.notebooks.count == 1 && iPad.store.notebook(mine)?.title == "שלי" && iPad.store.notebook(mine)?.subject == nil)
    }

    @Test func aLessonThatTheCalendarHasTooIsThereOnce() async throws {
        let theirs = first()
        let calendar = [Lesson(id: "a", title: "סטטיסטיקה, הרצאה", start: theirs.starts, end: theirs.ends),
                        Lesson(id: "b", title: "ספורט", start: theirs.starts + 9000, end: theirs.ends + 9000)]
        let iPad = try StudentIPad(calendar: calendar)
        iPad.lessons.refresh()
        #expect(iPad.lessons.today.map(\.title) == ["סטטיסטיקה, הרצאה", "ספורט"])
        try await iPad.connect()
        #expect(iPad.lessons.today.map(\.title).sorted() == ["מיקרו כלכלה", "סטטיסטיקה", "ספורט"].sorted())
        await iPad.desk.disconnect()
        #expect(iPad.lessons.today.map(\.title) == ["סטטיסטיקה, הרצאה", "ספורט"])
    }

    // MARK: Slides that came after the notebook

    @Test func slidesThatCameLateAreAddedAtTheEndAndTakenBackInOneStep() async throws {
        iPad.campus.has(lessons: [first(material: [])])
        try await iPad.connect()
        let opened = try #require(try await open(iPad.today.first))
        let page = try #require(await iPad.pages(opened).first)
        #expect(iPad.store.save(testInk(), notebook: opened, page: page.id))
        #expect(iPad.desk.late(try #require(iPad.today.first)) == nil)

        try has(deck)
        iPad.campus.has(lessons: [first(material: [deck])])
        await iPad.front(anyway: true)
        let lesson = try #require(iPad.today.first)
        #expect(iPad.desk.late(lesson) == deck && iPad.desk.notebook(of: lesson)?.id == opened)
        #expect(await iPad.pages(opened).count == 1, "nothing is added by itself")
        await iPad.desk.add(deck, to: opened)
        let pages = await iPad.pages(opened)
        #expect(pages.count == 4 && pages.first?.id == page.id && pages.last?.background != nil)
        #expect(iPad.store.drawing(notebook: opened, page: page.id).strokes.count == 1)
        #expect(iPad.desk.late(lesson) == nil)
        await iPad.desk.add(deck, to: opened)
        #expect(await iPad.pages(opened).count == 4, "a second tap adds nothing")

        iPad.store.takeBack(try #require(iPad.store.lastTrashed))
        #expect(await iPad.pages(opened).map(\.id) == [page.id] && iPad.desk.late(lesson) == deck)
        #expect(iPad.store.drawing(notebook: opened, page: page.id).strokes.count == 1)
    }

    // MARK: What leaves the iPad

    @Test func nothingTheStudentWroteIsEverSentOrMoved() async throws {
        try has(deck)
        iPad.campus.says.withLock { $0.files[Campus.statistics] = [deck] }
        let own = iPad.store.create(title: "שלי")
        #expect(iPad.store.save(testInk(), notebook: own.id, page: own.pages[0].id))
        try await iPad.connect()
        let opened = try #require(try await open(iPad.today.first))
        let page = try #require(await iPad.pages(opened).first)
        #expect(iPad.store.save(testInk(), notebook: opened, page: page.id))
        await iPad.desk.askFiles(of: Campus.statistics)
        for refusal in [StubPlatform.refusal(401, "SDR-PEN-001"), StubPlatform.refusal(403, "SDR-PEN-002"), .noNetwork, .status(200, Data("{".utf8)), nil] {
            iPad.campus.says.withLock { $0.instead = refusal }
            iPad.wait(minutes: 11)
            await iPad.front()
            if iPad.desk.connection.state == .needsSignIn { try await iPad.connect(as: "two") }
        }
        await iPad.desk.disconnect()
        for asked in iPad.campus.platform.asked {
            switch asked.method {
            case "GET", "DELETE": #expect(asked.body.isEmpty && (asked.method == "GET" || asked.call == "DELETE token"))
            default: #expect(asked.call == "POST token" && Set(asked.json.keys) == ["code", "verifier", "device"])
            }
        }
        for (notebook, page) in [(own.id, own.pages[0].id), (opened, page.id)] {
            #expect(iPad.store.notebook(notebook)?.deletedAt == nil && iPad.store.drawing(notebook: notebook, page: page).strokes.count == 1)
        }
        #expect(iPad.store.notebook(own.id)?.title == "שלי" && iPad.store.notebook(own.id)?.subject == nil)
        #expect(iPad.store.notebook(opened)?.title == "הרצאה 6, רווחי סמך לתוחלת")
    }

    // MARK: What the opening shows after signing in

    @Test func theNextLessonIsTheOneThatRunsAndThenTheOneAfterIt() async throws {
        #expect(iPad.desk.next == nil)
        try has(deck)
        let hour = 3600.0, one = first(), two = first(id: UUID(), starts: one.starts + 26 * hour, material: [])
        let after = PenToday.Lesson(id: two.id, course: two.course, kind: two.kind, title: two.title, topic: two.topic, starts: two.starts, ends: two.starts + hour, room: two.room, material: [])
        iPad.campus.has(lessons: [after, one])
        try await iPad.connect()
        #expect(iPad.desk.next?.id == one.id)
        let file = try #require(iPad.desk.next.flatMap { iPad.desk.brought(for: $0) })
        #expect(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        #expect(iPad.desk.brought(for: after) == nil)
        iPad.wait(minutes: one.ends.timeIntervalSince(one.starts) / 60 + 61)
        #expect(iPad.desk.next?.id == after.id)
    }

    @Test func aLessonIsSaidByItsDayItsHourAndItsRoom() {
        let calendar = Calendar(identifier: .gregorian)
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9))!
        func said(_ hours: Double, room: String?) -> String {
            let known = first(), starts = morning + hours * 3600
            return Words.meeting(.init(id: known.id, course: known.course, kind: known.kind, title: known.title, topic: nil, starts: starts, ends: starts + 5400, room: room, material: []),
                                 course: "סטטיסטיקה", now: morning)
        }
        #expect(said(3, room: "204") == "סטטיסטיקה, היום ב־12:00, חדר 204")
        #expect(said(25, room: "אולם 3") == "סטטיסטיקה, מחר ב־10:00, אולם 3")
        #expect(said(72, room: nil) == "סטטיסטיקה, יום ראשון ב־09:00")
        #expect(said(-1, room: " ") == "סטטיסטיקה, עכשיו, מ־08:00")
        #expect(Words.coursesHere(1) == "קורס אחד מהסמסטר הזה." && Words.coursesHere(6) == "שישה קורסים מהסמסטר הזה." && Words.coursesHere(14) == "14 קורסים מהסמסטר הזה.")
    }
}
