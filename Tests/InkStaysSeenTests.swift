#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// What was written stays to be seen from the lift on: in its own colour, and all of it.
@MainActor @Suite(.serialized)
struct InkStaysSeenTests {
    private final class Teller: NSObject, PKCanvasViewDelegate {
        var times = 0, told: () -> Void = {}
        func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
            times += 1
            told()
        }
    }

    private func stroke(_ from: CGPoint, _ to: CGPoint, wide: CGFloat = 4) -> PKStroke {
        PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: (0...20).map { i in
            let part = CGFloat(i) / 20
            return PKStrokePoint(location: CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part), timeOffset: Double(i) / 100,
                                 size: CGSize(width: wide, height: wide), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }, creationDate: .now))
    }

    /// Lines right across the canvas, in every square of it, `times` over.
    private func ink(_ times: Int) -> PKDrawing {
        PKDrawing(strokes: (0..<30).flatMap { row in Array(repeating: stroke(CGPoint(x: 20, y: 30 + CGFloat(row) * 24), CGPoint(x: 760, y: 30 + CGFloat(row) * 24)), count: times) })
    }

    /// How much of `part` is black, and how much white. What lies under the ink is grey.
    private func seen(_ window: UIWindow, _ part: CGRect? = nil, updated: Bool = true) -> (black: Int, white: Int) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: updated) }
        guard let picture = image.cgImage?.cropping(to: part ?? window.bounds) else { return (0, 0) }
        var grey = [UInt8](repeating: 128, count: picture.width * picture.height)
        CGContext(data: &grey, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width,
                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        return (grey.count { $0 < 50 }, grey.count { $0 > 215 })
    }

    private func shown() throws -> (UIWindow, PKCanvasView, Teller) {
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.windowLevel = .alert
        window.backgroundColor = .gray
        window.isHidden = false
        let canvas = PKCanvasView(frame: window.bounds), teller = Teller()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.contentSize = CGSize(width: 780, height: 780)
        (canvas.minimumZoomScale, canvas.maximumZoomScale) = (0.5, 4)
        canvas.delegate = teller
        window.addSubview(canvas)
        window.layoutIfNeeded()
        return (window, canvas, teller)
    }

    /// The ways to have PencilKit draw all its ink again.
    private var ways: [(String, (PKCanvasView) -> Void)] {
        func trait(_ set: @escaping (PKCanvasView) -> Void, _ unset: @escaping (PKCanvasView) -> Void) -> (PKCanvasView) -> Void {
            { canvas in
                set(canvas)
                canvas.updateTraitsIfNeeded()
                unset(canvas)
                canvas.updateTraitsIfNeeded()
            }
        }
        return [
            ("contrast", trait({ $0.traitOverrides.accessibilityContrast = .high }, { $0.traitOverrides.remove(UITraitAccessibilityContrast.self) })),
            ("level", trait({ $0.traitOverrides.userInterfaceLevel = .elevated }, { $0.traitOverrides.remove(UITraitUserInterfaceLevel.self) })),
            ("gamut", trait({ $0.traitOverrides.displayGamut = .P3 }, { $0.traitOverrides.remove(UITraitDisplayGamut.self) })),
            ("scale", trait({ $0.traitOverrides.displayScale = 1 }, { $0.traitOverrides.remove(UITraitDisplayScale.self) })),
            ("look", { canvas in
                canvas.overrideUserInterfaceStyle = .dark
                canvas.updateTraitsIfNeeded()
                canvas.overrideUserInterfaceStyle = .light
            }),
        ]
    }

    /// What PencilKit does, in numbers: when it tells that it is done, and what a turn of the look leaves behind.
    @Test(.timeLimit(.minutes(10))) func probe() async throws {
        let (window, canvas, teller) = try shown()
        defer { window.isHidden = true }
        canvas.drawing = ink(4)
        try await Task.sleep(for: .seconds(4))
        print("PROBE begin: told \(teller.times), \(seen(window))")
        for (name, way) in ways {
            let before = teller.times
            way(canvas)
            try await Task.sleep(for: .seconds(2))
            print("PROBE way \(name): told \(teller.times - before) times, \(seen(window))")
        }
        for wait in [0, 2, 5, 10, 20, 40, 80] {
            canvas.overrideUserInterfaceStyle = .dark
            if wait > 0 { try await Task.sleep(for: .milliseconds(wait)) }
            canvas.overrideUserInterfaceStyle = .light
            try await Task.sleep(for: .seconds(2))
            var left = seen(window)
            print("PROBE turn \(wait) ms: \(left)")
            for (name, way) in ways where left.white > 20 {
                way(canvas)
                try await Task.sleep(for: .seconds(2))
                left = seen(window)
                print("PROBE turn \(wait) ms, then \(name): \(left)")
            }
        }
        // A stroke right after a zoom, over the edges of the squares; and then the look turns, as it does when all is drawn.
        for turns in [false, true] {
            for time in 0..<6 {
                canvas.drawing = PKDrawing()
                canvas.setZoomScale(time.isMultiple(of: 2) ? 1.6 : 1, animated: true)
                try await Task.sleep(for: .milliseconds([350, 420, 500][time % 3]))
                let began = CACurrentMediaTime(), y = 100 + CGFloat(time) * 40
                let new = stroke(CGPoint(x: 20, y: y), CGPoint(x: 460, y: y))
                var said: [String] = []
                teller.told = {
                    said.append("\(Int((CACurrentMediaTime() - began) * 1000)) ms \(self.seen(window, updated: false).black)")
                    guard turns, said.count == 1 else { return }
                    self.ways.last!.1(canvas)
                }
                canvas.drawing = PKDrawing(strokes: [new])
                try await Task.sleep(for: .seconds(2))
                teller.told = {}
                print("PROBE stroke, \(turns ? "turned" : "as it is") \(time): \(said), at the end \(seen(window))")
            }
        }
    }

    /// The look of the paper turned and turned back over a page with no ink. The first stroke on it is never
    /// drawn in the colours of the other look, under a line that goes.
    @Test func theLookDoesNotTurnOverAStrokeThatWasJustWritten() throws {
        let store = NotebookStore(directory: tempDirectory()), notebook = store.create(title: "סטטיסטיקה א")
        let name = "seen-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defaults.set(false, forKey: InputSettings.fingerDraws)
        defaults.set(true, forKey: InputSettings.pencilPresses)
        let tools = ToolState(defaults: defaults, notebook: notebook.id), view = NotebookCanvasView(store: store, notebookID: notebook.id, settings: defaults)
        defer { view.close() }
        view.tools = tools
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.restedAtLift = { 0 }
        for night in [true, false] {
            view.night = night
            view.reload()
        }
        var looks: [UIUserInterfaceStyle] = []
        let watch = view.paper.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (canvas: PKCanvasView, _: UITraitCollection) in looks.append(canvas.traitCollection.userInterfaceStyle) }
        view.paper.updateTraitsIfNeeded()
        looks = []
        let hand = Writer(view.paper)
        hand.write(at: 300)
        #expect(view.paper.drawing.strokes.count == 1 && !view.line.isEmpty)
        for _ in 0..<2 {
            view.canvasViewDidFinishRendering(view.paper)
            view.paper.updateTraitsIfNeeded()
        }
        #expect(!looks.contains(.dark), "the ink was drawn in the colours of dark paper")
        view.paper.unregisterForTraitChanges(watch)
    }

    /// The line of a stroke that lifted goes in one frame. A layer that is taken out fades by itself.
    @Test func theLineGoesAtOnce() async throws {
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.isHidden = false
        defer { window.isHidden = true }
        let line = PressureLine()
        line.frame = window.bounds
        window.addSubview(line)
        let sheet = try #require(line.layer.sublayers?.first)
        let ways: [() -> Void] = [{ line.lift(); line.clear() }, { line.drop() }, { line.lift(); line.rendered() }]
        for goes in ways {
            line.go([.init(place: CGPoint(x: 40, y: 40), width: 4, mark: 0), .init(place: CGPoint(x: 90, y: 40), width: 4, mark: 1)], colour: .black)
            try await Task.sleep(for: .milliseconds(50)) // on the screen
            goes()
            try await until { line.isEmpty }
            #expect((sheet.animationKeys() ?? []).isEmpty)
        }
    }

    private func until(_ what: () -> Bool) async throws {
        for _ in 0..<400 where !what() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(what())
    }
}
#endif
