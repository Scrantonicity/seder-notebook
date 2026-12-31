#if canImport(UIKit)
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// A highlighter along the words of a file, and what a marker does to the ink it goes over.
@MainActor
struct TextMarksTests {
    /// Two lines of words, at 100 and at 150 from the top, from 50 on.
    static func page() throws -> PDFPage {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800)).pdfData { ctx in
            ctx.beginPage()
            for (i, line) in ["alpha beta gamma", "delta epsilon zeta"].enumerated() {
                (line as NSString).draw(at: CGPoint(x: 50, y: 100 + 50 * CGFloat(i)), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            }
        }
        return try #require(PDFDocument(data: data)?.page(at: 0))
    }
    /// From the file's space, from the bottom up, to the page's.
    static let way = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 800)

    @Test(.enabled(if: isInTheApp)) func aMarkGoesFromTheFirstWordToTheLast() throws {
        let page = try Self.page()
        let one = TextMarks.lines(from: CGPoint(x: 60, y: 110), to: CGPoint(x: 110, y: 112), on: page, Self.way)
        try #require(one.count == 1)
        #expect(abs(one[0].minX - 50) < 3)
        #expect(abs(one[0].maxX - 140) < 30)
        #expect(abs(one[0].midY - 112) < 8)
        let two = TextMarks.lines(from: CGPoint(x: 60, y: 110), to: CGPoint(x: 80, y: 160), on: page, Self.way)
        try #require(two.count == 2)
        #expect(two[0].maxX > 180 && two[1].maxX < 120) // the first to its end, the second to its first word's
        #expect(TextMarks.lines(from: CGPoint(x: 400, y: 600), to: CGPoint(x: 80, y: 160), on: page, Self.way).isEmpty)
    }

    @Test func partsOfALineAreOneMark() {
        let (a, b, c) = (CGRect(x: 0, y: 0, width: 50, height: 20), CGRect(x: 55, y: 2, width: 50, height: 18), CGRect(x: 0, y: 24, width: 80, height: 20))
        #expect(TextMarks.joined([c, b, a]) == [CGRect(x: 0, y: 0, width: 105, height: 20), c])
        #expect(TextMarks.joined([a, CGRect(x: 300, y: 0, width: 50, height: 20)]).count == 2)
        let turned = CGRect(x: 0, y: 0, width: 20, height: 50)
        #expect(TextMarks.joined([turned, CGRect(x: 0, y: 55, width: 20, height: 50)], upright: false) == [CGRect(x: 0, y: 0, width: 20, height: 105)])
    }

    /// As high as it is seen in a picture, and as wide over a line that goes down the page.
    @Test(arguments: [8, 12, 24, 40, 70] as [CGFloat], [true, false]) func aMarkIsAsHighAsItsLine(_ high: CGFloat, upright: Bool) throws {
        let line = upright ? CGRect(x: 50, y: 100 - high / 2, width: 200, height: high) : CGRect(x: 100 - high / 2, y: 50, width: high, height: 200)
        let mark = try #require(TextMarks.mark(line, tool: PKInkingTool(.marker, color: .yellow, width: 12), upright: upright))
        let first = mark.path[0].location, begins = upright ? first.x : first.y
        #expect(mark.ink.inkType == .marker && abs(begins - 50) < 1)
        #expect(InkPick.places(of: mark).allSatisfy { abs((upright ? $0.y : $0.x) - 100) < 1 })
        let seen = try MadeInkTests.seen(mark, down: !upright).thick
        print("MEASURE mark over a line of \(high), \(upright ? "across" : "down"): \(seen)")
        #expect(abs(seen - high) < max(0.5, 0.05 * high), "\(seen) for \(high)")
    }

    /// Writing stays dark under a marker, whichever of them came first.
    @Test(arguments: [true, false]) func aMarkerLiesBehindTheWriting(_ last: Bool) throws {
        let pen = InkEraseTests.line(50, width: 8), marker = InkEraseTests.line(50, width: 30, ink: PKInk(.marker, color: .yellow), at: 1001)
        let drawing = PKDrawing(strokes: last ? [pen, marker] : [marker, pen])
        var picture: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { picture = drawing.image(from: CGRect(x: 0, y: 0, width: 200, height: 100), scale: 1) }
        var pixels = [UInt8](repeating: 255, count: 200 * 100 * 4)
        let ctx = try #require(CGContext(data: &pixels, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 800, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(try #require(picture?.cgImage), in: CGRect(x: 0, y: 0, width: 200, height: 100))
        let at = (50 * 200 + 100) * 4
        print("MEASURE marker over ink:", last, pixels[at], pixels[at + 1], pixels[at + 2])
        #expect(pixels[at] < 90 && pixels[at + 1] < 90 && pixels[at + 2] < 90)
    }
}
#endif
