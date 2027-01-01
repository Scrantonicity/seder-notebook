import Foundation
import os
@preconcurrency import UserNotifications

/// A line that comes up on the iPad's screen at its time: before a lesson, or as a round of study ends.
nonisolated struct Reminder: Equatable, Sendable {
    let at: Date
    let title: String
    let body: String
}

/// What the app keeps waiting at the iPad, by what rang it. Each kind sets and takes away its own
/// lines only: the lessons are planned anew whenever the app comes to the front, also while a round
/// of study runs.
nonisolated enum Ring: String, CaseIterable {
    case lesson, timer

    /// How many of one kind may wait: the iPad holds 64 for an app.
    static let most = 64
    func name(_ number: Int) -> String { "\(rawValue).\(number)" }
    func owns(_ name: String) -> Bool { name.hasPrefix(rawValue + ".") }

    /// Of the names that wait, those of a build that gave each line a name of its own and took all
    /// of them away at once. Nobody would take them away now.
    static func left(among names: [String]) -> [String] { names.filter { name in !allCases.contains { $0.owns(name) } } }

    /// A lesson is at an hour of the day; a round ends so many seconds from now, whatever the clock says then.
    func request(_ number: Int, _ reminder: Reminder, now: Date = Date()) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        let trigger: UNNotificationTrigger = switch self {
        case .lesson: UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.at), repeats: false)
        case .timer: UNTimeIntervalNotificationTrigger(timeInterval: max(1, reminder.at.timeIntervalSince(now)), repeats: false)
        }
        return UNNotificationRequest(identifier: name(number), content: content, trigger: trigger)
    }
}

/// The iPad's list of lines that wait.
struct Waiting {
    /// In the place of one of the same name.
    var add: (UNNotificationRequest) -> Void
    var remove: ([String]) -> Void
    var names: () async -> [String]

    static var ofDevice: Waiting {
        Waiting(add: { UNUserNotificationCenter.current().add($0) },
                remove: { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: $0) },
                names: { await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier) })
    }
}

/// What shows the reminders. Nothing is asked of the student before `ask`.
struct Bell {
    var isAllowed: () async -> Bool
    var ask: () async -> Bool
    /// These are the ones that wait from now on, in place of all of its kind that waited.
    var set: ([Reminder]) -> Void

    /// Shows none, and asks nothing.
    static var silent: Bell { Bell(isAllowed: { false }, ask: { false }, set: { _ in }) }

    /// The iPad's own. They are kept and shown by the iPad itself, with nothing sent anywhere.
    static func ofDevice(_ ring: Ring = .lesson, _ waiting: Waiting = .ofDevice) -> Bell {
        Bell(
            isAllowed: { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized },
            ask: { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false },
            set: { reminders in
                let reminders = reminders.prefix(Ring.most)
                for (number, reminder) in reminders.enumerated() { waiting.add(ring.request(number, reminder)) }
                waiting.remove((reminders.count..<Ring.most).map(ring.name))
                // Only once the lessons have lines of their own in the place of the old ones.
                guard ring == .lesson else { return }
                Task {
                    let old = Ring.left(among: await waiting.names())
                    if !old.isEmpty { waiting.remove(old) }
                }
            })
    }
}

/// A reminder that comes while the app is in front, and one that was tapped.
final class ReminderTap: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderTap()
    /// Gets the name of the lesson.
    private var open: (String) -> Void = { _ in }

    /// How many cards of the timer are on the screen: there the end of a round is said on the card.
    nonisolated static let cards = OSAllocatedUnfairLock(initialState: 0)

    /// Before the app has opened, or the tap that opened it is missed.
    func follow(_ open: @escaping (String) -> Void) {
        self.open = open
        UNUserNotificationCenter.current().delegate = self
    }

    /// The name of the lesson a line was about. A line of the timer only brings the app to the front.
    nonisolated static func lesson(of request: UNNotificationRequest) -> String? {
        Ring.timer.owns(request.identifier) ? nil : request.content.title
    }

    /// Over the page it is a line with no sound: the student is in the middle of a word.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done(Ring.timer.owns(notification.request.identifier) && Self.cards.withLock { $0 > 0 } ? [] : [.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        if let lesson = Self.lesson(of: response.notification.request) { Task { @MainActor in self.open(lesson) } }
        done()
    }
}
