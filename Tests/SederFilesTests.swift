import Foundation
import Testing
@testable import SederNotebook

/// The files of a course, and the dates the platform knows beside those kept by hand.
@MainActor struct SederFilesTests {
    private let iPad: StudentIPad
    init() throws { iPad = try StudentIPad() }

    private var calls: [String] { iPad.campus.platform.calls }

    private func file(_ title: String, _ kind: PenFileKind = .document) -> PenFile {
        PenFile(id: UUID(), course: Campus.statistics, title: title, kind: kind, lesson: nil, pages: nil, addedAt: Date(timeIntervalSince1970: 1_798_000_000))
    }

    // MARK: Files

    @Test func theFilesOfACourseComeInPartsAndAreKept() async throws {
        let files = (0..<120).map { file("קובץ \($0)") }
        iPad.campus.says.withLock { $0.files[Campus.statistics] = files }
        try await iPad.connect()
        #expect(iPad.desk.files(of: Campus.statistics) == nil)
        iPad.campus.platform.forget()
        await iPad.desk.askFiles(of: Campus.statistics)
        #expect(calls.count == 3 && iPad.desk.files(of: Campus.statistics) == files)
        await iPad.desk.askFiles(of: Campus.statistics)
        #expect(calls.count == 3)
        iPad.relaunch()
        iPad.campus.says.withLock { $0.instead = .noNetwork }
        iPad.wait(minutes: 11)
        await iPad.desk.askFiles(of: Campus.statistics)
        #expect(calls.count == 4 && iPad.desk.files(of: Campus.statistics) == files, "with no network the last list is shown")
    }

    @Test func aTapOnAFileOpensItAsANotebookAndTheNextOneTheSame() async throws {
        let exam = file("מבחן 2024", .pastExam)
        let pdf = try testPDF(2)
        iPad.campus.says.withLock { ($0.files[Campus.statistics], $0.pdfs[exam.id]) = ([exam], pdf) }
        try await iPad.connect()
        await iPad.desk.askFiles(of: Campus.statistics)
        let opened = try #require(await iPad.desk.open(exam.id, title: exam.title, of: exam.course))
        #expect(await iPad.pages(opened).count == 2)
        #expect(iPad.store.notebook(opened)?.title == "מבחן 2024" && iPad.store.notebook(opened)?.subject == iPad.subject(Campus.statistics)?.id)
        iPad.campus.platform.forget()
        #expect(await iPad.desk.open(exam.id, title: exam.title, of: exam.course) == opened && calls.isEmpty)
        #expect(iPad.desk.notebooks(of: [exam]) == [exam.id: opened])
    }

    @Test func aFileWithNoPDFSaysSoAndOneThatIsGoneLeavesTheNextList() async throws {
        let (bare, gone) = (file("גיליון"), file("נמחק"))
        iPad.campus.says.withLock { $0.files[Campus.statistics] = [bare, gone] }
        try await iPad.connect()
        await iPad.desk.askFiles(of: Campus.statistics)
        #expect(await iPad.desk.open(bare.id, title: bare.title, of: bare.course) == nil)
        #expect(iPad.desk.bare[bare.id] != nil && iPad.desk.failed.isEmpty && iPad.store.notebooks.isEmpty)
        iPad.campus.says.withLock { $0.files[Campus.statistics] = [bare] }
        #expect(await iPad.desk.open(gone.id, title: gone.title, of: gone.course) == nil)
        #expect(iPad.desk.files(of: Campus.statistics) == [bare, gone] && iPad.desk.gone == [gone.id])
        iPad.wait(minutes: 11)
        await iPad.desk.askFiles(of: Campus.statistics)
        #expect(iPad.desk.files(of: Campus.statistics) == [bare])
        // The lecturer put it back: nothing is said of it any more.
        iPad.campus.says.withLock { $0.files[Campus.statistics] = [bare, gone] }
        iPad.wait(minutes: 11)
        await iPad.desk.askFiles(of: Campus.statistics)
        #expect(iPad.desk.files(of: Campus.statistics) == [bare, gone] && iPad.desk.gone.isEmpty && iPad.desk.bare[gone.id] == nil)
    }

    @Test func whenTheInstitutionDoesNotShareFilesNoneIsShown() async throws {
        iPad.campus.says.withLock { $0.me = PenMe(account: $0.me.account, institution: $0.me.institution, courses: $0.me.courses, can: .init(material: false)) }
        try await iPad.connect()
        let lesson = try #require(iPad.today.first)
        #expect(iPad.desk.file(of: lesson) == nil && iPad.desk.others(of: lesson).isEmpty && iPad.desk.dates().first?.file == nil)
        iPad.campus.platform.forget()
        await iPad.desk.askFiles(of: Campus.statistics)
        #expect(calls.isEmpty && iPad.desk.files(of: Campus.statistics) == nil)
    }

    @Test func aSearchFindsAFileByItsNameAndItsKind() {
        let files = [file("מבחן מועד א 2023", .pastExam), file("מועד א, פתרון", .document), file("Lecture 3", .slides)]
        func found(_ query: String) -> [PenFile] { SederDesk.files(files, matching: query) }
        #expect(found("  ") == files)
        #expect(found("מועד א") == Array(files.prefix(2)))
        #expect(found("עבר 2023") == [files[0]] && found("מצגת lecture") == [files[2]] && found("אין כזה").isEmpty)
    }

    // MARK: Dates

    private func dates(_ own: [OwnDate] = [], within days: Int = 60) -> [DateAhead] { DateAhead.all(own, iPad.desk.dates(within: days)) }

    @Test func whatIsDueAndTheExamsAreByDay() async throws {
        iPad.campus.has(exams: [.init(course: Campus.statistics, label: "מועד א׳", day: "2027-01-23", time: "09:00"),
                                .init(course: Campus.economics, label: "בוחן אמצע", day: "2026-12-25", time: nil),
                                .init(course: Campus.economics, label: "", day: "2020-01-01", time: nil)])
        try await iPad.connect()
        #expect(dates().map(\.date.title) == ["בוחן אמצע", "תרגיל 5", "מבחן, מועד א׳"])
        #expect(dates().map(\.date.day) == ["2026-12-25", "2026-12-26", "2027-01-23"])
        #expect(dates().map(\.date.course) == ["מיקרו כלכלה", "סטטיסטיקה", "סטטיסטיקה"])
        #expect(dates().last?.date.minute == 540)
        #expect(dates().map(\.isExam) == [true, false, true])
        let own = [OwnDate(title: "בוחן", course: "סטטיסטיקה", day: "2026-12-29"), OwnDate(title: "עבודה", course: "אנגלית", day: "2026-12-30")].map(DateAhead.own)
        #expect(own.map(\.isExam) == [true, false] && own.map { $0.isOf(Campus.statistics, named: "סטטיסטיקה") } == [true, false])
        #expect(dates().map { $0.isOf(Campus.statistics, named: "סטטיסטיקה") } == [false, true, true])
        #expect(dates(within: 21).count == 2, "a far exam waits for its weeks")
    }

    @Test func aDateKeptByHandIsThereOnceAndIsNotDeleted() async throws {
        try await iPad.connect()
        let same = OwnDate(title: "תרגיל 5 להגשה", course: "סטטיסטיקה", day: "2026-12-26")
        let exam = OwnDate(title: "סטטיסטיקה", course: "", day: "2027-01-23")
        let other = [OwnDate(title: "תרגיל 5", course: "סטטיסטיקה", day: "2026-12-27"), OwnDate(title: "תרגיל 5", course: "אנגלית", day: "2026-12-26"),
                     OwnDate(title: "רופא", course: "", day: "2026-12-26")]
        let all = dates([same, exam] + other)
        let kept: Set<UUID> = Set(all.filter { if case .own = $0 { true } else { false } }.map(\.date.id))
        #expect(kept == Set(other.map(\.id)))
        #expect(all.count == other.count + iPad.desk.dates(within: 60).count)
        await iPad.lessons.keep([same])
        await iPad.front(anyway: true)
        await iPad.desk.disconnect()
        #expect(iPad.lessons.dates == [same])
    }
}
