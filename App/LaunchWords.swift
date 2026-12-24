import PencilKit
import SwiftUI

/// The pages of the pictures of typed text: its styles and formulas, the blocks that are put on a
/// page whole, and English handwriting that is read.
extension Launch {
    static func seedWords(_ store: NotebookStore) -> UUID? {
        let title = "מיקרו כלכלה · סיכום"
        if let made = store.liveNotebooks.first(where: { $0.title == title }) { return made.id }
        let notebook = store.create(title: title)
        store.addPage(to: notebook.id)
        store.addPage(to: notebook.id)
        guard let pages = store.notebook(notebook.id)?.livePages, pages.count == 3 else { return nil }
        store.save([PageElement(frame: CGRect(x: 60, y: 60, width: 640, height: 900), kind: .text(summary))], notebook: notebook.id, page: pages[0].id)
        store.save(blocks, notebook: notebook.id, page: pages[1].id)
        store.save(PKDrawing(strokes: writing("THE COST", at: CGPoint(x: 90, y: 150)) + writing("Y=2X+3", at: CGPoint(x: 90, y: 330))),
                   notebook: notebook.id, page: pages[2].id)
        return notebook.id
    }

    /// The page a picture is about, and what on it is chosen.
    static func words(_ screen: String, among elements: [PageElement]) -> PageElement? {
        switch screen {
        case "words-cell": elements.first { $0.text?.table != nil }
        case "words-code": elements.first { $0.text?.code != nil }
        case "words-graph": elements.first { $0.text?.graph != nil }
        default: elements.first
        }
    }

    static func wordsPage(_ screen: String) -> Int {
        switch screen {
        case "words-cell", "words-code", "words-graph", "words-blocks": 1
        case "words-hand": 2
        default: 0
        }
    }

    private static var summary: TextBody {
        let rows: [(String, TextBody.Line.Style?)] = [
            ("ביקוש והיצע", .title), ("שיווי משקל", .heading),
            ("הכמות המבוקשת שווה לכמות המוצעת. המחיר שבו זה קורה הוא $P^*$, ומשפט ישן נמחק.", nil),
            ("$Q_d = \\frac{a - P}{b} = \\sqrt{\\sum_{i=1}^{n} x_i^2}$", nil),
            ("גמישות", .subheading),
            ("גמישות הביקוש היא השינוי באחוזים בכמות, חלקי השינוי באחוזים במחיר.", .quote),
            ("• מוצר חיוני: $|E| < 1$", nil), ("• מוצר מותרות: $|E| > 1$", nil),
            ("Demand is called elastic when a small change in price moves a lot of it.", nil),
            ("הנתונים מן ההרצאה השלישית", .caption),
        ]
        var text = TextBody(string: rows.map(\.0).joined(separator: "\n"), size: 18, rightToLeft: true)
        for (row, line) in rows.enumerated() where line.1 != nil { text.lines[row] = TextBody.Line(style: line.1) }
        text.lines[8] = TextBody.Line(spacing: 1.5, rightToLeft: false)
        func dress(_ words: String, _ edit: (inout TextBody.Look) -> Void) {
            text.take(text.dressed((text.string as NSString).range(of: words), edit))
        }
        dress("שווה לכמות המוצעת") { $0.behind = TextLook.marker }
        dress("ומשפט ישן נמחק") { $0.struck = true }
        dress("elastic") { $0.italic = true }
        let letters = text.string as NSString
        var (spans, from) = ([TextBody.Span](), 0)
        while case let open = letters.range(of: "$", range: NSRange(location: from, length: letters.length - from)), open.location != NSNotFound {
            let close = letters.range(of: "$", range: NSRange(location: open.location + 1, length: letters.length - open.location - 1))
            guard close.location != NSNotFound else { break }
            spans.append(TextBody.Span(start: open.location, length: close.location + 1 - open.location))
            from = close.location + 1
        }
        text.read(formulas: spans)
        return text
    }

    private static var blocks: [PageElement] {
        var table = TableBody(rows: 4, columns: 3, width: 640, like: TextBody(string: "", size: 18))
        for (row, cells) in [["שוק", "מחיר", "כמות"], ["חלב", "6.2", "1,400"], ["לחם", "8.1", "920"], ["ביצים, תבנית של 12", "13.6", "310"]].enumerated() {
            for (column, cell) in cells.enumerated() { table[.init(row: row, column: column)].string = cell }
        }
        var code = TextBody(code: .python, like: TextBody(string: "", size: 16))
        code.string = "def surplus(price, demand):\n    # what buyers gain\n    total = 0\n    for worth in demand:\n        if worth > price:\n            total += worth - price\n    return total\n\nprint(\"surplus:\", surplus(4, [9, 7, 3]))"
        var graph = GraphBody("10 - x", "x^2 / 4", "(4, 6)")
        (graph.nameX, graph.nameY, graph.special) = ("Q", "P", true)
        return [
            PageElement(frame: CGRect(x: 60, y: 60, width: 640, height: 200), kind: .text(TextBody(.table(table), size: 18))),
            PageElement(frame: CGRect(x: 60, y: 300, width: 640, height: 260), kind: .text(code), z: 1),
            PageElement(frame: CGRect(x: 100, y: 590, width: 560, height: 400), kind: .text(TextBody(.graph(graph))), z: 2),
        ]
    }

    /// Capital letters of straight lines, as a careful hand writes them.
    static func writing(_ words: String, at start: CGPoint, size: CGFloat = 50) -> [PKStroke] {
        let shapes: [Character: [[(CGFloat, CGFloat)]]] = [
            "C": [arc(60, 300)], "O": [arc(0, 360)],
            "E": [[(0.6, 0), (0, 0), (0, 1), (0.6, 1)], [(0, 0.5), (0.5, 0.5)]],
            "H": [[(0, 0), (0, 1)], [(0.6, 0), (0.6, 1)], [(0, 0.5), (0.6, 0.5)]],
            "L": [[(0, 0), (0, 1), (0.6, 1)]],
            "S": [[(0.6, 0.1), (0.4, 0), (0.15, 0.05), (0.05, 0.25), (0.2, 0.45), (0.45, 0.55), (0.6, 0.75), (0.5, 0.95), (0.25, 1), (0, 0.9)]],
            "T": [[(0, 0), (0.7, 0)], [(0.35, 0), (0.35, 1)]],
            "X": [[(0, 0), (0.6, 1)], [(0.6, 0), (0, 1)]],
            "Y": [[(0, 0), (0.3, 0.5)], [(0.6, 0), (0.3, 0.5), (0.3, 1)]],
            "=": [[(0.05, 0.4), (0.6, 0.4)], [(0.05, 0.65), (0.6, 0.65)]],
            "+": [[(0.05, 0.55), (0.6, 0.55)], [(0.32, 0.28), (0.32, 0.82)]],
            "2": [[(0.02, 0.25), (0.12, 0.05), (0.35, 0), (0.55, 0.12), (0.55, 0.35), (0.3, 0.65), (0, 1), (0.6, 1)]],
            "3": [[(0.05, 0.08), (0.35, 0), (0.55, 0.15), (0.5, 0.38), (0.25, 0.47), (0.5, 0.55), (0.6, 0.75), (0.45, 0.96), (0.2, 1), (0, 0.9)]],
        ]
        return words.enumerated().flatMap { i, letter in
            (shapes[letter] ?? []).map { line in
                let corners = line.map { CGPoint(x: start.x + (CGFloat(i) + $0.0) * size, y: start.y + $0.1 * size) }
                // Each side in many points: a path through its corners alone would round them.
                let points = zip(corners, corners.dropFirst()).flatMap { a, b in
                    (0...8).map { CGPoint(x: a.x + (b.x - a.x) * CGFloat($0) / 8, y: a.y + (b.y - a.y) * CGFloat($0) / 8) }
                }
                return stroke(points, PKInk(.pen, color: blue), width: 4)
            }
        }
    }

    private static func arc(_ from: CGFloat, _ to: CGFloat) -> [(CGFloat, CGFloat)] {
        (0...24).map { step in
            let angle = (from + (to - from) * CGFloat(step) / 24) * .pi / 180
            return (0.35 + 0.35 * cos(angle), 0.5 - 0.5 * sin(angle))
        }
    }
}
