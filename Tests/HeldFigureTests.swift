import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#endif

/// A figure the pencil made by resting, and what the pencil does to it before it lifts.
struct ShapeSizingTests {
    @Test func aLinesEndFollowsThePencilAndItsStartStays() {
        let line = RecognizedShape.line(CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 160))
        #expect(line.carried(from: CGPoint(x: 200, y: 160), to: CGPoint(x: 260, y: 220)) == .line(CGPoint(x: 100, y: 100), CGPoint(x: 260, y: 220)))
        // Nearly level, it is level, and the hand feels it.
        let level = line.carried(from: CGPoint(x: 200, y: 160), to: CGPoint(x: 300, y: 103))
        guard case .line(_, let end) = level else { Issue.record("no line"); return }
        #expect(abs(end.y - 100) < 0.001 && level.eighth == 0 && line.eighth == nil)
    }

    @Test func aClosedFigureGrowsAboutItsMiddle() {
        let box = RecognizedShape.rectangle(CGRect(x: 100, y: 100, width: 200, height: 100), rotation: 0)
        #expect(box.carried(from: CGPoint(x: 300, y: 200), to: CGPoint(x: 400, y: 250)) == .rectangle(CGRect(x: 0, y: 50, width: 400, height: 200), rotation: 0))
        #expect(box.eighth == nil)
    }

    @Test func aClosedFigureTurnsWithThePencilAndStaysUprightWhenNearlySo() {
        let box = RecognizedShape.rectangle(CGRect(x: 100, y: 100, width: 200, height: 200), rotation: 0)
        func turned(_ degrees: CGFloat) -> CGFloat {
            let angle = degrees * .pi / 180
            guard case .rectangle(_, let rotation) = box.carried(from: CGPoint(x: 300, y: 200), to: CGPoint(x: 200 + 100 * cos(angle), y: 200 + 100 * sin(angle))) else { return .nan }
            return rotation * 180 / .pi
        }
        #expect(abs(turned(30) - 30) < 0.001 && turned(3) == 0 && abs(turned(88) - 90) < 0.001)
    }

    @Test func aTriangleKeepsItsAngles() {
        let square = RecognizedShape.polygon([CGPoint(x: 100, y: 0), CGPoint(x: 200, y: 100), CGPoint(x: 100, y: 200), CGPoint(x: 0, y: 100)])
        guard case .polygon(let corners) = square.carried(from: CGPoint(x: 100, y: 0), to: CGPoint(x: 100, y: -100)) else { Issue.record("no polygon"); return }
        #expect(hypot(corners[0].x - 100, corners[0].y + 100) < 0.01 && hypot(corners[1].x - 300, corners[1].y - 100) < 0.01)
        // A bend stays where it began; its end goes with the pencil and its form with its end.
        let bend = RecognizedShape.curve(CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50), CGPoint(x: 100, y: 0))
        guard case .curve(let from, let pull, let to) = bend.carried(from: CGPoint(x: 99, y: 1), to: CGPoint(x: 199, y: 1)) else { Issue.record("no curve"); return }
        #expect(from == .zero && hypot(to.x - 200, to.y) < 0.01 && hypot(pull.x - 100, pull.y - 100) < 0.01)
        let triangle = RecognizedShape.triangle(CGPoint(x: 100, y: 0), CGPoint(x: 200, y: 150), CGPoint(x: 0, y: 150))
        guard case .triangle(let a, let b, let c) = triangle.carried(from: CGPoint(x: 100, y: 0), to: CGPoint(x: 100, y: -100)) else { Issue.record("no triangle"); return }
        #expect(abs(a.x - 100) < 0.001 && abs(a.y + 100) < 0.001 && abs(b.x - c.x - 400) < 0.001 && abs(b.y - c.y) < 0.001)
    }
}

#if canImport(UIKit)
/// The same on the canvas: the figure is there before the pencil lifts, and the stroke as it was
/// drawn is one step back.
@MainActor
struct HeldFigureTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: Notebook
    let tools: ToolState
    let manager = UndoManager()
    let view: NotebookCanvasView
    let handle = CanvasHandle()

    init() throws {
        notebook = store.create(title: "סטטיסטיקה א")
        let name = "held-\(UUID().uuidString)"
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

    private var strokes: [PKStroke] { view.paper.drawing.strokes }
    private var pages: [CGRect] { view.layout.slots.map(\.frame) }

    @Test func aHeldLineIsCarriedOnAndTheDrawnOneIsOneStepBack() throws {
        let drawn = Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 360)]), by: 2)
        #expect(view.held.make(steps(drawn), pages: pages))
        #expect(view.held.isOn && strokes.isEmpty && !view.paper.drawingGestureRecognizer.isEnabled)
        let last = try #require(drawn.last)
        // A hand that only trembles does not move it.
        view.held.go(to: CGPoint(x: last.x + 1, y: last.y))
        view.held.go(to: CGPoint(x: last.x + 100, y: last.y + 80))
        view.held.finish()
        #expect(!view.held.isOn && view.paper.drawingGestureRecognizer.isEnabled)
        let line = try #require(strokes.first)
        let end = try #require(line.path.last?.location)
        #expect(strokes.count == 1 && hypot(end.x - last.x - 100, end.y - last.y - 80) < 1)
        view.undo()
        #expect(strokes.count == 1 && (strokes.first?.path.count ?? 0) > 20) // as it was drawn
        view.undo()
        #expect(strokes.isEmpty)
        view.redo()
        view.redo()
        #expect(strokes.count == 1 && strokes.first?.path.count == line.path.count)
        view.flush()
        #expect(store.drawing(notebook: notebook.id, page: notebook.pages[0].id).strokes.count == 1)
    }

    @Test func aFigureNeverLeavesItsPage() throws {
        let circle = Hand.ellipse(CGPoint(x: 200, y: 300), 60, 60)
        #expect(view.held.make(steps(circle), pages: pages))
        view.held.go(to: CGPoint(x: 700, y: 300))
        view.held.finish()
        let drawn = try #require(strokes.first)
        #expect(pages[0].contains(drawn.renderBounds.insetBy(dx: 4, dy: 4)))
    }

    @Test func writingIsLeftToTheCanvas() {
        #expect(!view.held.make(steps(Hand.path([CGPoint(x: 100, y: 100), CGPoint(x: 104, y: 108)])), pages: pages))
        #expect(!view.held.isOn && view.paper.drawingGestureRecognizer.isEnabled)
        view.held.finish()
        #expect(strokes.isEmpty)
    }

    @Test func thePencilIsWatchedOnlyUntilItLifts() async throws {
        var asked = 0
        view.held.watch(hold: 0.05, rested: { 1 }, steps: { asked += 1; return [] }, pages: pages)
        view.held.stopWatching()
        try await Task.sleep(for: .milliseconds(120))
        #expect(asked == 0)
        let line = steps(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 300)]))
        view.held.watch(hold: 0.05, rested: { 1 }, steps: { line }, pages: pages)
        try await Task.sleep(for: .milliseconds(400))
        #expect(view.held.isOn)
        view.held.finish()
        #expect(strokes.count == 1)
    }
}
#endif
