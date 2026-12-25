import CoreGraphics
import Foundation

/// A Markdown file as a notebook of typed text: its headings, lists, quotes, code and tables as
/// the page has them, and the spaces between them. Nothing it names is fetched: of a picture the
/// words are kept, and a link leads out only when it is touched.
nonisolated enum MarkdownFile {
    static let endings = ["md", "markdown"]
    static func reads(_ url: URL) -> Bool { endings.contains(url.pathExtension.lowercased()) }

    enum Failure: LocalizedError {
        case unreadable, tooLong

        var errorDescription: String? {
            switch self {
            case .unreadable: "אין בקובץ טקסט שאפשר לקרוא."
            case .tooLong: "הקובץ ארוך מדי. אפשר לחלק אותו לכמה קבצים ולהוסיף אותם."
            }
        }
    }

    /// One line of the notebook, or one row of a table: the cells in their places.
    enum Row: Hashable, Sendable {
        case line(TextBody)
        case cells([TextBody], table: Int, row: Int, isHeader: Bool)
    }

    /// The letters of a page of paper, at the width a page has here.
    static let size: CGFloat = 16

    /// The lines of the file, an empty one between two blocks. After a heading there is none.
    static func rows(of markdown: String) throws -> [Row] {
        // The sign that stands for a formula is no letter of a file.
        let clean = markdown.replacingOccurrences(of: Formula.mark, with: " ")
        let read = try AttributedString(markdown: clean, options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible))
        var rows: [Row] = [], begun: Set<Int> = [], outermost: Int?, afterHeading = true
        for (intent, range) in read.runs[\.presentationIntent] {
            let parts = intent?.components ?? [] // the innermost first
            var line = TextBody.Line(), mark = "", deep = 0
            var table: (id: Int, columns: Int)?, place = (row: 0, id: 0, column: 0)
            for (at, part) in parts.enumerated() {
                switch part.kind {
                case .header(let level): line.style = level == 1 ? .title : level == 2 ? .heading : .subheading
                case .codeBlock: line.style = .code
                case .blockQuote: line.style = line.style ?? .quote
                case .listItem(let number):
                    deep += 1
                    if deep == 1, begun.insert(part.identity).inserted {
                        mark = parts.dropFirst(at + 1).first?.kind == .orderedList ? "\(number). " : TextList.bullet + " "
                    }
                case .table(let columns): table = (part.identity, min(columns.count, TableBody.most.column))
                case .tableHeaderRow: (place.row, place.id) = (0, part.identity)
                case .tableRow(let row): (place.row, place.id) = (max(1, row), part.identity)
                case .tableCell(let column): place.column = column
                default: break // a paragraph, a list as a whole, a line across the page
                }
            }
            line.indent = min(max(0, deep - 1), TextBody.Line.deepest)

            let isNew = parts.last?.identity == nil || parts.last?.identity != outermost
            if isNew, !afterHeading { rows.append(.line(TextBody(string: "", size: size))) }
            outermost = parts.last?.identity
            afterHeading = [.title, .heading, .subheading].contains(line.style)

            var lines = Self.lines(of: read[range])
            if let table {
                guard place.column < table.columns else { continue }
                if case .cells(var cells, table.id, place.id, let isHeader) = rows.last {
                    cells[place.column] = joined(lines)
                    rows[rows.count - 1] = .cells(cells, table: table.id, row: place.id, isHeader: isHeader)
                } else {
                    var cells = Array(repeating: TextBody(string: "", size: size), count: table.columns)
                    cells[place.column] = joined(lines)
                    rows.append(.cells(cells, table: table.id, row: place.id, isHeader: place.row == 0))
                }
                continue
            }
            // Code ends with the end of its last line.
            if lines.count > 1, lines.last?.string.isEmpty == true { lines.removeLast() }
            if !mark.isEmpty { lines[0] = marked(lines[0], mark) }
            rows += lines.map { text -> Row in
                var text = text
                if line != TextBody.Line() { text.lines[0] = line }
                return .line(text)
            }
        }
        return rows
    }

    /// The line with the mark of its list. A box to tick is a mark of its own.
    private static func marked(_ line: TextBody, _ mark: String) -> TextBody {
        let boxes = ["[ ] ": TextList.box, "[x] ": TextList.ticked, "[X] ": TextList.ticked]
        let box = boxes.first { line.string.hasPrefix($0.key) && line.runs.allSatisfy { $0.start >= 4 } }
        let mark = box.map { $0.value + " " } ?? mark, cut = box == nil ? 0 : 4
        var marked = TextBody(string: mark + line.string.dropFirst(cut), size: line.size)
        marked.take(line.runs.map { .init(start: $0.start - cut + mark.utf16.count, length: $0.length, look: $0.look) })
        return marked
    }

    /// The letters of a block with how they look, each of its lines by itself. There is always one.
    private static func lines(of block: AttributedSubstring) -> [TextBody] {
        var lines: [(string: String, runs: [TextBody.Run])] = [("", [])]
        for run in block.runs {
            let inline = run.inlinePresentationIntent ?? []
            var string = String(block[run.range].characters), look = TextBody.Look()
            // Signs of a web page within a line are not words, and one of them ends the line.
            if inline.contains(.inlineHTML) { string = string.lowercased().hasPrefix("<br") ? "\n" : "" }
            (look.bold, look.italic) = (inline.contains(.stronglyEmphasized), inline.contains(.emphasized))
            (look.code, look.struck) = (inline.contains(.code), inline.contains(.strikethrough))
            if let link = run.link, ["http", "https", "mailto", "tel"].contains(link.scheme?.lowercased()) { look.link = link.absoluteString }
            for (at, part) in string.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
                if at > 0 { lines.append(("", [])) }
                guard !part.isEmpty else { continue }
                let last = lines.count - 1
                if look != TextBody.Look() { lines[last].runs.append(.init(start: lines[last].string.utf16.count, length: part.utf16.count, look: look)) }
                lines[last].string += part
            }
        }
        return lines.map { line in
            var text = TextBody(string: line.string, size: size)
            text.take(line.runs)
            return text
        }
    }

    /// Lines as one text, each read from the side its own first letter says.
    static func joined(_ lines: [TextBody]) -> TextBody {
        var whole = TextBody(string: lines.map(\.string).joined(separator: "\n"), size: size), runs: [TextBody.Run] = [], start = 0
        for (at, text) in lines.enumerated() {
            runs += text.runs.map { .init(start: $0.start + start, length: $0.length, look: $0.look) }
            var line = text.lines[0] ?? TextBody.Line()
            if text.rightToLeft != whole.rightToLeft, line.style != .code, !text.string.isEmpty { line.rightToLeft = text.rightToLeft }
            if line != TextBody.Line() { whole.lines[at] = line }
            start += text.string.utf16.count + 1
        }
        whole.take(runs)
        return whole
    }
}

#if canImport(UIKit)
nonisolated extension MarkdownFile {
    /// Between the letters and the edges of the page.
    private static let edge: CGFloat = 56
    private static let room = CGSize(width: PageGeometry.size.width - 2 * edge, height: PageGeometry.size.height - 2 * edge)
    private static let mostPages = 500, mostBytes = 5_000_000

    /// Lays the file out as a notebook in a new folder, which the caller deletes.
    @concurrent static func open(_ url: URL) async throws -> CopyFound {
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= mostBytes else { throw Failure.tooLong }
        let data = try Data(contentsOf: url)
        var other: NSString?
        if String(data: data, encoding: .utf8) == nil { NSString.stringEncoding(for: data, encodingOptions: nil, convertedString: &other, usedLossyConversion: nil) }
        guard let text = String(data: data, encoding: .utf8) ?? other as String? else { throw Failure.unreadable }
        let pages = try Self.pages(of: rows(of: text))
        guard pages.contains(where: { !$0.isEmpty }) else { throw Failure.unreadable }

        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: "arrived-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            var files: [String: CopyRecord.Stamp] = [:]
            let made = try pages.map { elements in
                try Task.checkCancellation()
                let page = Page(id: UUID(), paper: .blank, paperColor: .white, revision: 1, elementsRevision: 1)
                let place = PageFiles(folder: folder, page: page.id).url(.elements), data = try PageElements.encode(elements)
                try data.write(to: place)
                files[place.lastPathComponent] = CopyRecord.Stamp(size: data.count, date: .now)
                return page
            }
            let title = String(url.deletingPathExtension().lastPathComponent.prefix(200))
            return CopyFound(folder: folder, record: CopyRecord(notebook: Notebook(id: UUID(), title: title, created: .now, modified: .now, pages: made), subjects: [], files: files))
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    /// What goes on each page: the lines one under another until it is full.
    static func pages(of rows: [Row]) throws -> [[PageElement]] {
        var pages: [[Row]] = [[]], left = room.height
        for row in rows.flatMap(fitting) {
            let isEmpty = if case .line(let text) = row { text.string.isEmpty } else { false }
            let height = Self.height(of: row)
            if height > left, !pages[pages.count - 1].isEmpty {
                try Task.checkCancellation()
                guard pages.count < mostPages else { throw Failure.tooLong }
                pages.append([])
                left = room.height
            }
            if isEmpty, pages[pages.count - 1].isEmpty { continue }
            pages[pages.count - 1].append(row)
            left -= height
        }
        return pages.map(elements)
    }

    /// A line with nothing on it is as high as one with a letter.
    private static let empty = TextLayout(TextBody(string: "א", size: size), width: room.width).height

    private static func height(of row: Row) -> CGFloat {
        switch row {
        case .line(let text): text.string.isEmpty ? empty : TextLayout(text, width: room.width).height
        case .cells: TableLayout(table([row])).size.height
        }
    }

    /// A line higher than a page is two, parted at a space.
    /// ponytail: a cell higher than a page is left as it is; part it too if such a table ever comes.
    private static func fitting(_ row: Row) -> [Row] {
        guard case .line(let text) = row, text.string.utf16.count > 500, height(of: row) > room.height else { return [row] }
        let letters = text.string as NSString, length = letters.length
        let space = letters.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(location: 0, length: length / 2)).location
        let middle = space == NSNotFound ? letters.rangeOfComposedCharacterSequence(at: length / 2).location : space + 1
        let first = text.part(NSRange(location: 0, length: middle))
        var second = text.part(NSRange(location: middle, length: length - middle))
        (second.lines, second.rightToLeft) = (text.lines, text.rightToLeft)
        return fitting(.line(first)) + fitting(.line(second))
    }

    private static func table(_ rows: [Row]) -> TableBody {
        let rows = rows.compactMap { row -> (cells: [TextBody], isHeader: Bool)? in
            if case .cells(let cells, _, _, let isHeader) = row { (cells, isHeader) } else { nil }
        }
        let words = rows.flatMap { $0.cells.map(\.string) }.joined(separator: " ")
        var table = TableBody(rows: rows.count, columns: rows.first?.cells.count ?? 1, width: room.width, header: rows.first?.isHeader ?? false,
                              rightToLeft: TextBody.startsRightToLeft(words) ?? true)
        for (row, across) in rows.enumerated() {
            for (column, cell) in across.cells.enumerated() { table[.init(row: row, column: column)] = cell }
        }
        return table
    }

    /// The lines of a page as one text, and each table between them as a table.
    private static func elements(_ rows: [Row]) -> [PageElement] {
        func id(of row: Row) -> Int? { if case .cells(_, let table, _, _) = row { table } else { nil } }
        var elements: [PageElement] = [], top = edge, rest = rows[...]
        while let first = rest.first {
            let group = rest.prefix { id(of: $0) == id(of: first) }
            rest = rest.dropFirst(group.count)
            let body: TextBody, height: CGFloat
            if id(of: first) != nil {
                let table = Self.table(Array(group))
                (body, height) = (TextBody(.table(table), size: size), TableLayout(table).size.height)
            } else {
                var lines = group.compactMap { if case .line(let text) = $0 { text } else { nil } }
                while lines.last?.string.isEmpty == true { lines.removeLast() }
                while lines.first?.string.isEmpty == true { lines.removeFirst() }
                guard !lines.isEmpty else { continue }
                body = joined(lines)
                height = TextLayout(body, width: room.width).height
            }
            elements.append(PageElement(frame: CGRect(x: edge, y: top, width: room.width, height: height), kind: .text(body), z: elements.count))
            top += height + size
        }
        return elements
    }
}
#endif
