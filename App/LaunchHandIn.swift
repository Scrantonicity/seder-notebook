import PencilKit
import UIKit

/// Assignments in the made-up platform (`LaunchPlatform.swift`), for the pictures and the tests:
/// "platform-assign" the first screen with one that was not opened, one that changed after its file went
/// out, one whose file went out and one that was marked, and "platform-assign-half" the same in a narrow
/// window, and "-locked" with the second of them under a password; "-solve", "-solve-half" and "-changed" the notebook of the first; "-sheet" its file before it
/// goes out, "-again" when one went out before, "-marked" when that one was marked, "-trouble" with a page
/// that cannot be read and a strip of tape, and "-after" when it has just gone out.
extension Launch {
    static let assigning: String? = sample.flatMap { $0.hasPrefix("platform-assign") ? String($0.dropFirst("platform-assign".count)) : nil }

    static func assignments(_ statistics: UUID, _ economics: UUID, _ learning: UUID) -> [PenToday.Due] {
        let today = Calendar.current.startOfDay(for: .now), file = UUID(), other = UUID()
        func due(_ key: String, _ course: UUID, _ title: String, in days: Int, _ file: UUID?) -> PenToday.Due {
            let day = Calendar.current.date(byAdding: .day, value: days, to: today) ?? today
            return .init(key: key, course: course, title: title, due: day + 86_340, day: nil, material: file)
        }
        return [due("fresh", statistics, "מטלה 4: מבחני השערות", in: 3, file),
                due("changed", economics, "תרגיל 5: עקומות אדישות וקו התקציב", in: 1, other),
                due("out", learning, "Project proposal", in: 6, nil),
                due("marked", statistics, "מטלה 3: דגימה", in: 2, file)]
    }

    /// Opens and solves them as a student does, up to where the picture wants each. The first
    /// assignment's notebook, when the picture is of it.
    static func assign(_ desk: SederDesk, _ store: NotebookStore) async -> UUID? {
        guard let assigning else { return nil }
        let dates = desk.dates().filter { $0.id != "fresh" }, first = desk.dates().first { $0.id == "fresh" }
        for date in dates {
            guard let id = await solve(date, desk, store) else { continue }
            goOut(id, store)
            if date.id == "changed" { write([700], id, page: 0, store) }
            if date.id == "marked" { store.markHandedIn(true, in: id) }
            if date.id == "changed", assigning == "-locked" { seedLock(store, on: id) }
        }
        guard !["", "-half", "-locked"].contains(assigning), let first, let id = await solve(first, desk, store) else { return nil }
        if ["-changed", "-again", "-after", "-marked"].contains(assigning) { goOut(id, store) }
        if ["-changed", "-again"].contains(assigning) { write([760, 800], id, page: 1, store) }
        if assigning == "-marked" { store.markHandedIn(true, in: id) }
        if assigning == "-trouble", let pages = store.notebook(id)?.livePages, pages.count > 2 {
            try? Data(repeating: 7, count: 4000).write(to: store.files(notebook: id, page: pages[1].id).url(.ink))
            if let strip = TapeBody.laid(along: [CGPoint(x: 120, y: 420), CGPoint(x: 620, y: 420)], width: 40, colour: ToolKind.tapeColours[0], pattern: .plain) {
                store.save([strip], notebook: id, page: pages[2].id)
            }
        }
        return id
    }

    private static func solve(_ date: CourseDate, _ desk: SederDesk, _ store: NotebookStore) async -> UUID? {
        guard let id = await desk.open(assignment: date) else { return nil }
        for _ in 0..<100 where store.isArriving(id) { try? await Task.sleep(for: .milliseconds(100)) }
        for page in 0..<(store.notebook(id)?.ownPages.count ?? 0) { write([330, 380, 430], id, page: page, store) }
        // One page to solve on, and the empty one that waits after it.
        if store.addWaitingPage(to: id), let last = store.notebook(id)?.livePages.count { write([150, 200, 250, 300], id, page: last - 1, store) }
        store.addWaitingPage(to: id)
        return id
    }

    private static func write(_ lines: [CGFloat], _ id: UUID, page: Int, _ store: NotebookStore) {
        guard let pages = store.notebook(id)?.livePages, pages.indices.contains(page) else { return }
        let old = store.drawing(notebook: id, page: pages[page].id)
        let new = lines.flatMap { scribble(from: CGPoint(x: 660, y: $0), length: 300 + $0.truncatingRemainder(dividingBy: 170), height: 12) }
        store.save(PKDrawing(strokes: old.strokes + new), notebook: id, page: pages[page].id)
    }

    private static func goOut(_ id: UUID, _ store: NotebookStore) {
        if let notebook = store.notebook(id) { store.wentOut(id, pages: notebook.stamps, name: nil) }
    }

    /// Three pages with a question on each and room to answer, as a lecturer writes them.
    static func assignmentPages() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "sample-assignment.pdf")
        let right = NSMutableParagraphStyle()
        (right.alignment, right.baseWritingDirection, right.lineSpacing) = (.right, .rightToLeft, 5)
        func write(_ text: String, size: CGFloat, y: CGFloat, bold: Bool = false) {
            (text as NSString).draw(in: CGRect(x: 56, y: y, width: 483, height: 200), withAttributes: [
                .font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular), .foregroundColor: UIColor.black, .paragraphStyle: right])
        }
        let questions = [
            "במדגם מקרי של 36 סטודנטים נמצא ממוצע של 74.5 שעות לימוד בסמסטר. סטיית התקן באוכלוסייה היא 12. בדקו ברמת מובהקות של 5% את ההשערה שהתוחלת גדולה מ־70.",
            "חשבו רווח סמך ברמה של 95% לתוחלת שעות הלימוד, והסבירו מה היה קורה לרווח אילו המדגם היה גדול פי ארבעה.",
            "הסבירו מהי טעות מסוג ראשון ומהי טעות מסוג שני בשאלה 1, ומה הקשר בין הסיכוי לכל אחת מהן.",
        ]
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).writePDF(to: url) { context in
            for (i, question) in questions.enumerated() {
                context.beginPage()
                if i == 0 { write("מטלה 4: מבחני השערות", size: 20, y: 48, bold: true) }
                write("שאלה \(i + 1)", size: 14, y: 96, bold: true)
                write(question, size: 12.5, y: 122)
            }
        }
        return url
    }
}
