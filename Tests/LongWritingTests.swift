#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// An hour of a lecture, in short: thousands of strokes over many pages, with what is taken back,
/// rubbed out and turned to on the way. The same is done on a canvas of the system's own with
/// nothing of the app around it, so what the app itself keeps is the difference.
@Suite(.serialized) @MainActor
struct LongWritingTests {
    static let turns = 420, pages = 30, atOnce = 10

    /// Ten strokes of handwriting, forty points each, on a page's line.
    fileprivate static func words(_ turn: Int, top: CGFloat) -> [PKStroke] {
        _ = testInk()
        return (0..<atOnce).map { i in
            let from = CGPoint(x: CGFloat(60 + 60 * i), y: top + CGFloat(60 + (turn % 25) * 38))
            let points = (0..<40).map { p in
                PKStrokePoint(location: CGPoint(x: from.x + CGFloat(p), y: from.y + 9 * sin(CGFloat(p) / 3)), timeOffset: Double(p) / 100,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: Double(turn * atOnce + i))))
        }
    }

    /// Writes for an hour. `told` is the canvas' own way to hear that its ink changed, and `turnTo` to turn a page.
    private func hour(_ name: String, on canvas: PKCanvasView, _ manager: UndoManager, pageHeight: CGFloat, told: () -> Void, turnTo: (Int) -> Void) async {
        let before = footprint()
        var longest = 0.0
        func change(_ change: InkChange) {
            let start = ContinuousClock.now
            canvas.change(change, undoManager: manager)
            told()
            longest = max(longest, (ContinuousClock.now - start) / .milliseconds(1))
        }
        for turn in 0..<Self.turns {
            let page = turn / 5 % Self.pages
            if turn % 5 == 0 { turnTo(page) }
            let end = canvas.drawing.strokes.count
            change(InkChange(put: Self.words(turn, top: CGFloat(page) * pageHeight).enumerated().map { (end + $0.offset, $0.element) }))
            if turn % 7 == 6 { // taken back, and put back
                manager.undo(); told()
                manager.redo(); told()
            }
            if turn % 12 == 11 { // thirty strokes rubbed out, here and there
                let strokes = canvas.drawing.strokes
                change(InkChange(out: stride(from: turn % 3, to: strokes.count, by: max(1, strokes.count / 30)).prefix(30).map { ($0, strokes[$0]) }))
            }
            try? await Task.sleep(for: .milliseconds(2)) // a turn for saving and for the screen
            if (turn + 1) % (Self.turns / 3) == 0 {
                try? await Task.sleep(for: .seconds(1))
                print("MEASURE hour, \(name), \((turn + 1) * 3 / Self.turns)/3: \(Int(footprint() - before)) MB more than before, \(canvas.drawing.strokes.count) strokes, a change \(Int(longest)) ms at the longest")
            }
        }
        // The same amount of ink all along: what grows here is what every change leaves.
        for lap in 1...3 {
            let start = footprint()
            for _ in 0..<40 {
                let last = canvas.drawing.strokes.count - 1
                change(InkChange(out: [(last, canvas.drawing.strokes[last])]))
                manager.undo(); told()
                try? await Task.sleep(for: .milliseconds(2))
            }
            let now = footprint()
            try? await Task.sleep(for: .seconds(1))
            print("MEASURE hour, \(name), eighty changes of the same ink, lap \(lap): \(Int(now - start)) MB more, \(Int(footprint() - start)) MB a second later")
        }
    }

    private func alone(_ name: String, in window: UIWindow) async {
        let before = footprint()
        var canvas: PKCanvasView? = PKCanvasView(frame: window.bounds)
        window.addSubview(canvas!)
        let manager = UndoManager()
        await hour(name, on: canvas!, manager, pageHeight: 1110, told: {}, turnTo: { canvas!.contentOffset.y = CGFloat($0) * 1110 })
        manager.removeAllActions()
        canvas!.removeFromSuperview()
        canvas = nil
        try? await Task.sleep(for: .seconds(2))
        print("MEASURE hour, \(name), closed: \(Int(footprint() - before)) MB more than before")
    }

    @Test func anHourOfWritingKeepsNothingOfTheAppsOwn() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let scene = try #require(UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1180, height: 820)
        window.isHidden = false
        defer { window.isHidden = true }
        await alone("the system's canvas", in: window)

        let before = footprint(), start = ContinuousClock.now
        let store = NotebookStore(directory: dir)
        let id = store.create(title: "Lecture").id
        for _ in 1..<Self.pages { store.addPage(to: id) }
        let pages = store.notebook(id)!.livePages
        var view: NotebookCanvasView? = NotebookCanvasView(store: store, notebookID: id)
        view!.frame = window.bounds
        window.addSubview(view!)
        view!.layoutIfNeeded()
        let manager = try #require(view!.undoManager)
        await hour("the notebook", on: view!.canvas, manager, pageHeight: 1110, told: { view!.canvasViewDrawingDidChange(view!.canvas) },
                   turnTo: { view!.scroll(to: pages[$0].id, animated: false) })
        try await until { store.saveState != .saving }
        let strokes = view!.canvas.drawing.strokes.count
        view!.close()
        view!.removeFromSuperview()
        weak var gone = view
        view = nil
        try await Task.sleep(for: .seconds(2))
        print("MEASURE hour, the notebook, closed: \(Int(footprint() - before)) MB more than before, \(Int((ContinuousClock.now - start) / .seconds(1))) s")
        #expect(gone == nil) // nothing holds on to a notebook that was closed
        let fresh = NotebookStore(directory: dir)
        #expect(fresh.notebook(id)!.livePages.reduce(0) { $0 + fresh.drawing(notebook: id, page: $1.id).strokes.count } == strokes)

        await alone("the system's canvas again", in: window)
    }
}

/// What each part of a change leaves behind, with three thousand strokes on thirty pages: ten strokes
/// go and come back, over and over, first on the canvas alone and then with more of the notebook each time.
@Suite(.serialized) @MainActor
struct ChangeCostTests {
    /// Megabytes that are in use, without those the system keeps for the next to ask.
    private func used() -> Double {
        var all = malloc_statistics_t()
        malloc_zone_statistics(nil, &all)
        return Double(all.size_in_use) / 1_048_576
    }

    private func leaves(_ name: String, on canvas: PKCanvasView, _ manager: UndoManager, then: () -> Void = {}) async {
        let (before, inUse) = (footprint(), used())
        for _ in 0..<40 {
            let strokes = canvas.drawing.strokes
            canvas.change(InkChange(out: (strokes.count - 10..<strokes.count).map { ($0, strokes[$0]) }), undoManager: manager)
            then()
            manager.undo()
            then()
            try? await Task.sleep(for: .milliseconds(2))
        }
        func now() -> String { "\(Int(footprint() - before)) (\(Int(used() - inUse)) in use)" }
        let atOnce = now()
        try? await Task.sleep(for: .seconds(2))
        let soon = now()
        manager.removeAllActions()
        try? await Task.sleep(for: .seconds(1))
        print("MEASURE eighty changes, \(name): \(atOnce) MB more, \(soon) after 2 s, \(now()) with no steps to take back")
    }

    @Test func whatEachPartOfAChangeLeaves() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let scene = try #require(UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1180, height: 820)
        window.isHidden = false
        defer { window.isHidden = true }
        let ink = PKDrawing(strokes: (0..<300).flatMap { LongWritingTests.words($0, top: CGFloat($0 / 10) * 1110) })

        let bare = PKCanvasView(frame: window.bounds)
        window.addSubview(bare)
        bare.drawing = ink
        await leaves("a canvas alone", on: bare, UndoManager())
        bare.contentSize = CGSize(width: 800, height: 30 * 1110)
        await leaves("a canvas alone that scrolls", on: bare, UndoManager())
        bare.removeFromSuperview()

        let store = NotebookStore(directory: dir), id = store.create(title: "Lecture").id
        for _ in 1..<30 { store.addPage(to: id) }
        let view = NotebookCanvasView(store: store, notebookID: id)
        view.frame = window.bounds
        window.addSubview(view)
        view.layoutIfNeeded()
        view.canvas.drawing = ink
        view.canvasViewDrawingDidChange(view.canvas)
        view.flush()
        let steps = try #require(view.undoManager), told = view.canvas.delegate
        view.canvas.delegate = nil
        await leaves("the notebook's canvas, untold", on: view.canvas, UndoManager())
        await leaves("and its own steps", on: view.canvas, steps)
        view.canvas.delegate = told
        view.wait = { _ in try await Task.sleep(for: .seconds(3600)) }
        await leaves("and told, with no save", on: view.canvas, steps) { view.canvasViewDrawingDidChange(view.canvas) }
        await leaves("and written each time", on: view.canvas, steps) {
            view.canvasViewDrawingDidChange(view.canvas)
            view.flush()
        }
        view.wait = { try await Task.sleep(for: $0) }
        await leaves("and written in its own time", on: view.canvas, steps) { view.canvasViewDrawingDidChange(view.canvas) }
        view.close()
        view.removeFromSuperview()
    }
}
#endif
