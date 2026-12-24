import Foundation
import PDFKit
import Testing
@testable import SederNotebook

/// The contents of a notebook: the tables of its PDFs, and the names of its bookmarks.
@MainActor
struct ContentsTests {
    private func slide(_ index: Int, of source: String = "ab12.pdf") -> Page {
        Page(id: UUID(), paper: .blank, paperColor: .white,
             background: PageBackground(source: source, pageIndex: index, slideRect: CGRect(x: 0, y: 0, width: 768, height: 432)))
    }

    @Test func aTableIsReadStepByStepAndALineThatLeadsNowhereTakesTheFirstUnderIt() async throws {
        let document = PDFDocument()
        for index in 0..<4 { document.insert(PDFPage(), at: index) }
        func line(_ title: String, _ page: Int?, in parent: PDFOutline) -> PDFOutline {
            let line = PDFOutline()
            line.label = title
            if let page, let place = document.page(at: page) { line.destination = PDFDestination(page: place, at: .zero) }
            parent.insertChild(line, at: parent.numberOfChildren)
            return line
        }
        let root = PDFOutline()
        let supply = line("היצע\n וביקוש", nil, in: root)
        let curve = line("עקומת הביקוש", 1, in: supply)
        let shift = line("תזוזה", 2, in: curve)
        _ = line("עמוק מדי", 2, in: shift)
        _ = line("סיכום", 3, in: root)
        document.outlineRoot = root

        let expected = [OutlineEntry(title: "היצע וביקוש", slide: 1, level: 0), OutlineEntry(title: "עקומת הביקוש", slide: 1, level: 1),
                        OutlineEntry(title: "תזוזה", slide: 2, level: 2), OutlineEntry(title: "סיכום", slide: 3, level: 0)]
        #expect(Contents.entries(of: document) == expected)

        // And as it is read from the file.
        let file = tempDirectory().appending(path: "table.pdf")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #expect(document.write(to: file))
        #expect(await Contents.outline(of: file) == expected)
        #expect(await Contents.outline(of: file.appendingPathExtension("none")).isEmpty)
    }

    @Test func aLineLeadsToTheFirstPageOfItsSlideAndGoesWithIt() {
        let entries = [OutlineEntry(title: "א", slide: 0, level: 0), OutlineEntry(title: "ב", slide: 1, level: 1),
                       OutlineEntry(title: "ג", slide: 2, level: 1), OutlineEntry(title: "ד", slide: 3, level: 0)]
        // The third slide was taken out, and the second is there twice.
        let pages = [Page(id: UUID(), paper: .lined, paperColor: .white), slide(0), slide(1), slide(1), slide(3), slide(0, of: "cd34.pdf")]
        #expect(Contents.sources(pages) == ["ab12.pdf", "cd34.pdf"])
        let lines = Contents.lines([("ab12.pdf", entries), ("cd34.pdf", [OutlineEntry(title: "ה", slide: 0, level: 0)])], pages: pages)
        #expect(lines.map(\.title) == ["א", "ב", "ד", "ה"])
        #expect(lines.map(\.number) == [2, 3, 5, 6])
        #expect(lines.map(\.page) == [pages[1], pages[2], pages[4], pages[5]].map(\.id))
        #expect(lines.map(\.hasLines) == [true, false, false, false])
        #expect(Contents.shown(lines, closed: [0]).map(\.title) == ["א", "ד", "ה"])
        #expect(Contents.shown(lines, closed: []) == lines)
    }

    @Test func aBookmarkKeepsItsNameAcrossALaunchAndIsNoChangeToThePage() throws {
        let directory = tempDirectory()
        let store = NotebookStore(directory: directory)
        let id = store.create(title: "מיקרו").id
        let page = try #require(store.notebook(id)?.pages.first)
        store.nameBookmark("  לפני המבחן ", page: page.id, in: id)
        let named = try #require(NotebookStore(directory: directory).notebook(id)?.pages.first)
        #expect(named.bookmarkName == "לפני המבחן")
        #expect(named.revision == page.revision)
        #expect(named.turned().page.bookmarkName == "לפני המבחן")
        store.nameBookmark(" ", page: page.id, in: id)
        #expect(store.notebook(id)?.pages.first?.bookmarkName == nil)
        // An index an earlier build wrote has no names.
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(named)) as? [String: Any])
        old["bookmarkName"] = nil
        #expect(try JSONDecoder().decode(Page.self, from: JSONSerialization.data(withJSONObject: old)).bookmarkName == nil)
    }
}
