import Foundation

/// The pages of a course's file that the platform has no PDF of. Made on the iPad: nothing in the
/// file runs, and nothing it names is fetched.
nonisolated enum CoursePages {
    /// The kinds that become pages, and the ending each has on the disk.
    static let endings = [
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "docx",
        "application/msword": "doc",
        "application/vnd.openxmlformats-officedocument.presentationml.presentation": "pptx",
        "text/markdown": "md",
        "text/plain": "txt",
        "image/png": "png",
        "image/jpeg": "jpg",
    ]

    /// Nil for a kind that is not known here.
    static func ending(of mime: String?) -> String? {
        mime?.split(separator: ";").first.flatMap { endings[$0.trimmingCharacters(in: .whitespaces).lowercased()] }
    }

    /// Letters alone never come to more than this.
    private static let most = 5_000_000

    /// The lines of a text. Of Markdown its signs are what they mean, and `$x^2$` is a formula.
    static func rows(of data: Data, isMarkdown: Bool) throws -> [MarkdownFile.Row] {
        guard data.count <= most else { throw MarkdownFile.Failure.tooLong }
        guard let text = text(of: data), text.contains(where: { !$0.isWhitespace }) else { throw MarkdownFile.Failure.unreadable }
        guard isMarkdown else {
            // The sign that stands for a formula is no letter of a file.
            return text.replacingOccurrences(of: Formula.mark, with: " ").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .map { .line(TextBody(string: String($0), size: MarkdownFile.size)) }
        }
        let (marked, formulas) = CourseFormulas.taken(from: text)
        let read = try MarkdownFile.rows(of: marked)
        // The side of a table is that of its first letter, as where its columns start.
        var tables: [Int: Bool] = [:]
        for case .cells(let cells, let table, _, _) in read where tables[table] == nil {
            tables[table] = TextBody.startsRightToLeft(cells.map(\.string).joined(separator: " "))
        }
        var side = true, columns: [Int: Bool] = [:]
        return read.map { row in
            switch row {
            case .line(let line): return .line(CourseFormulas.put(formulas, in: line, side: &side))
            case .cells(let cells, let table, let at, let isHeader):
                return .cells(cells.enumerated().map { column, cell in
                    // A formula or a number has no letter to say where it starts: it is under the heading of its column.
                    let starts = TextBody.startsRightToLeft(cell.string)
                    if isHeader { columns[column] = starts ?? tables[table] ?? true }
                    var start = starts ?? columns[column] ?? true
                    var made = CourseFormulas.put(formulas, in: cell, side: &start)
                    made.rightToLeft = start
                    return made
                }, table: table, row: at, isHeader: isHeader)
            }
        }
    }

    /// Nil for what is no text.
    /// ponytail: of the old one-byte encodings only the Hebrew one, and the western one for bytes it has not.
    static func text(of data: Data) -> String? {
        let isWide = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        let hebrew = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsHebrew.rawValue)))
        let read = isWide ? String(data: data, encoding: .utf16)
            : String(data: data, encoding: .utf8) ?? String(data: data, encoding: hebrew) ?? String(data: data, encoding: .windowsCP1252)
        guard let read, !read.contains("\0") else { return nil }
        // Before the first letter it would keep a heading from being one.
        return read.hasPrefix("\u{FEFF}") ? String(read.dropFirst()) : read
    }
}

/// The formulas in a Markdown file. While its signs are read each is one letter that no file has,
/// so what is in a formula is never taken for a sign.
nonisolated enum CourseFormulas {
    private static let first: UInt16 = 0xE000, most = 6400

    /// Read from the start on, so whatever comes first holds what is in it: a block of code, a word
    /// of code, a sign that was escaped, and only then a formula, `$$…$$`, `$…$`, `\(…\)` or `\[…\]`.
    /// A dollar with a space inside it, or a digit after it, is money, and so is one that opens right
    /// after a digit: "5$-10$". Only a power, an index or a command says it is not: "10$^3$", "90$^\circ$".
    /// "2$x$" can be read both ways, and stays whole as it was typed.
    /// ponytail: a formula in code that is only indented by four spaces is still a formula.
    private static let signs = try? NSRegularExpression(pattern: #"""
        ^[\ \t>]*(`{3,}(?!`)(?=[^`\n]*$)|~{3,})[^\n]*+(?:\n(?![\ \t>]*\1)[^\n]*+)*+(?:\n[\ \t>]*\1[^\n]*+)?
        |(?<!`)(`+)(?!`)[^\n]{1,2000}?(?<!`)\2(?!`)
        |\\[\\$]
        |\$\$([^`$]{1,2000})\$\$
        |(?<=\d)\$[A-Za-z][^`$\s]*\$(?!\d)
        |(?:(?<!\d)|(?=\$[\\^_]))\$(?![\s$])([^`$\n]{1,500})(?<![\s\\])\$(?!\d)
        |\\\(([^\n]{1,500}?)\\\)
        |\\\[([\s\S]{1,2000}?)\\\]
        """#, options: [.anchorsMatchLines, .allowCommentsAndWhitespace])

    static func taken(from markdown: String) -> (markdown: String, formulas: [String]) {
        // A letter of a font of its own, as some programs leave for a bullet, shows as an empty box.
        let text = String(String.UnicodeScalarView(markdown.unicodeScalars.map { (0xE000...0xF8FF).contains($0.value) ? " " : $0 })) as NSString
        var formulas: [String] = [], made = "", from = 0
        for found in signs?.matches(in: text as String, range: NSRange(location: 0, length: text.length)) ?? [] {
            guard let way = (3...6).first(where: { found.range(at: $0).location != NSNotFound }), formulas.count < most else { continue }
            let latex = text.substring(with: found.range(at: way)).components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            guard isFormula(latex, way), let letter = Unicode.Scalar(first + UInt16(formulas.count)) else { continue }
            made += text.substring(with: NSRange(location: from, length: found.range.location - from)) + String(Character(letter))
            from = NSMaxRange(found.range)
            formulas.append(latex)
        }
        return (made + text.substring(from: from), formulas)
    }

    /// One that cannot be read here stays as it was typed.
    private static func isFormula(_ latex: String, _ way: Int) -> Bool {
        guard !latex.isEmpty, (try? Formula(latex)) != nil else { return false }
        switch way {
        case 3: return true
        case 4: return latex.contains("\\") || TextBody.startsRightToLeft(latex) != true // "5$ או 6$"
        // In a plain text these are only escaped brackets: "\[1\]", "\(א\)", "\(see page 3\)".
        default: return latex.contains { "\\^_=".contains($0) } || latex.wholeMatch(of: #/[A-Za-z\u{370}-\u{3FF}]/#) != nil
        }
    }

    /// The text with its formulas in their places. `side` is the side of the line before: a line that is
    /// only a formula has no letter to say where it starts.
    static func put(_ formulas: [String], in text: TextBody, side: inout Bool) -> TextBody {
        let starts = TextBody.startsRightToLeft(text.string)
        side = starts ?? side
        let places = text.string.utf16.enumerated().filter { $0.element >= first && $0.element < first + UInt16(formulas.count) }
        guard !places.isEmpty else { return text }
        var made = text
        made.string = String(String.UnicodeScalarView(text.string.unicodeScalars.map {
            $0.value >= UInt32(first) && $0.value < UInt32(first) + UInt32(formulas.count) ? "\u{FFFC}" : $0
        }))
        made.rightToLeft = starts ?? side
        for (at, letter) in places {
            made.take(made.dressed(NSRange(location: at, length: 1)) { $0.formula = formulas[Int(letter - first)] })
        }
        return made
    }
}

#if canImport(UIKit)
import ImageIO
import UIKit

nonisolated extension CoursePages {
    /// The file as a PDF, in a new temporary file that is the caller's. Throws, and leaves nothing
    /// behind, when there is nothing to show.
    @MainActor static func pdf(of original: URL) async throws -> URL {
        if let office = OfficeFile(original) { return try await office.pages(of: original) }
        return try await drawn(original)
    }

    /// Away from the main actor: a long text and a large picture take longer than a pencil waits.
    @concurrent private static func drawn(_ original: URL) async throws -> URL {
        let made = FileManager.default.temporaryDirectory.appending(path: "course-\(UUID().uuidString).pdf")
        do {
            let data = try Data(contentsOf: original, options: .mappedIfSafe)
            if ["png", "jpg"].contains(original.pathExtension) { try draw(picture: data, to: made) } else {
                try draw(rows: rows(of: data, isMarkdown: original.pathExtension == "md"), to: made)
            }
            return made
        } catch {
            try? FileManager.default.removeItem(at: made)
            throw error
        }
    }

    /// The most dots a picture's page has: over a sheet of paper, 350 to the inch. A long narrow picture keeps its share.
    static let mostDots = 4096.0 * 4096

    /// One with more dots is made smaller as it is read. Whole it can be more than the iPad's memory, out of a small file.
    private static func image(of data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let said = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (said[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let height = (said[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else { return nil }
        guard width * height > mostDots else { return UIImage(data: data) }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: Int(max(width, height) * (mostDots / (width * height)).squareRoot())]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    /// One page, as large as the picture, which goes in as it came: small writing in it stays sharp.
    private static func draw(picture data: Data, to url: URL) throws {
        guard let image = image(of: data), image.size.width >= 1, image.size.height >= 1 else { throw ImportError.unreadable }
        let page = CGRect(origin: .zero, size: image.size)
        try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { context in
            context.beginPage()
            image.draw(in: page)
        }
    }

    private static func draw(rows: [MarkdownFile.Row], to url: URL) throws {
        let pages = try MarkdownFile.pages(of: rows)
        guard pages.contains(where: { !$0.isEmpty }) else { throw MarkdownFile.Failure.unreadable }
        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: PageGeometry.size)).writePDF(to: url) { context in
            for elements in pages {
                autoreleasepool {
                    context.beginPage()
                    PageImage.drawBackground(Page(id: UUID(), paper: .blank, paperColor: .white, revision: 1, elementsRevision: 1),
                                             source: nil, elements: elements, in: context.cgContext)
                }
            }
        }
    }
}
#else
extension CoursePages {
    static func pdf(of original: URL) async throws -> URL { throw ImportError.unreadable }
}
#endif
