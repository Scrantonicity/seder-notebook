import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

struct InkFillTests {
    static let page = CGSize(width: 300, height: 400)

    static func wall(_ points: [CGPoint], closed: Bool = false, width: CGFloat = 3) -> InkFill.Wall {
        let way = CGMutablePath()
        way.addLines(between: points)
        if closed { way.closeSubpath() }
        return InkFill.Wall(way: way, width: width)
    }
    static let square = [CGPoint(x: 50, y: 60), CGPoint(x: 150, y: 60), CGPoint(x: 150, y: 160), CGPoint(x: 50, y: 160)]

    static func box(_ points: [CGPoint]) -> CGRect {
        let (xs, ys) = (points.map(\.x), points.map(\.y))
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    @Test func aClosedPlaceIsFilledToTheMiddleOfItsLine() throws {
        let outline = try #require(InkFill.outline(around: CGPoint(x: 100, y: 100), on: Self.page, walls: [Self.wall(Self.square, closed: true)]))
        #expect(outline.count == 4)
        let box = Self.box(outline)
        #expect(abs(box.minX - 50) <= 2 && abs(box.minY - 60) <= 2 && abs(box.maxX - 150) <= 2 && abs(box.maxY - 160) <= 2)
        let fill = try #require(InkFill.element(outline, colour: [1, 0, 0, 1]))
        #expect(fill.frame == box && fill.shape?.outlined == false && fill.shape?.fill == [1, 0, 0, 1])
        // It is read back as it was written.
        #expect(try JSONDecoder().decode(PageElement.self, from: JSONEncoder().encode(fill)) == fill)
    }

    @Test func aCornerIsOnePointWhereverItLies() throws {
        for part in 0..<10 {
            for width in [1.5, 3, 5.4] as [CGFloat] {
                let square = Self.square.map { CGPoint(x: $0.x + CGFloat(part) / 10, y: $0.y + CGFloat(part) / 10) }
                let outline = InkFill.outline(around: CGPoint(x: 100, y: 100), on: Self.page, walls: [Self.wall(square, closed: true, width: width)])
                #expect(outline?.count == 4, "a line of \(width), \(part) tenths off")
            }
        }
    }

    @Test func whereItIsOpenOrOnInkOrOutsideNothingIsFilled() {
        let open = [Self.wall(Self.square)], closed = [Self.wall(Self.square, closed: true)]
        #expect(InkFill.outline(around: CGPoint(x: 100, y: 100), on: Self.page, walls: open) == nil)
        #expect(InkFill.outline(around: CGPoint(x: 50, y: 100), on: Self.page, walls: closed) == nil)
        #expect(InkFill.outline(around: CGPoint(x: 250, y: 300), on: Self.page, walls: closed) == nil)
        #expect(InkFill.outline(around: CGPoint(x: 100, y: 500), on: Self.page, walls: closed) == nil)
    }

    @Test func thePageEdgesCloseAPlace() throws {
        let outline = try #require(InkFill.outline(around: CGPoint(x: 20, y: 20), on: Self.page, walls: [Self.wall([CGPoint(x: -5, y: 100), CGPoint(x: 305, y: 100)])]))
        let box = Self.box(outline)
        #expect(box.minX == 0 && box.minY == 0 && box.maxX == 300 && abs(box.maxY - 100) <= 2)
    }

    @Test func aRoundOneKeepsItsForm() throws {
        let ring = InkFill.Wall(way: CGPath(ellipseIn: CGRect(x: 50, y: 50, width: 200, height: 200), transform: nil), width: 4)
        let outline = try #require(InkFill.outline(around: CGPoint(x: 150, y: 150), on: Self.page, walls: [ring]))
        #expect(outline.count > 12 && outline.count <= ShapeBody.mostPoints)
        #expect(outline.allSatisfy { abs(hypot($0.x - 150, $0.y - 150) - 100) < 4 })
    }

    @Test func aWholePageIsLookedThroughAtOnce() {
        let size = PageGeometry.size
        let walls: [InkFill.Wall] = (0..<2000).map { i in
            let from = CGPoint(x: CGFloat(i % 50 * 15), y: CGFloat(i / 50 * 27))
            return Self.wall([from, CGPoint(x: from.x + 9, y: from.y + 12)], width: 2)
        }
        let time = ContinuousClock().measure { _ = InkFill.outline(around: CGPoint(x: 13, y: 20), on: size, walls: walls + [Self.wall([CGPoint(x: -5, y: 1000), CGPoint(x: 800, y: 1000)])]) }
        print("MEASURE fill of a page with 2000 strokes:", time)
        #expect(time < .seconds(5 * pace)) // not a release build
    }
}

struct FigurePointsTests {
    static func figure(_ form: ShapeBody.Form, angle: CGFloat = 0) -> PageElement {
        PageElement(frame: CGRect(x: 100, y: 100, width: 100, height: 60), kind: .shape(ShapeBody(form: form, width: 4)), angle: angle)
    }
    /// The corners of a figure where they are seen on the page.
    static func corners(_ figure: PageElement) -> [CGPoint] {
        let middle = ElementGeometry.centre(of: figure.frame)
        return (figure.shape?.placed(in: figure.frame) ?? []).map {
            let away = ElementGeometry.turned(CGPoint(x: $0.x - middle.x, y: $0.y - middle.y), by: figure.angle)
            return CGPoint(x: middle.x + away.x, y: middle.y + away.y)
        }
    }

    @Test(arguments: [ShapeBody.Form.rectangle, .triangle, .star, .diamond, .polygon], [CGFloat(0), 30, 200])
    func oneCornerMovesAndTheOthersStay(_ form: ShapeBody.Form, _ angle: CGFloat) {
        let figure = Self.figure(form, angle: angle), old = Self.corners(figure)
        let new = Self.corners(figure.moving(1, by: CGPoint(x: 40, y: -25)))
        for i in old.indices {
            let to = i == 1 ? CGPoint(x: old[i].x + 40, y: old[i].y - 25) : old[i]
            #expect(hypot(new[i].x - to.x, new[i].y - to.y) < 0.01)
        }
    }

    @Test func eachFormHasItsPoints() {
        #expect(Self.figure(.rectangle).pointGrips?.count == 4 && Self.figure(.triangle).pointGrips?.count == 3 && Self.figure(.star).pointGrips?.count == 10)
        #expect(Self.figure(.ellipse).pointGrips == ElementGeometry.sides && Self.figure(.line).pointGrips == nil)
        #expect(ElementAction.keys(for: Self.figure(.rectangle)).contains(.points) && ElementAction.keys(for: Self.figure(.rectangle), pointing: true).contains(.box))
        #expect(!ElementAction.keys(for: Self.figure(.line)).contains(.points))
    }

    @Test func aFigurePulledFlatStaysAsItWas() {
        let flat = Self.figure(.triangle)
        #expect(flat.moving(0, by: CGPoint(x: 0, y: 56)) == flat && flat.moving(9, by: CGPoint(x: 5, y: 5)) == flat)
    }

    @Test func twoFingersKeepTheProportions() {
        let old = Self.figure(.rectangle)
        let new = old.pinched(from: (CGPoint(x: 120, y: 130), CGPoint(x: 180, y: 130)), to: (CGPoint(x: 90, y: 130), CGPoint(x: 210, y: 130)))
        #expect(abs(new.frame.width - 200) < 0.01 && abs(new.frame.height - 120) < 0.01 && new.angle == 0 && new.id == old.id)
        #expect(abs(new.frame.midX - 150) < 0.01 && abs(new.frame.midY - 130) < 0.01)
    }

    @Test func aThingStandsOnALineOfThePaper() {
        let thing = Self.figure(.rectangle), page = PageGeometry.size
        func moved(_ y: CGFloat) -> PageElement { ElementGeometry.moved(thing, by: CGPoint(x: 0, y: y), page: page, reach: 8, ruling: ([], [96, 128, 160, 192])).element }
        #expect(moved(29).frame.maxY == 192 && moved(35).frame.maxY == 192 && moved(20).frame.maxY == 180)
    }
}
