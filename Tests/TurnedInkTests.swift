import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Ink on a page that turns dark while the ink is still being drawn. PencilKit draws it in
/// squares, and the squares that were ready before the turn have to turn too.
@MainActor @Suite(.serialized)
struct TurnedInkTests {
    enum Place: String, CaseIterable { case page, window, audience }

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

    /// Rows of black zigzags, each `copies` times over, so that there is time between the first square and the last.
    private func ink(_ copies: Int) -> PKDrawing {
        var strokes: [PKStroke] = []
        for row in 0..<34 { for word in 0..<9 {
            let points = (0..<40).map { step in
                PKStrokePoint(location: CGPoint(x: 50 + CGFloat(word) * 76 + CGFloat(step) * 1.5, y: 40 + CGFloat(row) * 30 + (step.isMultiple(of: 2) ? 0 : 9)),
                              timeOffset: Double(step) / 100, size: CGSize(width: 2.5, height: 2.5), opacity: 1, force: 1, azimuth: 0, altitude: 1)
            }
            let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
            strokes += Array(repeating: stroke, count: copies)
        } }
        return PKDrawing(strokes: strokes)
    }

    /// How many points of `part` are black, and how many are nearly white, as the window looks now.
    private func points(_ window: UIWindow, _ part: CGRect, updated: Bool) throws -> (black: Int, white: Int) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: part, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: updated) }
        let picture = try #require(image.cgImage)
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

    /// Turns the notebook dark after the first ink is seen. False when all of it was drawn by then.
    private func turns(_ place: Place, copies: Int) async throws -> Bool {
        let store = NotebookStore(directory: .temporaryDirectory.appending(path: "turned-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let id = store.create(title: "לילה").id
        _ = store.save(ink(copies), notebook: id, page: try #require(store.notebook(id)?.livePages.first?.id))
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.windowLevel = .alert
        window.backgroundColor = .gray
        window.isHidden = false
        defer { window.isHidden = true }
        let handle = CanvasHandle(), showing = Showing()
        let view = NotebookCanvasView(store: store, notebookID: id)
        (handle.view, view.handle) = (view, handle)
        defer { view.close() }
        view.frame = window.bounds
        window.addSubview(view)
        let part = place == .page ? window.bounds : CGRect(x: 0, y: window.bounds.height - 300, width: window.bounds.width, height: 300)
        let stage = AudienceView(frame: part), strip = handle.writing.strip
        let canvas = switch place {
        case .page: view.paper
        case .window: strip.canvas as PKCanvasView
        case .audience: stage.canvas as PKCanvasView
        }
        let first = Teller(view.paper)
        defer { showing.end() }
        window.layoutIfNeeded()
        if place != .page {
            let isOpen = try await wait(.seconds(60)) { first.isDone }
            #expect(isOpen)
            view.isHidden = true // its ink is not the one that is waited for
            let isAway = try await wait(.seconds(10)) { try points(window, part, updated: false).black == 0 }
            #expect(isAway)
        }
        if place == .window {
            handle.writing.open(on: view)
            strip.frame = part
            window.addSubview(strip)
        }
        if place == .audience {
            window.addSubview(stage)
            showing.offer(view)
            showing.begin(on: stage)
        }
        let teller = place == .page ? first : Teller(canvas)
        let isSeen = try await wait(.seconds(60)) {
            if teller.isDone { return true }
            return try points(window, part, updated: false).black > 20
        }
        #expect(isSeen)
        guard !teller.isDone else { return false }
        view.night = true
        view.reload()
        #expect(canvas.overrideUserInterfaceStyle == .dark)
        let isDrawn = try await wait(.seconds(60)) { teller.isDone }
        #expect(isDrawn)
        let isTurned = try await wait(.seconds(30)) {
            let seen = try points(window, part, updated: true)
            return seen.black < 20 && seen.white > 500
        }
        let left = try points(window, part, updated: true)
        #expect(isTurned, "\(place.rawValue), \(copies) copies: \(left.black) points stayed black, \(left.white) are white")
        return true
    }

    @Test(.timeLimit(.minutes(10)), arguments: Place.allCases) func whatWasDrawnBeforeTheTurnTurnsToo(_ place: Place) async throws {
        for copies in [4, 8, 16] where try await turns(place, copies: copies) { return }
        Issue.record("all of the ink was drawn before the page turned, so nothing was checked")
    }
}
