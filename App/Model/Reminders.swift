import Foundation
@preconcurrency import UserNotifications

/// A line that comes up on the iPad's screen a while before a lesson.
nonisolated struct Reminder: Equatable, Sendable {
    let at: Date
    let title: String
    let body: String
}

/// What shows the reminders. Nothing is asked of the student before `ask`.
struct Bell {
    var isAllowed: () async -> Bool
    var ask: () async -> Bool
    /// These are the ones that wait from now on, in place of all that waited.
    var set: ([Reminder]) -> Void

    /// Shows none, and asks nothing.
    static var silent: Bell { Bell(isAllowed: { false }, ask: { false }, set: { _ in }) }

    /// The iPad's own. They are kept and shown by the iPad itself, with nothing sent anywhere.
    static func ofDevice() -> Bell {
        Bell(
            isAllowed: { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized },
            ask: { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false },
            set: { reminders in
                let center = UNUserNotificationCenter.current()
                center.removeAllPendingNotificationRequests()
                for reminder in reminders {
                    let content = UNMutableNotificationContent()
                    content.title = reminder.title
                    content.body = reminder.body
                    content.sound = .default
                    let at = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.at)
                    center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content,
                                                     trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false)))
                }
            })
    }
}

/// A reminder that comes while the app is in front, and one that was tapped.
final class ReminderTap: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderTap()
    /// Gets the name of the lesson.
    private var open: (String) -> Void = { _ in }

    /// Before the app has opened, or the tap that opened it is missed.
    func follow(_ open: @escaping (String) -> Void) {
        self.open = open
        UNUserNotificationCenter.current().delegate = self
    }

    /// Over the page it is a line with no sound: the student is in the middle of a word.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let lesson = response.notification.request.content.title
        Task { @MainActor in self.open(lesson) }
        done()
    }
}
