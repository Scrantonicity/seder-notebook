#if canImport(UIKit)
import PencilKit
import SwiftUI
import Testing
@testable import SederNotebook

/// The ticks in the pencil, and what the page closes when the hand goes back to it.
@MainActor
struct PencilFeelTests {
    /// The pencil itself, at a place of the window.
    final class Pencil: UITouch {
        var on: UIView?
        var at = CGPoint.zero
        var now = Phase.began
        override var type: TouchType { .pencil }
        override var view: UIView? { on }
        override var phase: Phase { now }
        override func location(in view: UIView?) -> CGPoint { view.map { $0.convert(at, from: nil) } ?? at }
    }

    let store = NotebookStore(directory: tempDirectory())
    let notebook: Notebook
    let tools: ToolState
    let manager = UndoManager()
    let view: NotebookCanvasView
    let handle = CanvasHandle()

    init() throws {
        notebook = store.create(title: "סטטיסטיקה א")
        let name = "feel-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        tools = ToolState(defaults: defaults, notebook: notebook.id)
        view = NotebookCanvasView(store: store, notebookID: notebook.id, settings: defaults)
        view.history = { [manager] _ in manager }
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
    }

    /// The choices of one tool are still on their way out as those of the next come in. A pen has colours and the
    /// eraser none, and the lasso no widths either: what leaves is drawn as the tool it belongs to.
    @Test func theArcGoesFromToolToToolWhileTheChoicesOfTheLastOneLeave() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), room = CGRect(x: 0, y: 0, width: 800, height: 800)
        let state = ArcState(tools: tools, canvas: handle, around: CGPoint(x: 400, y: 400), in: room)
        window.rootViewController = UIHostingController(rootView: PencilArcView(state: state, room: room, close: {}))
        window.isHidden = false
        defer { window.isHidden = true }
        for kind in [ToolKind.pencil, .eraser, .highlighter, .lasso, .ballPen, .eraser, .lasso, .pencil, .lasso, .highlighter, .eraser] {
            state.choose(.tool(kind))
            try await Task.sleep(for: .milliseconds(80))
            #expect(tools.tool == kind)
        }
        for next in [ToolKind.eraser, .lasso] {
            state.choose(.tool(.pencil))
            state.choose(.moreColours)
            try await Task.sleep(for: .milliseconds(80))
            state.choose(.tool(next))
            try await Task.sleep(for: .milliseconds(80))
            #expect(tools.tool == next)
        }
    }

    private struct Slid: View {
        @Bindable var tools: ToolState
        var body: some View { Color.clear.felt(.selection, tools.style.width(of: .ballPen)) }
    }

    /// A change while the pencil slides is felt at the pencil's own place, in the view it touches,
    /// and not in the middle of what changed.
    @Test func aTickIsGivenWhereThePencilTouches() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        window.rootViewController = UIHostingController(rootView: Slid(tools: tools))
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        let touched = try #require(window.gestureRecognizers?.compactMap { $0 as? Touched }.first)
        #expect(!touched.cancelsTouchesInView && !touched.delaysTouchesBegan && !touched.delaysTouchesEnded)
        var ticks: [(UIView, CGPoint)] = []
        touched.give = { ticks.append(($1, $2)) }

        let pencil = Pencil(), slider = UIView(frame: CGRect(x: 20, y: 30, width: 200, height: 44))
        window.rootViewController?.view.addSubview(slider)
        (pencil.on, pencil.at) = (slider, CGPoint(x: 60, y: 50))
        touched.touchesBegan([pencil], with: UIEvent())
        for (stop, x) in [(5, 90), (8, 120), (8, 125)] as [(CGFloat, CGFloat)] {
            (pencil.at.x, pencil.now) = (x, .moved)
            tools.setWidth(stop)
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(ticks.count == 2 && ticks.allSatisfy { $0.0 === slider })
        #expect(ticks.map(\.1) == [CGPoint(x: 70, y: 20), CGPoint(x: 100, y: 20)])
    }

    // MARK: The lasso

    private func content(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        view.paper.convert(view.things.onScreen(CGPoint(x: x, y: y), of: notebook.pages[0].id), from: view.things)
    }

    /// A tick for each dash the pencil leaves behind it, however fast the touches come, and another when the loop takes something.
    @Test func theLassoIsFeltDashByDashAndWhenItTakes() async throws {
        let box = CGRect(x: 150, y: 150, width: 60, height: 60)
        view.things.put([PageElement(frame: box, kind: .shape(ShapeBody(form: .rectangle, width: 3)))], on: notebook.pages[0].id, choosing: false)
        tools.tap(.lasso)
        try await Task.sleep(for: .milliseconds(30))
        var time = 100.0, ticks: [Feeler.Tick] = []
        view.lasso.clock = { time }
        view.lasso.feeler.give = { tick, _ in ticks.append(tick) }
        let period = Thing.loopDash.reduce(0, +) / view.things.zoom
        func draw(_ corners: [CGPoint], every wait: TimeInterval) -> CGFloat {
            var long: CGFloat = 0
            view.lasso.start([content(corners[0].x, corners[0].y)])
            for (a, b) in zip(corners, corners.dropFirst()) {
                let steps = Int(hypot(b.x - a.x, b.y - a.y) / 4)
                for step in 1...steps {
                    time += wait
                    let part = CGFloat(step) / CGFloat(steps)
                    view.lasso.go(on: [content(a.x + (b.x - a.x) * part, a.y + (b.y - a.y) * part)])
                }
                long += hypot(b.x - a.x, b.y - a.y)
            }
            let end = corners[corners.count - 1]
            view.lasso.end(at: [content(end.x, end.y)])
            return long
        }
        let around = [CGPoint(x: 100, y: 100), CGPoint(x: 260, y: 100), CGPoint(x: 260, y: 260), CGPoint(x: 100, y: 260), CGPoint(x: 100, y: 104)]
        // Slowly: a tick for every dash, and the last one another.
        let long = draw(around, every: 0.05)
        #expect(view.things.chosen != nil)
        #expect(abs(ticks.filter { $0 == .snapped }.count - Int(long / period)) <= 1)
        #expect(ticks.filter { $0 == .made }.count == 1 && ticks.last == .made)

        // Fast: no more than 17 in a second.
        ticks = []
        let from = time
        _ = draw(around, every: 0.002)
        #expect(ticks.filter { $0 == .snapped }.count <= Int((time - from) / Thing.loopTick) + 1 && ticks.count > 1)

        // Around nothing: only its dashes.
        ticks = []
        _ = draw(around.map { CGPoint(x: $0.x + 200, y: $0.y + 300) }, every: 0.05)
        #expect(view.things.chosen == nil && !ticks.isEmpty && !ticks.contains(.made))
    }

    // MARK: The arc around the pencil's tip

    private func arc() throws -> ArcState {
        view.pencilAsked(.palette, at: CGPoint(x: 600, y: 400))
        return try #require(view.arc).state
    }

    /// A squeeze opens the tools alone. What a tool has to choose opens when that tool is tapped, the one in
    /// hand too; another tap on a pen opens its kinds, and one more goes back.
    @Test func theChoicesOpenOnlyFromATapOnTheTool() throws {
        let arc = try arc()
        #expect(arc.more == nil && arc.outer.isEmpty && arc.around == nil && arc.inner.first == .undo && arc.inner.last == .redo)
        let above = CGPoint(x: arc.plan.centre.x, y: arc.plan.centre.y - ArcPlan.choices.radius)
        #expect(view.arc?.point(inside: above, with: nil) == false) // the page is written on there
        arc.choose(.tool(.ballPen))
        #expect(arc.more == .choices && arc.outer.count == 9 && view.arc?.point(inside: above, with: nil) == true)
        arc.choose(.tool(.ballPen))
        #expect(arc.more == .kinds)
        arc.choose(.tool(.ballPen))
        #expect(arc.more == .choices)
        // Another tool shows its own at once, and the pencil has no kinds.
        arc.choose(.tool(.pencil))
        #expect(tools.tool == .pencil && arc.more == .choices)
        arc.choose(.tool(.pencil))
        #expect(arc.more == .choices)
    }

    /// Nothing that is chosen closes it, and the canvas has it at once: a marker and its colour are one visit.
    @Test func whatIsChosenLeavesItOpen() throws {
        let arc = try arc()
        arc.choose(.tool(.highlighter))
        arc.choose(.colour(2))
        arc.choose(.width(2))
        #expect(view.arc != nil && tools.tool == .highlighter && tools.style.colour == 2 && tools.style.width == 2 && arc.more == .choices)
        // Again on the width: the slider, from one end to the other.
        arc.choose(.width(2))
        let around = try #require(arc.around)
        #expect(arc.more == .slider && arc.key(at: around.place(at: 0.5)) == nil)
        arc.slide(to: around.place(at: 0))
        #expect(tools.style.width(of: .highlighter) == ToolKind.highlighter.allWidths.first)
        arc.slide(to: around.place(at: 1))
        #expect(tools.style.width(of: .highlighter) == ToolKind.highlighter.allWidths.last)
        // Again on the colour: the whole row, and from there the pages of colours and back.
        arc.choose(.tool(.highlighter))
        arc.choose(.colour(2))
        #expect(arc.more == .colours && arc.outer.count == 9)
        arc.choose(.colour(6))
        #expect(arc.more == .choices && tools.style.colour == 6 && arc.isOn(.moreColours))
        arc.choose(.moreColours)
        arc.choose(.allColours)
        #expect(arc.more == .pages)
        arc.done()
        #expect(arc.more == .choices && view.arc != nil)
    }

    /// The eraser, the lasso and the pens each by what is theirs. The size counts only where a part is taken.
    @Test func eachToolIsSetFromTheArc() throws {
        let arc = try arc()
        arc.choose(.tool(.eraser))
        #expect(!arc.isLive(.width(0)) && arc.isOn(.eraser(.whole)))
        arc.choose(.width(0))
        #expect(tools.style.width == 1)
        arc.choose(.eraser(.part))
        arc.choose(.width(0))
        #expect(tools.style.eraser == .part && tools.style.width == 0)
        arc.choose(.tool(.lasso))
        arc.choose(.boxed(true))
        #expect(tools.style.boxed && arc.isOn(.boxed(true)))
        // Another pen takes the place of the pen, and keeps it with another tool in hand.
        arc.choose(.tool(.ballPen))
        arc.choose(.tool(.ballPen))
        arc.choose(.pen(.fountainPen))
        #expect(tools.tool == .fountainPen && arc.more == .kinds && arc.inner[1] == .tool(.fountainPen))
        arc.choose(.line(.dashed))
        #expect(tools.style.line == .dashed && arc.isOn(.line(.dashed)) && !arc.isOn(.line(.pressed)))
        arc.choose(.tool(.pencil))
        arc.choose(.tool(.eraser))
        #expect(arc.inner[1] == .tool(.fountainPen) && Set(arc.inner).count == arc.inner.count)
    }

    /// Each thing that is chosen is one tick, a stop of the slider another, and what cannot be chosen none.
    @Test func whatIsChosenIsFeltOnce() async throws {
        let window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        let arc = try arc()
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        var ticks: [Bool] = []
        Touched.in(window).give = { done, _, _ in ticks.append(done) }
        for key in [.tool(.eraser), .width(0), .eraser(.part), .width(0), .undo, .redo] as [ArcKey] { // no undo and no redo yet, and at first no size
            arc.choose(key)
            try await Task.sleep(for: .milliseconds(60))
        }
        #expect(ticks == [true, true, true])
    }

    /// The three dots differ at every size of the page, and the thickest has room.
    @Test func theDotsOfTheWidthsDiffer() {
        for kind in ToolKind.allCases where !kind.widths.isEmpty {
            for zoom in [0.5, 1, 3] as [CGFloat] {
                let dots = ArcKey.dots(ToolStyle(), of: kind, zoom: zoom)
                #expect(dots.count == 3 && dots == dots.sorted() && dots[2] > dots[0] && dots[2] <= Size.swatch, "\(kind) \(zoom)")
            }
        }
    }

    // MARK: Writing begins

    /// Something came down on the page, and has not moved.
    private func down() {
        for case let watcher as RestWatcher in (view.gestureRecognizers ?? []) + (view.paper.gestureRecognizers ?? []) { watcher.onDown() }
    }

    private func openArc() throws {
        view.pencilAsked(.palette, at: CGPoint(x: 600, y: 400))
        #expect(view.arc != nil)
    }

    /// The pencil on the page, a line, a scroll and a pinch each close the tools around its tip.
    /// The first line is the page's as any other.
    @Test func theToolsAroundTheTipGoWhenTheHandIsBackOnThePage() throws {
        try openArc()
        view.canvasViewDidBeginUsingTool(view.paper)
        #expect(view.arc == nil)
        view.canvasViewDidEndUsingTool(view.paper)
        try openArc()
        view.scrollViewWillBeginDragging(view.paper)
        #expect(view.arc == nil)
        try openArc()
        view.scrollViewWillBeginZooming(view.paper, with: nil)
        #expect(view.arc == nil)
        // The hand that rests beside the pencil closes nothing.
        try openArc()
        down()
        #expect(view.arc != nil)
    }

    /// Any touch on the page closes the panel the bar has open over it.
    @Test func aPanelOfTheBarGoesWhenTheHandIsBackOnThePage() {
        var closed = 0
        handle.closePanel = { closed += 1 }
        down()
        #expect(closed == 1)
    }

    private struct Paneled: View {
        let tools: ToolState
        let canvas: CanvasHandle
        @State var open = ToolBarOpen()
        var body: some View { ToolStrip(tools: tools, canvas: canvas, open: $open).onAppear { open.panel = .all } }
    }

    /// The row of the bar tells the page how to close its panel, only while one is open.
    @Test func theRowOfChoicesTellsThePageOfItsPanel() async throws {
        #expect(handle.closePanel == nil)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 800, height: 700))
        window.rootViewController = UIHostingController(rootView: Paneled(tools: tools, canvas: handle))
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        let close = try #require(handle.closePanel)
        close()
        try await Task.sleep(for: .milliseconds(400))
        #expect(handle.closePanel == nil)
    }
}
#endif
