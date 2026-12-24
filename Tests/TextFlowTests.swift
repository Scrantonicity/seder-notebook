#if canImport(UIKit)
import Testing
import UIKit
@testable import SederNotebook

/// Typed text goes round a picture that asks for it, and is as it was when it no longer does.
struct TextFlowTests {
    private static let words = Array(repeating: "ממוצע המדגם הוא אומד חסר הטיה", count: 30).joined(separator: " ")

    private func text(_ string: String = words, _ frame: CGRect = CGRect(x: 50, y: 100, width: 600, height: 0)) -> PageElement {
        let body = TextBody(string: string, size: 18)
        var frame = frame
        frame.size.height = TextLayout(body, width: frame.width).height
        return PageElement(frame: frame, kind: .text(body))
    }

    private func picture(_ frame: CGRect, wraps: Bool = true) -> PageElement {
        var look = PictureLook()
        look.wraps = wraps
        return PageElement(frame: frame, kind: .picture(PictureBody(file: "a.png", look: look.orNil)), z: 1)
    }

    /// Where each letter of the text lies on the page.
    private func letters(_ element: PageElement) throws -> [CGRect] {
        let body = try #require(element.text), layout = TextLayout(body, width: element.frame.width)
        return (0..<body.string.utf16.count).filter { Array(body.string.utf16)[$0] != 32 }
            .map { layout.rect(of: NSRange(location: $0, length: 1)).offsetBy(dx: element.frame.minX, dy: element.frame.minY) }
    }

    @Test func linesGoRoundThePictureAndComeBack() throws {
        let (plain, photo) = (text(), picture(CGRect(x: 50, y: 130, width: 250, height: 80)))
        let flowed = try #require(PageElements.flowed([plain, photo]).first)
        #expect(flowed.frame.height > plain.frame.height && flowed.frame.width == plain.frame.width)
        #expect(try letters(flowed).allSatisfy { !$0.insetBy(dx: 1, dy: 1).intersects(photo.frame) })
        #expect(try !letters(plain).allSatisfy { !$0.insetBy(dx: 1, dy: 1).intersects(photo.frame) })
        // Twice is as once; and without the picture, or with one that does not ask, it is as it was.
        #expect(PageElements.flowed([flowed, photo]).first == flowed)
        #expect(PageElements.flowed([flowed]) == [plain])
        #expect(PageElements.flowed([flowed, picture(photo.frame, wraps: false)]).first == plain)
    }

    @Test func aLabelStaysOnItsPicture() {
        let label = text("גרעין", CGRect(x: 120, y: 140, width: 90, height: 0))
        let photo = picture(CGRect(x: 50, y: 100, width: 300, height: 200))
        #expect(PageElements.flowed([photo, label]) == [photo, label])
    }

    @Test func aPictureAsWideAsTheTextPartsIt() throws {
        let photo = picture(CGRect(x: 40, y: 140, width: 620, height: 100))
        let flowed = try #require(PageElements.flowed([text(), photo]).first), all = try letters(flowed)
        #expect(all.contains { $0.maxY <= 140 } && all.contains { $0.minY >= 240 })
        #expect(all.allSatisfy { !$0.insetBy(dx: 1, dy: 1).intersects(photo.frame) })
    }

    @Test func itIsWrittenWithTheTextAndABrokenOneIsLeftOut() throws {
        let flowed = try #require(PageElements.flowed([text(), picture(CGRect(x: 50, y: 130, width: 250, height: 80))]).first)
        #expect(try JSONDecoder().decode(PageElement.self, from: JSONEncoder().encode(flowed)) == flowed)
        let plain = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(TextBody(string: "א"))) as? [String: Any])
        #expect(plain["around"] == nil)
        let broken = Data(#"{"string":"א","size":18,"colour":[0,0,0,1],"rightToLeft":true,"around":"x"}"#.utf8)
        #expect(try JSONDecoder().decode(TextBody.self, from: broken).around == nil)
    }
}
#endif
