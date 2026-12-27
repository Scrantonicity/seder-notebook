import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Ink on a page that turns dark while the ink is still being drawn. PencilKit draws it in
/// squares, and the squares that were ready before the turn have to turn too.
@MainActor @Suite(.serialized)
struct TurnedInkTests {
    /// Hears that all the ink was drawn, and passes it on.
    private final class Teller: NSObject, PKCanvasViewDelegate {
        var isDone = false
        private weak var next: PKCanvasViewDelegate?

        init(_ canvas: PKCanvasView) {
            next = canvas.delegate
            super.init()
            canvas.delegate = self
        }

        func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
            isDone = true
            next?.canvasViewDidFinishRendering?(canvasView)
        }
    }

    /// Rows of black zigzags, each six times over, so that there is time between the first square and the last.
    private var ink: PKDrawing {
        PKDrawing(strokes: (0..<34).flatMap { row in (0..<9).flatMap { word in
            let points = (0..<40).map { step in
                PKStrokePoint(location: CGPoint(x: 50 + CGFloat(word) * 76 + CGFloat(step) * 1.5, y: 40 + CGFloat(row) * 30 + (step.isMultiple(of: 2) ? 0 : 9)),
                              timeOffset: Double(step) / 100, size: CGSize(width: 2.5, height: 2.5), opacity: 1, force: 1, azimuth: 0, altitude: 1)
            }
            return Array(repeating: PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now)), count: 6)
        } })
    }

    /// How many points of `part` are black, and how many are nearly white, as the window looks now.
    /// The main thread stands still for it, and so does the drawing: a look now and then, not a loop.
    private func points(_ window: UIWindow, _ part: CGRect, scale: CGFloat, updated: Bool) throws -> (black: Int, white: Int) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: updated) }
        let picture = try #require(image.cgImage?.cropping(to: part.applying(CGAffineTransform(scaleX: scale, y: scale))))
        var grey = [UInt8](repeating: 128, count: picture.width * picture.height)
        let context = try #require(CGContext(data: &grey, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        return (grey.count { $0 < 12 }, grey.count { $0 > 200 })
    }

    private func wait(_ time: Duration, for what: () throws -> Bool) async throws -> Bool {
        let end = ContinuousClock.now + time
        while ContinuousClock.now < end {
            if try what() { return true }
            try await Task.sleep(for: .milliseconds(5))
        }
        return try what()
    }

    /// The writing window opens over a page full of ink, and the notebook turns dark when the
    /// first of the window's ink is seen. The page behind turns with it, as it does in the app:
    /// that is what makes the turn come between two squares. It does nearly every time, so three times.
    @Test(.timeLimit(.minutes(10)), arguments: 1...3) func whatWasDrawnBeforeTheTurnTurnsToo(_ time: Int) async throws {
        let store = NotebookStore(directory: .temporaryDirectory.appending(path: "turned-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let id = try #require(Launch.seedSample(store))
        let ink = ink
        for page in try #require(store.notebook(id)?.livePages.map(\.id)) { _ = store.save(ink, notebook: id, page: page) }
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.windowLevel = .alert
        window.backgroundColor = .gray
        window.isHidden = false
        defer { window.isHidden = true }
        let handle = CanvasHandle()
        let view = NotebookCanvasView(store: store, notebookID: id)
        (handle.view, view.handle) = (view, handle)
        defer { view.close() }
        view.frame = window.bounds
        window.addSubview(view)
        window.layoutIfNeeded()
        try await Task.sleep(for: .seconds(6))

        let strip = handle.writing.strip
        handle.writing.open(on: view)
        strip.frame = CGRect(x: 0, y: window.bounds.height - 300, width: window.bounds.width, height: 300)
        window.addSubview(strip)
        let teller = Teller(strip.canvas), part = strip.frame.insetBy(dx: 0, dy: 20)
        let isSeen = try await wait(.seconds(60)) { try points(window, part, scale: 0.5, updated: false).black > 20 }
        #expect(isSeen)
        try #require(!teller.isDone, "all of the ink was drawn before the page turned, so nothing is checked")
        view.night = true
        view.reload()
        #expect(strip.canvas.overrideUserInterfaceStyle == .dark)
        let isDrawn = try await wait(.seconds(60)) { teller.isDone }
        #expect(isDrawn)

        var left = (black: Int.max, white: 0)
        for _ in 0..<5 where left.black > 20 {
            try await Task.sleep(for: .seconds(3))
            left = try points(window, part, scale: 1, updated: true)
        }
        #expect(left.black <= 20, "\(left.black) points stayed black")
        #expect(left.white > 500)
    }
}
