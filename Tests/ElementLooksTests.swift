#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Where a picture of a screen is left to be looked at, when the run asks for one.
nonisolated func leave(_ image: UIImage, as name: String) {
    guard let folder = ProcessInfo.processInfo.environment["SEDER_LOOKS"] else { return }
    try? image.pngData()?.write(to: URL(fileURLWithPath: folder).appending(path: name + ".png"))
}

/// What a text, a note and a picture can have beyond their bare selves is drawn, and drawn
/// where the arithmetic says it is.
nonisolated struct ElementLooksTests {
    let dir = tempDirectory()

    private func blank(_ color: PaperColor = .white) -> Page { Page(id: UUID(), paper: .blank, paperColor: color) }
    private func picture(of page: Page, _ elements: [PageElement], media: URL? = nil) throws -> Pixels {
        try Pixels(PageImage.image(page, ink: PKDrawing(), source: nil, elements: elements, media: media, width: 768, scale: 1))
    }
    private func text(_ body: TextBody, _ frame: CGRect, angle: CGFloat = 0) -> PageElement {
        PageElement(frame: frame, kind: .text(body), angle: angle)
    }

    @Test func boldAndUnderlinedLettersAreDrawnAndReadBack() throws {
        var body = TextBody(string: "משפט הגבול: central limit theorem", size: 22)
        let frame = CGRect(x: 100, y: 200, width: 400, height: 40)
        let plain = try picture(of: blank(), [text(body, frame)]).marks(in: frame)
        body.bold = [TextBody.Span(start: 0, length: 10), TextBody.Span(start: 12, length: 7)]
        let bold = try picture(of: blank(), [text(body, frame)]).marks(in: frame)
        #expect(bold > plain)
        body.underlined = [TextBody.Span(start: 5, length: 5)]
        #expect(try picture(of: blank(), [text(body, frame)]).marks(in: frame) > bold)
        // As the box that edits the text gives it back: what was put in.
        let storage = NSTextStorage(attributedString: TextLayout.styled(body))
        let read = TextLayout.spans(of: storage)
        #expect(read.bold == body.bold && read.underlined == body.underlined)
        // A bold heading moves nothing of the lines under it.
        #expect(TextLayout(body, width: 400).height == TextLayout(TextBody(string: body.string, size: 22), width: 400).height)
    }

    @Test func aListsLinesLieUnderEachOther() {
        let long = "☐ " + String(repeating: "לקרוא את הפרק ", count: 8)
        for (string, side) in [(long, true), ("1. " + String(repeating: "read the chapter ", count: 8), false)] {
            let layout = TextLayout(TextBody(string: string, size: 22), width: 300)
            let mark = layout.rect(of: NSRange(location: 0, length: 1))
            // The second line and those after it start where the first word does, not under the mark.
            let rest = (2..<string.utf16.count).map { layout.rect(of: NSRange(location: $0, length: 1)) }.filter { $0.minY > mark.maxY - 1 }
            #expect(rest.count > 40)
            #expect(rest.allSatisfy { side ? $0.maxX < mark.minX + 1 : $0.minX > mark.maxX - 1 })
        }
    }

    @Test func aBoxIsTickedByATapOnItAlone() {
        let string = "רשימה\n☐ לקרוא\n☑ לפתור"
        let layout = TextLayout(TextBody(string: string, size: 22), width: 300)
        for start in [6, 14] {
            let box = layout.rect(of: NSRange(location: start, length: 1))
            #expect(box.width > 8 && box.maxX > 290)
            #expect(layout.check(at: CGPoint(x: box.midX, y: box.midY), reach: 10) == start)
            #expect(layout.check(at: CGPoint(x: box.minX - 60, y: box.midY), reach: 10) == nil)
        }
        #expect(layout.check(at: CGPoint(x: 290, y: 5), reach: 10) == nil)
    }

    @Test func aBoxEndsWhereItsTextDoesUnlessALineGoesOn() throws {
        func width(_ string: String) -> CGFloat? { TextLayout(TextBody(string: string, size: 22), width: 300).widthOnOneLineEach }
        let short = try #require(width("ממוצע"))
        #expect(short < 100)
        #expect(try #require(width("ממוצע\n\nשונות\n")) < 100)
        #expect(width("") != nil)
        #expect(width(String(repeating: "ממוצע ", count: 30)) == nil)
        // At that width the line still is one line.
        #expect(TextLayout(TextBody(string: "ממוצע המדגם", size: 22), width: try #require(width("ממוצע המדגם"))).height
            == TextLayout(TextBody(string: "ממוצע המדגם", size: 22), width: 300).height)
    }

    @Test func aNoteHasItsGroundOnLightPaperAndOnDark() throws {
        let frame = CGRect(x: 100, y: 200, width: 200, height: 200)
        for note in TextBody.Note.allCases {
            let light = try picture(of: blank(), [text(TextBody(string: "לזכור", note: note), frame)])
            #expect(light.shade(200, 380) < 0.96 && light.shade(200, 380) > 0.85)
            #expect(light.shade(90, 380) > 0.99)
            #expect(light.marks(in: CGRect(x: 200, y: 210, width: 90, height: 40)) > 20) // the letters, inside its edge
            let dark = try picture(of: blank(.dark), [text(TextBody(string: "לזכור", note: note), frame)])
            #expect(dark.shade(200, 380) < 0.35)
            #expect(dark.marks(in: CGRect(x: 200, y: 210, width: 90, height: 40), paper: dark.shade(200, 380)) > 20)
        }
    }

    @Test func aTurnedAndCroppedPictureIsWhereItsFrameSays() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Left half red, right half blue.
        let two = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 50)).image {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 50, height: 50))
            UIColor.blue.setFill()
            $0.fill(CGRect(x: 50, y: 0, width: 50, height: 50))
        }
        try #require(two.pngData()).write(to: dir.appending(path: "ab.png"))
        var element = PageElement(frame: CGRect(x: 100, y: 200, width: 200, height: 100), kind: .picture(PictureBody(file: "ab.png")), angle: 90)
        // Turned a quarter: it stands, and its left side is on top.
        var drawn = try picture(of: blank(), [element], media: dir)
        #expect(drawn.colour(200, 170).r > 0.9 && drawn.colour(200, 330).b > 0.9)
        #expect(drawn.shade(110, 250) > 0.98)
        // Its right half alone.
        element.angle = 0
        element.kind = .picture(PictureBody(file: "ab.png", crop: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)))
        element.frame = CGRect(x: 200, y: 200, width: 100, height: 100)
        drawn = try picture(of: blank(), [element], media: dir)
        #expect(drawn.colour(210, 250).b > 0.9 && drawn.colour(210, 250).r < 0.1)
        #expect(drawn.shade(190, 250) > 0.98)
    }

    /// One page with everything on it, to be looked at.
    @Test func aPageWithEverythingOnIt() throws {
        var heading = TextBody(string: "שיעור 4: משפט הגבול המרכזי (Central Limit Theorem)", size: 26)
        heading.bold = [TextBody.Span(start: 0, length: 8)]
        heading.underlined = [TextBody.Span(start: 9, length: 17)]
        var middle = TextBody(string: "נוסחה לדף\nn ≥ 30", size: 18)
        middle.alignment = .middle
        let list = TextBody(string: "☑ לקרוא פרק 3\n☐ לפתור תרגילים 1 עד 12, ולבדוק את התשובות מול הפתרונות באתר הקורס\n☐ office hours", size: 18)
        let english = TextBody(string: "1. Read the chapter\n2. Solve problems 1-12, then check the answers\n• כלל\n• rule", size: 18)
        let elements = [text(heading, CGRect(x: 60, y: 60, width: 640, height: 80)),
                        text(list, CGRect(x: 400, y: 180, width: 300, height: 200)), text(english, CGRect(x: 60, y: 180, width: 300, height: 200)),
                        text(middle, CGRect(x: 60, y: 400, width: 300, height: 60))]
            + TextBody.Note.allCases.enumerated().map { i, note in
                text(TextBody(string: "לזכור למבחן: סטיית התקן של הממוצע קטנה עם n", size: 18, note: note),
                     CGRect(x: 50 + CGFloat(i % 4) * 175, y: 520 + CGFloat(i / 4) * 175, width: 160, height: 160), angle: i == 3 ? 8 : 0)
            }
        for paper in [PaperColor.white, .dark] {
            let page = Page(id: UUID(), paper: .lined, paperColor: paper)
            leave(PageImage.image(page, ink: PKDrawing(), source: nil, elements: elements, width: 768, scale: 1), as: "page-\(paper)")
        }
    }
}
#endif
