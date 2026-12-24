#if canImport(UIKit)
import PencilKit
import SwiftUI
import Testing
import UIKit
@testable import SederNotebook

/// Figures, lines, tape and the laser under a hand on the real canvas: what a drag makes, what a
/// tap does, what the eraser takes, and that one undo takes each back.
@MainActor
struct PageDrawingTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let page: UUID
    let tools: ToolState
    let manager = UndoManager()
    let view: NotebookCanvasView
    let canvas: PKCanvasView
    let handle = CanvasHandle()

    var things: ElementLayer { view.things }
    var drawing: PageDrawing { view.drawing }

    init() throws {
        let made = store.create(title: "סטטיסטיקה א")
        (notebook, page) = (made.id, made.pages[0].id)
        store.addPage(to: made.id)
        let name = "drawing-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        tools = ToolState(defaults: defaults, notebook: notebook)
        view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        view.history = { [manager] _ in manager }
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
    }

    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }

    private func onPage(_ other: UUID? = nil) -> [PageElement] { store.elements(notebook: notebook, page: other ?? page) }

    /// A place of the page, in the canvas's content.
    private func content(_ point: CGPoint) -> CGPoint { canvas.convert(things.onScreen(point, of: page), from: things) }

    private func drag(_ places: CGPoint..., lifts: Bool = true) {
        drawing.start([content(places[0])])
        for place in places.dropFirst() { drawing.go(on: [content(place)]) }
        if lifts { drawing.end(at: [content(places[places.count - 1])]) }
    }

    private func tap(_ x: CGFloat, _ y: CGFloat) { drawing.tap(at: content(CGPoint(x: x, y: y))) }

    private func take(_ kind: ToolKind, _ change: (inout ToolStyle) -> Void = { _ in }) async throws {
        tools.tap(kind)
        var style = tools.style
        change(&style)
        tools.style = style
        try await turn()
    }

    private func about(_ a: CGRect, _ b: CGRect, _ far: CGFloat = 1.5) -> Bool {
        abs(a.minX - b.minX) < far && abs(a.minY - b.minY) < far && abs(a.maxX - b.maxX) < far && abs(a.maxY - b.maxY) < far
    }

    // MARK: Figures

    @Test(arguments: Figure.allCases)
    func aDragMakesTheFigureInOneStep(_ figure: Figure) async throws {
        try await take(.shapes) { ($0.figure, $0.sides) = (figure, 5) }
        drag(CGPoint(x: 100, y: 200), CGPoint(x: 180, y: 260), CGPoint(x: 340, y: 320))
        let element = try #require(onPage().first)
        let shape = try #require(element.shape)
        #expect(onPage().count == 1 && shape.form == figure.form && shape.width == 3)
        if figure.isLine {
            let ends = shape.ends(in: element.frame)
            #expect(hypot(ends.start.x - 100, ends.start.y - 200) < 1.5 && hypot(ends.end.x - 340, ends.end.y - 320) < 1.5)
            #expect(shape.end.head == (figure == .line ? .none : .arrow))
            #expect(shape.route == (figure == .connector ? .elbow : .straight))
        } else {
            #expect(about(element.frame, CGRect(x: 100, y: 200, width: 240, height: 120)))
            #expect(shape.form != .polygon || shape.sides == 5)
        }
        // It is in hand to be sized at once, and no ink was made.
        #expect(things.chosen?.element.id == element.id && canvas.drawing.strokes.isEmpty)
        try await turn()
        manager.undo()
        #expect(onPage().isEmpty && !manager.canUndo)
        manager.redo()
        #expect(onPage() == [element])
        // A new canvas on the same folder has it: it was written, not only shown.
        #expect(NotebookStore(directory: store.directory).elements(notebook: notebook, page: page) == [element])
    }

    @Test func aTapPutsAFigureOfItsOwnSizeAndOnOneThatIsThereTakesIt() async throws {
        try await take(.shapes) { $0.figure = .ellipse }
        tap(300, 300)
        let element = try #require(onPage().first)
        #expect(about(element.frame, CGRect(x: 240, y: 240, width: 120, height: 120)))
        // The page beside it lets go; the next tap is on its line and takes it.
        tap(500, 500)
        #expect(things.chosen == nil && onPage().count == 1)
        tap(241, 300)
        #expect(things.chosen?.element.id == element.id && onPage().count == 1)
        // By the corner of the page it is wholly on it.
        things.letGo()
        tap(4, 900)
        #expect(onPage().count == 2 && onPage()[1].frame.minX >= 0)
    }

    @Test func nearlyLevelIsLevelAndNearlySquareIsSquare() async throws {
        try await take(.shapes) { $0.figure = .line }
        drag(CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 212))
        let line = try #require(onPage().first), ends = try #require(line.shape).ends(in: line.frame)
        #expect(abs(ends.end.y - ends.start.y) < 0.5)
        things.letGo()
        try await take(.shapes) { $0.figure = .rectangle }
        drag(CGPoint(x: 400, y: 600), CGPoint(x: 300, y: 497))
        let box = try #require(onPage().last)
        #expect(abs(box.frame.width - box.frame.height) < 0.01 && abs(box.frame.maxX - 400) < 1.5 && abs(box.frame.maxY - 600) < 1.5)
    }

    @Test func theFigureJustDrawnTakesTheToolsChoicesInOneStep() async throws {
        try await take(.shapes) { $0.figure = .rectangle }
        drag(CGPoint(x: 100, y: 200), CGPoint(x: 340, y: 320))
        try await turn()
        for width in [4, 5, 6] as [CGFloat] {
            tools.setWidth(width)
            try await turn()
        }
        #expect(onPage()[0].shape?.width == 6)
        manager.undo()
        #expect(onPage()[0].shape?.width == 3)
        // Another figure, a colour inside, no outline.
        try await take(.shapes) { ($0.figure, $0.fill, $0.outlined) = (.star, [1, 0, 0, 0.3], false) }
        #expect(onPage().count == 1)
        // Let go of, it stays as it is.
        things.letGo()
        let kept = onPage()
        tools.setWidth(12)
        try await turn()
        #expect(onPage() == kept)
        // Asked to change its look, the tool takes the figure's and the figure the tool's.
        things.choose(kept[0], on: page)
        things.perform(.style)
        try await turn()
        #expect(tools.tool == .shapes && onPage() == kept)
        tools.setWidth(9)
        try await turn()
        #expect(onPage()[0].shape?.width == 9)
    }

    // MARK: Lines that hold on

    /// Another look, or another figure, is not another text.
    @Test func whatIsWrittenStaysWhenTheFigureIsChanged() throws {
        var box = PageElement(frame: CGRect(x: 80, y: 300, width: 120, height: 40), kind: .shape(ShapeBody(form: .rectangle)))
        box.letters = TextBody(string: "ביקוש")
        var style = ToolStyle()
        (style.figure, style.fill) = (.diamond, [1, 0, 0, 0.3])
        let new = try #require(PageDrawing.restyled(box, style))
        let lines = try #require(new.laidLetters())
        #expect(new.shape?.form == .diamond && new.letters == box.letters && new.room.height >= lines.layout.height - 0.01)
    }

    @Test func aTapOnASideAddsACopyJoinedToIt() async throws {
        let box = PageElement(frame: CGRect(x: 80, y: 300, width: 120, height: 80), kind: .shape(ShapeBody(form: .diamond, fill: [1, 0, 0, 1])))
        store.save([box], notebook: notebook, page: page)
        view.reload()
        try await take(.shapes) { $0.figure = .connector }
        tap(201, 341)
        let all = onPage()
        try #require(all.count == 3)
        let line = try #require(all[1].shape), copy = all[2]
        #expect(copy.shape == box.shape && copy.frame.size == box.frame.size && copy.frame.minY == box.frame.minY && copy.frame.minX > box.frame.maxX)
        #expect(line.start.hold?.id == box.id && line.start.hold?.side == .right && line.end.hold?.id == copy.id && line.end.hold?.side == .left)
        #expect(things.chosen?.element.id == copy.id)
        // One step to take back, and no copy where the page ends.
        try await turn()
        manager.undo()
        #expect(onPage() == [box])
        #expect(PageElements.joined(box, by: PageElements.hold(.left, of: box), line: line, page: CGSize(width: 794, height: 1123)).isEmpty)
    }

    @Test func aConnectorHoldsWhatItIsDrawnBetweenAndGoesWithIt() async throws {
        let boxes = [CGRect(x: 80, y: 100, width: 120, height: 80), CGRect(x: 400, y: 400, width: 120, height: 80)]
            .enumerated().map { PageElement(frame: $1, kind: .shape(ShapeBody(form: .rectangle)), z: $0) }
        store.save(boxes, notebook: notebook, page: page)
        view.reload()
        try await take(.shapes) { $0.figure = .connector }
        drag(CGPoint(x: 195, y: 142), CGPoint(x: 300, y: 300), CGPoint(x: 406, y: 438))
        let line = try #require(onPage().last?.shape)
        #expect(line.start.hold?.id == boxes[0].id && line.start.hold?.side == .right && line.end.hold?.id == boxes[1].id && line.end.hold?.side == .left)

        // The second box is moved by a finger: the line goes along, and one undo takes both back.
        things.choose(boxes[1], on: page)
        let before = onPage()
        try await turn()
        #expect(things.take(at: things.onScreen(CGPoint(x: 460, y: 440), of: page)))
        things.drag(to: things.onScreen(CGPoint(x: 500, y: 640), of: page))
        things.drag(to: things.onScreen(CGPoint(x: 500, y: 641), of: page))
        things.drop()
        let box = try #require(onPage().first { $0.id == boxes[1].id }), moved = try #require(onPage().last)
        #expect(abs(box.frame.minY - 601) < 2)
        let end = try #require(moved.shape).ends(in: moved.frame).end
        #expect(hypot(end.x - box.frame.minX, end.y - box.frame.midY) < 0.5)
        try await turn()
        manager.undo()
        #expect(onPage() == before)
    }

    // MARK: Tape

    @Test func aStripCoversAndATapOpensItWithoutAStepToTakeBack() async throws {
        try await take(.tape) { $0.pattern = .dots }
        #expect(things.tapesCover == nil)
        drag(CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 310), CGPoint(x: 400, y: 296))
        let strip = try #require(onPage().first)
        #expect(strip.tape?.pattern == .dots && strip.tape?.width == 24 && things.chosen == nil && things.tapesCover == true)
        try await turn()
        tap(200, 308)
        #expect(onPage()[0].tape?.open == true && things.tapesCover == false && onPage().count == 1)
        // One undo takes the strip itself; put back, it is as open as it was.
        manager.undo()
        #expect(onPage().isEmpty && !manager.canUndo)
        manager.redo()
        #expect(onPage()[0].id == strip.id)
        things.setAllTapes(open: false)
        #expect(things.tapesCover == true)
        things.setAllTapes(open: true)
        #expect(things.tapesCover == false && NotebookStore(directory: store.directory).elements(notebook: notebook, page: page)[0].tape?.open == true)
    }

    @Test func aStraightStripIsStraightAndNoneLeavesThePage() async throws {
        try await take(.tape) { $0.alwaysStraight = true }
        drag(CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 360), CGPoint(x: 400, y: 303))
        #expect(onPage()[0].tape?.points.count == 2)
        try await take(.tape) { $0.alwaysStraight = false }
        drag(CGPoint(x: 60, y: 500), CGPoint(x: -40, y: 520))
        let strip = try #require(onPage().last)
        #expect(try #require(strip.tape).track(in: strip.frame).allSatisfy { $0.x >= -0.01 })
    }

    // MARK: The eraser

    @Test func theEraserTakesAFigureByItsLineAndAStripWholeInOneStep() async throws {
        let box = PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 200), kind: .shape(ShapeBody(form: .rectangle)))
        var locked = PageElement(frame: CGRect(x: 100, y: 340, width: 200, height: 40), kind: .shape(ShapeBody(form: .rectangle)), z: 1)
        locked.locked = true
        let strip = try #require(TapeBody.laid(along: [CGPoint(x: 100, y: 450), CGPoint(x: 400, y: 450)], width: 24, colour: [1, 1, 0, 1], pattern: .plain))
        let text = PageElement(frame: CGRect(x: 100, y: 500, width: 200, height: 30), kind: .text(TextBody(string: "ממוצע")), z: 3)
        store.save([box, locked, strip, text], notebook: notebook, page: page)
        view.reload()
        func over(_ x: CGFloat, _ y: CGFloat) { things.erase(at: things.onScreen(CGPoint(x: x, y: y), of: page)) }
        // Through its empty middle nothing goes.
        over(200, 200)
        things.eraserLifted()
        #expect(onPage().count == 4 && !manager.canUndo)
        over(101, 200)
        over(200, 341)
        over(250, 455)
        over(150, 510)
        #expect(onPage().count == 4) // until it lifts
        things.eraserLifted()
        #expect(onPage().map(\.id) == [locked.id, text.id])
        try await turn()
        manager.undo()
        #expect(Set(onPage().map(\.id)) == [box.id, locked.id, strip.id, text.id] && !manager.canUndo)
    }

    // MARK: What the hand does in the middle

    /// The laser is taken while a figure is drawn: what was seen of the figure goes.
    @Test func aFigureLeftForTheLaserLeavesNothing() async throws {
        try await take(.shapes)
        drag(CGPoint(x: 100, y: 200), CGPoint(x: 340, y: 320), lifts: false)
        #expect(drawing.subviews.count == 1)
        try await take(.laser)
        #expect(drawing.subviews.isEmpty)
        drawing.go(on: [content(CGPoint(x: 360, y: 340))])
        drawing.end(at: [content(CGPoint(x: 360, y: 340))])
        #expect(drawing.subviews.isEmpty && onPage().isEmpty)
    }

    /// The page goes from under the hand, thrown out from the strip or in another window. What was
    /// drawn stays with it, and is not seen over the page that came in its place.
    @Test(arguments: [ToolKind.shapes, .tape]) func whatIsDrawnGoesWithItsPage(_ tool: ToolKind) async throws {
        try await take(tool)
        drag(CGPoint(x: 100, y: 200), CGPoint(x: 340, y: 320), lifts: false)
        #expect(drawing.subviews.count == 1)
        store.trashPages([page], in: notebook)
        view.reload()
        #expect(drawing.subviews.isEmpty)
        drawing.go(on: [content(CGPoint(x: 360, y: 340))])
        #expect(drawing.subviews.isEmpty)
        drawing.end(at: [content(CGPoint(x: 360, y: 340))])
        #expect(drawing.subviews.isEmpty && onPage().count == 1)
        #expect(store.notebook(notebook)?.livePages.allSatisfy { onPage($0.id).isEmpty } == true)
    }

    /// So does the line along a known length, and with it the question of how long it is.
    @Test func theKnownLengthGoesWithItsPage() async throws {
        tools.measure(.scale)
        try await turn()
        drag(CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200))
        #expect(handle.measures.known != nil && drawing.subviews.count == 1)
        store.trashPages([page], in: notebook)
        view.reload()
        #expect(handle.measures.known == nil && drawing.subviews.isEmpty)
    }

    // MARK: The laser and the hand

    @Test func theLaserLeavesNothing() async throws {
        // The dot first: a trail is still in sight when the next one is drawn.
        for dot in [true, false] {
            try await take(.laser) { $0.dot = dot }
            drag(CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 360), lifts: false)
            #expect(drawing.isLit)
            drawing.end(at: [content(CGPoint(x: 220, y: 380))])
            #expect(drawing.isLit == !dot) // a trail stays for a moment
        }
        try await take(.laser) { $0.dot = false }
        drag(CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 360))
        #expect(drawing.isLit)
        try await take(.ballPen)
        #expect(!drawing.isLit && onPage().isEmpty && canvas.drawing.strokes.isEmpty && !manager.canUndo)
    }

    @Test func withTheHandEveryTouchScrollsAndThePenIsBackAfterIt() async throws {
        let (policy, fingers) = (canvas.drawingPolicy, canvas.panGestureRecognizer.allowedTouchTypes)
        try await take(.hand)
        #expect(!canvas.drawingGestureRecognizer.isEnabled)
        #expect(canvas.panGestureRecognizer.allowedTouchTypes.contains(NSNumber(value: UITouch.TouchType.pencil.rawValue)))
        try await take(.shapes)
        #expect(!canvas.drawingGestureRecognizer.isEnabled)
        try await take(.ballPen)
        #expect(canvas.drawingGestureRecognizer.isEnabled && canvas.drawingPolicy == policy && canvas.panGestureRecognizer.allowedTouchTypes == fingers)
    }
}

/// Figures, lines and tape as they are drawn, on light paper and on dark, in the small picture
/// and in the file that goes out. With `SEDER_LOOKS` set they are left as pictures.
@MainActor
struct PageDrawingLooksTests {
    private func elements() throws -> [PageElement] {
        var all: [PageElement] = []
        let red: [CGFloat] = [0.84, 0.15, 0.16, 1]
        let forms: [(ShapeBody.Form, Int)] = [(.rectangle, 6), (.ellipse, 6), (.triangle, 6), (.star, 6), (.diamond, 6), (.polygon, 5), (.polygon, 6), (.polygon, 7), (.polygon, 8)]
        for (i, (form, sides)) in forms.enumerated() {
            var body = ShapeBody(form: form, sides: sides, colour: i % 2 == 0 ? TextBody.black : red, width: CGFloat(2 + i % 3))
            body.line = LineStyle.allCases[i % 3]
            if i % 3 == 1 { body.fill = [0.05, 0.33, 0.8, 0.3] }
            all.append(PageElement(frame: CGRect(x: 40 + 150 * CGFloat(i % 5), y: 40 + 130 * CGFloat(i / 5), width: 110, height: 90), kind: .shape(body), z: i, angle: i == 6 ? 20 : 0))
        }
        for (i, head) in ShapeBody.Head.allCases.enumerated() {
            var body = ShapeBody(form: .line, colour: red, width: 3)
            (body.start.head, body.end.head) = (.none, head)
            let laid = body.laid(from: CGPoint(x: 60, y: 330 + 30 * CGFloat(i)), to: CGPoint(x: 230, y: 330 + 30 * CGFloat(i)))
            all.append(PageElement(frame: laid.frame, kind: .shape(laid.body), z: 20 + i))
        }
        for (i, route) in ShapeBody.Route.allCases.enumerated() {
            var body = ShapeBody(form: .line, width: 2)
            (body.route, body.end.head) = (route, .arrow)
            (body.start.hold, body.end.hold) = (PageElements.hold(.bottom, of: all[2 + i]), PageElements.hold(.top, of: all[6 + i]))
            all.append(PageElement(frame: CGRect(x: 0, y: 0, width: 10, height: 10), kind: .shape(body), z: 30 + i))
        }
        for (i, pattern) in TapeBody.Pattern.allCases.enumerated() {
            let (x, y) = (300 + 230 * CGFloat(i % 2), 330 + 44 * CGFloat(i / 2))
            var strip = try #require(TapeBody.laid(along: [CGPoint(x: x, y: y), CGPoint(x: x + 200, y: y + 6)], width: 30, colour: ToolKind.tapeColours[i % 4], pattern: pattern))
            strip.z = 40 + i
            all.append(strip)
        }
        let open = try #require(TapeBody.laid(along: (0...40).map { CGPoint(x: 60 + CGFloat($0) * 5, y: 600 + 30 * sin(CGFloat($0) / 6)) }, width: 26, colour: ToolKind.tapeColours[1], pattern: .grid))
        all += PageElements.opened([open], true)
        return PageElements.followed(all)
    }

    @Test(arguments: [PaperColor.white, .dark])
    func theWholePage(_ paper: PaperColor) throws {
        let page = Page(id: UUID(), paper: .grid, paperColor: paper)
        let ink = PKDrawing(strokes: (0..<6).flatMap { testInk(at: CGPoint(x: 60 + 40 * CGFloat($0), y: 340), to: CGPoint(x: 90 + 100 * CGFloat($0), y: 520)).strokes })
        let things = try elements()
        leave(PageImage.image(page, ink: ink, source: nil, elements: things, media: nil, width: 768, scale: 2), as: "shapes-\(paper.rawValue)")
        // A strip covers the ink under it, and shows it once it is open.
        func dark(_ elements: [PageElement]) throws -> Int {
            try Pixels(PageImage.image(Page(id: UUID(), paper: .blank, paperColor: .white), ink: testInk(at: CGPoint(x: 100, y: 200), to: CGPoint(x: 300, y: 200)),
                                       source: nil, elements: elements, media: nil, width: 768, scale: 1)).marks(in: CGRect(x: 120, y: 194, width: 160, height: 12))
        }
        let strip = try #require(TapeBody.laid(along: [CGPoint(x: 90, y: 200), CGPoint(x: 310, y: 200)], width: 30, colour: [1, 1, 1, 1], pattern: .plain))
        let bare = try dark([]), covered = try dark([strip]), opened = try dark(PageElements.opened([strip], true))
        #expect(bare > 100 && covered == 0 && opened == bare)
    }
}
#endif
