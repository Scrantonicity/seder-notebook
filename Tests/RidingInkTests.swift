#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Ink that lies on a picture or on a note goes with it, and a highlight with its text, on the real canvas.
@MainActor
struct RidingInkTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let page: UUID
    let manager = UndoManager()
    let view: NotebookCanvasView
    let canvas: PKCanvasView
    let handle = CanvasHandle()

    var things: ElementLayer { view.things }

    init() throws {
        let made = store.create(title: "פיזיקה")
        (notebook, page) = (made.id, made.pages[0].id)
        let name = "riding-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        view.history = { [manager] _ in manager }
        view.handle = handle
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        canvas.drawingPolicy = .pencilOnly
    }

    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }

    /// One line on the thing, and one far under it.
    private func write() throws {
        let origin = try #require(view.layout.frame(of: page)?.origin)
        canvas.drawing = PKDrawing(strokes: [InkEraseTests.line(150, from: 120, to: 220, at: 1000), InkEraseTests.line(600, from: 120, to: 220, at: 2000)])
            .transformed(using: CGAffineTransform(translationX: origin.x, y: origin.y))
    }

    /// Where the lines lie on the page: the middle of each, whichever order they are in.
    private func lines(_ drawing: PKDrawing? = nil) throws -> [CGPoint] {
        let origin = drawing == nil ? try #require(view.layout.frame(of: page)?.origin) : .zero
        return (drawing ?? canvas.drawing).strokes.map { CGPoint(x: ($0.renderBounds.midX - origin.x).rounded(), y: ($0.renderBounds.midY - origin.y).rounded()) }
    }

    private func saved() throws -> [CGPoint] {
        view.flush()
        return try lines(store.drawing(notebook: notebook, page: page))
    }

    private func screen(_ place: CGPoint) -> CGPoint { things.onScreen(place, of: page) }

    private func drag(_ from: CGPoint, by: CGPoint, lifts: Bool = true) throws {
        let took = things.take(at: screen(from))
        try #require(took)
        for part in [0.3, 0.7, 1] { things.drag(to: screen(CGPoint(x: from.x + by.x * part, y: from.y + by.y * part))) }
        if lifts { things.drop() }
    }

    private func picture() throws -> PageElement {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20)).pngData {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
        let file = try store.addPicture(PictureFile(image), notebook: notebook)
        return PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 100), kind: .picture(PictureBody(file: file)))
    }

    /// How far the thing itself went: its place may be drawn to a line of the page.
    private func way(_ element: PageElement) throws -> CGPoint {
        let now = try #require(store.elements(notebook: notebook, page: page).first { $0.id == element.id }).frame
        return CGPoint(x: now.midX - element.frame.midX, y: now.midY - element.frame.midY)
    }

    @Test(arguments: [true, false]) func inkGoesWithWhatItLiesOn(note: Bool) async throws {
        var text = TextBody(string: "")
        text.note = .yellow
        let element = note ? PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 100), kind: .text(text)) : try picture()
        try write()
        let before = try lines()
        things.put([element], on: page)
        try await turn()
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170), lifts: false)
        #expect(canvas.drawing.strokes.count == 1)
        #expect(try saved() == before) // what is on disk while it is in the hand
        things.drop()
        let by = try way(element), after = try lines()
        #expect(by.x > 100 && by.y > 140)
        #expect(abs(after[0].x - before[0].x - by.x) <= 1 && abs(after[0].y - before[0].y - by.y) <= 1 && after[1] == before[1])
        #expect(try saved() == after)
        try await turn()
        manager.undo()
        #expect(try lines() == before && way(element) == .zero)
        manager.redo()
        #expect(try lines() == after && way(element) == by)
    }

    @Test func aMoveThatIsCalledOffLeavesTheInk() async throws {
        let element = try picture()
        try write()
        let before = try lines()
        things.put([element], on: page)
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 100, y: 100), lifts: false)
        things.drop(keeps: false)
        #expect(try lines().sorted { $0.y < $1.y } == before && things.riding == nil)
        // And when the screen lets go of all that is held.
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 100, y: 100), lifts: false)
        things.letGo()
        #expect(try lines().count == 2 && saved() == before)
    }

    @Test func aPictureThatWasSentBackMovesAlone() async throws {
        let element = try picture()
        try write()
        let before = try lines()
        things.put([element], on: page)
        try await turn()
        #expect(handle.objects.sinks && !handle.objects.rises)
        handle.objects.perform(.backwards)
        #expect(!handle.objects.sinks && handle.objects.rises)
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170))
        #expect(try lines() == before && way(element).x > 100)
        handle.objects.perform(.forwards)
        #expect(handle.objects.chosen?.carriesInk == true)
    }

    /// Two rows of two, with a line of ink in the first cell and in the last one. The caret is in the first.
    private func writtenTable() async throws -> PageElement {
        handle.objects.insert(.table(rows: 2, columns: 2, header: false))
        try await turn()
        things.flush()
        let element = try #require(store.elements(notebook: notebook, page: page).first), layout = TableLayout(try #require(element.text?.table))
        let origin = try #require(view.layout.frame(of: page)?.origin)
        let strokes = [TableBody.Place(row: 0, column: 0), .init(row: 1, column: 1)].enumerated().map { at, place in
            let cell = layout.frame(of: place).offsetBy(dx: element.frame.minX, dy: element.frame.minY)
            return InkEraseTests.line(cell.midY, from: cell.midX - 15, to: cell.midX + 15, at: Double(1000 * (at + 1)))
        }
        canvas.drawing = PKDrawing(strokes: strokes).transformed(using: CGAffineTransform(translationX: origin.x, y: origin.y))
        return element
    }

    @Test func inkInATableGoesWithIt() async throws {
        let table = TableBody(rows: 2, columns: 2, width: 200, header: false)
        let element = PageElement(frame: CGRect(origin: CGPoint(x: 100, y: 100), size: TableLayout(table).size), kind: .text(TextBody(.table(table))))
        try write()
        let before = try lines()
        things.put([element], on: page)
        try await turn()
        // Held inside a cell: on a line between two it is the line that moves.
        try drag(CGPoint(x: 150, y: 118), by: CGPoint(x: 130, y: 170))
        let by = try way(element), after = try lines()
        #expect(by.y > 100)
        #expect(abs(after[0].x - before[0].x - by.x) <= 1 && abs(after[0].y - before[0].y - by.y) <= 1)
        #expect(after[1] == before[1])
        manager.undo()
        #expect(try lines() == before && way(element) == .zero)
    }

    /// Two fingers have the table when its move is called off: the ink is where it was written, and there is nothing to take back.
    @Test func inkInATableStaysWhenAMoveOfTwoFingersIsCalledOff() async throws {
        let table = TableBody(rows: 2, columns: 2, width: 200, header: false)
        let element = PageElement(frame: CGRect(origin: CGPoint(x: 100, y: 100), size: TableLayout(table).size), kind: .text(TextBody(.table(table))))
        try write()
        let before = try lines()
        things.put([element], on: page)
        try await turn()
        manager.removeAllActions()
        try drag(CGPoint(x: 150, y: 118), by: CGPoint(x: 0, y: 20), lifts: false)
        let pair = (screen(CGPoint(x: 150, y: 138)), screen(CGPoint(x: 220, y: 138)))
        things.drag(to: pair.0, pair: pair)
        things.drop(keeps: false)
        #expect(try lines() == before && saved() == before && way(element) == .zero)
        #expect(!manager.canUndo)
    }

    @Test func inkInACellGoesWithItsRow() async throws {
        let element = try await writtenTable(), high = element.frame.height / 2
        let before = try lines().sorted { $0.x < $1.x }
        things.moveTyped(true, to: 1)
        try await turn()
        #expect(handle.objects.cell?.place == .init(row: 1, column: 0))
        things.letGo()
        let after = try lines().sorted { $0.x < $1.x }
        try #require(after.count == 2)
        // The rows changed places: the ink of the last cell went up, and that of the first one down.
        #expect(abs(after[0].y - before[0].y + high) <= 1 && after[0].x == before[0].x)
        #expect(abs(after[1].y - before[1].y - high) <= 1 && after[1].x == before[1].x)
        #expect(try saved().sorted { $0.x < $1.x } == after)
        manager.undo()
        #expect(try lines().sorted { $0.x < $1.x } == before)
    }

    // MARK: A plain text box

    /// A marker's line and the pen's on a text box, and a marker's far under it, which was there first.
    private func highlighted() async throws -> PageElement {
        let origin = try #require(view.layout.frame(of: page)?.origin)
        canvas.drawing = PKDrawing(strokes: [InkEraseTests.line(600, from: 120, to: 220, width: 13, ink: InkEraseTests.marker, at: 1000),
                                             InkEraseTests.line(150, from: 120, to: 220, width: 13, ink: InkEraseTests.marker, at: 2000),
                                             InkEraseTests.line(120, from: 120, to: 220, at: 3000)])
            .transformed(using: CGAffineTransform(translationX: origin.x, y: origin.y))
        let element = PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 100), kind: .text(TextBody(string: "ממוצע")))
        things.put([element], on: page)
        try await turn()
        return element
    }

    private func isNear(_ a: CGPoint, _ b: CGPoint, _ slack: CGFloat = 1) -> Bool { abs(a.x - b.x) <= slack && abs(a.y - b.y) <= slack }

    @Test func aHighlightGoesWithItsTextAndHandwritingStays() async throws {
        let element = try await highlighted(), before = try lines()
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170), lifts: false)
        #expect(canvas.drawing.strokes.count == 2)
        #expect(try saved() == before) // what is on disk while it is in the hand
        things.drop()
        let by = try way(element), after = try lines()
        #expect(by.x > 100 && by.y > 140)
        try #require(after.count == 3)
        #expect(after[0] == before[0] && after[2] == before[2])
        #expect(isNear(after[1], CGPoint(x: before[1].x + by.x, y: before[1].y + by.y)))
        #expect(try saved() == after)
        try await turn()
        manager.undo()
        #expect(try lines() == before && way(element) == .zero)
        manager.redo()
        #expect(try lines() == after && way(element) == by)
    }

    @Test func aHighlightIsBackWhenTheMoveIsGivenUp() async throws {
        let element = try await highlighted(), before = try lines()
        for lets in [false, true] {
            try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170), lifts: false)
            #expect(canvas.drawing.strokes.count == 2)
            if lets { things.letGo() } else { things.drop(keeps: false) }
            #expect(try things.riding == nil && lines() == before && saved() == before && way(element) == .zero)
        }
    }

    @Test func aHighlightTurnsWithItsTextAndStaysWhenTheBoxIsMadeWider() async throws {
        let element = try await highlighted(), before = try lines()
        try drag(CGPoint(x: 300, y: 150), by: CGPoint(x: 60, y: 0))
        #expect(try lines() == before)
        #expect(store.elements(notebook: notebook, page: page)[0].frame.width > 240)
        manager.undo()
        try await turn()
        // The handle under the box, a quarter of a turn around its middle, (200, 150).
        let stem = 50 + Thing.turnStem / things.zoom
        try drag(CGPoint(x: 200, y: 150 + stem), by: CGPoint(x: -stem, y: -stem))
        let after = try lines()
        try #require(after.count == 3)
        #expect(store.elements(notebook: notebook, page: page)[0].angle == 90)
        #expect(isNear(after[1], CGPoint(x: 200, y: 120), 3) && after[0] == before[0] && after[2] == before[2])
        manager.undo()
        #expect(try lines() == before && way(element) == .zero)
    }

    /// A step is taken back while the thing and its ink are in the hand. It finds all of the ink on the page.
    @Test(arguments: [true, false]) func aStepBackInTheMiddleOfAMoveLosesNoInk(note: Bool) async throws {
        var element = try await highlighted()
        if note, var text = element.text {
            text.note = .yellow
            element.kind = .text(text)
            things.set([element], on: page)
            things.choose(element, on: page)
        }
        let before = try lines(), other = InkEraseTests.line(700, from: 120, to: 220, at: 4000)
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + [other])
        let all = try lines()
        manager.removeAllActions()
        canvas.change(InkChange.recut([0: []], of: canvas.drawing.strokes), undoManager: manager) // the first one is erased
        #expect(try lines().count == before.count)
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170), lifts: false)
        #expect(things.riding != nil)
        manager.undo()
        things.drop()
        #expect(try lines() == all && saved() == all && way(element) == .zero && things.riding == nil)
        manager.redo()
        #expect(try lines() == Array(all.dropFirst()) && !manager.canRedo)
    }

    /// A step is taken back, or done `again`, while any kind of thing is in the hand with its ink: it finds all of the ink on the page.
    @Test(arguments: ["words", "note", "picture", "table"], [false, true]) func aStepInTheMiddleOfAMoveLosesNoInk(_ kind: String, again: Bool) async throws {
        let element: PageElement, from = kind == "table" ? CGPoint(x: 150, y: 118) : CGPoint(x: 200, y: 180)
        switch kind {
        case "words": element = try await highlighted()
        case "picture": element = try picture()
        case "table":
            let table = TableBody(rows: 2, columns: 2, width: 200, header: false)
            element = PageElement(frame: CGRect(origin: CGPoint(x: 100, y: 100), size: TableLayout(table).size), kind: .text(TextBody(.table(table))))
        default:
            var text = TextBody(string: "")
            text.note = .yellow
            element = PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 100), kind: .text(text))
        }
        if kind != "words" {
            try write()
            things.put([element], on: page)
            try await turn()
        }
        let all = try lines(), far = try #require(all.firstIndex { $0.y > 500 })
        let less = all.indices.filter { $0 != far }.map { all[$0] }
        manager.removeAllActions()
        canvas.change(InkChange.recut([far: []], of: canvas.drawing.strokes), undoManager: manager) // the one far under it is erased
        if again { manager.undo() }
        #expect(try lines() == (again ? all : less))
        try drag(from, by: CGPoint(x: 130, y: 170), lifts: false)
        try #require(things.riding != nil)
        if again { manager.redo() } else { manager.undo() }
        #expect(try saved() == (again ? less : all))
        things.drop()
        #expect(try lines() == (again ? less : all) && saved() == (again ? less : all))
        #expect(try way(element) == .zero && things.riding == nil)
        if again { manager.undo() } else { manager.redo() }
        #expect(try lines() == (again ? all : less) && saved() == (again ? all : less))
        #expect(again ? !manager.canUndo : !manager.canRedo)
    }

    // MARK: The pencil comes down while the ink is in the hand

    /// The ink is back only a moment after the pencil lifts. A step that is taken back before then finds all of it.
    @Test(arguments: [false, true]) func aStepBackRightAfterThePencilCameLosesNoInk(lifted: Bool) async throws {
        let element = try await highlighted(), all = try lines()
        manager.removeAllActions()
        canvas.change(InkChange.recut([0: []], of: canvas.drawing.strokes), undoManager: manager) // the first one is erased
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170), lifts: false)
        view.canvasViewDidBeginUsingTool(canvas)
        if lifted { view.canvasViewDidEndUsingTool(canvas) }
        #expect(things.riding != nil && canvas.drawing.strokes.count == 1)
        manager.undo()
        #expect(try saved() == all)
        if !lifted { view.canvasViewDidEndUsingTool(canvas) }
        try await Task.sleep(for: .milliseconds(400))
        #expect(try lines() == all && saved() == all && way(element) == .zero && things.riding == nil)
        manager.redo()
        #expect(try lines() == Array(all.dropFirst()))
    }

    /// A line went meanwhile, by the canvas' own eraser or by a step back, and another was written: the one is gone, and the other is there.
    @Test(arguments: [false, true]) func whatWentAndWhatCameWhileTheInkWasInTheHandIsSo(erased: Bool) async throws {
        _ = try await highlighted()
        let all = try lines(), origin = try #require(view.layout.frame(of: page)?.origin)
        let more = PKDrawing(strokes: [700, 750].map { InkEraseTests.line($0, from: 120, to: 220, at: Double($0) * 10) })
            .transformed(using: CGAffineTransform(translationX: origin.x, y: origin.y)).strokes
        manager.removeAllActions()
        canvas.change(InkChange(put: [(all.count, more[0])]), undoManager: manager)
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170), lifts: false)
        view.canvasViewDidBeginUsingTool(canvas)
        #expect(things.riding != nil && canvas.drawing.strokes.count == all.count)
        if erased { canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes.dropLast()) } else { manager.undo() }
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + [more[1]])
        #expect(try saved().count == all.count + 1)
        view.canvasViewDidEndUsingTool(canvas)
        try await Task.sleep(for: .milliseconds(400))
        let now = try lines()
        #expect(now.count == all.count + 1 && Array(now.prefix(all.count)) == all && now.last.map { abs($0.y - 750) <= 1 } == true)
        #expect(try saved() == now)
    }

    /// The eraser comes down on a marker's line right after the pencil lifted: it knows of all the ink while it is down.
    @Test func anEraserRightAfterThePencilLosesNoInk() async throws {
        let element = try await highlighted(), before = try lines()
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170), lifts: false)
        view.canvasViewDidBeginUsingTool(canvas)
        view.canvasViewDidEndUsingTool(canvas)
        #expect(things.riding != nil)
        view.eraser.go(on: [.zero])
        #expect(try saved() == before)
        try await Task.sleep(for: .milliseconds(400))
        view.eraser.stop()
        #expect(try lines() == before && saved() == before && way(element) == .zero && things.riding == nil)
    }

    /// The eraser of markers alone is in the middle of a pass when a finger starts to move a text with a highlight on it: the
    /// text waits until all the ink is on the canvas, and then its highlight goes with it. Whichever of the two lifts first.
    @Test(arguments: [false, true]) func aThingThatIsMovedUnderAnEraserHasItsInkOnce(eraserLiftsFirst: Bool) async throws {
        let element = try await highlighted(), before = try lines(), tools = ToolState(defaults: try #require(UserDefaults(suiteName: "riding-\(UUID().uuidString)")))
        tools.tap(.eraser)
        tools.style.onlyMarker = true
        manager.removeAllActions()
        view.eraser.tools = tools
        for y in [580.0, 600, 620] { view.eraser.go(on: [canvas.convert(screen(CGPoint(x: 170, y: y)), from: things)]) }
        #expect(canvas.drawing.strokes.count == 2) // the marker's line far under it is under the eraser
        try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170), lifts: false)
        #expect(try saved() == before)
        if eraserLiftsFirst {
            view.eraser.end()
            things.drag(to: screen(CGPoint(x: 330, y: 350)))
            things.drop()
        } else {
            things.drop()
            view.eraser.end()
            #expect(try way(element) == .zero && lines() == Array(before.dropFirst()))
            try drag(CGPoint(x: 200, y: 180), by: CGPoint(x: 130, y: 170))
        }
        let by = try way(element), after = try lines()
        #expect(by.x > 100 && by.y > 140)
        try #require(after.count == 2)
        #expect(isNear(after[0], CGPoint(x: before[1].x + by.x, y: before[1].y + by.y)) && after[1] == before[2])
        #expect(try saved() == after)
        try await turn()
        manager.undo()
        #expect(try lines() == Array(before.dropFirst()) && way(element) == .zero)
        manager.undo()
        #expect(try lines() == before && saved() == before)
    }

    @Test func onlyWhatLiesOnItIsTaken() {
        let turned = PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 40), kind: .picture(PictureBody(file: "a.png")), angle: 90)
        let strokes = [InkEraseTests.line(120, from: 110, to: 160), // beside it, now that it stands
                       InkEraseTests.line(60, from: 185, to: 215), // on its upper end
                       InkEraseTests.line(120, from: 50, to: 400)] // across it
        #expect(turned.carried(of: strokes, page: .zero) == [1])
    }
}
#endif
