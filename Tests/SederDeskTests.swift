import Foundation
import Testing
@testable import SederNotebook

/// The platform on the iPad: absent from a build with no address, the courses as subjects, and
/// every state the connection can be in.
@MainActor struct SederDeskTests {
    private let iPad: StudentIPad
    init() throws { iPad = try StudentIPad() }

    private var subjects: [String] { iPad.store.subjects.map(\.name).sorted() }
    private var calls: [String] { iPad.campus.platform.calls }

    @Test func aBuildWithNoAddressHasNoneOfIt() {
        let library = tempDirectory()
        let store = NotebookStore(directory: library)
        let source = LessonSource(isAllowed: { false }, ask: { false }, calendars: { [] }, lessons: { _, _ in [] })
        let lessons = LessonDesk(store: store, source: source, settings: UserDefaults(suiteName: "absent \(UUID())")!)
        #expect(SederConnection.builtInAddress == nil)
        #expect(SederDesk.ofThisBuild(store: store, lessons: lessons, settings: .standard) == nil)
        #if canImport(UIKit)
        #expect(Launch.sederDesk(store: store, lessons: lessons) == nil)
        #endif
        lessons.refresh()
        #expect(lessons.platform == nil && lessons.today.isEmpty && !lessons.isInUse && store.subjects.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: library.appending(path: "connection").path))
    }

    @Test func nothingIsAskedOrWrittenBeforeTheStudentConnects() async {
        await iPad.front(anyway: true)
        #expect(calls.isEmpty && iPad.store.subjects.isEmpty && iPad.lessons.platform == nil)
        #expect(!FileManager.default.fileExists(atPath: iPad.library.appending(path: "connection").path))
    }

    // MARK: Courses are subjects

    @Test func everyCourseIsASubjectAndTheStudentsOwnStaysAsItIs() async throws {
        let own = iPad.store.createSubject(name: "מיקרו־כלכלה", colour: "red")
        try await iPad.connect()
        #expect(subjects == ["מיקרו־כלכלה", "סטטיסטיקה"])
        #expect(iPad.subject(Campus.economics) == own)
        #expect(iPad.subject(Campus.statistics)?.colour == "purple")
        #expect(iPad.desk.course(of: own.id)?.name == "מיקרו כלכלה")
    }

    @Test func aRenameOnEitherSideBreaksNothing() async throws {
        try await iPad.connect()
        let subject = try #require(iPad.subject(Campus.statistics))
        iPad.store.renameSubject(subject.id, to: "סטט")
        iPad.campus.has(courses: [(Campus.statistics, "סטטיסטיקה ב", 1), (Campus.economics, "מיקרו", 2)])
        await iPad.front(anyway: true)
        #expect(subjects == ["מיקרו כלכלה", "סטט"])
        #expect(iPad.subject(Campus.statistics)?.id == subject.id && iPad.lessons.today.first?.title == "סטט")
        iPad.relaunch()
        #expect(iPad.subject(Campus.statistics)?.id == subject.id)
    }

    @Test func aSubjectTheStudentDeletedIsNotMadeAgain() async throws {
        try await iPad.connect()
        iPad.store.deleteSubject(try #require(iPad.subject(Campus.statistics)).id)
        await iPad.front(anyway: true)
        #expect(subjects == ["מיקרו כלכלה"] && iPad.lessons.today.first?.title == "סטטיסטיקה")
    }

    @Test func disconnectingTakesOnlyWhatNobodyTouched() async throws {
        let names = ["ריק", "ששונה", "עם מחברת", "עם מחברת באשפה", "עם צבע אחר", "שהיה קודם"]
        let courses = names.enumerated().map { (id: UUID(), name: $1, colour: $0 % 6 + 1) }
        iPad.campus.has(courses: courses)
        iPad.campus.has(lessons: [], due: [], exams: [])
        let store = iPad.store
        store.createSubject(name: "שהיה קודם", colour: "red")
        try await iPad.connect()
        func subject(_ at: Int) throws -> UUID { try #require(iPad.subject(courses[at].id)).id }
        store.renameSubject(try subject(1), to: "שם אחר")
        let (kept, binned) = (store.create(title: "א").id, store.create(title: "ב").id)
        store.setSubject(try subject(2), notebooks: [kept])
        store.setSubject(try subject(3), notebooks: [binned])
        store.trashNotebook(binned)
        store.setSubjectColour("green", subject: try subject(4))
        let (ids, notebooks) = (try (0...5).map(subject), store.notebooks)

        await iPad.desk.disconnect()
        #expect(subjects == ["עם מחברת", "עם מחברת באשפה", "עם צבע אחר", "שהיה קודם", "שם אחר"].sorted())
        #expect(store.notebooks == notebooks)
        #expect(iPad.desk.connection.state == .signedOut && iPad.held.withLock { $0 } == nil && calls.last == "DELETE token")
        #expect(iPad.lessons.platform == nil && !iPad.desk.isShown)
        #expect(!files(under: iPad.library).contains { $0.contains("/kept/") })

        try await iPad.connect() // the same student again: each course finds what it had
        #expect(try (1...5).map(subject) == Array(ids[1...5]) && store.subjects.count == 6)
    }

    @Test func anotherAccountHasItsOwnTiesAndTheFirstFindsItsOwnAgain() async throws {
        try await iPad.connect(as: "one")
        let lesson = try #require(iPad.today.first)
        let notebook = try #require(await iPad.desk.open(lesson, blank: PageStyle()))
        let mine = try #require(iPad.subject(Campus.statistics))
        iPad.store.renameSubject(mine.id, to: "סטט")

        try await iPad.connect(as: "two")
        #expect(iPad.subject(Campus.statistics)?.id != mine.id, "the other student's course is not tied to a subject called otherwise")
        #expect(iPad.desk.notebook(of: lesson) == nil && iPad.store.notebook(notebook)?.subject == mine.id)

        try await iPad.connect(as: "one")
        #expect(iPad.subject(Campus.statistics)?.id == mine.id && iPad.desk.notebook(of: lesson)?.id == notebook)
        #expect(subjects == ["מיקרו כלכלה", "סטט"])
    }

    // MARK: When it asks

    @Test func whatWasAnsweredInTheLastTenMinutesIsNotAskedAgain() async throws {
        try await iPad.connect()
        iPad.campus.platform.forget()
        await iPad.front()
        iPad.wait(minutes: 9)
        await iPad.front()
        #expect(calls.isEmpty)
        iPad.wait(minutes: 2)
        await iPad.front()
        #expect(Array(calls.prefix(2)) == ["GET me", "GET today"])
        iPad.campus.platform.forget()
        await iPad.front()
        #expect(calls.isEmpty)
    }

    @Test func aPlatformThatAsksToWaitIsLeftAlone() async throws {
        try await iPad.connect()
        iPad.wait(minutes: 11)
        iPad.campus.says.withLock { $0.instead = StubPlatform.refusal(429, "SDR-RATE-003", headers: ["Retry-After": "900"]) }
        iPad.campus.platform.forget()
        await iPad.front()
        #expect(calls == ["GET me"])
        iPad.campus.says.withLock { $0.instead = nil }
        iPad.relaunch()
        iPad.wait(minutes: 14)
        await iPad.front()
        #expect(calls == ["GET me"] && iPad.today.count == 2, "what was known is shown, also after another launch")
        iPad.wait(minutes: 2)
        await iPad.front()
        #expect(calls.count > 1)
    }

    // MARK: Every state

    @Test func withNoNetworkTheLastAnswersAreShown() async throws {
        try await iPad.connect()
        iPad.campus.says.withLock { $0.instead = .noNetwork }
        iPad.wait(minutes: 20)
        iPad.relaunch()
        #expect(iPad.today.map(\.title) == ["הרצאה 6", "הרצאה"], "at once, before anything was asked")
        await iPad.front()
        #expect(iPad.today.count == 2 && iPad.desk.connection.state == .connected && iPad.desk.dates().count == 1)
        iPad.campus.says.withLock { $0.instead = nil }
        iPad.campus.has(lessons: [])
        await iPad.front()
        #expect(iPad.today.isEmpty, "an asking that had no answer does not count for the ten minutes")
    }

    @Test func aTokenThatEndedIsAskedForAgainAndEverythingStays() async throws {
        try await iPad.connect()
        let before = iPad.store.subjects
        iPad.campus.says.withLock { $0.instead = StubPlatform.refusal(401, "SDR-PEN-001") }
        iPad.wait(minutes: 11)
        await iPad.front()
        #expect(iPad.desk.connection.state == .needsSignIn && iPad.held.withLock { $0 } == nil)
        #expect(iPad.today.count == 2 && iPad.store.subjects == before)
        iPad.campus.platform.forget()
        iPad.wait(minutes: 60)
        await iPad.front(anyway: true)
        #expect(calls.isEmpty)
        iPad.campus.says.withLock { $0.instead = nil }
        try await iPad.connect()
        #expect(iPad.desk.connection.state == .connected && iPad.store.subjects == before)
    }

    @Test func whileTheInstitutionHasItClosedNothingOfItShowsAndNothingIsLost() async throws {
        try await iPad.connect()
        let last = try #require(iPad.today.last)
        let notebook = try #require(await iPad.desk.open(last, blank: PageStyle()))
        iPad.campus.says.withLock { $0.instead = StubPlatform.refusal(403, "SDR-PEN-002") }
        iPad.wait(minutes: 11)
        await iPad.front()
        #expect(iPad.desk.connection.state == .closedByInstitution)
        #expect(iPad.lessons.platform == nil && iPad.desk.dates().isEmpty && !iPad.desk.isShown)
        #expect(iPad.store.notebook(notebook) != nil && iPad.store.subjects.count == 2)
        iPad.campus.platform.forget()
        await iPad.front()
        #expect(calls.isEmpty, "that it is closed is an answer too")
        iPad.campus.says.withLock { $0.instead = nil }
        iPad.wait(minutes: 11)
        await iPad.front()
        #expect(iPad.today.count == 2 && iPad.desk.notebook(of: iPad.today[1])?.id == notebook)
    }

    @Test func aConsentThatIsMissingIsAskedAboutAgainAtOnce() async throws {
        try await iPad.connect()
        iPad.campus.says.withLock { $0.instead = StubPlatform.refusal(403, "SDR-PEN-003", ["scope": "materials"]) }
        iPad.wait(minutes: 11)
        await iPad.front()
        #expect(iPad.desk.connection.missingConsent == "materials" && iPad.today.count == 2)
        iPad.campus.says.withLock { $0.instead = nil }
        await iPad.front()
        #expect(iPad.desk.connection.missingConsent == nil && iPad.desk.connection.state == .connected)
    }

    @Test func aPlatformThatIsNotThereChangesNothing() async throws {
        try await iPad.connect()
        iPad.campus.says.withLock { $0.instead = StubPlatform.refusal(404, "SDR-PEN-004") }
        iPad.wait(minutes: 11)
        await iPad.front()
        #expect(iPad.desk.connection.state == .connected && iPad.today.count == 2 && iPad.store.subjects.count == 2)
    }

    @Test func aKeptFileThatDoesNotReadIsSetAsideAndAskedForAgain() async throws {
        try await iPad.connect()
        let folder = try #require(iPad.desk.connection.accountFolder)
        let answers = SederDesk.kept(in: folder).appending(path: "answers.json")
        try Data("{".utf8).write(to: answers)
        iPad.relaunch()
        #expect(iPad.today.isEmpty && iPad.desk.connection.state == .connected)
        #expect(!FileManager.default.fileExists(atPath: answers.path))
        await iPad.front()
        #expect(iPad.today.count == 2 && iPad.store.subjects.count == 2, "and no course has two subjects")
    }
}
