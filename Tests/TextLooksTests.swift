import Foundation
import Testing
@testable import SederNotebook

/// What some letters and some lines have, beside the letters: written so that a file from before
/// reads as it was, and one from here still gives an earlier build its letters.
struct TextLooksTests {
    private func file(_ body: TextBody) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(body), as: UTF8.self)
    }
    private func read(_ json: String) throws -> TextBody { try JSONDecoder().decode(TextBody.self, from: Data(json.utf8)) }

    @Test func aTextFromBeforeIsReadAndWrittenAsItWas() throws {
        let old = #"{"bold":[{"length":4,"start":0}],"colour":[0,0,0,1],"rightToLeft":true,"size":22,"string":"שלום mean"}"#
        let body = try read(old)
        #expect(body.looks.isEmpty && body.lines.isEmpty && body.ground == nil && body.font == nil)
        #expect(try file(body) == old)
    }

    /// The fields an earlier build reads, and no more: it has every letter, and bold where it was.
    @Test func anEarlierBuildStillHasTheLetters() throws {
        struct Earlier: Decodable { var string: String, size: CGFloat, colour: [CGFloat], rightToLeft: Bool, bold: [TextBody.Span] }
        var body = TextBody(string: "כותרת\nx2 ועוד")
        body.lines[0] = TextBody.Line(style: .title)
        body.take([TextBody.Run(start: 7, length: 1, look: .init(bold: true, script: .above))])
        body.ground = TextBody.Ground(colour: [1, 1, 0, 1], pattern: .grid)
        let earlier = try JSONDecoder().decode(Earlier.self, from: Data(try file(body).utf8))
        #expect(earlier.string == body.string && earlier.bold == [TextBody.Span(start: 7, length: 1)])
    }

    @Test func everyLookComesBackFromTheFile() throws {
        var body = TextBody(string: "אחת שתיים שלוש\nארבע")
        body.take([.init(start: 0, length: 3, look: .init(bold: true, italic: true, behind: [1, 1, 0, 1], size: 48, font: "Arial", link: "https://a.b")),
                   .init(start: 4, length: 5, look: .init(underlined: true, struck: true, code: true, script: .below, colour: [1, 0, 0, 1]))])
        body.lines = [0: .init(style: .quote, indent: 2, spacing: 1.5), 1: .init(rightToLeft: false, alignment: .middle)]
        (body.font, body.ground) = ("Arial", TextBody.Ground(pattern: .dots))
        let back = try read(file(body))
        #expect(back == body && back.runs.count == 2)
        #expect(back.runs[0].look.bold && back.runs[0].look.size == 48 && back.runs[1].look.script == .below)
    }

    /// A box of an earlier build has round corners, and one with sharp corners keeps its colour there.
    @Test func theCornersOfABoxAreRoundUntilTheyAreMadeSharp() throws {
        var body = try read(#"{"string":"א","size":22,"colour":[0,0,0,1],"rightToLeft":true,"ground":{"colour":[1,1,0,1]}}"#)
        #expect(body.ground?.square == nil)
        body.changeGround { $0.square = true }
        body.changeGround { $0.pattern = .lines }
        #expect(try read(file(body)).ground == TextBody.Ground(colour: [1, 1, 0, 1], pattern: .lines, square: true))
        struct Earlier: Decodable {
            struct Ground: Decodable { var colour: [CGFloat]?, pattern: String? }
            var ground: Ground
        }
        #expect(try JSONDecoder().decode(Earlier.self, from: Data(file(body).utf8)).ground.colour == [1, 1, 0, 1])
        body.changeGround { ($0.colour, $0.pattern) = (nil, nil) }
        #expect(body.ground == nil) // corners alone are nothing to see
    }

    /// A look this build cannot read costs the look and never the text.
    @Test func aLookOfALaterBuildDoesNotLoseTheText() throws {
        let body = try read(#"{"string":"א","size":22,"colour":[0,0,0,1],"rightToLeft":true,"looks":"?","lines":{"0":{"style":"poster","indent":1}},"ground":7}"#)
        #expect(body.string == "א" && body.looks.isEmpty && body.lines == [0: TextBody.Line(indent: 1)] && body.ground == nil)
    }

    @Test func aPartOfTheLettersIsDressed() {
        var body = TextBody(string: "0123456789")
        body.take(body.dressed(NSRange(location: 2, length: 6)) { $0.italic = true })
        body.take(body.dressed(NSRange(location: 4, length: 2)) { $0.bold = true })
        #expect(body.looks.map(\.start) == [2] && body.looks.map(\.length) == [6] && body.bold == [TextBody.Span(start: 4, length: 2)])
        #expect(body.look(in: NSRange(location: 2, length: 6)).italic && !body.look(in: NSRange(location: 2, length: 6)).bold)
        #expect(!body.look(in: NSRange(location: 0, length: 6)).italic)
        body.take(body.dressed(NSRange(location: 0, length: 10)) { $0 = .init() })
        #expect(body.runs.isEmpty)
        // A gap between two runs is dressed as well.
        body.take([.init(start: 0, length: 2, look: .init(bold: true)), .init(start: 8, length: 2, look: .init(bold: true))])
        body.take(body.dressed(NSRange(location: 1, length: 8)) { $0.struck = true })
        #expect(body.looks.map { [$0.start, $0.length] } == [[1, 8]] && body.bold.map { [$0.start, $0.length] } == [[0, 2], [8, 2]])
    }

    @Test func aListInAListCountsForItself() {
        let text = "1. א\n5. ב\n7. ג\n9. ד"
        var made = text as NSString
        for edit in TextList.renumbering(text, levels: [1: 1, 2: 1]) { made = made.replacingCharacters(in: edit.range, with: edit.text) as NSString }
        #expect(made as String == "1. א\n1. ב\n2. ג\n2. ד")
    }

    @Test func whatLeadsSomewhereIsFound() {
        var body = TextBody(string: "ראו www.example.com ביום")
        body.findLinks()
        #expect(body.looks.map { [$0.start, $0.length] } == [[4, 15]])
        #expect(body.link(at: 6)?.absoluteString.contains("www.example.com") == true && body.link(at: 1) == nil)
        body.string = "ראו אותי באתר" // the letters changed, and lead nowhere
        body.findLinks()
        #expect(body.looks.isEmpty)
        body.take([.init(start: 0, length: 3, look: .init(link: "https://a.b"))])
        body.findLinks()
        #expect(body.link(at: 0) == URL(string: "https://a.b"))
    }

    @Test func wordsAreCountedWithoutTheMarksOfAList() {
        #expect(TextBody(string: "• ממוצע ושונות\n☐ mean, 3").words == 4 && TextBody(string: " • ").words == 0)
    }

    @Test func upToThreeStylesAreSaved() throws {
        let name = "saved-\(UUID().uuidString)", settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        #expect(SavedTextStyle.all(settings).isEmpty)
        SavedTextStyle.keep((1...4).map { SavedTextStyle(size: CGFloat($0), colour: [0, 0, 0, 1], bold: true) }, settings)
        #expect(SavedTextStyle.all(settings).map(\.size) == [1, 2, 3])
    }
}
