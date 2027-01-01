#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The pencil on a handle of a figure that was only just made, in each way there is to make one:
/// it sizes the figure from its first touch, and beside the handles it goes on as its tool does.
@MainActor
struct HandleTests {
    enum Way: CaseIterable { case tool, held, lasso }

    final class Touch: UITouch {
        let at: CGPoint, kind: TouchType
        init(_ at: CGPoint, _ kind: TouchType = .pencil) {
            (self.at, self.kind) = (at, kind)
            super.init()
        }
        override var type: TouchType { kind }
        override func location(in view: UIView?) -> CGPoint { at }
    }

    let store = NotebookStore(directory: tempDirectory())
    let notebook: Notebook
    let tools: ToolState
    let manager = UndoManager()
    let view: NotebookCanvasView
    let handle = CanvasHandle()

    init() throws {
        notebook = store.create(title: "סטטיסטיקה א")
        let name = "handles-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        tools = ToolState(defaults: defaults, notebook: notebook.id)
        view = NotebookCanvasView(store: store, notebookID: notebook.id, settings: defaults)
        view.history = { [manager] _ in manager }
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
    }

    private var things: ElementLayer { view.things }
    private var page: UUID { notebook.pages[0].id }
    private var pan: UIGestureRecognizer {
        get throws { try #require(view.paper.gestureRecognizers?.first { $0 is UIPanGestureRecognizer && $0.delegate === things }) }
    }

    /// A figure about 200 wide and 120 high, made this way a moment ago.
    private func make(_ way: Way) async throws -> PageElement {
        let box = CGRect(x: 100, y: 120, width: 200, height: 120)
        if way != .held {
            tools.tap(way == .tool ? .shapes : .lasso)
            tools.style.figure = .rectangle
            try await Task.sleep(for: .milliseconds(30))
        }
        switch way {
        case .tool:
            func content(_ x: CGFloat, _ y: CGFloat) -> CGPoint { view.paper.convert(things.onScreen(CGPoint(x: x, y: y), of: page), from: things) }
            view.drawing.start([content(box.minX, box.minY)])
            view.drawing.end(at: [content(box.maxX, box.maxY)])
        case .held:
            let slot = view.layout.slots[0].frame, on = box.offsetBy(dx: slot.minX, dy: slot.minY)
            let drawn = Hand.path([CGPoint(x: on.minX, y: on.minY), CGPoint(x: on.maxX, y: on.minY), CGPoint(x: on.maxX, y: on.maxY), CGPoint(x: on.minX, y: on.maxY), CGPoint(x: on.minX, y: on.minY)])
            #expect(view.held.make(drawn.enumerated().map { HeldFigure.Step(place: $1, time: Double($0) / 120) }, pages: view.layout.slots.map(\.frame)))
            view.held.finish()
        case .lasso:
            things.put([PageElement(frame: box, kind: .shape(ShapeBody(form: .rectangle, width: 3)))], on: page, choosing: false)
            func content(_ x: CGFloat, _ y: CGFloat) -> CGPoint { view.paper.convert(things.onScreen(CGPoint(x: x, y: y), of: page), from: things) }
            view.lasso.start([content(80, 100)])
            view.lasso.go(on: [content(330, 100), content(330, 270), content(80, 270)])
            view.lasso.end(at: [content(80, 100)])
        }
        return try #require(things.chosen?.element)
    }

    private func place(_ x: CGFloat, _ y: CGFloat, of element: PageElement) -> CGPoint {
        things.onScreen(ElementGeometry.place(x: x, y: y, of: element), of: page)
    }

    /// The pencil comes down at `from` and goes by `by`, both on the screen. Nil: nothing here took it.
    private func pull(_ from: CGPoint, by: CGPoint) throws -> PageElement? {
        guard try pan.delegate?.gestureRecognizer?(pan, shouldReceive: Touch(from)) == true, try pan.view?.gestureRecognizerShouldBegin(pan) == true else { return nil }
        things.drag(to: CGPoint(x: from.x + by.x, y: from.y + by.y))
        let live = things.chosen?.element
        things.drop()
        #expect(things.chosen?.element == live && store.elements(notebook: notebook.id, page: page).first == live)
        return live
    }

    /// The undo manager holds one step open for each turn of the run loop: a hand's two moves are never in one.
    private func closeStep() {
        for _ in 0..<100 where manager.groupingLevel > 0 { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01)) }
    }

    @Test(arguments: Way.allCases) func aCornerSizesBothWaysAtOnce(_ way: Way) async throws {
        let made = try await make(way), zoom = things.zoom
        closeStep()
        let sized = try #require(try pull(place(1, 1, of: made), by: CGPoint(x: 90 * zoom, y: 10 * zoom)))
        #expect(abs(sized.frame.width - made.frame.width - 90) < 0.5 && abs(sized.frame.height - made.frame.height - 10) < 0.5)
        #expect(abs(sized.frame.minX - made.frame.minX) < 0.5 && abs(sized.frame.minY - made.frame.minY) < 0.5)
        manager.undo()
        #expect(things.elements(on: page).first?.frame == made.frame)
    }

    @Test(arguments: Way.allCases) func aSideSizesOneWay(_ way: Way) async throws {
        let made = try await make(way), zoom = things.zoom
        let wider = try #require(try pull(place(1, 0, of: made), by: CGPoint(x: 60 * zoom, y: 40 * zoom)))
        #expect(abs(wider.frame.width - made.frame.width - 60) < 0.5 && abs(wider.frame.height - made.frame.height) < 0.5)
        let higher = try #require(try pull(place(0, 1, of: wider), by: CGPoint(x: 60 * zoom, y: 40 * zoom)))
        #expect(abs(higher.frame.width - wider.frame.width) < 0.5 && abs(higher.frame.height - wider.frame.height - 40) < 0.5)
    }

    /// While the app takes the touch itself the canvas holds PencilKit's lasso, whose own
    /// recognisers take the pencil too. Each of them waits for the one that holds the handle,
    /// also one of the lasso's that is off while a tool of the app's is in the hand (`gate`). What draws
    /// is left out while it is off: it was never on with such a tool.
    @Test(arguments: Way.allCases) func pencilKitWaitsForTheHandle(_ way: Way) async throws {
        let made = try await make(way), pan = try pan
        #expect(pan.delegate?.gestureRecognizer?(pan, shouldReceive: Touch(place(1, 1, of: made))) == true)
        func own(_ view: UIView) -> [UIGestureRecognizer] { view.subviews.flatMap { ($0.gestureRecognizers ?? []) + own($0) } }
        let pencils = own(view.paper).filter { ($0.isEnabled || $0 !== view.paper.drawingGestureRecognizer) && $0.allowedTouchTypes.contains(NSNumber(value: UITouch.TouchType.pencil.rawValue)) }
        #expect(!pencils.isEmpty)
        for other in pencils { #expect(pan.delegate?.gestureRecognizer?(pan, shouldBeRequiredToFailBy: other) == true, "\(other.name ?? "\(type(of: other))")") }
    }

    /// Who writes on beside a figure just made writes, also close to a handle.
    @Test func besideAHandleThePenWrites() async throws {
        let made = try await make(.held), corner = place(1, 1, of: made)
        #expect(things.pencilMayHold(at: corner) && things.pencilMayHold(at: place(0, -1, of: made)))
        #expect(!things.pencilMayHold(at: CGPoint(x: corner.x + 16, y: corner.y)))
        #expect(!things.pencilMayHold(at: place(0, 0, of: made)))
        view.canvasViewDidBeginUsingTool(view.paper)
        #expect(things.chosen == nil)
        view.canvasViewDidEndUsingTool(view.paper)
    }

    /// Nearly as high as it is wide it is exactly so, as when it is drawn.
    @Test func aCornerFindsTheSquare() async throws {
        let made = try await make(.tool), zoom = things.zoom
        let even = try #require(try pull(place(1, 1, of: made), by: CGPoint(x: 0, y: (made.frame.width - made.frame.height - 3) * zoom)))
        #expect(abs(even.frame.width - even.frame.height) < 0.001 && abs(even.frame.width - made.frame.width) < 0.5)
    }
}
#endif
