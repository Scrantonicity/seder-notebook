import Foundation
import Testing
@preconcurrency import UserNotifications
@testable import SederNotebook

/// The iPad's list of waiting lines, made up.
@MainActor struct RemindersTests {
    final class List {
        var waits: [String: UNNotificationRequest] = [:]
        var waiting: Waiting {
            Waiting(add: { self.waits[$0.identifier] = $0 },
                    remove: { for name in $0 { self.waits[name] = nil } },
                    names: { Array(self.waits.keys) })
        }
        var titles: [String] { waits.values.map(\.content.title).sorted() }
    }

    private func line(_ title: String, in minutes: Double = 30) -> Reminder {
        Reminder(at: Date(timeIntervalSinceNow: minutes * 60), title: title, body: "")
    }

    /// The lessons are planned anew each time the app comes to the front.
    @Test func theLessonsLeaveTheTimersLines() {
        let list = List(), lessons = Bell.ofDevice(.lesson, list.waiting), timer = Bell.ofDevice(.timer, list.waiting)
        lessons.set([line("א"), line("ב")])
        timer.set([line("סבב"), line("הפסקה")])
        lessons.set([line("ג")])
        #expect(list.titles == ["ג", "הפסקה", "סבב"])
        lessons.set([])
        #expect(list.titles == ["הפסקה", "סבב"])
        timer.set([])
        #expect(list.waits.isEmpty)
    }

    @Test func theTimerLeavesTheLessonsLines() {
        let list = List(), lessons = Bell.ofDevice(.lesson, list.waiting), timer = Bell.ofDevice(.timer, list.waiting)
        lessons.set([line("א"), line("ב")])
        timer.set([line("סבב")])
        timer.set([])
        #expect(list.titles == ["א", "ב"])
    }

    /// An older build gave each line a name of its own. They go once the lessons are planned, so that
    /// a lesson is not told twice; a timer that starts before that takes away none of them.
    @Test func whatAnOlderBuildLeftGoes() async throws {
        let list = List()
        for title in ["א", "ב"] {
            let content = UNMutableNotificationContent()
            content.title = title
            list.waiting.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
        Bell.ofDevice(.timer, list.waiting).set([line("סבב")])
        #expect(list.titles == ["א", "ב", "סבב"])
        Bell.ofDevice(.lesson, list.waiting).set([line("א")])
        try await until { list.waits.keys.sorted() == [Ring.lesson.name(0), Ring.timer.name(0)] }
    }

    @Test func aTapOnTheTimersLineOpensNoLesson() {
        #expect(ReminderTap.lesson(of: Ring.timer.request(0, line("סטטיסטיקה"))) == nil)
        #expect(ReminderTap.lesson(of: Ring.lesson.request(0, line("סטטיסטיקה"))) == "סטטיסטיקה")
        // One that an older build left, and is tapped after the update.
        let content = UNMutableNotificationContent()
        content.title = "סטטיסטיקה"
        #expect(ReminderTap.lesson(of: UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) == "סטטיסטיקה")
    }

    /// Another time zone, or a clock that was set, does not move the end of a round.
    @Test func aRoundEndsSoManySecondsFromNow() throws {
        let now = Date.now
        let trigger = try #require(Ring.timer.request(0, Reminder(at: now.addingTimeInterval(2700), title: "", body: ""), now: now).trigger as? UNTimeIntervalNotificationTrigger)
        #expect(trigger.timeInterval == 2700)
        #expect(Ring.lesson.request(0, line("א")).trigger is UNCalendarNotificationTrigger)
    }
}
