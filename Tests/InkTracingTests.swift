import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// A picture of lines becomes those lines: one to each, as wide and in the colour they were.
nonisolated struct InkTracingTests {
    /// White paper with what `draw` puts on it, its origin at the top left.
    private func pixels(_ width: Int, _ height: Int, ground: CGFloat = 1, _ draw: (CGContext) -> Void) throws -> [UInt8] {
        let ctx = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: ground, green: ground, blue: ground, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setLineCap(.round)
        draw(ctx)
        return Array(UnsafeBufferPointer(start: try #require(ctx.data).assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    private func line(_ ctx: CGContext, _ from: CGPoint, _ to: CGPoint, _ width: CGFloat, _ colour: CGColor = CGColor(gray: 0, alpha: 1)) {
        ctx.setStrokeColor(colour)
        ctx.setLineWidth(width)
        ctx.move(to: from)
        ctx.addLine(to: to)
        ctx.strokePath()
    }

    private func length(_ line: InkTracing.Line) -> CGFloat {
        zip(line.points, line.points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    @Test func aLineIsOneStroke() throws {
        let found = InkTracing.lines(in: try pixels(300, 200) { line($0, CGPoint(x: 40, y: 60), CGPoint(x: 240, y: 120), 6) }, width: 300, height: 200)
        let only = try #require(found.first)
        #expect(found.count == 1)
        #expect((190...225).contains(length(only)))
        #expect((4...8).contains(only.width))
        #expect(only.colour == nil)
        let ends = [only.points[0], only.points[only.points.count - 1]].sorted { $0.x < $1.x }
        #expect(hypot(ends[0].x - 40, ends[0].y - 60) < 6 && hypot(ends[1].x - 240, ends[1].y - 120) < 6)
    }

    /// Two that cross: the straight one goes on through the crossing, and nothing is lost of the other.
    @Test func acrossEachOther() throws {
        let found = InkTracing.lines(in: try pixels(300, 300) {
            line($0, CGPoint(x: 30, y: 150), CGPoint(x: 270, y: 150), 5)
            line($0, CGPoint(x: 150, y: 30), CGPoint(x: 150, y: 270), 5)
        }, width: 300, height: 300)
        #expect((2...3).contains(found.count))
        #expect((460...500).contains(found.map(length).reduce(0, +)))
        #expect((found.map(length).max() ?? 0) > 220)
    }

    @Test func aClosedOneAndADot() throws {
        let found = InkTracing.lines(in: try pixels(300, 300) {
            line($0, CGPoint(x: 250, y: 250), CGPoint(x: 250, y: 250), 8)
            $0.setLineWidth(4)
            $0.strokeEllipse(in: CGRect(x: 50, y: 50, width: 120, height: 120))
        }, width: 300, height: 300)
        #expect(found.count == 2, "\(found.map { "\(Int(length($0))) long, \($0.width) wide, \($0.points[0]) to \($0.points[$0.points.count - 1])" })")
        let ring = try #require(found.max { length($0) < length($1) }), dot = try #require(found.min { length($0) < length($1) })
        #expect((330...400).contains(length(ring))) // it closes
        #expect(dot.width > 4 && abs(dot.points[0].x - 250) < 5)
    }

    @Test func inItsColour() throws {
        let red = CGColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1)
        let found = InkTracing.lines(in: try pixels(200, 200) { line($0, CGPoint(x: 40, y: 40), CGPoint(x: 160, y: 40), 6, red) }, width: 200, height: 200)
        let colour = try #require(found.first?.colour)
        #expect(colour[0] > 0.7 && colour[1] < 0.35)
    }

    /// A page half in shadow, a board with light writing, and a page with nothing on it.
    @Test func whateverTheGroundIs() throws {
        let shadow = try pixels(400, 200) {
            $0.setFillColor(CGColor(gray: 0.6, alpha: 1))
            $0.fill(CGRect(x: 0, y: 0, width: 400, height: 100))
            line($0, CGPoint(x: 40, y: 50), CGPoint(x: 360, y: 50), 5, CGColor(gray: 0.2, alpha: 1))
        }
        #expect(InkTracing.lines(in: shadow, width: 400, height: 200).contains { length($0) > 300 })
        let board = try pixels(300, 200, ground: 0.12) { line($0, CGPoint(x: 40, y: 100), CGPoint(x: 260, y: 100), 5, CGColor(gray: 0.95, alpha: 1)) }
        #expect(InkTracing.lines(in: board, width: 300, height: 200).count == 1)
        #expect(InkTracing.lines(in: try pixels(300, 200) { _ in }, width: 300, height: 200).isEmpty)
        #expect(InkTracing.lines(in: [], width: 0, height: 0).isEmpty)
    }
}
