import Foundation
import Testing
@testable import SederNotebook

/// The dates of a syllabus, and what the app does with them. The day it is read on is 24.12.2026.
@MainActor struct SyllabusDatesTests {
    private let today = Day(2026, 12, 24)

    private func only(_ line: String) throws -> SyllabusDates.Found {
        let read = SyllabusDates.read(line, today: today).coming
        #expect(read.count == 1, "\(line): \(read.map(\.title))")
        return try #require(read.first)
    }

    @Test(arguments: [
        ("מבחן מועד א: 28.1.2027 בשעה 9:00", "מבחן מועד א", "2027-01-28", 540),
        ("מבחן סופי, יום חמישי, 28/01/27, 13:30-16:30", "מבחן סופי", "2027-01-28", 810),
        ("הגשת תרגיל 3 עד 15 בינואר 2027", "הגשת תרגיל 3", "2027-01-15", nil),
        ("בוחן אמצע ביום ג׳ 5.1", "בוחן אמצע", "2027-01-05", nil),
        ("2027-02-10 הגשת עבודה מסכמת", "הגשת עבודה מסכמת", "2027-02-10", nil),
        ("Final exam: January 28, 2027 at 09:00", "Final exam", "2027-01-28", 540),
        ("Assignment 2 due 3rd of March 2027", "Assignment 2 due", "2027-03-03", nil),
        ("מבחן \u{200F}28.1.2027\u{200E}", "מבחן", "2027-01-28", nil),
        ("הגשת כל המטלות: 5.1", "הגשת כל המטלות", "2027-01-05", nil),
        ("מטלות 3, 4: 12.1", "מטלות 3, 4", "2027-01-12", nil),
    ] as [(String, String, String, Int?)])
    func aDateIsReadWithItsNameAndItsHour(line: String, title: String, day: String, minute: Int?) throws {
        let found = try only(line)
        #expect(found.title == title && found.day.name == day && found.minute == minute && found.isLikely, "\(found)")
    }

    @Test func twoDatesInOneLineEachHaveTheirOwn() {
        let named = SyllabusDates.read("מועד א: 28.1.2027 בשעה 9:00, מועד ב: 25.2.2027 בשעה 13:00", today: today).coming
        #expect(named.map(\.title) == ["מועד א", "מועד ב"] && named.map(\.minute) == [540, 780], "\(named)")
        let first = SyllabusDates.read("5.1.2027 בוחן, 12.1.2027 הגשת תרגיל 4", today: today).coming
        #expect(first.map(\.title) == ["בוחן", "הגשת תרגיל 4"], "\(first)")
    }

    @Test func theCellsOfATableAreReadTogether() throws {
        let found = try #require(SyllabusDates.read("מבחן סופי\n28.1.2027\n", today: today).coming.first)
        #expect(found.title == "מבחן סופי" && found.isLikely)
    }

    /// Shown all the same, and not ticked: the rules may be wrong, and the student sees it.
    @Test(arguments: ["שבוע 12, 5.1.2027, היצע וביקוש", "2.1 מטלות ודרישות הקורס"])
    func aDateOfSomethingElseIsNotTicked(line: String) throws { #expect(try !only(line).isLikely) }

    @Test(arguments: ["משקל המבחן 3.5 נ״ז", "מטלות 10.5% מהציון", "עמודים 3-5 במבחן", "31.2.2027 מבחן", "מבחן 45.3.2027", "גרסה 1.2.3.4", "טלפון 03-6408111", "ספר: Smith, 12.5.2009", "שעת קבלה 10:12", "192.168.1.2", "פרק 4.2 בספר", "12.5 ק״מ"])
    func whatIsNoDateIsNotOne(line: String) {
        let read = SyllabusDates.read(line, today: today)
        #expect(read.coming.isEmpty && read.past == 0, "\(line): \(read)")
    }

    /// As some files give their Hebrew: every line from its end.
    @Test func aFileWhoseLettersComeBackwardsIsRead() throws {
        let found = try #require(SyllabusDates.read("הקיטסיטטס אובמ סרוק\n9:00 העשב 28.1.2027 :םויסה ןחבמ\nםיטנדוטס לכל", today: today).coming.first)
        #expect(found.title == "מבחן הסיום" && found.day.name == "2027-01-28" && found.minute == 540 && found.isLikely, "\(found)")
    }

    @Test func theLastDayOfSomethingIsWork() throws { #expect(try only("עד 5/1 באתר הקורס").isLikely) }

    @Test func whatHasPassedIsCountedAndNotOffered() {
        let read = SyllabusDates.read("הגשת תרגיל 1: 5.11.2026\nהגשת תרגיל 2: 20.11\nמבחן: 28.1.2027\nמבחן: 28.1.2027", today: today)
        #expect(read.past == 2 && read.coming.map(\.day.name) == ["2027-01-28"])
    }

    @Test func theCourseIsReadFromTheNameOfTheFile() {
        #expect(SyllabusDates.course(of: "סילבוס_סטטיסטיקה א_2027") == "סטטיסטיקה א")
        #expect(SyllabusDates.course(of: "syllabus") == "")
    }

    // MARK: What is kept

    private func desk(_ folder: URL, bell: Bell = .silent) -> LessonDesk {
        let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12)) ?? .now
        let source = LessonSource(isAllowed: { false }, ask: { false }, calendars: { [] }, lessons: { _, _ in [] })
        return LessonDesk(store: NotebookStore(directory: folder), source: source, bell: bell, settings: UserDefaults(suiteName: "dates \(UUID())")!, now: { noon })
    }

    @Test func datesAreKeptOnceAndComeBackAfterAnotherLaunch() async {
        let folder = tempDirectory(), desk = desk(folder)
        await desk.keep([OwnDate(title: "מבחן", course: "חשבון", day: "2027-01-28", minute: 540), OwnDate(title: "בוחן", day: "2027-01-05"), OwnDate(title: " ", day: "2027-01-06")])
        await desk.keep([OwnDate(title: "מבחן", course: "חשבון", day: "2027-01-28")])
        #expect(desk.dates.map(\.title) == ["בוחן", "מבחן"] && desk.coming().map(\.title) == ["בוחן"] && desk.dates.first.map(desk.days) == 12)
        let again = self.desk(folder)
        #expect(again.dates == desk.dates)
        again.remove(date: desk.dates[0].id)
        #expect(self.desk(folder).dates.map(\.title) == ["מבחן"])
    }

    /// Testers have this file from the builds before there were dates in it.
    @Test func theFileOfAnEarlierBuildIsRead() async throws {
        let folder = tempDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = #"{"version":1,"own":[{"id":"6F9619FF-8B86-4D01-B42D-00CF4FC964FF","title":"אנגלית","days":[5],"start":720,"length":120}],"links":[]}"#
        try Data(old.utf8).write(to: folder.appending(path: "timetable.json"))
        let desk = desk(folder)
        #expect(desk.own.map(\.title) == ["אנגלית"] && desk.dates.isEmpty)
        await desk.keep([OwnDate(title: "מבחן", day: "2027-01-28")])
        #expect(self.desk(folder).own.map(\.title) == ["אנגלית"])
    }

    @Test func aReminderComesOnTheEveningBefore() async throws {
        var rung: [Reminder] = []
        let bell = Bell(isAllowed: { true }, ask: { true }, set: { rung = $0 })
        let desk = desk(tempDirectory(), bell: bell)
        await desk.keep([OwnDate(title: "מבחן", course: "חשבון", day: "2027-01-28", minute: 540, remind: 1), OwnDate(title: "בוחן", day: "2027-01-05")])
        let one = try #require(rung.first), parts = Calendar.current.dateComponents([.month, .day, .hour], from: one.at)
        #expect(rung.count == 1 && one.title == "מבחן, חשבון" && one.body == "יום חמישי, 28 בינואר, 09:00")
        #expect(parts.month == 1 && parts.day == 27 && parts.hour == 18)
        desk.remove(date: desk.dates[1].id)
        #expect(rung.isEmpty)
    }
}
