import Foundation

// What the opening has of the platform: the lesson that is next, for a student who connected, and
// the way to an account, for one who learns for a degree and has none.

extension SederDesk {
    /// The lesson the student is in, or the first one after it. Nil when none is known of.
    var next: PenToday.Lesson? {
        guard isShown else { return nil }
        let now = now()
        return kept.today?.lessons.filter { $0.ends > now }.min { $0.starts < $1.starts }
    }

    /// The file of a lesson, when it is on the iPad already.
    func brought(for lesson: PenToday.Lesson) -> URL? {
        file(of: lesson).flatMap { ties.hashes[$0.id] }.flatMap { cache?.file($0) }
    }

    /// ponytail: the platform has only a waiting list. When it takes students in, this is "להירשם"
    /// and the page of signing up.
    static let signUp = (way: "לרשימת ההמתנה", page: "join")

    /// Whether the first screen offers an account: once more after three notebooks were written in,
    /// to whoever was not offered one and answered.
    static func offersSignUp(_ store: NotebookStore, state: SederConnection.State, settings: UserDefaults) -> Bool {
        guard state == .signedOut, settings.bool(forKey: OpeningAnswers.forDegree), !settings.bool(forKey: OpeningAnswers.wasOffered) else { return false }
        return store.liveNotebooks.lazy.filter { book in
            !book.isSample && book.livePages.contains { store.isWritten($0.id, in: book.id) }
        }.prefix(3).count == 3
    }
}

extension Words {
    /// "שישה קורסים מהסמסטר הזה."
    static func coursesHere(_ count: Int) -> String {
        let numbers = ["שלושה", "ארבעה", "חמישה", "שישה", "שבעה", "שמונה", "תשעה", "עשרה"]
        return switch count {
        case 1: "קורס אחד מהסמסטר הזה."
        case 2: "שני קורסים מהסמסטר הזה."
        case 3...10: "\(numbers[count - 3]) קורסים מהסמסטר הזה."
        default: "\(count) קורסים מהסמסטר הזה."
        }
    }

    /// "סטטיסטיקה א, היום ב־12:15, חדר 204"
    static func meeting(_ lesson: PenToday.Lesson, course: String, now: Date) -> String {
        let hour = SaveState.time(lesson.starts)
        let when = lesson.starts <= now ? "עכשיו, מ־\(hour)" : "\(day(lesson.starts, from: now)) ב־\(hour)"
        return [course, when, place(lesson.room)].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// A room that is only a number says what it is.
    static func place(_ room: String?) -> String {
        let room = (room ?? "").trimmingCharacters(in: .whitespaces)
        return !room.isEmpty && room.allSatisfy(\.isNumber) ? "חדר \(room)" : room
    }

    /// "היום", "מחר", "יום ראשון"
    static func day(_ date: Date, from now: Date) -> String {
        switch Day(of: date).number - Day(of: now).number {
        case 0: "היום"
        case 1: "מחר"
        default: weekday(date)
        }
    }

    private static func weekday(_ date: Date) -> String {
        let name = Day.weekdays[Calendar(identifier: .gregorian).component(.weekday, from: date) - 1]
        return name == "שבת" ? name : "יום \(name)"
    }
}
