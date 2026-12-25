import Foundation
import SwiftUI

/// The pictures of a search in what was said, and of lessons.
extension Launch {
    /// One word on the slides, in a text on the first of them, and in what was said over them.
    static func seedHeard(_ desk: SoundDesk?, _ store: NotebookStore, in notebook: UUID) {
        guard let desk, let page = store.notebook(notebook)?.livePages.first?.id else { return }
        seedRecordings(desk, in: notebook)
        if store.elements(notebook: notebook, page: page).isEmpty {
            let note = PageElement(frame: CGRect(x: 60, y: 60, width: 260, height: 60), kind: .text(TextBody(string: "מחיר שיווי משקל: לחזור על זה", size: 18)))
            store.save([note], notebook: notebook, page: page)
        }
        guard let sound = desk.shelf.book(notebook).live.first?.clips.first?.sound else { return }
        let said = ["היום נדבר על שיווי משקל בשוק", "כשהמחיר עולה, הכמות המבוקשת יורדת", "ומה עושים היצרנים? הם רוצים למכור יותר", "עד שמגיעים למחיר שבו שתי הכמויות שוות"]
        var words = SoundWords(language: "he-IL", upTo: 24)
        words.lines = said.enumerated().map { .init(from: Double($0) * 6, to: Double($0) * 6 + 5, text: $1) }
        try? JSONEncoder().encode(words).write(to: desk.transcriber.file(sound, in: notebook))
    }

    /// A lesson as it is written in by hand, half done.
    static var ownLesson: OwnLesson { OwnLesson(title: "תרגול במיקרו כלכלה", days: [2, 4], start: 14 * 60, length: 90) }

    /// The lines of a syllabus that have dates in them, all of days to come.
    static var syllabus: String {
        func day(_ after: Int) -> String {
            let parts = (Day(of: .now) + after).parts
            return "\(parts.day).\(parts.month).\(parts.year)"
        }
        return """
        סטטיסטיקה א, דרישות הקורס
        הגשת תרגיל 1: \(day(9)) בשעה 23:59
        שבוע 4, \(day(12)), התפלגות נורמלית ומשפט הגבול המרכזי
        בוחן אמצע, \(day(26)), 10:00
        הגשת עבודה מסכמת בזוגות, כולל ניתוח נתונים וקובץ נלווה, עד \(day(40))
        מבחן מועד א: \(day(58)) בשעה 9:00, מועד ב: \(day(83)) בשעה 9:00
        """
    }

    /// Before the desk reads it: two lessons by hand, and a timetable that was connected.
    static func seedTimetable() {
        struct Kept: Encodable {
            let version = 1
            let own: [OwnLesson], links: [TimetableLink], dates: [OwnDate]
        }
        guard let url = URL(string: "https://example.org/timetable.ics") else { return }
        let own = [OwnLesson(title: "סטטיסטיקה א", days: [1, 3], start: 10 * 60, length: 90, remind: 10), OwnLesson(title: "אנגלית", days: [5], start: 12 * 60, length: 120)]
        let kept = Kept(own: own, links: [TimetableLink(url: url, name: "מערכת שעות, סמסטר א", read: .now)],
                        dates: [("בוחן אמצע", "סטטיסטיקה א", 1, 600), ("הגשת תרגיל 4", "מיקרו כלכלה", 5, 1439), ("מבחן מועד א", "חדו״א ב", 19, 540)].map {
                            OwnDate(title: $0.0, course: $0.1, day: (Day(of: .now) + $0.2).name, minute: $0.3, remind: 1)
                        })
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(kept).write(to: directory.appending(path: "timetable.json"))
    }
}
