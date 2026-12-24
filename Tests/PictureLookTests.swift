import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// What is done to a picture is written beside it and never into its file, so that all of it can
/// be taken off again, and a page of before there were looks is read and written as it was.
struct PictureLookTests {
    private func picture(_ frame: CGRect = CGRect(x: 100, y: 200, width: 200, height: 100), crop: CGRect? = nil, look: PictureLook? = nil, z: Int = 0) -> PageElement {
        PageElement(frame: frame, kind: .picture(PictureBody(file: "a.png", crop: crop, look: look)), z: z)
    }

    private func near(_ one: CGRect, _ other: CGRect) -> Bool {
        abs(one.minX - other.minX) < 0.01 && abs(one.minY - other.minY) < 0.01 && abs(one.width - other.width) < 0.01 && abs(one.height - other.height) < 0.01
    }

    @Test func aPictureOfBeforeIsReadAndWrittenAsItWas() throws {
        let body = try JSONDecoder().decode(PictureBody.self, from: Data(#"{"file":"a.png"}"#.utf8))
        #expect(body.look == nil && body.link == nil && body.crop == nil)
        let written = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        #expect(Array(written.keys) == ["file"])
    }

    @Test func aLookComesBackAsItWasWritten() throws {
        var look = PictureLook()
        (look.mirrored, look.corner, look.opacity, look.filter, look.caption) = (true, 12, 0.5, .noir, "גרף 3")
        look.border = PictureLook.Border(colour: [0, 0, 0], width: 2)
        #expect(try JSONDecoder().decode(PictureLook.self, from: JSONEncoder().encode(look)) == look)
        #expect(PictureLook().orNil == nil)
        #expect(look.orNil == look)
    }

    /// A later build may know more filters, and a number may be broken: the rest of the look stays.
    @Test func whatCannotBeReadIsLeftOut() throws {
        let look = try JSONDecoder().decode(PictureLook.self, from: Data(#"{"filter":"glow","opacity":7,"brightness":"x","mirrored":true}"#.utf8))
        #expect(look.filter == nil && look.opacity == 1 && look.brightness == 0 && look.mirrored)
    }

    /// The left of a mirrored picture is the right of its file.
    @Test func thePartThatIsShownIsAsItIsSeen() {
        var look = PictureLook()
        look.mirrored = true
        var body = PictureBody(file: "a.png", look: look)
        body.shown = CGRect(x: 0, y: 0, width: 0.25, height: 1)
        #expect(body.crop == CGRect(x: 0.75, y: 0, width: 0.25, height: 1))
        #expect(body.shown == CGRect(x: 0, y: 0, width: 0.25, height: 1))
    }

    @Test func backToHowItCameTakesOffEverything() {
        var look = PictureLook()
        (look.mirrored, look.filter) = (true, .mono)
        // The left half of what is seen: 200 points of a picture 400 wide.
        let was = picture(crop: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), look: look).asItCame
        #expect(was.picture?.crop == nil && was.picture?.look == nil)
        #expect(near(was.frame, CGRect(x: 100, y: 200, width: 400, height: 100)))
    }

    @Test func anotherPictureTakesThePlace() {
        var look = PictureLook()
        look.corner = 10
        let other = picture(crop: CGRect(x: 0, y: 0, width: 0.5, height: 1), look: look).replaced(by: "b.png", size: CGSize(width: 50, height: 50))
        #expect(other.picture == PictureBody(file: "b.png", look: look))
        #expect(near(other.frame, CGRect(x: 100, y: 150, width: 200, height: 200)))
    }

    @Test func asWideAsThePage() {
        let page = CGSize(width: 800, height: 1000)
        #expect(near(picture().fitted(to: page).frame, CGRect(x: 0, y: 200, width: 800, height: 400)))
        // Low on the page it goes up until all of it is on it.
        #expect(near(picture(CGRect(x: 0, y: 900, width: 200, height: 100)).fitted(to: page).frame, CGRect(x: 0, y: 600, width: 800, height: 400)))
        var turned = picture()
        turned.angle = 90
        #expect(abs(ElementGeometry.bounds(of: turned.fitted(to: page)).width - 800) < 0.01)
    }

    @Test func toTheFrontAndToTheBack() throws {
        let all = [picture(z: 0), picture(z: 1), picture(z: 2)]
        let first = try #require(PageElements.sent(all[0].id, toFront: true, in: all))
        #expect(PageElements.pile(first).map(\.id) == [all[1].id, all[2].id, all[0].id])
        let last = try #require(PageElements.sent(all[2].id, toFront: false, in: all))
        #expect(PageElements.pile(last).map(\.id) == [all[2].id, all[0].id, all[1].id])
        #expect(PageElements.sent(all[2].id, toFront: true, in: all) == nil) // it is there
    }

    // MARK: Moving pictures

    private func film(_ frame: CGRect, z: Int, file: String = "a.gif") -> PageElement {
        PageElement(frame: frame, kind: .picture(PictureBody(file: file)), z: z)
    }

    /// One plays only where nothing lies on it; what the page's picture then has of it is its words.
    @Test func aMovingPicturePlaysWhereNothingCoversIt() {
        let box = CGRect(x: 100, y: 100, width: 200, height: 100)
        let free = film(box, z: 0), still = film(box.offsetBy(dx: 0, dy: 300), z: 1, file: "a.png")
        #expect(PageElements.playing([free, still]).map(\.id) == [free.id])
        let over = film(box.offsetBy(dx: 50, dy: 50), z: 2, file: "a.png")
        #expect(PageElements.playing([free, still, over]).isEmpty)
        #expect(PageElements.still([free, still, over]) == [free, still, over])
        let under = film(box.offsetBy(dx: 50, dy: 50), z: -1, file: "a.png")
        let page = PageElements.still([free, still, under])
        #expect(page.map { $0.picture?.look?.opacity ?? 1 } == [0, 1, 1] && page.map(\.id) == [free.id, still.id, under.id])
    }
}

#if canImport(UIKit)
import PencilKit
import UIKit

/// The same, as it is drawn.
nonisolated struct PictureDrawingTests {
    /// A picture red on its left and blue on its right, on a white page.
    private func pixels(_ look: PictureLook, crop: CGRect? = nil) throws -> Pixels {
        let dir = tempDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let halves = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 20, y: 0, width: 20, height: 20))
        }
        let file = try PictureFile(#require(halves.pngData()))
        try file.data.write(to: dir.appending(path: file.name))
        let element = PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 100), kind: .picture(PictureBody(file: file.name, crop: crop, look: look)))
        let page = Page(id: UUID(), paper: .blank, paperColor: .white)
        return try Pixels(PageImage.image(page, ink: .init(), source: nil, elements: [element], media: dir, width: 768, scale: 1))
    }

    @Test func turnedOver() throws {
        var look = PictureLook()
        #expect(try pixels(look).colour(120, 150).r > 0.8)
        look.mirrored = true
        let mirrored = try pixels(look)
        #expect(mirrored.colour(120, 150).b > 0.8 && mirrored.colour(280, 150).r > 0.8)
        // Cut to what its file has on the right, all of it is blue, mirrored or not.
        #expect(try pixels(look, crop: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)).colour(280, 150).b > 0.8)
    }

    @Test func roundSheerAndWithALine() throws {
        var look = PictureLook()
        (look.corner, look.opacity) = (40, 0.5)
        look.border = PictureLook.Border(colour: [0, 0, 0], width: 6)
        let drawn = try pixels(look)
        #expect(drawn.shade(102, 102) > 0.95) // the corner is the paper's
        let inside = drawn.colour(160, 150)
        #expect(inside.r > 0.9 && (0.4...0.6).contains(inside.b))
        #expect((0.4...0.6).contains(drawn.shade(200, 102))) // the line, as sheer as the picture
    }

    @Test func wordsUnderIt() throws {
        var look = PictureLook()
        #expect(try pixels(look).marks(in: CGRect(x: 100, y: 202, width: 200, height: 30)) == 0)
        look.caption = "גרף של התפלגות"
        #expect(try pixels(look).marks(in: CGRect(x: 100, y: 202, width: 200, height: 30)) > 20)
    }

    @Test func withoutColours() throws {
        var look = PictureLook()
        look.filter = .mono
        let grey = try pixels(look).colour(120, 150)
        #expect(abs(grey.r - grey.g) < 0.05 && abs(grey.g - grey.b) < 0.05)
    }
}
#endif
