import Foundation
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#endif

/// A block of code: what is coloured in it, how a line goes on, and what its file keeps.
struct CodeTests {
    /// What `language` colours in `code`, as `letters: mark`.
    private func marked(_ code: String, _ language: CodeLanguage) -> [String] {
        language.marks(in: code).map { "\((code as NSString).substring(with: $0.range)):\($0.mark)" }
    }

    @Test func theLettersOfALanguageAreColouredByWhatTheyAre() {
        #expect(marked("def f(x): return 12 # \"no\"", .python) == ["def:keyword", "f:name", "return:keyword", "12:number", "# \"no\":comment"])
        #expect(marked("let s = \"if // 1\" // end", .swift) == ["let:keyword", "\"if // 1\":string", "// end:comment"])
        #expect(marked("select 1 from t -- all", .sql) == ["select:keyword", "1:number", "from:keyword", "-- all:comment"])
        #expect(marked("let x = 1 # if", .plain).isEmpty)
    }

    /// Whatever is typed: also half of a sign, and also Hebrew.
    @Test(arguments: CodeLanguage.allCases)
    func everyLanguageReadsWhateverIsTyped(_ language: CodeLanguage) {
        for code in ["", "\"", "/*", "'", "`", "\\", "#", "<", "<a href=", "&", "```", "\"\\", "מחלקה \"שלום", "0x", "1.", "\"\"\"", "-", "a\n\n\"b\n", "🙂 'x' 🙂"] {
            var last = 0
            for (range, _) in language.marks(in: code) {
                #expect(range.location >= last && range.length > 0 && NSMaxRange(range) <= code.utf16.count, "\(language) \(code)")
                last = NSMaxRange(range)
            }
        }
    }

    @Test func aLanguageIsFoundByTheNameWrittenAfterTheSign() {
        #expect(CodeLanguage(written: "py") == .python)
        #expect(CodeLanguage(written: "C++") == .cpp)
        #expect(CodeLanguage(written: "Swift") == .swift)
        #expect(CodeLanguage(written: "שלום") == nil)
    }

    @Test func aNewLineIsAsDeepAsTheOneBefore() {
        var code = TextBody(string: "")
        code.makeCode(.python)
        code.string = "def f():\n    x = 1\n\nif"
        #expect(code.newCodeLine(at: 8) == "\n    ")
        #expect(code.newCodeLine(at: 18) == "\n    ")
        #expect(code.newCodeLine(at: 19) == "\n")
        #expect(code.newCodeLine(at: 0) == "\n")
    }

    @Test func aTextBecomesCodeAndATextAgainWithItsLetters() {
        var text = TextBody(string: "שלום\nif x")
        text.take([TextBody.Run(start: 0, length: 4, look: TextBody.Look(bold: true))])
        text.lines[1] = TextBody.Line(style: .quote)
        text.makeCode(.swift)
        #expect(text.code == .swift && text.string == "שלום\nif x" && text.runs.isEmpty && text.lines.isEmpty && !text.rightToLeft)
        #expect(text.ground != nil && !text.staysEmpty)
        text.makePlain()
        #expect(text.block == nil && text.ground == nil && text.string == "שלום\nif x")
    }

    @Test func aBlockOfCodeComesBackFromItsFileAsItWas() throws {
        var text = TextBody(string: "x = 1")
        text.makeCode(.r)
        let element = PageElement(frame: CGRect(x: 1, y: 2, width: 300, height: 40), kind: .text(text))
        let back = try JSONDecoder().decode(PageElement.self, from: JSONEncoder().encode(element))
        #expect(back == element)
        #expect(back.text?.code == .r)
    }

    /// The name of a language of a later build is kept, and its letters are shown as they are.
    @Test func aLanguageThatIsNotKnownKeepsItsName() throws {
        var text = TextBody(string: "x")
        text.set(.code("later"))
        let back = try JSONDecoder().decode(TextBody.self, from: JSONEncoder().encode(text))
        #expect(back.block == .code("later") && back.code == .plain)
    }
}

#if canImport(UIKit)
@MainActor
struct CodeTypingTests {
    private func view(_ string: String, _ language: CodeLanguage? = .python) -> ElementTextView {
        var text = TextBody(string: string)
        if let language { text.makeCode(language) }
        return ElementTextView(text, width: 400, dark: false)
    }

    /// As the keyboard does it: asks first, and then puts the letters in.
    private func type(_ letters: String, in view: ElementTextView) {
        for letter in letters.map(String.init) {
            guard view.takes(letter, in: view.selectedRange) else { continue }
            view.textStorage.replaceCharacters(in: view.selectedRange, with: NSAttributedString(string: letter, attributes: view.typingAttributes))
            view.selectedRange = NSRange(location: view.selectedRange.location + 1, length: 0)
            view.typed()
        }
    }

    @Test func returnAndTabKeepTheCodeDeep() {
        let view = view("def f():")
        type("\nx\n\ty", in: view)
        #expect(view.body.string == "def f():\n    x\n        y")
        view.selectedRange = NSRange(location: 0, length: view.body.string.utf16.count)
        #expect(!view.takes("\t", in: view.selectedRange))
        #expect(view.body.string == "    def f():\n        x\n            y")
    }

    @Test func nothingInCodeBecomesAList() {
        let view = view("")
        type("- a\n1. b\n5. c\n$x^2$", in: view)
        #expect(view.body.string == "- a\n1. b\n5. c\n$x^2$")
        #expect(view.caret.list == nil && !view.body.rightToLeft && view.body.code == .python)
    }

    @Test func threeSignsAndALanguageMakeABlock() {
        let view = view("", nil)
        type("```py x", in: view)
        #expect(view.body.code == .python && view.body.string == "x")
        #expect(view.autocorrectionType == .no && view.smartQuotesType == .no)
        view.setCode(nil)
        #expect(view.body.block == nil && view.body.string == "x" && view.autocorrectionType == .default)
    }

    /// Between other lines the signs make a line of code, and the text stays a text.
    @Test func inALongerTextTheSignsMakeALine() {
        let view = view("שלום\n", nil)
        type("``` x", in: view)
        #expect(view.body.block == nil && view.body.lines[1]?.style == .code && view.body.string == "שלום\nx")
    }

    @Test func aFormulaInCodeIsWhatWasTypedForIt() {
        let view = view("", nil)
        view.putFormula("x^2")
        view.setCode(.plain)
        #expect(view.body.string == "$x^2$" && view.body.looks.isEmpty)
    }

    @Test func theLettersStandClearOfTheNumbersAndAreColoured() {
        var text = TextBody(string: "def f():\n    pass")
        text.makeCode(.python)
        let styled = TextLayout.styled(text)
        let first = styled.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor, plain = styled.attribute(.foregroundColor, at: 7, effectiveRange: nil) as? UIColor
        #expect(first != plain)
        #expect(TextLayout(text, width: 400).rect(of: NSRange(location: 0, length: 1)).minX >= TextLook.codeGutter(text.size))
    }
}
#endif
