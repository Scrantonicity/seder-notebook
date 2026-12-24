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
}
