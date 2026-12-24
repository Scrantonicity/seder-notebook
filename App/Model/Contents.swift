import Foundation
import PDFKit

/// One line of the table of contents a PDF carries.
nonisolated struct OutlineEntry: Sendable, Equatable {
    let title: String
    /// 0-based page in that PDF.
    let slide: Int
    /// 0 for a chapter, and one more for every step in.
    let level: Int
}

/// One line of the contents of a notebook, on the page it leads to.
nonisolated struct ContentsLine: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let page: UUID
    /// The page's place in the notebook, from 1.
    let number: Int
    let level: Int
    /// Lines lie under this one, and can be put away.
    let hasLines: Bool
}

/// The contents of a notebook: the tables of the PDFs brought into it, on the pages where their
/// slides are now. The student's bookmarks stand beside them on screen.
nonisolated enum Contents {
    /// A deeper step of a PDF's table is left out: three fit beside a page.
    static let levels = 3

    /// The table of the PDF in `file`, read off the main actor. Empty for a PDF that has none.
    @concurrent static func outline(of file: URL) async -> [OutlineEntry] {
        PDFDocument(url: file).map(entries(of:)) ?? []
    }

    static func entries(of document: PDFDocument) -> [OutlineEntry] {
        func under(_ parent: PDFOutline, _ level: Int) -> [OutlineEntry] {
            guard level < levels else { return [] }
            return (0..<parent.numberOfChildren).flatMap { index -> [OutlineEntry] in
                guard let child = parent.child(at: index) else { return [] }
                let rest = under(child, level + 1)
                let destination = child.destination ?? (child.action as? PDFActionGoTo)?.destination
                let title = (child.label ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
                // A chapter that leads nowhere itself leads to the first line under it.
                guard let slide = destination?.page.map(document.index(for:)) ?? rest.first?.slide,
                      (0..<document.pageCount).contains(slide), !title.isEmpty else { return rest }
                return [OutlineEntry(title: title, slide: slide, level: level)] + rest
            }
        }
        return document.outlineRoot.map { under($0, 0) } ?? []
    }

    /// The PDFs of a notebook, in the order their slides stand in it.
    static func sources(_ pages: [Page]) -> [String] {
        var seen = Set<String>()
        return pages.compactMap { $0.background?.source }.filter { seen.insert($0).inserted }
    }

    /// The lines of the tables, each on the first page that shows its slide. A line whose slide is
    /// no longer in the notebook is left out. `pages`: the notebook's pages that are not in the trash.
    static func lines(_ tables: [(source: String, entries: [OutlineEntry])], pages: [Page]) -> [ContentsLine] {
        var places: [String: [Int: (page: UUID, number: Int)]] = [:]
        for (index, page) in pages.enumerated() {
            guard let slide = page.background, places[slide.source]?[slide.pageIndex] == nil else { continue }
            places[slide.source, default: [:]][slide.pageIndex] = (page.id, index + 1)
        }
        var lines: [ContentsLine] = []
        for table in tables {
            let there = table.entries.compactMap { entry in places[table.source]?[entry.slide].map { (entry: entry, place: $0) } }
            for (index, line) in there.enumerated() {
                let hasLines = index + 1 < there.count && there[index + 1].entry.level > line.entry.level
                lines.append(ContentsLine(id: lines.count, title: line.entry.title, page: line.place.page, number: line.place.number,
                                          level: line.entry.level, hasLines: hasLines))
            }
        }
        return lines
    }

    /// The headings the student typed, page after page and down each page, as lines beside those of
    /// the PDFs. Their ids are below zero, so that none is one of a PDF's.
    @concurrent static func headings(of pages: [(id: UUID, file: URL)]) async -> [ContentsLine] {
        let found = pages.enumerated().flatMap { index, page in
            headings(in: PageElements.read(page.file)).map { (title: $0.title, level: $0.level, page: page.id, number: index + 1) }
        }
        return found.enumerated().map { index, line in
            ContentsLine(id: -1 - index, title: line.title, page: line.page, number: line.number, level: line.level,
                         hasLines: index + 1 < found.count && found[index + 1].level > line.level)
        }
    }

    static func headings(in elements: [PageElement]) -> [(title: String, level: Int)] {
        elements.filter { $0.text != nil }.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }.flatMap { element -> [(title: String, level: Int)] in
            guard let text = element.text, text.lines.values.contains(where: { step(of: $0.style) != nil }) else { return [] }
            return text.string.components(separatedBy: "\n").enumerated().compactMap { place, words in
                let title = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard !title.isEmpty, let level = step(of: text.lines[place]?.style) else { return nil }
                return (title, level)
            }
        }
    }

    /// How deep a heading stands; nil for a line that is not one.
    private static func step(of style: TextBody.Line.Style?) -> Int? {
        switch style {
        case .title: 0
        case .heading: 1
        case .subheading: 2
        default: nil
        }
    }

    /// The lines on screen: those under a line in `closed` are put away.
    static func shown(_ lines: [ContentsLine], closed: Set<Int>) -> [ContentsLine] {
        var under: Int?
        return lines.filter { line in
            if let level = under, line.level > level { return false }
            under = closed.contains(line.id) ? line.level : nil
            return true
        }
    }
}
