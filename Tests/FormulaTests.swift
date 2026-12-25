import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// A formula is read, or said not to be one; its room follows from what is in it; and in the file
/// it stays the letters that were typed.
struct FormulaTests {
    @Test(arguments: [
        "x^2+y^2=r^2", #"\frac{1}{2}"#, #"\sqrt[3]{x+1}"#, #"\int_{0}^{\infty} e^{-x^2}\,dx = \frac{\sqrt{\pi}}{2}"#, #"\sum_{i=1}^{n} i = \frac{n(n+1)}{2}"#,
        #"\begin{pmatrix} a & b \\ c & d \end{pmatrix}"#, #"f(x)=\begin{cases} x & x \geq 0 \\ -x & x < 0 \end{cases}"#, #"\left( \frac{a}{b} \right)^{2}"#,
        #"\lim_{x \to 0} \frac{\sin x}{x} = 1"#, #"\vec{v} \cdot \hat{u} = |v||u|\cos\theta"#, #"\forall \varepsilon > 0 \; \exists \delta > 0"#, "f'(x)",
        #"\overline{A \cup B} = \overline{A} \cap \overline{B}"#, #"A \xrightarrow{f} B"#, #"A \xrightarrow[n \to \infty]{x^2+y^2+z^2} B \xleftarrow{} C"#, #"x \in \mathbb{R}"#, "1+1=2", #"\binom{n}{k}"#, #"P(\text{קלף אדום})=0.5"#,
    ])
    func isRead(_ latex: String) throws {
        let formula = try Formula(latex)
        for alone in [true, false] {
            let layout = FormulaLayout(formula, size: 20, alone: alone)
            let ink = layout.path.boundingBoxOfPath
            #expect(layout.width > 5 && layout.ascent > 5 && !ink.isEmpty)
            #expect(ink.minX > -4 && ink.maxX < layout.width + 6, "\(latex) is drawn beside its room")
            #expect(ink.maxY <= layout.ascent + 2 && ink.minY >= -layout.descent - 2, "\(latex) is drawn above or under its room")
        }
    }

    @Test(arguments: [
        ("", Formula.Problem.nothing), (#"\frac{1}{"#, .missing("}")), (#"\blob x"#, .unknown(#"\blob"#)), ("x}", .spare("}")), ("x^", .nothingAfter("^")),
        ("x^2^3", .twice("^")), (#"\left( x"#, .missing(#"\right"#)), (#"\frac{1}"#, .nothingAfter(#"\frac"#)),
    ])
    func whatIsNoFormulaIsSaid(_ latex: String, _ problem: Formula.Problem) {
        #expect(throws: problem) { try Formula(latex) }
        #expect(!problem.words.isEmpty)
    }

    @Test func itsRoomIsOfItsParts() throws {
        func room(_ latex: String, alone: Bool = false) throws -> FormulaLayout { FormulaLayout(try Formula(latex), size: 20, alone: alone) }
        let (x, squared, over) = (try room("x"), try room("x^2"), try room(#"\frac{x}{y}"#))
        #expect(squared.width > x.width && squared.ascent > x.ascent)
        #expect(over.ascent > x.ascent && over.descent > x.descent)
        #expect(try room(#"\frac{x}{y}"#, alone: true).ascent > over.ascent) // by itself it is not made small
        #expect(try room(#"\sum_{i=1}^{n}"#, alone: true).ascent > (try room(#"\sum_{i=1}^{n}"#)).ascent)
        #expect(try room(#"\left(\frac{\frac{a}{b}}{c}\right)"#).ascent > (try room(#"(x)"#)).ascent)
        #expect(FormulaLayout(try Formula("x^2"), size: 40, alone: false).width > squared.width * 1.9)
    }

    // MARK: Among letters

    private func body() -> TextBody {
        var body = TextBody(string: "השטח \(Formula.mark) ועוד \(Formula.mark) סוף")
        body.take([.init(start: 0, length: 4, look: .init(bold: true)), .init(start: 5, length: 1, look: .init(formula: "x^2")),
                   .init(start: 12, length: 1, look: .init(size: 36, formula: #"\frac{1}{2}"#)), .init(start: 14, length: 3, look: .init(struck: true))])
        return body
    }

    @Test func inTheFileItIsTheLettersThatWereTyped() throws {
        let body = body()
        let data = try JSONEncoder().encode(body)
        struct Earlier: Decodable { var string: String }
        #expect(try JSONDecoder().decode(Earlier.self, from: data).string == #"השטח $x^2$ ועוד $\frac{1}{2}$ סוף"#)
        #expect(try JSONDecoder().decode(TextBody.self, from: data) == body)
        #expect(body.plain == #"השטח $x^2$ ועוד $\frac{1}{2}$ סוף"#)
    }

    /// An earlier build changed the letters and left `formulas` as it was, or dropped it.
    @Test func placesThatNoLongerFitAreLetters() throws {
        let cut = #"{"colour":[0,0,0,1],"rightToLeft":true,"size":22,"string":"אב $x$","formulas":[{"start":0,"length":4},{"start":3,"length":40}]}"#
        let read = try JSONDecoder().decode(TextBody.self, from: Data(cut.utf8))
        #expect(read.string == "אב $x$" && read.runs.isEmpty)
    }

    @Test func aFormulaInACellIsKept() throws {
        var table = TableBody(rows: 2, columns: 2, width: 200, header: false)
        table[.init(row: 0, column: 1)] = body()
        let text = TextBody(.table(table))
        let back = try JSONDecoder().decode(TextBody.self, from: JSONEncoder().encode(text))
        #expect(back.table?[.init(row: 0, column: 1)] == body())
        #expect(!text.plain.contains(Formula.mark))
    }

    @Test func aSecondDollarMakesOneAndAnAmountDoesNot() {
        func closed(_ string: String) -> String? { TextBody(string: string).formula(closedAt: string.utf16.count)?.latex }
        #expect(closed("נניח ש-$x^2") == "x^2")
        #expect(closed("עולה 5$ או 7") == nil)
        #expect(closed(#"$\blob"#) == nil)
        #expect(closed("$x=\n2") == nil)
    }
}

#if canImport(UIKit)
import UIKit

@MainActor
struct FormulaDrawingTests {
    private func text(_ latex: String, before: String = "", after: String = "") -> TextBody {
        var body = TextBody(string: before + Formula.mark + after)
        body.take([.init(start: before.utf16.count, length: 1, look: .init(formula: latex))])
        return body
    }

    /// The rows of the picture that have ink, in some of its columns or in all.
    private func rows(_ body: TextBody, width: CGFloat = 300, in columns: Range<Int>? = nil) -> (first: Int, last: Int, height: Int)? {
        let layout = TextLayout(body, width: width, dark: false)
        let height = Int(layout.height.rounded(.up))
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: CGFloat(height)), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: CGFloat(height)))
            layout.draw(at: .zero)
        }
        guard let picture = image.cgImage else { return nil }
        var pixels = [UInt8](repeating: 255, count: picture.width * picture.height)
        CGContext(data: &pixels, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?
            .draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        let part = columns ?? 0..<picture.width
        let inked = (0..<picture.height).filter { row in pixels[row * picture.width + part.lowerBound..<row * picture.width + part.upperBound].contains { $0 < 128 } }
        return inked.first.map { ($0, inked.last ?? $0, picture.height) }
    }

    /// The `x` of a formula stands on the line that the letter x beside it stands on.
    @Test func itStandsOnTheLineOfItsLetters() throws {
        var both = text("x", before: "x" + String(repeating: " ", count: 12))
        both.rightToLeft = false
        let gap = Int(TextLayout(TextBody(string: "x      ", rightToLeft: false), width: 300, dark: false).rect(of: NSRange(location: 0, length: 6)).maxX)
        let letters = try #require(rows(both, in: 0..<gap)), formula = try #require(rows(both, in: gap..<300))
        #expect(abs(letters.last - formula.last) <= 1)
    }

    @Test func aHighOneMakesItsLineHighAndIsWhole() throws {
        let plain = TextLayout(TextBody(string: "שורה"), width: 300, dark: false).height
        let tall = text(#"\frac{\frac{a}{b}}{\frac{c}{d}}"#, before: "שורה ", after: " אחרי")
        #expect(TextLayout(tall, width: 300, dark: false).height > plain * 1.3)
        let ink = try #require(rows(tall))
        #expect(ink.first >= 0 && ink.last < ink.height)
    }

    /// A notebook that came from someone may hold anything.
    @Test func partsInsideEachOtherWithoutEndAreRefused() {
        #expect(throws: Formula.Problem.deep) { try Formula(String(repeating: #"\sqrt{"#, count: 20_000)) }
        #expect((try? Formula(String(repeating: "{", count: 40) + "x" + String(repeating: "}", count: 40))) != nil)
        #expect((try? GraphExpression(String(repeating: "(", count: 20_000))) == nil)
    }

    @Test func aLongOneShrinksIntoItsBox() {
        let long = text((1...30).map { "x_{\($0)}" }.joined(separator: "+"))
        let size = TextLayout(long, width: 200, dark: false)
        #expect(size.height < TextLayout(TextBody(string: "שורה"), width: 200, dark: false).height * 2)
    }
}
#endif
