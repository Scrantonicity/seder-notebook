#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The strokes the app itself makes of a pen's way, and not PencilKit: a line along the ruler, the
/// ruler's own line, and the stroke that is one step back from a figure the pencil held. They are
/// seen, and as wide as the same pen writes.
@MainActor
struct MadeLineTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: Notebook
    let tools: ToolState
    let manager = UndoManager()
    let view: NotebookCanvasView
    let handle = CanvasHandle()

    init() throws {
        notebook = store.create(title: "סטטיסטיקה א")
        let name = "made-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        tools = ToolState(defaults: defaults, notebook: notebook.id)
        view = NotebookCanvasView(store: store, notebookID: notebook.id, settings: defaults)
        view.history = { [manager] _ in manager }
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
    }

    private func steps(_ places: [CGPoint]) -> [HeldFigure.Step] {
        places.enumerated().map { HeldFigure.Step(place: $1, time: Double($0) / 120) }
    }

    /// How wide the level line `stroke` is drawn: all the ink of the column in its middle.
    private func drawn(_ stroke: PKStroke) throws -> CGFloat {
        let scale: CGFloat = 8, points = stroke.path.map(\.location), at = try #require(points.first), to = try #require(points.last)
        let box = CGRect(x: (at.x + to.x) / 2, y: (at.y + to.y) / 2 - 20, width: 1, height: 40)
        let image = try #require(PKDrawing(strokes: [stroke]).image(from: box, scale: scale).cgImage)
        let (w, h) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let context = try #require(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (0..<h).reduce(0) { $0 + CGFloat(pixels[($1 * w + w / 2) * 4 + 3]) / 255 } / scale
    }

    /// Of the pen's own widths, and of the even pen's, which writes twice as wide as it says.
    @Test(arguments: [(1.3, false, 1.15), (2.7, false, 2.13), (5.4, false, 4.02), (1.3, true, 2.6), (2.7, true, 5.4)] as [(CGFloat, Bool, CGFloat)])
    func aLineTheAppMakesIsAsWideAsThePenWrites(_ pen: CGFloat, _ even: Bool, _ wide: CGFloat) throws {
        (tools.style.customWidth, tools.style.even) = (pen, even)
        (view.tools, view.tools) = (nil, tools)
        let tool = try #require(view.paper.tool as? PKInkingTool)
        #expect(tool.width == pen && tool.inkType == (even ? .monoline : .pen))

        // A line held until it is a figure, and one step back.
        #expect(view.held.make(steps((0...60).map { CGPoint(x: 100 + 4 * CGFloat($0), y: 600) }), pages: view.layout.slots.map(\.frame)))
        view.held.finish()
        view.undo()
        let held = try #require(view.paper.drawing.strokes.first)

        // A line along the ruler's edge.
        view.toggleRuler()
        let ruler = try #require(view.ruler.ruler)
        let way = steps((0..<60).map { ruler.place(CGFloat($0) * 3, off: -ruler.half + 4) })
        view.ruler.penBegan(at: way.first)
        for end in 1...way.count { view.ruler.penWent(Array(way[..<end])) }
        view.ruler.penLifted()
        // The line two taps on the ruler put between its triangles.
        let shown = try #require(view.ruler.shown)
        for time in [1.0, 1.2] {
            view.ruler.down(1, at: CGPoint(x: shown.middle.x + 150, y: shown.middle.y), time: time)
            view.ruler.up(1, time: time + 0.05)
        }

        // As they are after the notebook was closed and opened.
        let all = try PKDrawing(data: view.paper.drawing.dataRepresentation()).strokes
        #expect(all.count == 3 && held.path.count > 20)
        let widths = try all.map(drawn)
        print("MEASURE lines the app made with the pen \(pen)\(even ? ", even" : ""), points \(all.map(\.path.count)): \(widths) wide, and it writes \(wide)")
        #expect(widths.allSatisfy { abs($0 - wide) < 0.2 })
    }
}
#endif
