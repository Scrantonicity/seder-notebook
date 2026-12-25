import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// A Markdown file comes in with what its signs mean, and none of its words is lost on the way.
@MainActor
struct MarkdownTests {
    private static let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Files/summary.md")

    private func texts(_ rows: [MarkdownFile.Row]) -> [TextBody] {
        rows.compactMap { if case .line(let text) = $0 { text } else { nil } }
    }

    @Test func theSignsBecomeWhatTheyMean() throws {
        let rows = try MarkdownFile.rows(of: String(contentsOf: Self.file, encoding: .utf8)), lines = texts(rows)
        func line(_ start: String) throws -> TextBody { try #require(lines.first { $0.string.hasPrefix(start) }, "\(lines.map(\.string))") }

        #expect(lines.first?.string == "היצע וביקוש" && lines.first?.lines[0]?.style == .title)
        #expect(try line("מה מזיז").lines[0]?.style == .heading && line("Example").lines[0]?.style == .subheading)
        #expect(try line("עקומת").lines[0]?.style == .quote)
        // Lists: the mark is of the text, and a list in a list stands in.
        #expect(try line("• הכנסה").lines[0] == nil && line("• מוצר תחליפי").lines[0]?.indent == 1)
        #expect(try line("1. ").string == "1. מסמנים את שיווי המשקל" && line("2. ").string == "2. מזיזים עקומה אחת")
        #expect(try line("☑").string == "☑ לקרוא את פרק 3" && line("☐").string == "☐ לפתור את תרגיל 4")
        // Code keeps its lines and the spaces they start with.
        let code = lines.filter { $0.lines[0]?.style == .code }.map(\.string)
        #expect(code == ["def revenue(price, quantity):", "    return price * quantity"])

        let first = try line("המחיר")
        func look(_ word: String) -> TextBody.Look? {
            let place = (first.string as NSString).range(of: word)
            return first.runs.first { $0.start == place.location && $0.length == place.length }?.look
        }
        #expect(look("הכמות המבוקשת")?.bold == true && look("כמות המוצעת")?.italic == true && look("price")?.code == true)
        #expect(look("באתר הקורס")?.link == "https://example.com/course")

        let cells = rows.compactMap { if case .cells(let cells, _, _, let isHeader) = $0 { (cells.map(\.string), isHeader) } else { nil } }
        #expect(cells.map(\.0) == [["מחיר", "כמות", "פדיון"], ["10", "50", "500"], ["20", "30", "600"]] && cells.map(\.1) == [true, false, false])
        // A space between blocks, not within a list, and none under a heading.
        let strings = lines.map(\.string), list = try #require(strings.firstIndex(of: "• הכנסה של הצרכנים"))
        #expect(strings[list - 1] == "מה מזיז את העקומה" && strings[list + 1] == "• מחיר של מוצר אחר" && strings[list - 2].isEmpty)
    }

    @Test func whatIsNotSafeOrNotWordsIsLeftOut() throws {
        let rows = texts(try MarkdownFile.rows(of: "[run](javascript:alert(1)) ![תרשים](https://example.com/x.png)<br>סוף \u{FFFC}"))
        #expect(rows.allSatisfy { $0.runs.allSatisfy { $0.look.link == nil && $0.look.formula == nil } })
        #expect(rows.map(\.string).joined().contains("תרשים") && rows.last?.string.hasPrefix("סוף") == true && !rows.map(\.string).joined().contains(Formula.mark))
        #expect(try MarkdownFile.rows(of: "").isEmpty)
    }

#if canImport(UIKit)
    @Test func aLongFileFillsPagesAndKeepsEveryWord() async throws {
        let words = (1...6000).map { "מילה\($0)" }
        // One paragraph longer than a page, then many short ones.
        let text = words.prefix(1500).joined(separator: " ") + "\n\n" + words.dropFirst(1500).map { $0 }.joined(separator: "\n\n")
        let url = tempDirectory().appending(path: "סיכום ארוך.md")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)

        let store = NotebookStore(directory: tempDirectory())
        let picked = await PickedFiles.open([url], ours: false)
        #expect(picked.hasNotebooks && picked.files.isEmpty && picked.unread == 0)
        let id = try #require(await picked.bring(into: store).first?.id)
        let notebook = try #require(store.notebook(id))
        #expect(notebook.title == "סיכום ארוך" && notebook.pages.count > 10)

        var read: [Substring] = []
        for page in notebook.pages {
            let elements = PageElements.read(PageFiles(folder: store.folder(id), page: page.id).url(.elements))
            #expect(!elements.isEmpty && elements.allSatisfy { $0.frame.maxY <= PageGeometry.size.height - 20 }, "\(elements.map(\.frame))")
            read += elements.flatMap { ($0.text?.string ?? "").split(whereSeparator: \.isWhitespace) }
        }
        #expect(read.map(String.init) == words)
    }

    @Test func aTableIsATableAndWhatIsNotTextIsRefused() async throws {
        let found = try await MarkdownFile.open(Self.file)
        defer { try? FileManager.default.removeItem(at: found.folder) }
        let elements = found.record.notebook.pages.flatMap { PageElements.read(PageFiles(folder: found.folder, page: $0.id).url(.elements)) }
        let tables = elements.compactMap { $0.text?.table }, table = try #require(tables.first)
        #expect(table.rows.count == 3 && table.columns.count == 3 && table.header && table.rightToLeft)
        #expect(elements.first?.text?.lines[0]?.style == .title && elements.last?.text?.string == "סוף הסיכום.")
        // One under another, with nothing on anything else.
        for (above, below) in zip(elements, elements.dropFirst()) { #expect(above.frame.maxY < below.frame.minY || below.frame.minY == elements[0].frame.minY) }

        let empty = tempDirectory().appending(path: "ריק.md")
        try FileManager.default.createDirectory(at: empty.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("\n\n".utf8).write(to: empty)
        let picked = await PickedFiles.open([empty], ours: false)
        #expect(!picked.hasNotebooks && picked.unread == 1 && picked.refusal == "אין בקובץ טקסט שאפשר לקרוא.")
    }
#endif
}
