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
    private var things: [PageElement] { view.things.elements(on: notebook.pages[0].id) }
    private var saved: [PageElement] { store.elements(notebook: notebook.id, page: notebook.pages[0].id) }

    /// A stroke as PencilKit puts one in: in the drawing, and a step of its own.
    private func write(_ stroke: PKStroke) {
        let at = strokes.count, byEvent = manager.groupsByEvent
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        view.paper.exchange([], for: [stroke], at: at, manager: manager)
        manager.endUndoGrouping()
        manager.groupsByEvent = byEvent
        view.canvasViewDrawingDidChange(view.paper)
    }

    private func stroke(at place: CGPoint) -> PKStroke {
        let points = (0..<6).map { PKStrokePoint(location: CGPoint(x: place.x + CGFloat($0), y: place.y + 2 * CGFloat($0)), timeOffset: Double($0) / 120,
                                                 size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: 1) }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }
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
        #expect(!view.held.isOn && view.pencilWrites)
        // It is a thing on the page and no ink, and it is chosen.
        let line = try #require(things.first)
        let ends = try #require(line.shape).ends(in: line.frame)
        #expect(strokes.isEmpty && things.count == 1 && view.things.chosen?.element.id == line.id)
        #expect(hypot(ends.end.x + pages[0].minX - last.x - 100, ends.end.y + pages[0].minY - last.y - 80) < 1)
        view.undo()
        #expect(things.isEmpty && strokes.count == 1 && (strokes.first?.path.count ?? 0) > 20) // as it was drawn
        view.undo()
        #expect(things.isEmpty && strokes.isEmpty)
        view.redo()
        #expect(things.isEmpty && strokes.count == 1)
        view.redo()
        #expect(strokes.isEmpty && things == [line])
        view.flush()
        #expect(store.drawing(notebook: notebook.id, page: notebook.pages[0].id).strokes.isEmpty && saved == [line])
    }

    /// The student writes on the moment the figure is made: every stroke stays, through every
    /// step back and forward, and the figure's handles do not take the pencil.
    @Test func whatIsWrittenRightAfterAFigureStays() throws {
        for kept in [false, true] {
            let before = strokes.count, made = things.count
            view.canvasViewDidBeginUsingTool(view.paper)
            let drawn = steps(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 360)]), by: 2))
            #expect(view.held.make(drawn, pages: pages))
            if kept { // PencilKit kept the stroke all the same
                let tool = try #require(view.paper.tool as? PKInkingTool)
                write(try #require(HeldFigure.stroke(drawn, tool: tool)))
            }
            view.held.finish()
            #expect(things.count == made + 1 && strokes.count == before && view.things.chosen != nil)
            let handle = try #require(things.last.map { CGPoint(x: $0.frame.minX + pages[0].minX, y: $0.frame.minY + pages[0].minY) })
            let shown = CGPoint(x: handle.x * view.paper.zoomScale - view.paper.contentOffset.x, y: handle.y * view.paper.zoomScale - view.paper.contentOffset.y)
            #expect(!view.things.pencilMayHold(at: shown))
            // The next strokes, with no time between.
            for i in 0..<5 {
                view.canvasViewDidBeginUsingTool(view.paper)
                #expect(view.things.chosen == nil)
                write(stroke(at: CGPoint(x: 120 + 12 * CGFloat(i), y: 420)))
                view.canvasViewDidEndUsingTool(view.paper)
            }
            #expect(strokes.count == before + 5 && things.count == made + 1)
            view.flush()
            #expect(store.drawing(notebook: notebook.id, page: notebook.pages[0].id).strokes.count == before + 5 && saved.count == made + 1)
            for _ in 0..<5 { view.undo() }
            #expect(strokes.count == before && things.count == made + 1)
            view.undo()
            #expect(strokes.count == before + 1 && things.count == made)
            view.undo()
            #expect(strokes.count == before && things.count == made)
            for _ in 0..<7 { view.redo() }
            #expect(strokes.count == before + 5 && things.count == made + 1)
        }
    }

    /// Only once the pencil lifts is it known that it rested: the stroke is in the drawing by then.
    @Test func aStrokeHeldUntilItLiftsBecomesTheSameThing() throws {
        let circle = Hand.ellipse(CGPoint(x: 200, y: 300), 60, 60)
        let tool = try #require(view.paper.tool as? PKInkingTool), drawn = try #require(HeldFigure.stroke(steps(circle), tool: tool))
        write(drawn)
        let element = try #require(ShapeRecognizer.recognize(drawn, zoom: 1)?.element(style: tools.style, of: tools.tool))
        view.paper.swapStroke(at: 0, for: [], undoManager: manager, and: { [view, notebook] in view.things.put([element], on: notebook.pages[0].id) })
        #expect(strokes.isEmpty && things.count == 1 && things.first?.shape?.form == .ellipse)
        view.undo()
        #expect(strokes.count == 1 && things.isEmpty)
        view.undo()
        #expect(strokes.isEmpty && things.isEmpty)
    }

    /// Ink that lies under the writing stays ink.
    @Test func aHighlighterHeldStaysInk() throws {
        tools.tap(.highlighter)
        (view.tools, view.tools) = (nil, tools)
        let drawn = steps(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 304)]))
        #expect(view.held.make(drawn, pages: pages))
        view.held.finish()
        #expect(things.isEmpty && strokes.count == 1)
    }

    @Test func aFigureNeverLeavesItsPage() throws {
        let circle = Hand.ellipse(CGPoint(x: 200, y: 300), 60, 60)
        #expect(view.held.make(steps(circle), pages: pages))
        view.held.go(to: CGPoint(x: 700, y: 300))
        view.held.finish()
        let made = try #require(things.first)
        #expect(CGRect(origin: .zero, size: pages[0].size).contains(made.frame.insetBy(dx: 4, dy: 4)))
    }

    /// Its page is deleted in another view while the pencil still holds the figure: it is on that
    /// page when it comes back, and not on the one that closed up into its place.
    @Test func aFigureWhosePageGoesStaysWithItsPage() async throws {
        let page = notebook.pages[0].id, other = try #require(store.addPage(to: notebook.id))
        view.reload()
        #expect(view.held.make(steps(Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 360)]), by: 2)), pages: pages))
        store.trashPages([page], in: notebook.id)
        view.reload()
        view.held.finish()
        try await until { view.layout.ids.first == other }
        view.leave()
        #expect(saved.count == 1 && view.things.elements(on: other).isEmpty && view.things.chosen == nil)
        #expect(strokes.isEmpty && store.drawing(notebook: notebook.id, page: other).strokes.isEmpty)
    }

    @Test func writingIsLeftToTheCanvas() {
        #expect(!view.held.make(steps(Hand.path([CGPoint(x: 100, y: 100), CGPoint(x: 104, y: 108)])), pages: pages))
        #expect(!view.held.isOn && view.pencilWrites)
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
        #expect(things.count == 1)
    }
}
#endif
