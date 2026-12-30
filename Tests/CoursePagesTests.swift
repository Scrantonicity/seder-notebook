import Foundation
import Testing
@testable import SederNotebook

/// What a course's text says is read as it was meant: its letters, its signs and its formulas.
@MainActor struct CoursePagesTests {
    private func rows(_ text: String, isMarkdown: Bool = true) throws -> [MarkdownFile.Row] { try CoursePages.rows(of: Data(text.utf8), isMarkdown: isMarkdown) }
    private func lines(_ text: String, isMarkdown: Bool = true) throws -> [TextBody] {
        try rows(text, isMarkdown: isMarkdown).compactMap { if case .line(let text) = $0 { text } else { nil } }
    }
    private func formulas(_ text: TextBody) -> [String] { text.runs.compactMap(\.look.formula) }
    private func formulas(in text: String) throws -> [String] { try lines(text).flatMap(formulas) }

    @Test func theKindsThatBecomePages() {
        #expect(CoursePages.ending(of: "text/plain; charset=utf-8") == "txt" && CoursePages.ending(of: "IMAGE/PNG") == "png")
        #expect(CoursePages.ending(of: "application/msword") == "doc")
        #expect(CoursePages.ending(of: nil) == nil && CoursePages.ending(of: "application/zip") == nil && CoursePages.ending(of: "") == nil)
    }

    // MARK: Formulas

    @Test func aFormulaStandsInItsPlaceInTheLine() throws {
        let line = try #require(try lines("השונות היא $\\sigma^2$ והתוחלת $\\mu$, עם price").first)
        #expect(line.string == "השונות היא \u{FFFC} והתוחלת \u{FFFC}, עם price" && line.rightToLeft)
        #expect(formulas(line) == ["\\sigma^2", "\\mu"])
        let places = line.runs.filter { $0.look.formula != nil }
        #expect(places.allSatisfy { $0.length == 1 && (line.string as NSString).substring(with: NSRange(location: $0.start, length: 1)) == "\u{FFFC}" })
    }

    /// Stars and lines in a formula are its own, and are not marks of the text.
    @Test func whatIsInAFormulaIsNoSignOfMarkdown() throws {
        let line = try #require(try lines("**חשוב**: $a_1 * b_1 + a_2 * b_2$ בסוף").first)
        #expect(formulas(line) == ["a_1 * b_1 + a_2 * b_2"] && line.string == "חשוב: \u{FFFC} בסוף")
        #expect(line.runs.contains { $0.look.bold == true } && !line.runs.contains { $0.look.italic == true })
    }

    @Test(arguments: [("$$\n\\frac{a}{b}\n$$", "\\frac{a}{b}"), ("\\[ x = 1 \\]", "x = 1"), ("נוסחה \\(x^2\\) בשורה", "x^2"), ("$$x+y$$", "x+y"),
                      ("$5$", "5"), ("x=$5$", "5"), ("10$^3$ מטר", "^3"), ("90$^\\circ$", "^\\circ"), ("\\(x\\)", "x")])
    func everyWayOfWritingOne(_ text: String, _ latex: String) throws {
        #expect(try formulas(in: text) == [latex])
    }

    @Test(arguments: ["עולה $5 או $6", "בין $5-$6 לכוס", "5$ או 6$", "\\$x\\$", "`$x$`", "```\n$x$\n```", "~~~\n$x$\n~~~", "ראו \\[1\\]", "\\(ראו עמוד 3\\)", "$ x $", "$$ $$",
                      "5$-10$", "100$, 200$ ו-300$", "100$/200$", "A costs 5$,B costs 6$", "2$x$", "\\(א\\)"])
    func whatIsNoFormula(_ text: String) throws {
        #expect(try formulas(in: text).isEmpty)
    }

    /// Money and code stay as they were typed.
    @Test func whatIsNoFormulaIsNotChanged() throws {
        for text in ["עולה $5 או $6", "5$-10$", "100$, 200$ ו-300$", "2$x$,3$y$"] { #expect(try lines(text).first?.string == text) }
        #expect(try lines("\\(א\\) ראשית").first?.string == "(א) ראשית")
        #expect(try lines("```\nlet $a = $b\n```").first?.string == "let $a = $b")
        let mixed = try #require(try lines("קוד `$x$` ואז $y$").first)
        #expect(mixed.string == "קוד $x$ ואז \u{FFFC}" && formulas(mixed) == ["y"])
    }

    @Test func aFormulaInATableIsInItsCell() throws {
        let cells = try rows("| שם | נוסחה |\n|---|---|\n| שונות | $\\sigma^2$ |").compactMap { if case .cells(let cells, _, _, _) = $0 { cells } else { nil } }
        #expect(cells.count == 2 && cells.last?.map(\.string) == ["שונות", "\u{FFFC}"] && cells.last.map { formulas($0[1]) } == ["\\sigma^2"])
    }

    /// A cell with no letter is on the side of its column's heading, or of the table: never of the cell
    /// before it. The lines after the table are not on the side of its last cell.
    @Test(arguments: [("| רמת סמך | $z$ | English |\n|---|---|---|\n| 90% | $1.645$ | two sided |\n| 95% | 1.96 | two sided |", [[true, true, false], [true, true, false], [true, true, false]]),
                      ("| מדד | value | $n$ |\n|---|---|---|\n| ממוצע | $12.5$ | 3 |\n| $s$ | 4 | $5$ |", [[true, false, true], [true, false, true], [true, false, true]]),
                      ("| $x$ | $y$ |\n|---|---|\n| $1$ | two |", [[false, false], [false, false]]),
                      ("| $x$ | $y$ |\n|---|---|\n| $1$ | $2$ |", [[true, true], [true, true]])])
    func aColumnIsOnOneSide(_ table: String, _ sides: [[Bool]]) throws {
        let read = try rows("שורה\n\n\(table)\n\n$$x^2$$")
        #expect(read.compactMap { if case .cells(let cells, _, _, _) = $0 { cells.map(\.rightToLeft) } else { nil } } == sides)
        #expect(read.compactMap { if case .line(let line) = $0, !line.string.isEmpty { line.rightToLeft } else { nil } } == [true, true])
    }

    /// A line that is only a formula has no letter to say on which side it starts.
    @Test func aLoneFormulaStartsWhereTheLineBeforeItDoes() throws {
        #expect(try lines("The variance is\n\n$$x^2$$").last?.rightToLeft == false)
        #expect(try lines("השונות היא\n\n$$x^2$$").last?.rightToLeft == true)
    }

    @Test func aFileOfManyFormulasIsRead() throws {
        let text = (0..<3000).map { "שורה \($0): $x_{\($0)}$" }.joined(separator: "\n\n")
        let read = try lines(text).flatMap(formulas)
        #expect(read.count == 3000 && read.last == "x_{2999}")
    }

    // MARK: Letters

    @Test func aPlainTextIsAsItWasTyped() throws {
        let read = try lines("# לא כותרת\n  *כוכבית* $x$\n\nEnglish 12", isMarkdown: false)
        #expect(read.map(\.string) == ["# לא כותרת", "  *כוכבית* $x$", "", "English 12"])
        #expect(read[0].rightToLeft && !read[3].rightToLeft && read.allSatisfy { $0.runs.isEmpty })
    }

    /// Notepad, and an editor of twenty years ago.
    @Test func theOldEncodingsOfHebrew() throws {
        let old = Data([0xF9, 0xEC, 0xE5, 0xED, 0x20, 0x31]) // "שלום 1" in one byte a letter
        #expect(CoursePages.text(of: old) == "שלום 1")
        #expect(CoursePages.text(of: Data([0xEF, 0xBB, 0xBF]) + Data("# שלום".utf8)) == "# שלום")
        let wide = try #require("שלום".data(using: .utf16))
        #expect(CoursePages.text(of: wide) == "שלום")
        let other = try #require("שלום".data(using: .utf16BigEndian))
        #expect(CoursePages.text(of: Data([0xFE, 0xFF]) + other) == "שלום")
    }

    @Test func whatIsNoTextDoesNotOpen() {
        for data in [Data(), Data(" \n \n".utf8), Data([0, 1, 2, 3])] {
            #expect(throws: MarkdownFile.Failure.unreadable) { try CoursePages.rows(of: data, isMarkdown: true) }
            #expect(throws: MarkdownFile.Failure.unreadable) { try CoursePages.rows(of: data, isMarkdown: false) }
        }
        #expect(throws: MarkdownFile.Failure.tooLong) { try CoursePages.rows(of: Data(repeating: 65, count: 5_000_001), isMarkdown: false) }
    }
}

#if canImport(UIKit)
import PDFKit
import UIKit

/// The pages themselves, of every kind the platform gives. One at a time: a test looks at what the
/// others would leave behind, and the pictures are kept beside those of the screens.
@Suite(.serialized) @MainActor struct CoursePagesMadeTests {
    private static let files = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Files")
    private let folder = tempDirectory()
    /// The first file of a run can wait minutes for the system's reader to start, and that is no fault of the file.
    private static let warm = Task {
        if let made = try? await CoursePages.pdf(of: files.appending(path: "lecture.docx")) { try? FileManager.default.removeItem(at: made) }
    }

    init() async throws {
        OfficeFile.patience = .seconds(240) // of what is read, not of how fast the machine is
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        await Self.warm.value
    }

    private func leftovers() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path(percentEncoded: false)).filter { $0.hasPrefix("course-") || $0.hasPrefix("office-") })
    }

    /// The file under a name the cache would give it, its pages, and pictures of the first of them.
    private func pages(of data: Data, as ending: String, picture: String) async throws -> PDFDocument {
        let original = folder.appending(path: "\(String(repeating: "a", count: 64)).\(ending)")
        try data.write(to: original)
        let made = try await CoursePages.pdf(of: original)
        defer { try? FileManager.default.removeItem(at: made) }
        #expect(try Data(contentsOf: original) == data, "it is the cache's, and stays as it was")
        let document = try #require(PDFDocument(data: try Data(contentsOf: made)))
        let place = Self.files.deletingLastPathComponent().deletingLastPathComponent().appending(path: "screenshots")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        for index in 0..<min(document.pageCount, 2) {
            let page = try #require(document.page(at: index)), size = page.bounds(for: .cropBox).size
            try page.thumbnail(of: CGSize(width: 900, height: 900 * size.height / size.width), for: .cropBox).pngData()?.write(to: place.appending(path: "pages-course-\(picture)-\(index + 1).png"))
        }
        return document
    }

    @Test(arguments: [("lecture.docx", "docx", ["היצע וביקוש", "price"]), ("old.doc", "doc", ["תרגיל בית", "submit"]), ("summary.md", "md", [])])
    func aDocumentBecomesPages(_ name: String, _ ending: String, _ words: [String]) async throws {
        let before = try leftovers()
        let document = try await pages(of: Data(contentsOf: Self.files.appending(path: name)), as: ending, picture: ending)
        #expect(document.pageCount >= 1 && !document.isLocked)
        for word in words { #expect(document.string?.contains(word) == true, "\(document.string?.prefix(400) ?? "")") }
        #expect(try leftovers().subtracting(before).isEmpty)
    }

    @Test func aDeckIsAPageForEachSlide() async throws {
        #expect(try await pages(of: Data(contentsOf: Self.files.appending(path: "slides.pptx")), as: "pptx", picture: "pptx").pageCount == 3)
    }

    @Test func aSummaryWithFormulasATableAndTwoLanguages() async throws {
        let text = """
        # סיכום הרצאה 6: רווחי סמך

        רווח סמך ברמה של $1-\\alpha$ לתוחלת, כשהשונות ידועה, הוא

        $$\\bar{x} \\pm z_{1-\\alpha/2} \\cdot \\frac{\\sigma}{\\sqrt{n}}$$

        כאשר $n = 36$ ו-$\\bar{x} = 12.5$. באנגלית: **confidence interval**, פרק 7.

        | רמת סמך | $z$ | English |
        |---|---|---|
        | 90% | $1.645$ | two sided |
        | 95% | $1.96$ | two sided |

        - הרווח קטן כש-$n$ גדל
        - מחיר הספר $5 או $6

        The sample mean is an unbiased estimator:

        $$E(\\bar{x}) = \\mu$$
        """
        #expect(try await pages(of: Data(text.utf8), as: "md", picture: "formulas").pageCount == 1)
    }

    @Test func aLongTextIsManyPages() async throws {
        let text = (1...1500).map { "שורה \($0) של סיכום ארוך, with English and 12.5% inside it, עד סוף השורה." }.joined(separator: "\n")
        let document = try await pages(of: Data(text.utf8), as: "txt", picture: "long")
        #expect(document.pageCount > 20 && document.pageCount < 120, "\(document.pageCount)")
    }

    @Test func aPictureIsOnePageInItsShape() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 900), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1600, height: 900))
            NSAttributedString(string: "הלוח מהשיעור", attributes: [.font: UIFont.systemFont(ofSize: 120)]).draw(at: CGPoint(x: 400, y: 380))
        }
        for (data, ending) in [(try #require(picture.pngData()), "png"), (try #require(picture.jpegData(compressionQuality: 0.8)), "jpg")] {
            let document = try await pages(of: data, as: ending, picture: ending)
            let size = try #require(document.page(at: 0)).bounds(for: .cropBox).size
            #expect(document.pageCount == 1 && abs(size.width - 1600) < 1 && abs(size.height - 900) < 1)
        }
    }

    /// Small as a file, and hundreds of megabytes once it is read whole.
    @Test func aHugePictureIsMadeSmaller() async throws {
        let (width, height) = (12_000, 3_000)
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.8, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let picture = try #require(context.makeImage().flatMap { UIImage(cgImage: $0).pngData() })
        let document = try await pages(of: picture, as: "png", picture: "huge")
        let size = try #require(document.page(at: 0)).bounds(for: .cropBox).size
        #expect(document.pageCount == 1 && abs(size.width / size.height - 4) < 0.01)
        #expect(size.width * size.height <= CoursePages.mostDots * 1.01 && size.width > 8000, "\(size)")
    }

    @Test func aBrokenFileThrowsAndLeavesNothing() async throws {
        let before = try leftovers()
        let whole = try Data(contentsOf: Self.files.appending(path: "lecture.docx"))
        for (data, ending) in [(Data("not a document".utf8), "docx"), (whole.prefix(600), "docx"), (Data(), "pptx"), (Data([0xD0, 0xCF, 0x11, 0xE0, 1]), "doc"),
                               (Data("no picture".utf8), "png"), (Data(), "jpg"), (Data(), "txt"), (Data(" \n".utf8), "md")] {
            await #expect(throws: (any Error).self, "\(ending)") { _ = try await pages(of: data, as: ending, picture: "broken") }
        }
        #expect(try leftovers().subtracting(before).isEmpty)
    }
}
#endif
