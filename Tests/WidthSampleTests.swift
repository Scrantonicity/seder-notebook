#if canImport(UIKit)
import PencilKit
import SwiftUI
import Testing
@testable import SederNotebook

/// The dot on the slider of widths and the line beside it are as thick as the line on the page.
@MainActor
struct WidthSampleTests {
    let tools: ToolState

    init() throws {
        let name = "width-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        tools = ToolState(defaults: defaults, notebook: UUID())
    }

    /// Its ink from above, 0 to 1 in each pixel.
    private func alpha(_ image: CGImage) throws -> (ink: [CGFloat], wide: Int, high: Int) {
        let (w, h) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let context = try #require(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ((0..<w * h).map { CGFloat(pixels[$0 * 4 + 3]) / 255 }, w, h)
    }

    /// How wide the page has a level line of this tool, under a hand that presses evenly, over a part `long` of it.
    private func written(_ kind: ToolKind, long: CGFloat = 1) throws -> CGFloat {
        let scale: CGFloat = 8, nib = Nib(try #require(ToolState.canvasTool(kind, tools.style) as? PKInkingTool), width: tools.style.width(of: kind))
        let steps = (0...60).map { HeldFigure.Step(place: CGPoint(x: 20 + 4 * CGFloat($0), y: 100), time: Double($0) / 60, force: 1, altitude: .pi / 3) }
        let stroke = try #require(HeldFigure.stroke(steps, tool: nib))
        let image = try #require(PKDrawing(strokes: [stroke]).image(from: CGRect(x: 140, y: 60, width: long, height: 80), scale: scale).cgImage)
        let (ink, w, h) = try alpha(image)
        guard long == 1 else { return ink.reduce(0, +) / max(ink.max() ?? 1, 0.01) / CGFloat(w) / scale } // the pencil has a grain
        let column = (0..<h).map { ink[$0 * w + w / 2] }
        return column.reduce(0, +) / max(column.max() ?? 1, 0.01) / scale
    }

    /// The thickest place of the sample line, whichever way it runs there.
    private func thickest(_ mark: LineMark) throws -> CGFloat {
        let scale: CGFloat = 8, renderer = ImageRenderer(content: mark.environment(\.colorScheme, .light))
        renderer.scale = scale
        let (ink, w, h) = try alpha(try #require(renderer.cgImage))
        let half = (ink.max() ?? 1) / 2
        func isInk(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < w && y < h && ink[y * w + x] >= half }
        // Around it: the first bare pixels.
        var bare: [(Int, Int)] = []
        for y in -1...h { for x in -1...w where !isInk(x, y) && (isInk(x - 1, y) || isInk(x + 1, y) || isInk(x, y - 1) || isInk(x, y + 1)) { bare.append((x, y)) } }
        var best = 0
        for y in stride(from: h / 4, to: 3 * h / 4, by: 2) {
            for x in stride(from: w / 3, to: 3 * w / 4, by: 2) where isInk(x, y) {
                var near = Int.max
                for (a, b) in bare { near = min(near, (a - x) * (a - x) + (b - y) * (b - y)) }
                best = max(best, near)
            }
        }
        return 2 * CGFloat(best).squareRoot() / scale
    }

    @Test(arguments: [false, true], [1, 2] as [CGFloat])
    func aWidthOfTheBallPenIsShownAsThickAsItWrites(even: Bool, zoom: CGFloat) throws {
        tools.tap(.ballPen)
        tools.style.even = even
        for stop in ToolKind.ballPen.allWidths {
            tools.setWidth(stop)
            let real = min(try written(.ballPen) * zoom, Size.widthShown)
            let shown = WidthSlider.shown(tools.style, of: .ballPen, zoom: zoom)
            #expect(abs(shown - real) < max(0.12 * zoom, 0.05 * real), "\(stop): \(shown) for \(real)")
            guard zoom > 1, shown >= 1 else { continue } // too fine to measure in a picture
            let line = try thickest(LineMark(line: .solid, even: even, width: shown))
            #expect(abs(line - shown) < max(0.35, 0.08 * shown), "\(stop): the line is \(line) and the dot \(shown)")
        }
    }

    /// The same of the inks whose width is one whichever way the line goes.
    @Test(arguments: [ToolKind.pencil, .highlighter])
    func aWidthOfTheOtherInksIsShownAsThickAsItWrites(_ kind: ToolKind) throws {
        tools.tap(kind)
        for stop in kind.allWidths {
            tools.setWidth(stop)
            let real = min(try written(kind, long: 60), Size.widthShown), shown = WidthSlider.shown(tools.style, of: kind, zoom: 1)
            print("MEASURE slider, \(kind) \(stop): shown \(shown), written \(real)")
            #expect(abs(shown - real) < max(0.4, 0.12 * real), "\(kind) \(stop): \(shown) for \(real)")
        }
    }

    private nonisolated static let byHand: [(ToolKind, CGFloat, CGFloat, CGFloat)] = [
        (.fountainPen, 2, 1.55, 4), (.fountainPen, 4, 1.22, 8), (.fountainPen, 8, 2.31, 16),
        (.calligraphy, 5, 1, 8.17), (.calligraphy, 8, 1.99, 14.06), (.calligraphy, 14, 3, 22.71),
        (.pencil, 2.5, 0.78, 0.74), (.pencil, 4, 1.39, 1.32), (.pencil, 7, 3.21, 3.14),
        (.highlighter, 12, 10.03, 10.03), (.highlighter, 20, 16.9, 16.9), (.highlighter, 32, 27.52, 27.52),
    ]

    /// And as thick as PencilKit's own line under a finger, measured on the screen of an iPad: `across` the page and `down` it.
    /// The fountain pen and the calligraphy pen are thin one way and thick the other, and the dot is between the two.
    @Test(arguments: WidthSampleTests.byHand)
    func theDotIsAsThickAsALineWrittenByHand(_ kind: ToolKind, _ width: CGFloat, across: CGFloat, down: CGFloat) {
        tools.tap(kind)
        tools.setWidth(width)
        let shown = WidthSlider.shown(tools.style, of: kind, zoom: 1), slack = max(0.4, 0.12 * min(across, down))
        #expect(shown > min(across, down) - slack && shown < max(across, down) + slack, "\(kind) \(width): \(shown) for \(across) and \(down)")
    }

    /// The thicker stop never looks thinner, and the page's zoom changes the line and not the eraser.
    @Test func theSampleGrowsWithTheWidthAndWithThePage() {
        for kind in ToolKind.allCases where !kind.allWidths.isEmpty {
            tools.tap(kind)
            let shown = kind.allWidths.map { width in tools.setWidth(width); return WidthSlider.shown(tools.style, of: kind, zoom: 1) }
            #expect(shown == shown.sorted() && shown.last! <= Size.widthShown)
            tools.setWidth(kind.allWidths[0])
            let twice = WidthSlider.shown(tools.style, of: kind, zoom: 2)
            #expect(twice == min(shown[0] * (kind == .eraser ? 1 : 2), Size.widthShown))
        }
    }
}
#endif
