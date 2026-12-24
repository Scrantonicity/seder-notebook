import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// A stroke's figure as a thing on the page: it lies just where the stroke's figure lay, and is
/// the form a student would have chosen for it.
nonisolated struct FigureFromInkTests {
    private static func turned(_ points: [CGPoint], _ degrees: CGFloat, about c: CGPoint = CGPoint(x: 300, y: 300)) -> [CGPoint] {
        let a = degrees * .pi / 180
        return points.map { CGPoint(x: c.x + ($0.x - c.x) * cos(a) - ($0.y - c.y) * sin(a), y: c.y + ($0.x - c.x) * sin(a) + ($0.y - c.y) * cos(a)) }
    }

    private static func even(_ count: Int, _ radius: CGFloat = 80, inner: CGFloat = 1, from: CGFloat = -90) -> [CGPoint] {
        (0..<count).map { i in
            let (a, r) = ((from + 360 * CGFloat(i) / CGFloat(count)) * .pi / 180, i % 2 == 1 ? radius * inner : radius)
            return CGPoint(x: 300 + r * cos(a), y: 300 + r * sin(a))
        }
    }

    private static let box = CGRect(x: 100, y: 120, width: 200, height: 90)
    private static let cases: [(RecognizedShape, ShapeBody.Form, Bool)] = [
        (.line(CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 260)), .line, false),
        (.curve(CGPoint(x: 100, y: 200), CGPoint(x: 260, y: 60), CGPoint(x: 300, y: 260)), .line, false),
        (.rectangle(box, rotation: 0.4), .rectangle, false), (.ellipse(box, rotation: -1.1), .ellipse, false),
        (.triangle(CGPoint(x: 200, y: 100), CGPoint(x: 260, y: 220), CGPoint(x: 140, y: 220)), .triangle, false),
        (.triangle(CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 220), CGPoint(x: 260, y: 220)), .triangle, true),
        (.polygon(turned([CGPoint(x: 300, y: 200), CGPoint(x: 360, y: 300), CGPoint(x: 300, y: 400), CGPoint(x: 240, y: 300)], 20)), .diamond, false),
        (.polygon([CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 120), CGPoint(x: 260, y: 240), CGPoint(x: 90, y: 210)]), .rectangle, true),
        (.polygon(even(5)), .polygon, false), (.polygon(even(6, from: 0)), .polygon, false), (.polygon(turned(even(7), 11)), .polygon, false),
        (.polygon(even(8, from: 22.5)), .polygon, false), (.polygon(turned(even(10, inner: 0.4), 9)), .star, false),
        (.polygon(even(10, from: 54)), .polygon, true),
    ]

    @Test(arguments: cases.indices) func theThingLiesWhereTheFigureLay(_ i: Int) throws {
        let (shape, form, own) = Self.cases[i]
        let element = try #require(shape.element(style: ToolStyle(), of: .ballPen))
        let body = try #require(element.shape)
        #expect(body.form == form && (body.points != nil) == own)
        let middle = CGPoint(x: element.frame.midX, y: element.frame.midY)
        let outline = Self.turned(body.traced(in: element.frame), element.angle, about: middle)
        let meant = ShapeRecognizer.outline(of: shape)
        for point in meant { #expect(Track.distance(from: point, to: outline) < 2.5, "\(point)") }
        for point in outline { #expect(Track.distance(from: point, to: meant) < 2.5, "\(point)") }
        // It is read back from a file as it was.
        let read = PageElements.decode(try PageElements.encode([element]))
        #expect(read?.first == element)
    }

    @Test func anArrowHasItsHeadWhereThePencilEnded() throws {
        let body = try #require(RecognizedShape.arrow(CGPoint(x: 100, y: 100), CGPoint(x: 260, y: 100)).element(style: ToolStyle(), of: .ballPen)?.shape)
        #expect(body.end.head == .arrow && body.start.head == .none && body.end.x > body.start.x)
    }

    @Test func cornersThatAreNoPlacesAreLeftOut() throws {
        let element = try #require(Self.cases[7].0.element(style: ToolStyle(), of: .ballPen))
        let text = String(decoding: try PageElements.encode([element]), as: UTF8.self)
        let broken = text.replacing(/"points" : \[\s*\[/, with: "\"points\" : [ 7, [")
        #expect(broken != text)
        #expect(PageElements.decode(Data(broken.utf8))?.first?.shape?.form == .rectangle)
    }
}
