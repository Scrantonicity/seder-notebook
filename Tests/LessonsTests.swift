import Foundation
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
        #expect([-16, -15, 0, 59, 60].map { one.standing(at: noon.addingTimeInterval($0 * 60)) } == [.later, .soon, .now, .now, .over])
    }
}
