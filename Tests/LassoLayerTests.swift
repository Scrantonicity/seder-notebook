#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The lasso on the real canvas: what a loop holds, what the hand and the keys do with it, one
/// undo for each, and that no ink is lost on the way.
@MainActor
struct LassoLayerTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let page: UUID
    let tools: ToolState
    let manager = UndoManager()
    let view: NotebookCanvasView
    let canvas: PKCanvasView

    var things: ElementLayer { view.things }
    var lasso: LassoLayer { view.lasso }

    init() async throws {
        let made = store.create(title: "אלגברה")
        (notebook, page) = (made.id, made.pages[0].id)
        store.addPage(to: made.id)
        let name = "lasso-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        tools = ToolState(defaults: defaults, notebook: notebook)
        view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        view.history = { [manager] _ in manager }
        view.tools = tools
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.things.pasteboard = UIPasteboard.withUniqueName()
        try await take(.lasso)
    }

    /// The canvas follows the tool in hand a turn later.
    private func take(_ tool: ToolKind) async throws {
        tools.tap(tool)
        if tool == .eraser { tools.style.backToPen = false } // it goes over the page again and again here
        try await Task.sleep(for: .milliseconds(30))
    }

    private func elements() -> [PageElement] { store.elements(notebook: notebook, page: page) }
    /// The page's ink as its file has it, after a save.
    private func saved() -> [PKStroke] { view.flush(); return store.drawing(notebook: notebook, page: page).strokes }
    private func content(_ point: CGPoint) -> CGPoint { canvas.convert(things.onScreen(point, of: page), from: things) }

    private func write(_ lines: (CGPoint, CGPoint)..., ink: PKInk = PKInk(.pen, color: .black)) {
        let strokes = lines.enumerated().map { i, line in
            let (from, to) = line
            let points: [PKStrokePoint] = (0...20).map { step in
                let part = CGFloat(step) / 20
                let at = CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
                return PKStrokePoint(location: at, timeOffset: Double(step) / 60, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            let made = Date(timeIntervalSinceReferenceDate: Double(1000 + canvas.drawing.strokes.count + i))
            return PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: made))
        }
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + strokes)
        view.flush()
    }

    private func put(_ new: PageElement...) { things.set(elements() + new, on: page); manager.removeAllActions() }

    private func drag(_ places: CGPoint..., lifts: Bool = true) {
        lasso.start([content(places[0])])
        for place in places.dropFirst() { lasso.go(on: [content(place)]) }
        if lifts { lasso.end(at: [content(places[places.count - 1])]) }
    }

    private func around(_ box: CGRect) {
        drag(CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.minX, y: box.minY))
    }

    private func start(_ stroke: PKStroke) -> CGPoint { stroke.path[0].location.applying(stroke.transform) }
    private func near(_ a: CGPoint, _ b: CGPoint, _ slack: CGFloat = 1.5) -> Bool { hypot(a.x - b.x, a.y - b.y) < slack }

    private let figure = PageElement(frame: CGRect(x: 200, y: 260, width: 80, height: 60), kind: .shape(ShapeBody(form: .rectangle)))

    // MARK: The hand

    @Test func aLoopHoldsInkAndThingsAndMovesThemInOneStep() throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 100, y: 230), CGPoint(x: 160, y: 230)), (CGPoint(x: 100, y: 600), CGPoint(x: 160, y: 600)))
        put(figure)
        around(CGRect(x: 80, y: 180, width: 260, height: 160))
        let chosen = try #require(lasso.selection)
        #expect(chosen.ink == [0, 1] && chosen.things == [figure.id])
        // In the hand the canvas shows the rest alone; the file still gets it all.
        drag(CGPoint(x: 180, y: 240), CGPoint(x: 200, y: 280), CGPoint(x: 230, y: 340), lifts: false)
        #expect(canvas.drawing.strokes.count == 1 && things.shown(on: page).isEmpty)
        #expect(saved().count == 3 && elements() == [figure])
        lasso.end(at: [content(CGPoint(x: 230, y: 340))])
        let ink = saved()
        #expect(ink.count == 3 && near(start(ink[0]), CGPoint(x: 150, y: 300), 6) && near(start(ink[2]), CGPoint(x: 100, y: 600)))
        #expect(near(elements()[0].frame.origin, CGPoint(x: 250, y: 360), 6) && lasso.selection?.ink == [0, 1])
        // Its moment in a recording is what it was.
        #expect(ink[0].path.creationDate == Date(timeIntervalSinceReferenceDate: 1000))
        manager.undo()
        #expect(near(start(saved()[0]), CGPoint(x: 100, y: 200)) && elements() == [figure])
        manager.redo()
        #expect(near(start(saved()[0]), CGPoint(x: 150, y: 300), 6) && saved().count == 3)
    }

    /// The notebook is open beside itself, and the other side writes while ink is in the hand here.
    @Test func whatIsInTheHandIsNotTakenForErasedWhenTheOtherSideWrites() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 100, y: 600), CGPoint(x: 160, y: 600)))
        let other = NotebookCanvasView(store: store, notebookID: notebook)
        other.frame = CGRect(x: 0, y: 0, width: 590, height: 750)
        other.layoutIfNeeded()
        let side = try #require(other.subviews.compactMap { $0 as? PKCanvasView }.first)
        around(CGRect(x: 80, y: 180, width: 100, height: 60))
        drag(CGPoint(x: 130, y: 200), CGPoint(x: 130, y: 240), CGPoint(x: 130, y: 300), lifts: false)
        #expect(canvas.drawing.strokes.count == 1)
        side.drawing.strokes.append(testInk(at: CGPoint(x: 300, y: 400)).strokes[0])
        other.canvasViewDrawingDidChange(side)
        other.flush()
        #expect(saved().count == 3)
        lasso.end(at: [content(CGPoint(x: 130, y: 300))])
        try await until { canvas.drawing.strokes.count == 3 } // it takes the other's ink once the hand is empty
        #expect(saved().count == 3 && canvas.drawing.strokes.count == 3)
        other.flush()
        #expect(saved().count == 3 && side.drawing.strokes.count == 3)
    }

    @Test func whatTheHandLosesIsBackWhereItWas() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 100, y: 230), CGPoint(x: 160, y: 230)))
        put(figure)
        for way in 0..<5 {
            around(CGRect(x: 80, y: 180, width: 260, height: 160))
            drag(CGPoint(x: 180, y: 240), CGPoint(x: 240, y: 440), lifts: false)
            #expect(canvas.drawing.strokes.isEmpty)
            switch way {
            case 0: lasso.stop()
            case 1: view.lend(true); view.lend(false)
            case 2: try await take(.ballPen); try await take(.lasso)
            case 3: manager.undo()
            default: view.reload()
            }
            lasso.stop()
            #expect(canvas.drawing.strokes.count == 2 && near(start(canvas.drawing.strokes[0]), CGPoint(x: 100, y: 200)))
            #expect(things.shown(on: page) == [figure] && lasso.whole == nil && saved().count == 2)
            lasso.letGo()
        }
    }

    @Test func aPageThatComesAtTheEndTakesNothingFromTheLasso() throws {
        write((CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 100)))
        // Half way around: the page that comes under the hand does not end the loop.
        drag(CGPoint(x: 60, y: 60), CGPoint(x: 260, y: 60), CGPoint(x: 260, y: 160), lifts: false)
        store.addPage(to: notebook)
        view.reload()
        lasso.end(at: [content(CGPoint(x: 60, y: 160))])
        #expect(lasso.selection?.ink == [0])
        // And what it chose stays chosen when the next one comes.
        store.addPage(to: notebook)
        view.reload()
        #expect(lasso.selection?.ink == [0])
        #expect(saved().count == 1)
    }

    @Test func aPageThatComesWhileInkIsInTheHandLosesNone() throws {
        write((CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 100)))
        around(CGRect(x: 60, y: 60, width: 200, height: 80))
        drag(CGPoint(x: 150, y: 100), CGPoint(x: 150, y: 300), lifts: false)
        store.addPage(to: notebook)
        view.reload()
        #expect(canvas.drawing.strokes.count == 1)
        #expect(saved().count == 1)
    }

    @Test func itNeverLeavesItsPage() throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 100, y: 230), CGPoint(x: 160, y: 230)))
        around(CGRect(x: 80, y: 180, width: 100, height: 80))
        drag(CGPoint(x: 130, y: 215), CGPoint(x: 130, y: 1400), CGPoint(x: -900, y: 4000))
        let ink = saved(), size = things.size(of: page)
        #expect(ink.count == 2 && store.drawing(notebook: notebook, page: things.layout.ids[1]).strokes.isEmpty)
        for stroke in ink { #expect(CGRect(origin: .zero, size: size).insetBy(dx: -1, dy: -1).contains(stroke.renderBounds)) }
    }

    @Test func aCornerSizesAndTwoFingersTurn() throws {
        write((CGPoint(x: 200, y: 200), CGPoint(x: 300, y: 200)), (CGPoint(x: 200, y: 300), CGPoint(x: 300, y: 300)))
        around(CGRect(x: 180, y: 180, width: 140, height: 140))
        let box = try #require(lasso.selection).box.frame
        drag(CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.maxX + box.width, y: box.maxY + box.height))
        // The frame stands a little off the ink, and it is the frame's corner that stays.
        #expect(near(start(saved()[1]), CGPoint(x: box.minX + 2 * (200 - box.minX), y: box.minY + 2 * (300 - box.minY))))
        manager.undo()
        // Two fingers beside each other, a quarter of a turn around their middle.
        let (a, b, c, d) = (CGPoint(x: 220, y: 250), CGPoint(x: 280, y: 250), CGPoint(x: 250, y: 220), CGPoint(x: 250, y: 280))
        lasso.start([content(a)], pair: (content(a), content(b)))
        lasso.go(on: [content(c)], pair: (content(c), content(d)))
        lasso.end(at: [])
        #expect(near(start(saved()[0]), CGPoint(x: 300, y: 200), 6))
        #expect(abs(abs(lasso.selection?.box.angle ?? 0) - 90) < 0.5)
    }

    @Test func aConnectorFollowsWhatTheLassoMoves() throws {
        let other = PageElement(frame: CGRect(x: 500, y: 260, width: 80, height: 60), kind: .shape(ShapeBody(form: .ellipse)))
        var line = ShapeBody(form: .line)
        line.start.hold = ShapeBody.Hold(id: figure.id, side: .right, way: .right)
        line.end.hold = ShapeBody.Hold(id: other.id, side: .left, way: .left)
        write((CGPoint(x: 210, y: 290), CGPoint(x: 260, y: 290)))
        put(figure, other, PageElement(frame: CGRect(x: 280, y: 290, width: 220, height: 1), kind: .shape(line)))
        around(CGRect(x: 180, y: 240, width: 120, height: 100))
        drag(CGPoint(x: 240, y: 275), CGPoint(x: 240, y: 475))
        let bounds = try ElementGeometry.bounds(of: #require(elements().last))
        #expect(bounds.minY < 300 && bounds.maxY > 470)
    }

    // MARK: Choosing

    @Test func aTapTakesOneThingAndABoxTakesWhatItsCornersHold() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 100, y: 230), CGPoint(x: 160, y: 230)))
        put(figure)
        lasso.tap(at: content(CGPoint(x: 130, y: 231)))
        #expect(lasso.selection?.ink == [1] && things.chosen == nil)
        lasso.tap(at: content(CGPoint(x: 240, y: 290)))
        #expect(lasso.selection == nil && things.chosen?.element.id == figure.id)
        lasso.tap(at: content(CGPoint(x: 500, y: 800)))
        #expect(lasso.selection == nil && things.chosen == nil)
        tools.style.boxed = true
        drag(CGPoint(x: 80, y: 180), CGPoint(x: 90, y: 300), CGPoint(x: 220, y: 270))
        #expect(lasso.selection?.ink == [0, 1] && lasso.selection?.things == [figure.id])
    }

    @Test func aRestAtTheEndOfALoopMakesItABox() {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 200, y: 320), CGPoint(x: 260, y: 320)))
        // Half of a round: a loop that closes across holds the first line alone.
        drag(CGPoint(x: 80, y: 180), CGPoint(x: 80, y: 340), CGPoint(x: 280, y: 340), lifts: false)
        lasso.rested()
        lasso.end(at: [content(CGPoint(x: 280, y: 340))])
        #expect(lasso.selection?.ink == [0, 1])
    }

    // MARK: The keys

    private func chooseAll() {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 100, y: 230), CGPoint(x: 160, y: 230)), (CGPoint(x: 100, y: 600), CGPoint(x: 160, y: 600)))
        put(figure)
        around(CGRect(x: 80, y: 180, width: 260, height: 160))
    }

    @Test(arguments: [LassoAction.duplicate, .cut, .group, .front, .back, .flipAcross, .flipDown, .lock, .delete, .colour([0.8, 0.1, 0.1, 1]), .width(0.6), .line(.dashed)])
    func eachKeyIsOneStepBackAndLosesNothing(_ action: LassoAction) throws {
        chooseAll()
        let before = saved()
        lasso.perform(action)
        // What is chosen is behind everything already: nothing to take back.
        #expect(manager.canUndo == (action != .back))
        let after = saved(), left = elements()
        switch action {
        case .duplicate:
            #expect(after.count == 5 && left.count == 2 && lasso.selection?.ink == [3, 4] && Set(after.map(\.path.creationDate)).count == 5)
            #expect(near(start(after[3]), CGPoint(x: 124, y: 224)) && left[0].id != left[1].id)
        case .cut, .delete: #expect(after.count == 1 && left.isEmpty && lasso.selection == nil)
        case .group: #expect(after.count == 3 && left.count == 2 && lasso.menu.isGroup)
        case .front: #expect(after.map(\.path.creationDate) == [before[2], before[0], before[1]].map(\.path.creationDate) && lasso.selection?.ink == [1, 2])
        case .colour:
            let red = after[0].ink.color.cgColor.components ?? []
            #expect(red.first.map { $0 > 0.6 } == true && left[0].shape?.colour == [0.8, 0.1, 0.1, 1] && after[0].path.creationDate == before[0].path.creationDate)
        // A ballpoint of 5 under an even hand, as it writes: its line is 3.74 wide.
        case .width: #expect(abs(after[0].path[10].size.width - PenPressure.size(ofWidth: PenPressure.middle(5))) < 0.02 && left[0].shape?.width == 4, "\(before[0].path[10].size) \(after[0].path[10].size) \(after[0].path.count) \(String(describing: left[0].shape?.width))")
        case .line: #expect(after.count > 5 && left[0].shape?.line == .dashed && after.last?.path.creationDate == before[2].path.creationDate)
        case .flipAcross: #expect(near(start(after[0]), CGPoint(x: 280, y: 200), 8) && left[0].frame.minX < 110)
        case .flipDown: #expect(near(start(after[0]), CGPoint(x: 100, y: 320), 8) && left[0].frame.minY < 210)
        case .lock: #expect(left[0].locked && lasso.selection == nil)
        default: break
        }
        // The pile of the page is what it was.
        guard action != .back else { return #expect(after.map(\.path.creationDate) == before.map(\.path.creationDate)) }
        manager.undo()
        #expect(saved().map(\.path.creationDate) == before.map(\.path.creationDate) && elements() == [figure])
        #expect(zip(saved(), before).allSatisfy { near(start($0), start($1), 0.2) })
        #expect(!manager.canUndo) // it was one step
        manager.redo()
        #expect(saved().count == after.count && elements().count == left.count)
    }

    // MARK: How thick a line is

    /// The sizes that PencilKit gives the points of a line of this ink, measured on an iPad, and for the
    /// ballpoint those that the app gives them, under `forces`.
    private func written(_ width: CGFloat, _ type: PKInk.InkType, forces: [CGFloat] = [1], at moment: Double = 1000) -> PKStroke {
        let size: CGFloat = switch type {
        case .monoline: 2 + width
        case .fountainPen: 2 + 0.8 * width
        case .marker: width * 2 / 3
        case .pencil: (12 + 3.5 * width) / 17
        default: width
        }
        let points = (0...40).map { step in
            PKStrokePoint(location: CGPoint(x: 100 + CGFloat(step) * 4, y: 200), timeOffset: Double(step) / 40, size: CGSize(width: size, height: size), opacity: 1,
                          force: forces[step * forces.count / 41], azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(type, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: moment)))
        return type == .pen ? PenPressure.shaped(stroke, pen: width) ?? stroke : stroke
    }

    private func hold(_ strokes: [PKStroke]) {
        lasso.letGo()
        canvas.drawing = PKDrawing(strokes: strokes)
        view.flush()
        manager.removeAllActions()
        around(CGRect(x: 80, y: 180, width: 200, height: 40))
    }

    private var sizes: [CGFloat] { canvas.drawing.strokes.flatMap { $0.path.map(\.size.width) } }

    @Test(arguments: [ToolKind.ballPen, .fountainPen, .calligraphy, .pencil, .highlighter])
    func aLineShowsTheWidthOfThePenThatWroteIt(_ kind: ToolKind) throws {
        guard let own = kind.inkType else { return }
        for type in kind == .ballPen ? [own, .monoline] : [own] {
            for (width, other) in zip(kind.allWidths, kind.allWidths.reversed()) where width != other {
                hold([written(width, type)])
                let before = sizes
                #expect(lasso.menu.width == kind.share(of: width), "\(type) \(width)")
                // What it has already changes nothing, and leaves nothing to take back.
                lasso.perform(.width(kind.share(of: width)))
                #expect(sizes == before && !manager.canUndo, "\(type) \(width)")
                // Another is what that pen writes.
                lasso.perform(.width(kind.share(of: other)))
                #expect(zip(sizes, written(other, type).path.map(\.size.width)).allSatisfy { abs($0 - $1) < 0.05 }, "\(type) \(width) \(other) \(sizes[20])")
                #expect(lasso.menu.width == kind.share(of: other), "\(type) \(width) \(other)")
                manager.undo()
                #expect(zip(sizes, before).allSatisfy { abs($0 - $1) < 0.01 } && !manager.canUndo)
            }
        }
    }

    /// The ballpoint is as thick as the hand presses: what is shown is the pen, and another pen has the same hand.
    @Test(arguments: [[0.2, 0.35, 0.5], [0.4, 1.1, 2], [1.6, 2.4, 2]] as [[CGFloat]], [false, true])
    func aLineTheHandPressedShowsItsPenAndKeepsItsHand(_ forces: [CGFloat], dashed: Bool) throws {
        let kind = ToolKind.ballPen
        func line(_ width: CGFloat) -> [PKStroke] {
            let whole = written(width, .pen, forces: forces)
            return dashed ? Nib(PKInkingTool(.pen, color: .black, width: width), width: width, line: .dashed).cut(whole) : [whole]
        }
        for width in [1, 3, 5, 10] as [CGFloat] {
            hold(line(width))
            let before = sizes
            #expect(lasso.menu.width == kind.share(of: width), "\(width) \(lasso.menu.width)")
            lasso.perform(.width(kind.share(of: width)))
            #expect(sizes == before && !manager.canUndo)
            lasso.perform(.width(kind.share(of: 15)))
            let by = PenPressure.middle(15) / PenPressure.middle(width)
            #expect(sizes.count == before.count && zip(sizes, before).allSatisfy { abs(($0 - 2) - ($1 - 2) * by) < 0.02 * by + 0.05 }, "\(width)")
        }
    }

    /// A line that an eraser went through shows its pen too. Thicker, each part of it is as thick as that pen writes, and
    /// nothing comes back where the eraser was. `halves`: as the canvas' own eraser leaves it, one line under two masks.
    @Test(arguments: [ToolKind.ballPen, .fountainPen, .calligraphy, .pencil, .highlighter], [false, true])
    func aLineAnEraserWentThroughIsWholeInAnotherWidth(_ kind: ToolKind, halves: Bool) throws {
        let type = try #require(kind.inkType)
        for (width, other) in zip(kind.allWidths, kind.allWidths.reversed()) where width != other {
            let whole = written(width, type), box = whole.renderBounds.insetBy(dx: -4, dy: -4), new = written(other, type)
            let sides = [box.divided(atDistance: 170 - box.minX, from: .minXEdge).slice, box.divided(atDistance: 190 - box.minX, from: .minXEdge).remainder]
            if halves {
                hold(sides.map { PKStroke(ink: whole.ink, path: whole.path, transform: .identity, mask: UIBezierPath(rect: $0), randomSeed: 1) })
            } else {
                hold(try #require(InkErase.cut(whole, by: InkEraseTests.across(180))))
            }
            let before = sizes
            #expect(canvas.drawing.strokes.count == 2 && lasso.menu.width == kind.share(of: width), "\(width)")
            lasso.perform(.width(kind.share(of: other)))
            let now = canvas.drawing.strokes
            #expect(now.count == 2 && sizes.allSatisfy { abs($0 - new.path[20].size.width) < 0.05 }, "\(width) \(other)")
            func shows(_ x: CGFloat, _ y: CGFloat) -> Bool {
                now.contains { $0.mask?.contains(CGPoint(x: x, y: y).applying($0.transform.inverted())) ?? true }
            }
            for y in [-0.4, 0, 0.4].map({ 200 + $0 * new.renderBounds.height }) {
                #expect(shows(130, y) && shows(230, y) && !shows(180, y), "\(width) \(other) \(y)")
            }
            #expect(lasso.menu.width == kind.share(of: other), "\(width) \(other)")
            manager.undo()
            #expect(zip(sizes, before).allSatisfy { abs($0 - $1) < 0.01 } && !manager.canUndo)
        }
    }

    /// Of two lines the first one's width is shown. Set, it changes the other alone.
    @Test func onlyTheLinesOfAnotherWidthChange() throws {
        var other = written(5, .marker, at: 2000)
        other.transform = CGAffineTransform(translationX: 0, y: 6)
        hold([written(20, .marker), other])
        let first = canvas.drawing.strokes[0].path.map(\.size.width)
        lasso.perform(.width(lasso.menu.width))
        let now = canvas.drawing.strokes
        #expect(now[0].path.map(\.size.width) == first && now[1].path.allSatisfy { abs($0.size.width - 40 / 3) < 0.05 })
        manager.undo()
        #expect(!manager.canUndo && abs(canvas.drawing.strokes[1].path[10].size.width - 10 / 3) < 0.05)
    }

    @Test func theKeysOfAKeyboardDoWhatTheBarDoes() throws {
        chooseAll()
        #expect(view.hasChosen)
        press("d")
        #expect(saved().count == 5 && elements().count == 2)
        manager.undo()
        around(CGRect(x: 80, y: 180, width: 260, height: 160))
        press("x")
        #expect(saved().count == 1 && elements().isEmpty && !view.hasChosen)
        press("v")
        #expect(saved().count == 3 && elements().count == 1)
        // One thing alone is held by the layer of things; a locked one is copied and stays.
        lasso.letGo()
        var locked = try #require(elements().first)
        locked.locked = true
        things.set([locked], on: page)
        things.choose(locked, on: page)
        press("\u{8}")
        press("x")
        #expect(elements() == [locked])
        things.set([figure], on: page)
        things.choose(figure, on: page)
        press("\u{8}")
        #expect(elements().isEmpty)
    }

    private func press(_ input: String) {
        if let key = (NotebookCanvasView.pageKeys + NotebookCanvasView.chosenKeys).first(where: { $0.input == input }) { view.pageKey(key) }
    }

    @Test func aSteadiedLineAndATapeOfAnotherPatternAreOneStepEach() throws {
        let shaky: [PKStrokePoint] = (0...40).map { step in
            PKStrokePoint(location: CGPoint(x: 100 + CGFloat(step) * 3, y: 200 + (step.isMultiple(of: 2) ? 3 : -3)), timeOffset: Double(step) / 60,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        canvas.drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: shaky, creationDate: Date(timeIntervalSinceReferenceDate: 1)))])
        view.flush()
        let tape = PageElement(frame: CGRect(x: 100, y: 240, width: 120, height: 24), kind: .tape(TapeBody(points: [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)], width: 24, colour: [1, 0.8, 0.2, 1])))
        put(tape)
        around(CGRect(x: 80, y: 180, width: 260, height: 140))
        #expect(lasso.menu.hasInk && lasso.menu.hasTape)
        lasso.perform(.steady)
        let steady = saved()[0].path.map(\.location.y)
        #expect(zip(steady, steady.dropFirst()).dropFirst().dropLast().allSatisfy { abs($0 - $1) < 3 })
        lasso.perform(.pattern(.hearts))
        guard case .tape(let now) = elements().first?.kind else { return #expect(Bool(false), "the tape is gone") }
        #expect(now.pattern == .hearts)
        manager.undo()
        manager.undo()
        #expect(elements() == [tape] && abs(saved()[0].path[10].location.y - shaky[10].location.y) < 0.2)
    }

    /// What the lasso went around is what is read, and nothing else on the page.
    @Test func onlyTheWritingInTheLoopIsRead() throws {
        chooseAll()
        lasso.perform(.words)
        #expect(things.objects?.sheet == .handwriting || things.objects == nil)
        #expect(things.writing()?.strokes.count == 2)
        #expect(things.writing()?.strokes.count == 3) // asked again: the page
    }

    @Test func aGroupIsTakenWholeUntilItIsUndone() {
        chooseAll()
        lasso.perform(.group)
        // A tap on what is chosen chooses nothing else.
        lasso.letGo()
        lasso.tap(at: content(CGPoint(x: 130, y: 201)))
        #expect(lasso.selection?.ink == [0, 1] && lasso.selection?.things == [figure.id] && lasso.menu.isGroup)
        lasso.perform(.ungroup)
        lasso.letGo()
        lasso.tap(at: content(CGPoint(x: 130, y: 201)))
        #expect(lasso.selection?.ink == [0] && elements() == [figure])
    }

    @Test func aCopyIsPastedOnTheOtherPageAsItLooked() throws {
        chooseAll()
        lasso.perform(.colour([0.1, 0.5, 0.2, 1]))
        #expect(lasso.copy())
        #expect(things.pasteboard.hasImages) // another app gets a picture of it
        let other = things.layout.ids[1], spot = ElementLayer.Spot(page: other, at: CGPoint(x: 300, y: 400))
        things.paste(at: spot)
        view.flush()
        let ink = store.drawing(notebook: notebook, page: other).strokes, there = store.elements(notebook: notebook, page: other)
        #expect(ink.count == 2 && there.count == 1 && there[0].id != figure.id && there[0].shape?.colour == [0.1, 0.5, 0.2, 1])
        let box = try #require(lasso.selection?.box.frame)
        #expect(near(CGPoint(x: box.midX, y: box.midY), spot.at, 2) && lasso.selection?.page == other)
        #expect(canvas.drawing.strokes.count == 5 && saved().count == 3)
        manager.undo()
        #expect(canvas.drawing.strokes.count == 3 && store.elements(notebook: notebook, page: other).isEmpty)
    }

    /// Another app that writes gets the ink itself, and its ink is ink here.
    @Test func inkGoesToAnotherAppAsInkAndComesFromItAsInk() throws {
        chooseAll()
        #expect(lasso.copy())
        let type = PKAppleDrawingTypeIdentifier as String, board = things.pasteboard
        let ink = try PKDrawing(data: try #require(board.data(forPasteboardType: type)))
        #expect(ink.strokes.count == 2 && ink.strokes.allSatisfy { $0.ink.inkType == .pen })
        // As that app would put it there: nothing of ours beside it, and a picture of it for those that take no ink.
        board.setItems([[type: ink.dataRepresentation(), "public.png": try #require(UIImage(systemName: "star")?.pngData())]])
        #expect(lasso.canPaste)
        let other = things.layout.ids[1], spot = ElementLayer.Spot(page: other, at: CGPoint(x: 300, y: 400)), count = saved().count
        things.paste(at: spot)
        view.flush()
        #expect(store.drawing(notebook: notebook, page: other).strokes.count == 2 && store.elements(notebook: notebook, page: other).isEmpty)
        let box = try #require(lasso.selection?.box.frame)
        #expect(near(CGPoint(x: box.midX, y: box.midY), spot.at, 2) && saved().count == count)
        manager.undo()
        view.flush()
        #expect(store.drawing(notebook: notebook, page: other).strokes.isEmpty)
    }

    /// What says it is ink and is none, or none that is written, is not pasted and takes nothing away.
    @Test func whatIsNoInkIsLeftToTheOthers() {
        let type = PKAppleDrawingTypeIdentifier as String, count = saved().count
        for data in [Data(repeating: 7, count: 300), PKDrawing().dataRepresentation()] {
            things.pasteboard.setItems([[type: data]])
            #expect(!lasso.paste() && saved().count == count)
        }
    }

    /// Things without writing are no ink to another app.
    @Test func thingsAloneAreNoInk() {
        // Two of them: one alone is not the lasso's, and has its own handles.
        put(figure, PageElement(frame: CGRect(x: 100, y: 220, width: 80, height: 60), kind: .shape(ShapeBody(form: .rectangle))))
        around(CGRect(x: 60, y: 180, width: 280, height: 180))
        #expect(lasso.copy() && !things.pasteboard.contains(pasteboardTypes: [PKAppleDrawingTypeIdentifier as String]))
    }

    @Test func aCutOfAPictureThatIsNotThereDeletesNothing() {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)))
        put(PageElement(frame: CGRect(x: 100, y: 220, width: 80, height: 60), kind: .picture(PictureBody(file: "gone.jpg"))))
        around(CGRect(x: 60, y: 180, width: 200, height: 160))
        lasso.perform(.cut)
        #expect(saved().count == 1 && elements().count == 1 && !manager.canUndo)
    }

    @Test func aCutLineOfDashesIsOneLineAgain() throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 200)), (CGPoint(x: 100, y: 600), CGPoint(x: 160, y: 600)))
        lasso.tap(at: content(CGPoint(x: 130, y: 201)))
        lasso.perform(.line(.dashed))
        let dashes = saved().count
        #expect(dashes > 4 && lasso.selection?.ink.count == dashes - 1)
        lasso.perform(.line(.solid))
        let ink = saved()
        #expect(ink.count == 2 && near(start(ink[0]), CGPoint(x: 100, y: 200)) && abs(ink[0].renderBounds.maxX - 400) < 6)
    }

    // MARK: A full page

    /// Twelve thousand strokes in the notebook, four thousand of them moved.
    @Test func aPageFullOfWritingIsChosenAndMovedWithoutAHitch() throws {
        var strokes: [PKStroke] = []
        for i in 0..<4000 {
            let at = CGPoint(x: 60 + CGFloat(i % 50) * 13, y: 60 + CGFloat(i / 50) * 11)
            let points = (0..<12).map { step in
                PKStrokePoint(location: CGPoint(x: at.x + CGFloat(step) * 0.8, y: at.y + CGFloat(step % 4)), timeOffset: Double(step) / 120, size: CGSize(width: 2, height: 2),
                              opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            strokes.append(PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: Double(i)))))
        }
        canvas.drawing = PKDrawing(strokes: strokes)
        view.flush()
        func measured(_ body: () -> Void) -> Double { let time = ContinuousClock().measure(body); return Double(time.components.attoseconds) / 1e15 + Double(time.components.seconds) * 1000 }
        let loop = (0..<120).map { i in
            let angle = CGFloat(i) / 120 * 2 * .pi
            return CGPoint(x: 384 + 380 * cos(angle), y: 500 + 490 * sin(angle))
        }
        let choosing = measured { lasso.take(loop, on: page) }
        let taken = try #require(lasso.selection).ink.count
        let taking = measured { lasso.start([content(CGPoint(x: 384, y: 500))]) }
        let steps = (1...20).map { i in measured { lasso.go(on: [content(CGPoint(x: 384 + CGFloat(i), y: 500 + CGFloat(i)))]) } }.sorted(), step = steps[19]
        let dropping = measured { lasso.end(at: []) }
        let undoing = measured { manager.undo() }
        print("MEASURE lasso: \(taken) of 4000 strokes; choosing \(Int(choosing)) ms, taking up \(Int(taking)) ms, slowest step \(String(format: "%.1f", step)) ms, letting go \(Int(dropping)) ms, undo \(Int(undoing)) ms")
        #expect(taken > 3000 && saved().count == 4000)
        // A step of the hand is within one frame. A machine that does other work too may be held up in one of them.
        #expect(steps[10] < 16 && step < 16 * pace)
    }

    // MARK: The eraser

    private func rub(_ places: CGPoint..., lifts: Bool = true) {
        for place in places { view.eraser.go(on: [content(place)]) }
        if lifts { view.eraser.end() }
    }

    /// Another tool comes to hand under the eraser: the pass goes on as it began, and takes no more than it should.
    @Test func thePassOfAnEraserKeepsItsStyleWhenAnotherToolComesToHand() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)))
        write((CGPoint(x: 100, y: 230), CGPoint(x: 300, y: 230)))
        try await take(.eraser)
        tools.style.eraser = .part
        rub(CGPoint(x: 200, y: 190), CGPoint(x: 200, y: 205), lifts: false)
        tools.tap(.ballPen)
        rub(CGPoint(x: 200, y: 240))
        #expect(saved().count == 4) // two lines, each open in its middle
    }

    @Test func aMarkerIsErasedBeforeTheInkUnderItAndTheFileHasBothMeanwhile() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)))
        write((CGPoint(x: 100, y: 202), CGPoint(x: 300, y: 202)), ink: PKInk(.marker, color: .yellow))
        write((CGPoint(x: 100, y: 400), CGPoint(x: 300, y: 400)))
        try await take(.eraser)
        tools.style.eraser = .whole
        #expect(view.eraser.holds(at: content(CGPoint(x: 200, y: 201))) && !view.eraser.holds(at: content(CGPoint(x: 200, y: 400))))
        rub(CGPoint(x: 200, y: 180), CGPoint(x: 200, y: 220), lifts: false)
        #expect(canvas.drawing.strokes.count == 2 && saved().count == 3)
        view.eraser.end()
        #expect(saved().map(\.ink.inkType) == [.pen, .pen])
        manager.undo()
        #expect(saved().map(\.ink.inkType) == [.pen, .marker, .pen])
        // Given up in the middle: nothing is gone.
        rub(CGPoint(x: 200, y: 180), CGPoint(x: 200, y: 220), lifts: false)
        view.eraser.stop()
        #expect(saved().count == 3 && canvas.drawing.strokes.count == 3)
        rub(CGPoint(x: 200, y: 180), CGPoint(x: 200, y: 220), lifts: false)
        manager.redo()
        #expect(view.eraser.whole == nil && saved().count == 2)
    }

    @Test func theMarkerAloneIsErasedAndOnlyWhereTheEraserPassed() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)), ink: PKInk(.marker, color: .yellow))
        write((CGPoint(x: 100, y: 230), CGPoint(x: 300, y: 230)))
        put(figure)
        try await take(.eraser)
        (tools.style.eraser, tools.style.onlyMarker) = (.part, true)
        rub(CGPoint(x: 200, y: 180), CGPoint(x: 200, y: 300))
        #expect(saved().map(\.ink.inkType) == [.marker, .marker, .pen] && elements() == [figure])
        manager.undo()
        #expect(saved().count == 2)
    }

    @Test func aFigureLosesThePartTheEraserWentOverInTheSameStep() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)))
        put(figure)
        try await take(.eraser)
        tools.style.eraser = .part
        rub(CGPoint(x: 240, y: 180), CGPoint(x: 240, y: 270))
        #expect(saved().count == 2 && elements().first?.shape?.cuts?.count == 1)
        manager.undo()
        #expect(saved().count == 1 && elements() == [figure] && !manager.canUndo)
    }

    /// The canvas' own eraser goes from one place of the page to another. Its work on the ink is
    /// PencilKit's, which has no touch here: the same cut is made as its step, before it tells that it lifted.
    private func rubOnCanvas(_ from: CGPoint, _ to: CGPoint) {
        let zoom = canvas.zoomScale
        let way = (0...30).map { step -> CGPoint in
            let part = CGFloat(step) / 30
            let at = content(CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
            return CGPoint(x: at.x / zoom, y: at.y / zoom)
        }
        view.eraser.canvasBegan()
        let all = canvas.drawing.strokes
        let left = InkErase.pass(Track.swath(way, width: tools.style.width(of: .eraser) / zoom), over: all, at: all.indices, whole: false).pieces
        if !left.isEmpty { canvas.change(InkChange.recut(left, of: all), undoManager: manager) }
        view.eraser.canvasLifted(way) { false }
    }

    @Test(arguments: [false, true])
    func aFigureOpensUnderTheCanvasEraserInOneStep(inkOverIt: Bool) async throws {
        if inkOverIt { write((CGPoint(x: 100, y: 275), CGPoint(x: 300, y: 275))) }
        put(figure)
        try await take(.eraser)
        tools.style.eraser = .part
        rubOnCanvas(CGPoint(x: 240, y: 230), CGPoint(x: 240, y: 290))
        try await until { elements().first?.shape?.cuts != nil }
        #expect(elements().count == 1 && elements()[0].id == figure.id && elements()[0].shape?.cuts?.count == 1)
        #expect(things.shown(on: page) == elements() && saved().count == (inkOverIt ? 2 : 0))
        manager.undo()
        #expect(elements() == [figure] && saved().count == (inkOverIt ? 1 : 0) && !manager.canUndo)
        manager.redo()
        #expect(elements().first?.shape?.cuts?.count == 1 && saved().count == (inkOverIt ? 2 : 0))
    }

    /// A line held until it is straight is a thing on the page, though the hand drew it as ink.
    @Test func aHeldLineOpensUnderTheCanvasEraserInOneStep() async throws {
        try await take(.ballPen)
        let drawn = Hand.wobbly(Hand.path([CGPoint(x: 100, y: 300), CGPoint(x: 340, y: 360)]), by: 2)
        #expect(view.held.make(drawn.enumerated().map { HeldFigure.Step(place: $1, time: Double($0) / 120) }, pages: view.layout.slots.map(\.frame)))
        view.held.finish()
        let line = try #require(elements().first)
        #expect(line.shape?.isLine == true && elements().count == 1 && saved().isEmpty)
        manager.removeAllActions()
        try await take(.eraser)
        tools.style.eraser = .part
        rubOnCanvas(CGPoint(x: line.frame.midX, y: line.frame.midY - 40), CGPoint(x: line.frame.midX, y: line.frame.midY + 40))
        try await until { elements().first?.shape?.cuts != nil }
        #expect(elements().count == 1 && elements()[0].shape?.cuts?.count == 1 && elements()[0].frame == line.frame)
        manager.undo()
        #expect(elements() == [line] && saved().isEmpty && !manager.canUndo)
    }

    /// The canvas' own eraser did more than was asked: its step gives way to the right one.
    @Test func whatTheCanvasEraserTookTooMuchIsPutBackInOneStep() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)))
        write((CGPoint(x: 100, y: 202), CGPoint(x: 300, y: 202)), ink: PKInk(.marker, color: .yellow))
        write((CGPoint(x: 100, y: 400), CGPoint(x: 300, y: 400)))
        try await take(.eraser)
        tools.style.eraser = .whole
        view.eraser.canvasBegan()
        let all = canvas.drawing.strokes
        canvas.change(InkChange.recut([0: [], 1: []], of: all), undoManager: manager)
        view.eraser.canvasLifted([CGPoint(x: 200, y: 180), CGPoint(x: 200, y: 220)]) { false }
        try await Task.sleep(for: .milliseconds(100))
        #expect(saved().map(\.ink.inkType) == [.pen, .pen])
        manager.undo()
        #expect(saved().count == 3 && !manager.canUndo)
    }

    /// A dot that was late comes to the drawing while the canvas' eraser is waited for: it is no work of the eraser's.
    @Test func whatLandsBeforeTheEraserIsDoneStays() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)))
        write((CGPoint(x: 100, y: 202), CGPoint(x: 300, y: 202)), ink: PKInk(.marker, color: .yellow))
        try await take(.eraser)
        tools.style.eraser = .whole
        view.eraser.canvasBegan()
        view.eraser.canvasLifted([CGPoint(x: 200, y: 180), CGPoint(x: 200, y: 220)]) { false }
        canvas.change(InkChange(put: [(Int.max, testInk(at: CGPoint(x: 100, y: 500)).strokes[0])]), undoManager: manager)
        try await until { saved().map(\.ink.inkType) == [.pen, .pen] }
    }

    /// A step that never closes is not waited for: after a second the ink stays as the canvas left it.
    @Test func aStepThatStaysOpenKeepsWhatTheCanvasEraserDid() async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)))
        write((CGPoint(x: 100, y: 202), CGPoint(x: 300, y: 202)), ink: PKInk(.marker, color: .yellow))
        try await take(.eraser)
        tools.style.eraser = .whole
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        view.eraser.canvasBegan()
        canvas.change(InkChange.recut([0: [], 1: []], of: canvas.drawing.strokes), undoManager: manager)
        view.eraser.canvasLifted([CGPoint(x: 200, y: 180), CGPoint(x: 200, y: 220)]) { false }
        try await Task.sleep(for: .seconds(6)) // more than its second: a machine that runs every test at once is slow
        manager.endUndoGrouping()
        try await Task.sleep(for: .milliseconds(100))
        #expect(saved().isEmpty)
        manager.undo()
        #expect(saved().count == 2)
    }

    /// The canvas closes its own step a moment after the lift, and only then the figure is cut or goes.
    /// What came to the page meanwhile, from another window, stays there.
    @Test(arguments: [true, false]) func whatComesToThePageAsTheEraserSettlesStays(_ isScribble: Bool) async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)))
        put(figure)
        try await take(isScribble ? .ballPen : .eraser)
        if !isScribble { tools.style.eraser = .part }
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        if isScribble {
            let scribble = InkEraseTests.stroke(InkEraseTests.zigzag(14).map { CGPoint(x: $0.x + 100, y: $0.y + 155) }, at: 5000)
            canvas.change(InkChange(put: [(1, scribble)]), undoManager: manager)
            #expect(view.scribble(out: try #require(canvas.drawing.strokes.last)))
        } else {
            view.eraser.canvasBegan()
            canvas.change(InkChange.recut([0: []], of: canvas.drawing.strokes), undoManager: manager)
            view.eraser.canvasLifted([CGPoint(x: 240, y: 180), CGPoint(x: 240, y: 270)]) { false }
        }
        let came = PageElement(frame: CGRect(x: 400, y: 500, width: 60, height: 40), kind: .shape(ShapeBody(form: .rectangle)))
        store.save([figure, came], notebook: notebook, page: page)
        things.changedElsewhere(on: page, from: [figure], to: [figure, came])
        manager.endUndoGrouping()
        try await until { !elements().contains(figure) }
        #expect(elements().contains(came) && elements().count == (isScribble ? 1 : 2) && saved().count == (isScribble ? 1 : 2))
        manager.undo()
        #expect(Set(elements().map(\.id)) == [figure.id, came.id] && elements().contains(figure) && saved().count == 1)
    }

    @Test func aScribbleTakesWhatItWentOverAndItselfInOneStep() throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 100, y: 500), CGPoint(x: 160, y: 500)))
        let scribble = InkEraseTests.stroke(InkEraseTests.zigzag(8).map { CGPoint(x: $0.x - 10, y: $0.y + 80) }, at: 5000)
        canvas.change(InkChange(put: [(2, scribble)]), undoManager: manager)
        var ticks = 0
        view.drawing.feeler.give = { _, _ in ticks += 1 }
        #expect(view.scribble(out: try #require(canvas.drawing.strokes.last)))
        #expect(saved().map { start($0).y.rounded() } == [500] && ticks == 1)
        manager.undo()
        #expect(saved().count == 2)
        // Over nothing it is ink like any other.
        let other = InkEraseTests.stroke(InkEraseTests.zigzag(8).map { CGPoint(x: $0.x + 300, y: $0.y + 80) }, at: 6000)
        canvas.change(InkChange(put: [(2, other)]), undoManager: manager)
        let last = try #require(canvas.drawing.strokes.last)
        #expect(!view.scribble(out: last))
        #expect(saved().count == 3 && ticks == 1)
    }

    /// A picture that became ink is as many lines as it had, and not the dashes of one.
    @Test func aLineOfAPictureThatBecameInkGoesAlone() async throws {
        let lines = [200.0, 230, 260].map { y in PictureInk.Line(points: [CGPoint(x: 100, y: y), CGPoint(x: 300, y: y)], width: 3) }
        canvas.drawing = PKDrawing(strokes: PictureInk.strokes(lines, from: lasso.origin(of: page)))
        #expect(saved().count == 3 && saved().allSatisfy { $0.path.creationDate < .now })
        lasso.tap(at: content(CGPoint(x: 130, y: 231)))
        #expect(lasso.selection?.ink == [1])
        lasso.letGo()
        try await take(.eraser)
        rub(CGPoint(x: 200, y: 190), CGPoint(x: 200, y: 210))
        #expect(saved().map { start($0).y.rounded() } == [230, 260])
    }

    // MARK: A page and its copy

    /// The strokes of a copied page have the moments of the page's own, and one canvas holds both pages.
    private func copied() throws -> UUID {
        view.flush()
        store.duplicatePages([page], in: notebook)
        view.reload()
        return try #require(store.notebook(notebook)?.livePages.dropFirst().first?.id)
    }
    private func saved(_ page: UUID) -> [PKStroke] { view.flush(); return store.drawing(notebook: notebook, page: page).strokes }

    enum Taking: CaseIterable { case canvasEraser, eraser, scribble, lasso }

    /// What is taken off a page stays on its copy, whatever took it. On its own page a line of
    /// dashes, which is a stroke for each dash, still goes as one line.
    @Test(arguments: Taking.allCases) func whatIsTakenOffAPageStaysOnItsCopy(_ way: Taking) async throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 180, y: 200)), (CGPoint(x: 100, y: 500), CGPoint(x: 160, y: 500)))
        lasso.tap(at: content(CGPoint(x: 130, y: 201)))
        lasso.perform(.line(.dashed))
        lasso.letGo()
        let all = saved().count, copy = try copied()
        try #require(all > 3 && saved(copy).count == all && canvas.drawing.strokes.count == 2 * all)
        manager.removeAllActions()
        let first = start(canvas.drawing.strokes[0]), across = [CGPoint(x: first.x + 1, y: first.y - 20), CGPoint(x: first.x + 1, y: first.y + 20)]
        switch way {
        case .canvasEraser: // it took the one dash it touched, and this app does the rest
            try await take(.eraser)
            view.eraser.canvasBegan()
            canvas.change(InkChange.recut([0: []], of: canvas.drawing.strokes), undoManager: manager)
            view.eraser.canvasLifted(across) { false }
            try await until { canvas.drawing.strokes.count < 2 * all - 1 }
        case .eraser:
            try await take(.eraser)
            view.eraser.go(on: across.map { CGPoint(x: $0.x * canvas.zoomScale, y: $0.y * canvas.zoomScale) })
            view.eraser.end()
        case .scribble:
            let scribble = InkEraseTests.stroke(InkEraseTests.zigzag(8).map { CGPoint(x: $0.x - 100 + first.x - 10, y: $0.y - 120 + first.y) }, at: 5000)
            canvas.change(InkChange(put: [(2 * all, scribble)]), undoManager: manager)
            #expect(view.scribble(out: try #require(canvas.drawing.strokes.last)))
        case .lasso:
            around(CGRect(x: 80, y: 180, width: 120, height: 40))
            #expect(lasso.selection?.ink.count == all - 1)
            lasso.perform(.delete)
        }
        #expect(saved().map { start($0).y.rounded() } == [500])
        #expect(saved(copy).count == all)
        manager.undo()
        #expect(saved().count == all && saved(copy).count == all)
    }

    /// After a step back what is chosen is found again by the moments of its strokes.
    @Test func aChoiceThatIsFoundAgainIsOnItsOwnPage() throws {
        write((CGPoint(x: 100, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 100, y: 500), CGPoint(x: 160, y: 500)))
        let copy = try copied()
        around(CGRect(x: 80, y: 180, width: 100, height: 40))
        lasso.perform(.front)
        manager.undo()
        #expect(lasso.selection?.ink == [0])
        lasso.perform(.delete)
        #expect(saved().count == 1 && saved(copy).count == 2)
    }

    @Test func aGroupIsTakenOnItsOwnPageAlone() throws {
        chooseAll()
        lasso.perform(.group)
        lasso.letGo()
        let copy = try copied()
        lasso.tap(at: content(CGPoint(x: 130, y: 201)))
        #expect(lasso.selection?.ink == [0, 1] && lasso.selection?.things == [figure.id])
        lasso.perform(.delete)
        #expect(saved().count == 1 && elements().isEmpty)
        #expect(saved(copy).count == 3 && store.elements(notebook: notebook, page: copy).contains { $0.id == figure.id })
    }

    // MARK: The highlighter along words

    // MARK: Filling

    /// Four lines of ink around `box`, each a stroke.
    private func fence(_ box: CGRect, open: Bool = false) {
        let corners = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
        write((corners[0], corners[1]), (corners[1], corners[2]), (corners[2], corners[3]))
        if !open { write((corners[3], corners[0])) }
    }
    private func fill(_ x: CGFloat, _ y: CGFloat) -> Bool {
        let origin = lasso.origin(of: page)
        return view.fill(at: CGPoint(x: x + origin.x, y: y + origin.y))
    }

    @Test func aPlaceClosedInInkIsFilledInOneStepAndTakesAnotherColour() async throws {
        fence(CGRect(x: 100, y: 100, width: 200, height: 120))
        try await take(.ballPen)
        #expect(fill(200, 160))
        let made = try #require(elements().first?.shape)
        #expect(elements().count == 1 && !made.outlined && made.fill == tools.style.ink(of: .ballPen) && saved().count == 4)
        #expect(abs(elements()[0].frame.width - 200) < 6 && abs(elements()[0].frame.height - 120) < 6)
        try await take(.highlighter)
        #expect(fill(200, 160))
        #expect(elements().count == 1 && elements()[0].shape?.fill == tools.style.ink(of: .highlighter))
        manager.undo()
        #expect(elements().count == 1 && elements()[0].shape?.fill == tools.style.ink(of: .ballPen))
        manager.undo()
        #expect(elements().isEmpty && saved().count == 4)
    }

    @Test func aFillLiesOverTheNoteItWasDrawnOnAndUnderWhatIsInIt() async throws {
        let note = PageElement(frame: CGRect(x: 60, y: 60, width: 300, height: 300), kind: .text(TextBody(string: "", note: .yellow)), z: 4)
        let inside = PageElement(frame: CGRect(x: 150, y: 140, width: 60, height: 40), kind: .shape(ShapeBody(form: .rectangle, width: 3)), z: 7)
        put(note, inside)
        fence(CGRect(x: 100, y: 100, width: 200, height: 120))
        try await take(.ballPen)
        #expect(fill(280, 200))
        let pile = PageElements.pile(elements())
        #expect(pile.count == 3 && pile.first?.id == note.id && pile.last?.id == inside.id && pile[1].shape?.outlined == false)
    }

    @Test func anOpenPlaceOrTheInkItselfIsNotFilled() async throws {
        fence(CGRect(x: 100, y: 100, width: 200, height: 120), open: true)
        try await take(.ballPen)
        #expect(!fill(200, 160) && !fill(200, 100) && elements().isEmpty && !manager.canUndo)
        try await take(.eraser)
        #expect(!fill(200, 160))
    }

    @Test func aFigureOnThePageIsFilledItself() async throws {
        put(PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 120), kind: .shape(ShapeBody(form: .ellipse, width: 3))))
        try await take(.pencil)
        #expect(fill(200, 160) && elements().count == 1 && elements()[0].shape?.fill == tools.style.ink(of: .pencil) && elements()[0].shape?.outlined == true)
    }

    @Test(arguments: [ToolKind.ballPen, .lasso, .shapes]) func aFigureShowsItsBoxAndItsPointsWhenAsked(_ tool: ToolKind) async throws {
        let figure = PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 120), kind: .shape(ShapeBody(form: .rectangle, width: 3)))
        put(figure)
        try await take(tool)
        things.choose(figure, on: page)
        #expect(!things.pointing)
        things.perform(.points)
        #expect(things.pointing && elements() == [figure])
        things.perform(.box)
        #expect(!things.pointing)
    }

    @Test(.enabled(if: isInTheApp)) func marksAlongWordsAreInkInOneStepAndTheNextGoOnAtOnce() async throws {
        write((CGPoint(x: 100, y: 600), CGPoint(x: 160, y: 600)))
        let page = try TextMarksTests.page()
        try await take(.highlighter)
        view.wordMarks.slide = { _ in (page, TextMarksTests.way) }
        #expect(!view.wordMarks.begin(at: CGPoint(x: 500, y: 700)) && !view.wordMarks.isOn)
        #expect(view.wordMarks.begin(at: CGPoint(x: 60, y: 110)) && view.wordMarks.goesOn)
        view.wordMarks.go(to: CGPoint(x: 80, y: 160))
        #expect(canvas.drawing.strokes.count == 1)
        view.wordMarks.finish()
        #expect(saved().map(\.ink.inkType) == [.pen, .marker, .marker] && canvas.drawingGestureRecognizer.isEnabled)
        manager.undo()
        #expect(saved().count == 1 && view.wordMarks.goesOn)
        try await take(.ballPen)
        #expect(!view.wordMarks.goesOn)
    }

    /// Another tool is taken before the pencil lifts: the marks are on the page all the same.
    @Test(.enabled(if: isInTheApp)) func marksAlongWordsOutliveTheToolThatMadeThem() async throws {
        let page = try TextMarksTests.page()
        try await take(.highlighter)
        view.wordMarks.slide = { _ in (page, TextMarksTests.way) }
        #expect(view.wordMarks.begin(at: CGPoint(x: 60, y: 110)))
        view.wordMarks.go(to: CGPoint(x: 80, y: 160))
        try await take(.eraser)
        view.wordMarks.finish()
        #expect(saved().map(\.ink.inkType) == [.marker, .marker])
    }

    /// A finger rests on a word of the file, goes along the line, and what it chose is marked as
    /// the highlighter is set, whatever tool is in the hand.
    @Test(.enabled(if: isInTheApp)) func wordsAFingerRestsOnAreCopiedOrMarkedInOneStep() async throws {
        write((CGPoint(x: 100, y: 600), CGPoint(x: 160, y: 600)))
        let page = try TextMarksTests.page()
        try await take(.ballPen)
        let words = view.words
        words.slide = { _ in (page, TextMarksTests.way) }
        #expect(!words.begin(at: CGPoint(x: 500, y: 700)))
        #expect(!words.isOn)
        #expect(words.begin(at: CGPoint(x: 60, y: 110)))
        #expect(words.string == "alpha")
        words.go(to: CGPoint(x: 110, y: 112))
        #expect(words.string == "alpha beta" && words.lines.count == 1)
        #expect(saved().count == 1)
        words.mark()
        #expect(!words.isOn && words.lines.isEmpty)
        #expect(saved().map(\.ink.inkType) == [.pen, .marker])
        manager.undo()
        #expect(saved().map(\.ink.inkType) == [.pen])
    }

    /// The words that are chosen are of the page they lie on: once another lies there, nothing is chosen on it.
    @Test(.enabled(if: isInTheApp), arguments: [false, true]) func chosenWordsGoWithTheirPage(_ onePage: Bool) async throws {
        let page = try TextMarksTests.page(), first = try #require(view.layout.ids.first)
        let next = try #require(store.addPage(to: notebook, after: first))
        view.onePage = onePage
        view.reload()
        view.words.slide = { _ in (page, TextMarksTests.way) }
        try #require(view.words.begin(at: CGPoint(x: 60, y: 110)))
        view.reload() // nothing moved
        #expect(view.words.isOn)
        if onePage { view.show(next) } else { store.movePages([next], in: notebook, toLiveIndex: 0) }
        view.reload()
        #expect(view.layout.ids.first == next && !view.words.isOn && view.words.lines.isEmpty)
    }
}
#endif
