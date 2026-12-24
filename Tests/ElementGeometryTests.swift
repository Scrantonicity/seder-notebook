import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The arithmetic of what is on a page: where a thing lands, how it is moved, sized, turned,
/// cropped and piled. All in the page's points, with no view.
nonisolated struct ElementGeometryTests {
    let page = CGSize(width: 768, height: 1086)

    private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, angle: CGFloat = 0, z: Int = 0, text: TextBody? = nil) -> PageElement {
        PageElement(frame: CGRect(x: x, y: y, width: w, height: h), kind: text.map { .text($0) } ?? .picture(PictureBody(file: "a.png")), z: z, angle: angle)
    }
    private func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.001 }
    private func near(_ a: CGRect, _ b: CGRect) -> Bool {
        near(a.origin, b.origin) && abs(a.width - b.width) < 0.001 && abs(a.height - b.height) < 0.001
    }

    // MARK: The file

    @Test func whatAnElementIsNotIsNotWritten() throws {
        let plain = String(decoding: try PageElements.encode([box(1, 2, 3, 4), box(1, 2, 3, 4, text: TextBody(string: "א"))]), as: UTF8.self)
        for key in ["angle", "locked", "crop", "alignment", "bold", "underlined", "note"] { #expect(!plain.contains(key), "\(key)") }

        var note = TextBody(string: "לזכור: n ≥ 30", size: 18, note: .green)
        note.alignment = .middle
        note.bold = [TextBody.Span(start: 0, length: 5)]
        note.underlined = [TextBody.Span(start: 7, length: 6)]
        var text = box(10, 20, 200, 200, angle: 12.5, text: note)
        text.locked = true
        var picture = box(1, 2, 300, 200)
        picture.kind = .picture(PictureBody(file: "ab.jpg", crop: CGRect(x: 0.1, y: 0, width: 0.5, height: 1)))
        let read = try #require(PageElements.decode(try PageElements.encode([text, picture])))
        #expect(read == [text, picture])
        #expect(Set(read).count == 2)
        var turned = text
        turned.angle = 90
        #expect(turned.hashValue != text.hashValue && turned != text)
    }

    @Test func aFileThatNamesLettersThatAreNotThereIsStillDrawn() {
        let spans = [TextBody.Span(start: 0, length: 3), TextBody.Span(start: 4, length: 90), TextBody.Span(start: 9, length: 1), TextBody.Span(start: -1, length: 2), TextBody.Span(start: 2, length: Int.max)]
        #expect(TextBody.ranges(spans, in: 5) == [NSRange(location: 0, length: 3), NSRange(location: 4, length: 1), NSRange(location: 2, length: 3)])
        #expect(TextBody.ranges(spans, in: 0).isEmpty)
    }

    @Test func theSizeOfLettersGoesThroughItsRowAndStopsAtItsEnds() {
        #expect(TextBody(string: "", size: 22).size(1) == 26)
        #expect(TextBody(string: "", size: 22).size(-1) == 18)
        #expect(TextBody(string: "", size: 20).size(1) == 22) // a size from another build
        #expect(TextBody(string: "", size: 12).size(-1) == nil)
        #expect(TextBody(string: "", size: 52).size(1) == nil)
    }

    // MARK: Lists

    /// `string` with the edits made, as the text view makes them: one after the other.
    private func made(_ edits: [TextList.Edit], _ string: String) -> String {
        edits.reduce(string) { ($0 as NSString).replacingCharacters(in: $1.range, with: $1.text) }
    }

    @Test func linesBecomeAListAndStopBeingOne() {
        let lines = "ממוצע\nחציון\nשכיח", all = NSRange(location: 0, length: lines.utf16.count)
        #expect(made(TextList.edits(making: .bullets, of: lines, lines: all), lines) == "• ממוצע\n• חציון\n• שכיח")
        #expect(made(TextList.edits(making: .numbers, of: lines, lines: all), lines) == "1. ממוצע\n2. חציון\n3. שכיח")
        // Only the line the caret is in.
        #expect(made(TextList.edits(making: .checks, of: lines, lines: NSRange(location: 7, length: 0)), lines) == "ממוצע\n☐ חציון\nשכיח")
        // From one list to another, and out; a tick is kept.
        let ticks = "☑ ממוצע\nחציון"
        #expect(made(TextList.edits(making: .checks, of: ticks, lines: NSRange(location: 0, length: ticks.utf16.count)), ticks) == "☑ ממוצע\n☐ חציון")
        #expect(made(TextList.edits(making: .numbers, of: ticks, lines: NSRange(location: 0, length: 3)), ticks) == "1. ממוצע\nחציון")
        #expect(made(TextList.edits(making: nil, of: ticks, lines: NSRange(location: 0, length: 3)), ticks) == "ממוצע\nחציון")
        // The numbers go on from the line above.
        let numbers = "1. ממוצע\n2. חציון\nשכיח"
        #expect(made(TextList.edits(making: .numbers, of: numbers, lines: NSRange(location: numbers.utf16.count, length: 0)), numbers) == "1. ממוצע\n2. חציון\n3. שכיח")
        #expect(made(TextList.edits(making: .bullets, of: "", lines: NSRange(location: 0, length: 0)), "") == "• ")
    }

    @Test func aNewLineGoesOnWithTheListAndAnEmptyOneEndsIt() throws {
        func enter(_ string: String) -> String? {
            TextList.newLine(in: string, at: string.utf16.count).map { made([$0], string) }
        }
        #expect(enter("• ממוצע") == "• ממוצע\n• ")
        #expect(enter("9. ממוצע") == "9. ממוצע\n10. ")
        #expect(enter("☑ ממוצע") == "☑ ממוצע\n☐ ") // the next one is not done yet
        #expect(enter("• ממוצע\n• ") == "• ממוצע\n")
        #expect(enter("ממוצע") == nil)
        #expect(enter("") == nil)
        #expect(TextList.newLine(in: "• ממוצע", at: 0) == nil) // over the first line
        // Numbers and dots that are not a list.
        for line in ["3.5 נקודות", "2024. שנה", "1.", "•ממוצע"] { #expect(TextList.mark(of: line) == nil, "\(line)") }
    }

    @Test func numbersCountUpFromTheFirst() {
        func counted(_ string: String) -> String { made(TextList.renumbering(string), string) }
        #expect(counted("1. א\n2. ב\n2. ג\n3. ד") == "1. א\n2. ב\n3. ג\n4. ד")
        #expect(counted("4. א\n9. ב\nביניים\n7. ג") == "4. א\n5. ב\nביניים\n7. ג")
        #expect(TextList.renumbering("1. א\n2. ב").isEmpty)
        #expect(counted((1...11).map { _ in "9. x" }.joined(separator: "\n")).hasSuffix("19. x"))
    }

    @Test func aTickGoesOnAndOff() throws {
        let string = "רשימה\n☐ לקרוא\n☑ לפתור"
        let on = try #require(TextList.tick(string, at: 8))
        #expect(made([on], string) == "רשימה\n☑ לקרוא\n☑ לפתור")
        #expect(made([try #require(TextList.tick(string, at: 20))], string) == "רשימה\n☐ לקרוא\n☐ לפתור")
        #expect(TextList.tick(string, at: 2) == nil)
        #expect(TextList.tick("", at: 0) == nil)
    }

    // MARK: Placed

    @Test func aTextStartsWhereTheFingerTouched() {
        let hebrew = ElementGeometry.textBox(from: CGPoint(x: 600, y: 200), rightToLeft: true, lineHeight: 30, page: page)
        #expect(hebrew == CGRect(x: 24, y: 185, width: 576, height: 30))
        let english = ElementGeometry.textBox(from: CGPoint(x: 100, y: 200), rightToLeft: false, lineHeight: 30, page: page)
        #expect(english == CGRect(x: 100, y: 185, width: 644, height: 30))
        // At any corner of the page it is on the page, and wide enough to type in.
        for point in [CGPoint.zero, CGPoint(x: 768, y: 1086), CGPoint(x: 0, y: 1086), CGPoint(x: 768, y: 0), CGPoint(x: -40, y: 2000)] {
            for side in [true, false] {
                let frame = ElementGeometry.textBox(from: point, rightToLeft: side, lineHeight: 30, page: page)
                #expect(CGRect(origin: .zero, size: page).contains(frame) && frame.width >= 120, "\(point) \(side) \(frame)")
            }
        }
    }

    @Test func theHighestThingUnderAFingerIsTheOneItTouches() {
        let low = box(100, 100, 200, 200), high = box(200, 200, 200, 200, z: 3), turned = box(500, 500, 200, 20, angle: 90, z: 1)
        let all = [high, low, turned]
        #expect(ElementGeometry.element(at: CGPoint(x: 250, y: 250), in: all)?.id == high.id)
        #expect(ElementGeometry.element(at: CGPoint(x: 150, y: 150), in: all)?.id == low.id)
        #expect(ElementGeometry.element(at: CGPoint(x: 600, y: 420), in: all)?.id == turned.id) // it stands up now
        #expect(ElementGeometry.element(at: CGPoint(x: 520, y: 510), in: all) == nil) // where it lay
        #expect(ElementGeometry.element(at: CGPoint(x: 95, y: 150), in: all) == nil)
        #expect(ElementGeometry.element(at: CGPoint(x: 95, y: 150), in: all, slack: 8)?.id == low.id)
        // Two at one height: the one put there later.
        let first = box(0, 0, 50, 50), second = box(0, 0, 50, 50)
        #expect(ElementGeometry.element(at: CGPoint(x: 20, y: 20), in: [first, second])?.id == second.id)
    }

    // MARK: Moved

    @Test func aMovedThingLiesOnThePagesMiddleAndEdges() {
        let element = box(100, 100, 200, 100)
        let free = ElementGeometry.moved(element, by: CGPoint(x: 30, y: 40), page: page, reach: 6)
        #expect(free.element.frame.origin == CGPoint(x: 130, y: 140) && free.guides == ElementGeometry.Guides())
        let middle = ElementGeometry.moved(element, by: CGPoint(x: 188, y: 40), page: page, reach: 6)
        #expect(middle.element.frame.midX == 384 && middle.guides == ElementGeometry.Guides(x: 384))
        let corner = ElementGeometry.moved(element, by: CGPoint(x: 465, y: 889), page: page, reach: 6)
        #expect(corner.element.frame.maxX == 768 && corner.element.frame.maxY == 1086)
        #expect(corner.guides == ElementGeometry.Guides(x: 768, y: 1086))
        // Turned: it is the box around it that lies on the edge.
        let turned = ElementGeometry.moved(box(100, 100, 200, 100, angle: 90), by: CGPoint(x: -147, y: 0), page: page, reach: 6)
        #expect(abs(ElementGeometry.bounds(of: turned.element).minX) < 0.001)
        // Thrown off the page, its middle stays on it.
        let away = ElementGeometry.moved(element, by: CGPoint(x: 5000, y: -5000), page: page, reach: 6).element
        #expect(near(ElementGeometry.centre(of: away.frame), CGPoint(x: 768, y: 0)))
    }

    // MARK: Sized

    @Test func aPictureKeepsItsShapeAndItsOtherCorner() {
        let element = box(100, 100, 200, 100)
        let larger = ElementGeometry.sized(element, edge: 1, 1, by: CGPoint(x: 100, y: 50), proportional: true)
        #expect(near(larger.frame, CGRect(x: 100, y: 100, width: 300, height: 150)))
        let start = ElementGeometry.sized(element, edge: -1, -1, by: CGPoint(x: 100, y: 50), proportional: true)
        #expect(near(start.frame, CGRect(x: 200, y: 150, width: 100, height: 50)))
        // Dragged past its other corner it is small, never turned over.
        let least = ElementGeometry.sized(element, edge: 1, 1, by: CGPoint(x: -900, y: -900), proportional: true)
        #expect(near(least.frame, CGRect(x: 100, y: 100, width: 64, height: 32)))
        // Turned, the corner across stays where it is on the page.
        let turned = box(100, 100, 200, 100, angle: 30)
        let held = ElementGeometry.place(x: -1, y: -1, of: turned)
        let sized = ElementGeometry.sized(turned, edge: 1, 1, by: CGPoint(x: 60, y: 80), proportional: true)
        #expect(near(ElementGeometry.place(x: -1, y: -1, of: sized), held))
        #expect(abs(sized.frame.width / sized.frame.height - 2) < 0.001 && sized.frame.width > 200)
    }

    @Test func aSideMovesAlone() {
        let element = box(100, 100, 200, 100)
        #expect(near(ElementGeometry.sized(element, edge: 1, 0, by: CGPoint(x: 40, y: 90), proportional: false).frame, CGRect(x: 100, y: 100, width: 240, height: 100)))
        #expect(near(ElementGeometry.sized(element, edge: -1, 0, by: CGPoint(x: 400, y: 0), proportional: false).frame, CGRect(x: 268, y: 100, width: 32, height: 100)))
        #expect(near(ElementGeometry.sized(element, edge: 1, 1, by: CGPoint(x: 10, y: 30), proportional: false).frame, CGRect(x: 100, y: 100, width: 210, height: 130)))
        // A text of one line is lower than the least a side is dragged to: made narrower, it stays where it is.
        var line = element
        line.frame = CGRect(x: 100, y: 100, width: 200, height: 26)
        #expect(near(ElementGeometry.sized(line, edge: 1, 0, by: CGPoint(x: -40, y: 0), proportional: false).frame, CGRect(x: 100, y: 100, width: 160, height: 26)))
    }

    // MARK: Turned

    @Test func aTurnFollowsTheFingerAndRestsStraight() {
        let element = box(100, 100, 200, 100) // its middle is at 200, 150
        let top = CGPoint(x: 200, y: 50)
        #expect(ElementGeometry.turned(element, from: top, to: CGPoint(x: 300, y: 150)).angle == 90)
        #expect(ElementGeometry.turned(element, from: top, to: CGPoint(x: 100, y: 150)).angle == 270)
        #expect(ElementGeometry.turned(element, from: top, to: CGPoint(x: 203, y: 50)).angle == 0)
        #expect(abs(ElementGeometry.turned(element, from: top, to: CGPoint(x: 200 + 100 * tan(20 * CGFloat.pi / 180), y: 50)).angle - 20) < 0.001)
        for degrees in stride(from: CGFloat(-720), through: 720, by: 7) {
            var turned = element
            turned.angle = degrees
            #expect((0..<360).contains(ElementGeometry.turned(turned, from: top, to: CGPoint(x: 190, y: 40)).angle))
        }
    }

    // MARK: Cropped

    @Test func whatIsLeftOfAPictureStaysWhereItWas() throws {
        let element = box(100, 100, 400, 200)
        let whole = ElementGeometry.whole(element.frame, crop: nil)
        #expect(whole == element.frame)
        let part = ElementGeometry.part(whole, edge: -1, -1, by: CGPoint(x: 100, y: 50), in: whole)
        #expect(part == CGRect(x: 200, y: 150, width: 300, height: 150))
        let cropped = ElementGeometry.cropped(element, to: part, of: whole)
        #expect(cropped.frame == part)
        guard case .picture(let picture) = cropped.kind else { return }
        let crop = try #require(picture.crop)
        #expect(near(crop, CGRect(x: 0.25, y: 0.25, width: 0.75, height: 0.75)))
        // What was cut off comes back whole, also after the picture was made larger.
        #expect(near(ElementGeometry.whole(cropped.frame, crop: crop), whole))
        let back = ElementGeometry.cropped(cropped, to: whole, of: whole)
        #expect(back.frame == whole && back.kind == element.kind)
        // It does not go past the picture, or to nothing.
        #expect(ElementGeometry.part(whole, edge: 1, 1, by: CGPoint(x: 900, y: 900), in: whole) == whole)
        #expect(ElementGeometry.part(whole, edge: 1, 0, by: CGPoint(x: -900, y: 0), in: whole).width == 32)
        // Turned a quarter: what was right of the middle is under it now, and still is.
        let turned = box(100, 100, 400, 200, angle: 90)
        let right = ElementGeometry.cropped(turned, to: CGRect(x: 300, y: 100, width: 200, height: 200), of: turned.frame)
        #expect(near(ElementGeometry.centre(of: right.frame), CGPoint(x: 300, y: 300)))
    }

    // MARK: Piled

    @Test func aStepUpPassesTheNextThingItTouches() throws {
        let low = box(0, 0, 100, 100, z: 0), away = box(500, 500, 10, 10, z: 1), high = box(50, 50, 100, 100, z: 2)
        let up = try #require(PageElements.moved(low.id, up: true, in: [low, away, high]))
        #expect(PageElements.pile(up).map(\.id) == [away.id, high.id, low.id])
        #expect(PageElements.moved(high.id, up: true, in: [low, away, high]) == nil)
        #expect(PageElements.moved(away.id, up: false, in: [low, away, high]) == nil) // nothing under it to pass
        let down = try #require(PageElements.moved(low.id, up: false, in: up))
        #expect(PageElements.pile(down).last?.id == high.id)
        #expect(PageElements.adding([away, low], to: [high]).map(\.z) == [2, 3, 4])
        #expect(PageElements.adding([high], to: []).map(\.z) == [0])
    }

    @Test func aFingerFindsTheNearestHandleAndTheBodyOfASmallOne() {
        let box = CGRect(x: 100, y: 100, width: 300, height: 200)
        let grip = { ElementGeometry.grip(at: $0, of: box, among: ElementGeometry.corners + [.turn], reach: 22, stem: 32) }
        #expect(grip(CGPoint(x: 110, y: 108)) == .edge(x: -1, y: -1))
        #expect(grip(CGPoint(x: 412, y: 306)) == .edge(x: 1, y: 1))
        #expect(grip(CGPoint(x: 250, y: 330)) == .turn)
        #expect(grip(CGPoint(x: 250, y: 200)) == .body)
        #expect(grip(CGPoint(x: 440, y: 200)) == nil)
        let small = CGRect(x: 0, y: 0, width: 36, height: 36)
        #expect(ElementGeometry.grip(at: CGPoint(x: 18, y: 18), of: small, among: ElementGeometry.corners, reach: 22, stem: 32) == .body)
        #expect(ElementGeometry.grip(at: CGPoint(x: 48, y: 44), of: small, among: ElementGeometry.corners, reach: 22, stem: 32) == .edge(x: 1, y: 1))
    }

    @Test func aTextIsTypedInABoxWithRoomFromTheSideItHoldsTo() {
        let page = PageGeometry.size
        let frame = CGRect(x: 500, y: 40, width: 100, height: 27)
        var text = TextBody(string: "שלום")
        let roomy = { (text: TextBody) in ElementGeometry.roomy(PageElement(frame: frame, kind: .text(text)), page: page).frame }
        #expect(roomy(text) == CGRect(x: 24, y: 40, width: 576, height: 27)) // its right side stays
        text.alignment = .left
        #expect(roomy(text) == CGRect(x: 500, y: 40, width: 244, height: 27))
        text.alignment = .middle
        #expect(roomy(text) == CGRect(x: 356, y: 40, width: 388, height: 27))
        text.note = .yellow
        #expect(roomy(text) == frame) // a note is as wide as it was made
    }
}
