import Foundation
import SwiftUI
import Testing
@testable import SederNotebook

/// Today's lessons, from a made-up calendar: nothing here touches the calendar of the machine.
@MainActor struct LessonsTests {
    private let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!

    private func lesson(_ title: String, _ from: Double, _ to: Double) -> Lesson {
        Lesson(id: "\(title) \(from)", title: title, start: noon.addingTimeInterval(from * 60), end: noon.addingTimeInterval(to * 60))
    }

    private func desk(_ store: NotebookStore, _ lessons: [Lesson], allowed: Bool = true, asked: @escaping () -> Void = {}) -> LessonDesk {
        let source = LessonSource(isAllowed: { allowed }, ask: { asked(); return allowed },
                                  calendars: { [LessonCalendar(id: "a", title: "לימודים", account: "")] },
                                  lessons: { _, hidden in hidden.contains("a") ? [] : lessons })
        let noon = noon
        return LessonDesk(store: store, source: source, settings: UserDefaults(suiteName: "lessons \(UUID())")!, now: { noon })
    }

    @Test func nothingIsAskedOrShownUntilItIsTurnedOn() async {
        var asked = 0
        let desk = desk(NotebookStore(directory: tempDirectory()), [lesson("ב", 60, 120), lesson("א", -60, 30)]) { asked += 1 }
        desk.refresh()
        #expect(desk.today.isEmpty && desk.calendars.isEmpty && asked == 0)
        await desk.turnOn()
        #expect(asked == 1 && desk.today.map(\.title) == ["א", "ב"])
        desk.show(false, calendar: "a")
        #expect(desk.today.isEmpty)
        desk.show(true, calendar: "a")
        #expect(desk.today.count == 2)
        desk.turnOff()
        #expect(!desk.isOn && desk.today.isEmpty)
    }

    @Test func theCalendarIsOfferedOnceThereIsANotebookAndNothingElseIs() async {
        let store = NotebookStore(directory: tempDirectory()), desk = desk(store, [])
        #expect(!desk.isInUse && !CalendarOffer.isDue(store.liveNotebooks, inUse: desk.isInUse, backupStands: false))
        store.create(title: "הרצאה 1")
        #expect(CalendarOffer.isDue(store.liveNotebooks, inUse: false, backupStands: false))
        #expect(!CalendarOffer.isDue(store.liveNotebooks, inUse: false, backupStands: true))
        await desk.turnOn()
        #expect(desk.isInUse && !CalendarOffer.isDue(store.liveNotebooks, inUse: desk.isInUse, backupStands: false))
    }

    @Test func theWayToBringNotebooksStandsOnTheHomeUntilItIsAnswered() {
        let store = NotebookStore(directory: tempDirectory())
        #expect(!MoveInOffer<EmptyView>.isDue(store.liveNotebooks, told: false, backupStands: false)) // the card says it
        store.create(title: "הרצאה 1")
        #expect(MoveInOffer<EmptyView>.isDue(store.liveNotebooks, told: false, backupStands: false))
        #expect(!MoveInOffer<EmptyView>.isDue(store.liveNotebooks, told: true, backupStands: false))
        #expect(!MoveInOffer<EmptyView>.isDue(store.liveNotebooks, told: false, backupStands: true))
    }

    @Test func aRefusalIsSaidAndNothingIsTurnedOn() async {
        let desk = desk(NotebookStore(directory: tempDirectory()), [lesson("א", 0, 1)], allowed: false)
        await desk.turnOn()
        #expect(desk.isRefused && !desk.isOn && desk.today.isEmpty)
    }

    @Test func aLessonOpensItsNotebookOrMakesOneWithItsName() throws {
        let directory = tempDirectory(), store = NotebookStore(directory: directory)
        let statistics = lesson("סטטיסטיקה א׳", 0, 90), maths = lesson("חדו״א", 100, 190)
        let there = store.create(title: "סטטיסטיקה א"), desk = desk(store, [])
        #expect(desk.open(statistics) == there.id)
        #expect(desk.notebook(of: maths) == nil)
        let made = desk.open(maths)
        #expect(store.notebook(made)?.title == "חדו״א")
        // Next week's lesson, after the notebook got another name and the app was opened again.
        var renamed = try #require(store.notebook(made))
        renamed.title = "חדו״א סמסטר ב"
        store.update(renamed)
        let again = self.desk(NotebookStore(directory: directory), [])
        #expect(again.notebook(of: lesson("חדו״א", 10_180, 10_270))?.id == made)
        // One that is in the trash is not opened; another one is made.
        store.trashNotebook(made)
        #expect(desk.open(maths) != made)
        desk.link(maths, to: there.id)
        #expect(desk.open(maths) == there.id)
    }

    @Test func whatIsAboutToBeginSaysSo() {
        let one = lesson("א", 0, 60)
        #expect([-61, -60, 0, 59, 60].map { one.standing(at: noon.addingTimeInterval($0 * 60)) } == [.later, .soon, .now, .now, .over])
        #expect([-60, -19.5, -2, -0.5].map { Words.standing(one, now: noon.addingTimeInterval($0 * 60)) } == ["בעוד שעה", "בעוד 20 דקות", "בעוד שתי דקות", "בעוד דקה"])
    }

    // MARK: By hand, and reminders

    /// What was asked of the iPad's reminders, and what it was given.
    private final class Rung {
        var asked = 0
        var waiting: [Reminder] = []
    }

    private func bell(_ rung: Rung, allowed: Bool = true) -> Bell {
        Bell(isAllowed: { allowed }, ask: { rung.asked += 1; return allowed }, set: { rung.waiting = $0 })
    }

    private var weekday: Int { Calendar.current.component(.weekday, from: noon) }

    @Test func aLessonByHandIsThereOnItsDaysWithNoCalendar() async {
        let directory = tempDirectory(), store = NotebookStore(directory: directory), noon = noon
        let settings = UserDefaults(suiteName: "lessons \(UUID())")!
        let source = LessonSource(isAllowed: { false }, ask: { false }, calendars: { [] }, lessons: { _, _ in [] })
        let desk = LessonDesk(store: store, source: source, settings: settings, now: { noon })
        var one = OwnLesson(title: "אנגלית", days: [weekday], start: 13 * 60, length: 90)
        await desk.keep(one)
        await desk.keep(OwnLesson(title: "חדו״א", days: [weekday % 7 + 1]))
        #expect(desk.today.map(\.title) == ["אנגלית"])
        #expect(desk.today.first.map { Words.hours($0) } == "13:00–14:30")
        one.title = "אנגלית מתקדמים"
        await desk.keep(one)
        #expect(desk.own.count == 2)
        // The app is opened again.
        let again = LessonDesk(store: NotebookStore(directory: directory), source: source, settings: settings, now: { noon })
        #expect(again.today.map(\.title) == ["אנגלית מתקדמים"])
        again.remove(one.id)
        #expect(again.today.isEmpty)
        #expect(again.own.map(\.title) == ["חדו״א"])
    }

    @Test func whatWasWrittenByHandIsSetAsideWhenItDoesNotRead() throws {
        let directory = tempDirectory(), store = NotebookStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not a list".utf8).write(to: directory.appending(path: "timetable.json"))
        #expect(desk(store, []).own.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
        #expect(names.contains { $0.hasPrefix("timetable.json.corrupt-") })
    }

    /// The timetable, and the notebook of each lesson: both stay as they are, and come back with what was added.
    @Test func aTimetableThatDoesNotOpenComesBackWithWhatWasAddedMeanwhile() async throws {
        let directory = tempDirectory(), first = NotebookStore(directory: directory), notebook = first.create(title: "מחברת")
        let before = desk(first, [])
        await before.keep(OwnLesson(title: "אנגלית", days: [weekday]))
        before.link(lesson("אנגלית", 0, 60), to: notebook.id)
        let files = ["timetable.json", "lessons.json"].map { directory.appending(path: $0) }, held = try files.map { try Data(contentsOf: $0) }
        for file in files { try doesNotOpen(file) }
        let store = NotebookStore(directory: directory, retryEvery: .milliseconds(20)), desk = desk(store, [])
        #expect(desk.own.isEmpty && store.lastError != nil)
        await desk.keep(OwnLesson(title: "חדו״א", days: [weekday]))
        desk.link(lesson("חדו״א", 0, 60), to: notebook.id)
        for (file, held) in zip(files, held) {
            try opensAgain(file)
            #expect(try Data(contentsOf: file) == held)
        }
        try await until { desk.own.count == 2 && desk.notebook(named: "אנגלית") != nil }
        #expect(desk.today.count == 2)
        let again = self.desk(NotebookStore(directory: directory), [])
        #expect(again.own.map(\.title) == ["אנגלית", "חדו״א"])
        #expect(again.notebook(named: "אנגלית")?.id == notebook.id && again.notebook(named: "חדו״א")?.id == notebook.id)
    }

    @Test func aReminderComesOnlyAfterItWasAskedFor() async {
        let rung = Rung(), noon = noon, lessons = [lesson("א", 5, 60), lesson("ב", 60, 120)]
        let source = LessonSource(isAllowed: { true }, ask: { true }, calendars: { [] }, lessons: { _, _ in lessons })
        let desk = LessonDesk(store: NotebookStore(directory: tempDirectory()), source: source, bell: bell(rung), settings: UserDefaults(suiteName: "lessons \(UUID())")!, now: { noon })
        await desk.turnOn()
        #expect(rung.asked == 0)
        #expect(rung.waiting.isEmpty)
        await desk.remind(10)
        #expect(rung.asked == 1)
        // Ten minutes before the first one have already passed.
        #expect(rung.waiting == [Reminder(at: noon.addingTimeInterval(50 * 60), title: "ב", body: "מתחיל ב־13:00")])
        await desk.remind(0)
        #expect(rung.waiting.isEmpty)
        #expect(rung.asked == 1)
    }

    @Test func aLessonByHandHasAReminderOfItsOwn() async {
        let rung = Rung(), noon = noon
        let source = LessonSource(isAllowed: { false }, ask: { false }, calendars: { [] }, lessons: { _, _ in [] })
        let desk = LessonDesk(store: NotebookStore(directory: tempDirectory()), source: source, bell: bell(rung, allowed: false), settings: UserDefaults(suiteName: "lessons \(UUID())")!, now: { noon })
        var one = OwnLesson(title: "אנגלית", days: [weekday], start: 13 * 60, length: 90)
        await desk.keep(one)
        #expect(rung.asked == 0)
        one.remind = 15
        await desk.keep(one)
        #expect(rung.asked == 1)
        #expect(desk.isMuted)
        // Today's, and next week's.
        #expect(rung.waiting.count == 2)
        #expect(rung.waiting.first?.at == noon.addingTimeInterval(45 * 60))
        // With none of its own, it stays quiet also when every other lesson has one.
        one.remind = 0
        await desk.keep(one)
        await desk.remind(10)
        #expect(rung.waiting.isEmpty)
    }

    // MARK: The link of a timetable

    private static func file(_ lines: String...) -> Data {
        Data((["BEGIN:VCALENDAR", "X-WR-CALNAME:מערכת שעות"] + lines + ["END:VCALENDAR"]).joined(separator: "\r\n").utf8)
    }

    private static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text) ?? .distantPast }

    /// The lessons between two days, as the hours they begin at in universal time.
    private func starts(_ data: Data, _ from: String, _ to: String) throws -> [String] {
        let timetable = try #require(Timetable(data, home: .gmt))
        let span = DateInterval(start: Self.date("\(from)T00:00:00Z"), end: Self.date("\(to)T00:00:00Z"))
        return timetable.lessons(in: span).map(\.start).sorted().map { ISO8601DateFormatter().string(from: $0) }
    }

    /// The clock in Israel moved back an hour in the night before 25 October 2026.
    @Test func aLessonThatRepeatsKeepsItsHourWhenTheClockChanges() throws {
        let weekly = Self.file("BEGIN:VEVENT", "UID:1", "SUMMARY:סטטיסטיקה א\\, תרגול", "LOCATION:אולם 101", "DTSTART;TZID=Asia/Jerusalem:20261018T101500", "DTEND;TZID=Asia/Jerusalem:20261018T114500",
                               "RRULE:FREQ=WEEKLY;BYDAY=SU,WE;UNTIL=20261101T235959Z", "BEGIN:VALARM", "TRIGGER:-PT15M", "END:VALARM", "END:VEVENT")
        let starts = try starts(weekly, "2026-10-01", "2026-12-01")
        #expect(starts == ["2026-10-18T07:15:00Z", "2026-10-21T07:15:00Z", "2026-10-25T08:15:00Z", "2026-10-28T08:15:00Z", "2026-11-01T08:15:00Z"])
        let one = try #require(Timetable(weekly)?.lessons(in: DateInterval(start: Self.date("2026-10-18T00:00:00Z"), duration: 86_400)).first)
        #expect(one.title == "סטטיסטיקה א, תרגול")
        #expect(one.place == "אולם 101")
        #expect(one.end.timeIntervalSince(one.start) == 90 * 60)
    }

    @Test func aLessonThatWasTakenOutOrMovedIsNotWhereItWas() throws {
        let row = ["BEGIN:VEVENT", "UID:1", "SUMMARY:א", "DTSTART;TZID=Asia/Jerusalem:20261101T100000", "DURATION:PT1H30M", "RRULE:FREQ=WEEKLY;COUNT=4", "EXDATE;TZID=Asia/Jerusalem:20261108T100000", "END:VEVENT"]
        let moved = ["BEGIN:VEVENT", "UID:1", "SUMMARY:א", "RECURRENCE-ID;TZID=Asia/Jerusalem:20261115T100000", "DTSTART;TZID=Asia/Jerusalem:20261116T120000", "DURATION:PT1H30M", "END:VEVENT"]
        let gone = ["BEGIN:VEVENT", "UID:1", "STATUS:CANCELLED", "RECURRENCE-ID;TZID=Asia/Jerusalem:20261122T100000", "DTSTART;TZID=Asia/Jerusalem:20261122T100000", "END:VEVENT"]
        let data = Data((["BEGIN:VCALENDAR"] + row + moved + gone + ["END:VCALENDAR"]).joined(separator: "\n").utf8)
        let starts = try starts(data, "2026-11-01", "2027-01-01")
        #expect(starts == ["2026-11-01T08:00:00Z", "2026-11-16T10:00:00Z"])
    }

    @Test func otherWaysToWriteATimeAreRead() throws {
        let data = Self.file("BEGIN:VEVENT", "UID:1", "DTSTART:20261102T080000Z", "DTEND:20261102T090000Z", "END:VEVENT",
                             "BEGIN:VEVENT", "UID:2", "DTSTART;TZID=\"Israel Standard Time\":20261103T100000", "END:VEVENT",
                             "BEGIN:VEVENT", "UID:3", "DTSTART;TZID=/example.org/2007/Asia/Jerusalem:20261104T100000", "END:VEVENT",
                             "BEGIN:VEVENT", "UID:4", "DTSTART:20261105T100000", "RRULE:FREQ=DAILY;INTERVAL=2;COUNT=2", "END:VEVENT",
                             "BEGIN:VEVENT", "UID:5", "DTSTART;VALUE=DATE:20261106", "END:VEVENT")
        let starts = try starts(data, "2026-11-01", "2026-12-01")
        #expect(starts == ["2026-11-02T08:00:00Z", "2026-11-03T08:00:00Z", "2026-11-04T08:00:00Z", "2026-11-05T10:00:00Z", "2026-11-07T10:00:00Z"])
        // A repeat that no calendar can hold ends too, and does not stop the app.
        let far = Self.file("BEGIN:VEVENT", "UID:1", "DTSTART:20261102T080000Z", "RRULE:FREQ=WEEKLY;INTERVAL=9223372036854775807", "END:VEVENT")
        #expect(try self.starts(far, "2026-11-01", "2027-12-01") == ["2026-11-02T08:00:00Z"])
        // A line that goes on in the next one, cut in the middle of a letter.
        var cut = Data("BEGIN:VCALENDAR\r\nX-WR-CALNAME:".utf8)
        let name = Data("שעות".utf8)
        cut.append(name.prefix(3))
        cut.append(Data("\r\n ".utf8))
        cut.append(name.dropFirst(3))
        cut.append(Data("\r\nEND:VCALENDAR".utf8))
        #expect(Timetable(cut)?.name == "שעות")
        #expect(Timetable(Data("<html><title>כניסה</title></html>".utf8))?.events.count == nil)
    }

    @Test func aLinkIsTakenAsItIsPasted() {
        #expect(Timetable.address(typed: " webcal://example.org/a.ics?t=1 ")?.absoluteString == "https://example.org/a.ics?t=1")
        #expect(Timetable.address(typed: "http://example.org/a")?.absoluteString == "https://example.org/a")
        #expect(Timetable.address(typed: "מערכת שעות") == nil)
        #expect(Timetable.address(typed: "file:///etc/hosts") == nil)
    }

    /// What the site answers, and when it is asked.
    private final class Site {
        var answer: Data?
        var asked = 0
        var now: Date
        init(_ answer: Data?, now: Date) { (self.answer, self.now) = (answer, now) }
    }

    private func desk(in directory: URL, _ site: Site) -> LessonDesk {
        let source = LessonSource(isAllowed: { false }, ask: { false }, calendars: { [] }, lessons: { _, _ in [] }, fetch: { _ in
            site.asked += 1
            guard let answer = site.answer else { throw URLError(.timedOut) }
            return answer
        })
        return LessonDesk(store: NotebookStore(directory: directory), source: source, settings: UserDefaults(suiteName: "lessons \(UUID())")!, now: { site.now })
    }

    private var todays: Data {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: noon)
        let day = "\((parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0))"
        return Self.file("BEGIN:VEVENT", "UID:1", "SUMMARY:מיקרו", "DTSTART:\(day)T140000", "DTEND:\(day)T153000", "END:VEVENT")
    }

    @Test func aLinkThatStopsAnsweringLeavesWhatItGave() async {
        let directory = tempDirectory(), site = Site(todays, now: noon), first = desk(in: directory, site)
        let trouble = await first.connect("webcal://example.org/a.ics")
        #expect(trouble == nil)
        #expect(first.today.map(\.title) == ["מיקרו"])
        #expect(first.timetables.map(\.name) == ["מערכת שעות"])
        // Within the hour it is not asked again.
        await first.readTimetables()
        #expect(site.asked == 1)
        // Later the site does not answer, also when the app is opened again.
        site.answer = nil
        site.now = noon.addingTimeInterval(2 * 3600)
        let again = desk(in: directory, site)
        await again.readTimetables()
        #expect(again.today.map(\.title) == ["מיקרו"])
        again.disconnect(again.timetables[0].id)
        #expect(again.today.isEmpty)
        #expect(again.timetables.isEmpty)
    }

    @Test func aLinkThatGivesNoTimetableIsNotKept() async {
        let site = Site(nil, now: noon), desk = desk(in: tempDirectory(), site)
        let first = await desk.connect("example.org/a.ics")
        #expect(first == .noAnswer)
        site.answer = Data("<html></html>".utf8)
        let second = await desk.connect("example.org/a.ics")
        #expect(second == .noTimetable)
        let third = await desk.connect("שלום")
        #expect(third == .noAddress)
        #expect(desk.timetables.isEmpty)
    }
}
