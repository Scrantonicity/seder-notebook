#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Pictures of one letter, at the last moment before the lift and a second after it. Only for a run that is looked at.
@MainActor struct LettersTests {
    @Test(arguments: [0.5, 1, 2] as [CGFloat], [OneLookTests.Hand.light, .firm])
    func letters(_ pen: CGFloat, _ press: OneLookTests.Hand) async throws {
        // The run uploads this folder.
        let to = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "screenshots")
        try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        let look = try OneLookTests()
        look.tools.setWidth(pen)
        look.view.tools = nil
        look.view.tools = look.tools
        let part = CGRect(x: 198, y: 198, width: 20, height: 20)
        func save(_ picture: Picture, _ name: String) throws {
            var pixels = picture.pixels
            let wide = picture.wide, high = pixels.count / 4 / wide
            let context = CGContext(data: &pixels, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            let image = try #require(context?.makeImage())
            try #require(UIImage(cgImage: image).pngData()).write(to: to.appending(path: "\(pen)-\(press)-\(name).png"))
        }
        try look.write(press, at: CGPoint(x: 200, y: 200), size: 16) {
            try save(look.written(part, scale: 12), "lift")
            look.hand.up()
        }
        look.hand.land()
        try await Task.sleep(for: .seconds(1))
        try save(look.kept(part, scale: 12), "after")
    }

    /// What it costs to put one stroke into a drawing of 30,000, by each way there is.
    @Test func costs() {
        let ink = (0..<30_000).map { testInk(at: CGPoint(x: 60 + CGFloat($0 % 10) * 40, y: 60 + CGFloat($0 / 10) * 28)).strokes[0] }
        let one = testInk(at: CGPoint(x: 70, y: 70)).strokes[0]
        let canvas = PKCanvasView(frame: CGRect(x: 0, y: 0, width: 1180, height: 750))
        canvas.contentSize = CGSize(width: 1180, height: 90_000)
        canvas.drawing = PKDrawing(strokes: ink)
        func time(_ name: String, _ step: () -> Void) {
            var all: [Double] = []
            for _ in 0..<9 { all.append(ContinuousClock().measure(step) / .milliseconds(1)) }
            all.sort()
            print("MEASURE cost of \(name): \(all[4]) ms, at most \(all[8])")
        }
        time("counting the strokes") { _ = canvas.drawing.strokes.count }
        time("the date of the last") { _ = canvas.drawing.strokes.last?.path.creationDate }
        let strokes = canvas.drawing.strokes, whole = PKDrawing(strokes: strokes + [one])
        time("a drawing made of all strokes") { _ = PKDrawing(strokes: strokes + [one]) }
        time("setting a drawing that is made") { canvas.drawing = whole }
        time("reading, making and setting") { canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + [one]) }
        time("appending in place") { canvas.drawing.append(PKDrawing(strokes: [one])) }
    }
}
#endif
