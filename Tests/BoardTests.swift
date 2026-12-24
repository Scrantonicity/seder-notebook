import Foundation
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import PDFKit
import UIKit
#endif

/// A board: one page without an edge, kept in the same files as every other page.
@MainActor
struct BoardTests {
    let dir = tempDirectory()

    private func made(_ store: NotebookStore) throws -> (id: UUID, page: UUID) {
        let board = store.createBoard(title: "מפת מושגים")
        return (board.id, try #require(board.pages.first?.id))
    }

    private func again() -> NotebookStore { NotebookStore(directory: dir) }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

    /// Ink and a figure to the left of the place the board began at, and above it.
    private let farInk = testInk(at: CGPoint(x: -9000, y: -4000))
    private let farBox = PageElement(frame: CGRect(x: -12_000, y: 7000, width: 120, height: 80), kind: .shape(ShapeBody(form: .rectangle)))

    // MARK: Its files

    @Test func whatLiesInEveryDirectionIsReadBackAsItWas() throws {
        let store = again(), (id, page) = try made(store)
        #expect(store.save(farInk, notebook: id, page: page) && store.save([farBox], notebook: id, page: page))
        let read = again(), notebook = try #require(read.notebook(id))
        #expect(notebook.isBoard && notebook.pages[0].paper == .dotted && notebook.pageCount == 1)
        #expect(abs(read.drawing(notebook: id, page: page).bounds.minX - farInk.bounds.minX) < 0.5)
        #expect(read.elements(notebook: id, page: page) == [farBox])
    }

    @Test func aNotebookOfAnyOtherBuildIsNoBoard() throws {
        let store = again(), id = store.create(title: "חשבון").id
        #expect(store.notebook(id)?.isBoard == false && !NotebookLayout(pages: store.notebook(id)?.pages ?? []).isBoard)
    }

    /// The build before boards reads the index, writes it back, and saves the page it takes the
    /// board for with one stroke more. Nothing the board had is gone.
    @Test func anEarlierBuildHarmsNothing() throws {
        let store = again(), (id, page) = try made(store)
        store.save(farInk, notebook: id, page: page)
        store.save([farBox], notebook: id, page: page)
        #expect(try Build020.read(dir).notebooks.first?.pages.first?.size == Board.size)
        try Build020.rewrite(dir)
        // Its canvas is this page's space, and it writes back all the ink it was given.
        let url = store.pageURL(notebook: id, page: page)
        var ink = try PKDrawing(data: Data(contentsOf: url))
        ink.append(testInk())
        try ink.dataRepresentation().write(to: url, options: .atomic)
        let back = again()
        #expect(back.notebook(id)?.isBoard == true)
        #expect(back.drawing(notebook: id, page: page).strokes.count == 2)
        #expect(back.elements(notebook: id, page: page) == [farBox])
    }

    /// The board the earlier build put an empty page after is a board again; with ink on that
    /// page it is a notebook, and both pages are there.
    @Test(arguments: [false, true]) func aPageAnEarlierBuildAddedIsNotLost(written: Bool) throws {
        let store = again(), (id, page) = try made(store)
        store.save(farInk, notebook: id, page: page)
        var notebook = try #require(store.notebook(id))
        var extra = Page(id: UUID(), paper: .lined, paperColor: .white)
        extra.waiting = true
        notebook.pages.append(extra)
        store.update(notebook)
        if written { store.save(testInk(), notebook: id, page: extra.id) }
        let back = again()
        #expect(back.notebook(id)?.isBoard == !written && back.notebook(id)?.livePages.count == (written ? 2 : 1))
        #expect(back.drawing(notebook: id, page: page).strokes.count == 1)
        if written { #expect(back.drawing(notebook: id, page: extra.id).strokes.count == 1) }
    }

    @Test func aBoardTheListLostComesBackAsABoard() throws {
        let store = again(), (id, page) = try made(store)
        store.save(farInk, notebook: id, page: page)
        try FileManager.default.removeItem(at: dir.appending(path: "notebooks.json"))
        let back = again()
        #expect(back.notebook(id)?.isBoard == true)
        #expect(back.drawing(notebook: id, page: page).strokes.count == 1)
    }

    @Test func aCopyIsABoardOfItsOwnAndTheTrashGivesItBack() throws {
        let store = again(), (id, page) = try made(store)
        store.save(farInk, notebook: id, page: page)
        let copy = try #require(store.duplicateNotebook(id)), copied = try #require(store.notebook(copy)?.pages.first?.id)
        #expect(store.notebook(copy)?.isBoard == true && store.drawing(notebook: copy, page: copied).strokes.count == 1)
        #expect(exists(store.folder(copy).appending(path: Board.marker)))
        store.trashNotebook(id)
        store.restoreNotebook(id)
        #expect(again().notebook(id)?.isBoard == true && again().drawing(notebook: id, page: page).strokes.count == 1)
    }

    // MARK: Made, and gone

    @Test func anEmptyBoardGoesAndAnyOtherStays() throws {
        let store = again(), empty = try made(store), inked = try made(store), figured = try made(store)
        store.save(testInk(), notebook: inked.id, page: inked.page)
        store.save([farBox], notebook: figured.id, page: figured.page)
        let notebook = store.create(title: "חשבון").id
        for id in [empty.id, inked.id, figured.id, notebook] { store.dropEmptyBoard(id) }
        #expect(Set(again().notebooks.map(\.id)) == [inked.id, figured.id, notebook])
        #expect(!exists(store.folder(empty.id)))
        // What was erased may still be asked back.
        store.save(PKDrawing(), notebook: inked.id, page: inked.page)
        store.dropEmptyBoard(inked.id)
        #expect(store.notebook(inked.id) != nil)
    }

    @Test func onlyAnEmptyNotebookBecomesABoard() throws {
        let store = again(), id = store.create(title: "חשבון").id, page = try #require(store.notebook(id)?.pages.first?.id)
        #expect(store.canBecomeBoard(id))
        store.save(testInk(), notebook: id, page: page)
        store.becomeBoard(id)
        #expect(!store.canBecomeBoard(id) && store.notebook(id)?.isBoard == false && store.drawing(notebook: id, page: page).strokes.count == 1)
        // Two empty pages are two pages, and one of them may be in the trash.
        let two = store.create(title: "שני").id
        store.addPage(to: two)
        #expect(!store.canBecomeBoard(two))
        let empty = store.create(title: "ריק").id
        store.becomeBoard(empty)
        #expect(again().notebook(empty)?.isBoard == true && !store.canBecomeBoard(empty))
        #expect(exists(store.folder(empty).appending(path: Board.marker)))
    }

    @Test func aBoardTakesNoPages() throws {
        let store = again(), (id, page) = try made(store)
        store.save(testInk(), notebook: id, page: page)
        store.addWaitingPage(to: id)
        store.addPage(to: id)
        let other = store.create(title: "חשבון").id
        store.copyPages(store.notebook(other)?.pages.map(\.id) ?? [], in: other)
        store.pastePages(in: id)
        #expect(store.notebook(id)?.pages.map(\.id) == [page] && store.notebook(id)?.isBoard == true)
    }

    // MARK: A great deal of ink

    /// More strokes than are put into bytes between two frames.
    private var much: PKDrawing { PKDrawing(strokes: (0..<700).map { testInk(at: CGPoint(x: CGFloat($0 % 40) * 300, y: CGFloat($0 / 40) * 300)).strokes[0] }) }

    @Test func aHeavySaveIsReadFromMemoryUntilItIsOnDisk() async throws {
        let store = again(), (id, page) = try made(store), ink = much
        store.save(ink, notebook: id, page: page, later: true)
        #expect(store.hasUnsaved(in: id) && store.drawing(notebook: id, page: page).strokes.count == 700)
        // A second one before the first is written takes its place.
        store.save(PKDrawing(strokes: ink.strokes + testInk().strokes), notebook: id, page: page, later: true)
        for _ in 0..<200 where store.hasUnsaved(in: id) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!store.hasUnsaved(in: id) && again().drawing(notebook: id, page: page).strokes.count == 701)
    }

    @Test func leavingWaitsForNoOne() throws {
        let store = again(), (id, page) = try made(store)
        store.save(much, notebook: id, page: page, later: true)
        store.retryFailedSaves() // what the canvas asks for as the notebook is left
        #expect(!store.hasUnsaved(in: id) && again().drawing(notebook: id, page: page).strokes.count == 700)
        // And a save someone waits for is there when it returns.
        #expect(store.save(PKDrawing(strokes: much.strokes + testInk().strokes), notebook: id, page: page))
        #expect(again().drawing(notebook: id, page: page).strokes.count == 701)
    }

    // MARK: Its places

    @Test func theCanvasIsOneSquareAroundTheBeginning() throws {
        let layout = NotebookLayout(pages: [.board()])
        let slot = try #require(layout.slots.first)
        #expect(layout.isBoard && slot.origin == Board.middle && slot.frame == CGRect(x: 0, y: 0, width: Board.side, height: Board.side))
        #expect(layout.contentSize == slot.frame.size && layout.page(at: 3) == slot.id)
        // A stroke of the canvas goes to the board's own space and back to the place it was drawn at.
        let ink = testInk(at: CGPoint(x: Board.middle.x - 5000, y: Board.middle.y - 300))
        let split = StrokeSplitter.split(ink, layout: layout)[slot.id] ?? PKDrawing()
        #expect(abs(split.bounds.minX + 5000) < 5 && abs(split.bounds.minY + 300) < 5)
        let whole = StrokeSplitter.merge([slot.id: split], layout: layout)
        #expect(abs(whole.bounds.minX - ink.bounds.minX) < 0.1)
    }

    @Test func aFileIsAsLargeAsWhatIsOnTheBoard() {
        let part = Board.part(ink: farInk, elements: [farBox])
        #expect(part.contains(farInk.bounds) && part.contains(farBox.frame))
        #expect(part.width < farInk.bounds.maxX - farBox.frame.minX + 3 * Board.margin)
        // An empty one has the part it began with; a library's picture has the shape of a page.
        #expect(Board.part(ink: PKDrawing(), elements: []) == CGRect(origin: .zero, size: PageGeometry.size))
        let picture = Board.part(ink: testInk(), elements: [], sheet: PageGeometry.size)
        #expect(abs(picture.width - PageGeometry.size.width) <= 1 && picture.contains(testInk().bounds))
    }

    /// The ground is drawn in pictures. At every zoom they cover the screen, there are few, and
    /// the same place has the same picture.
    @Test(arguments: Board.zooms) func theGroundIsMadeOfAFewPictures(zoom: CGFloat) {
        let screen = CGSize(width: 1180, height: 820), scale = Board.full * zoom
        let visible = CGRect(x: 30_000, y: 41_000, width: screen.width / scale, height: screen.height / scale)
        let step = Board.step(zoom: scale), tiles = Board.tiles(over: visible, step: step)
        #expect(!tiles.isEmpty && tiles.count <= 40, "\(tiles.count)")
        #expect(tiles.reduce(CGRect.null) { $0.union($1.frame) }.contains(visible))
        #expect(Set(tiles.map(\.id)).count == tiles.count)
        // No picture is drawn with fewer pixels than the screen shows of it, nor with far more.
        let density = Board.density(step: step, screenScale: 2)
        #expect(density >= scale * 2 - 0.05 && density <= scale * 2 * 1.7)
        let moved = Board.tiles(over: visible.offsetBy(dx: visible.width / 2, dy: 0), step: step)
        #expect(!Set(moved.map(\.id)).isDisjoint(with: tiles.map(\.id)))
        #expect(Board.tiles(over: CGRect(x: -900_000, y: 0, width: 10, height: 10), step: step).isEmpty)
    }

    @Test func aThingOnABoardStaysWhereItIsPut() {
        let frame = CGRect(x: -7000, y: -90, width: 400, height: 300)
        #expect(ElementGeometry.onPage(frame, page: .endless) == frame)
        #expect(ElementGeometry.onPage(frame, page: PageGeometry.size).minX >= 0)
        #expect(CGSize.endless.sheet == PageGeometry.size && PageGeometry.size.sheet == PageGeometry.size)
    }

    // MARK: Its tools

    @Test func aBoardHasABarOfItsOwn() throws {
        let name = "board-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let tools = ToolState(defaults: defaults)
        tools.setBar([ToolSlot(.pencil), ToolSlot(.eraser)])
        tools.stand(onBoard: true)
        #expect(tools.bar == ToolState.ownBar)
        tools.setBar([ToolSlot(.shapes), ToolSlot(.laser)])
        tools.stand(onBoard: false)
        #expect(tools.bar == [ToolSlot(.pencil), ToolSlot(.eraser)])
        // Put back on the board, the notebooks' bar stays as the student made it.
        tools.stand(onBoard: true)
        #expect(tools.bar == [ToolSlot(.shapes), ToolSlot(.laser)])
        tools.setBar(ToolState.ownBar)
        tools.stand(onBoard: false)
        #expect(tools.bar == [ToolSlot(.pencil), ToolSlot(.eraser)])
    }

    /// The ends of a line go to the dots nearest to them; a letter stays as it was written.
    @Test func inkIsDrawnToTheDots() throws {
        let every = PaperRenderer.gridSpacing, from = CGPoint(x: 1000, y: 1000)
        let line = testInk(at: CGPoint(x: 1000 + 3 * every + 4, y: 1000 - 5), to: CGPoint(x: 1000 + 9 * every - 6, y: 1000 + 2 * every + 3)).strokes[0]
        let set = try #require(StrokeProcessor.onDots(line, from: from)), places = Array(set.path).map(\.location)
        #expect(hypot(places[0].x - (1000 + 3 * every), places[0].y - 1000) < 0.01)
        #expect(hypot(places[places.count - 1].x - (1000 + 9 * every), places[places.count - 1].y - (1000 + 2 * every)) < 0.01)
        #expect(set.path.creationDate == line.path.creationDate && set.path.count == line.path.count)
        #expect(StrokeProcessor.onDots(testInk(at: CGPoint(x: 1004, y: 1004), to: CGPoint(x: 1012, y: 1020)).strokes[0], from: from) == nil)
    }
}

#if canImport(UIKit)
/// A board under a hand, on the real canvas.
@MainActor
struct BoardCanvasTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let page: UUID
    let tools: ToolState
    let defaults: UserDefaults
    let manager = UndoManager()
    let handle = CanvasHandle()
    let view: NotebookCanvasView

    var canvas: PKCanvasView { view.canvas }
    var things: ElementLayer { view.things }

    init() throws {
        let made = store.createBoard(title: "מפת מושגים")
        (notebook, page) = (made.id, made.pages[0].id)
        let name = "board-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        tools = ToolState(defaults: defaults, notebook: notebook)
        view = Self.canvas(store, notebook, defaults)
        view.history = { [manager] _ in manager }
        (view.handle, view.tools) = (handle, tools)
        view.things.pasteboard = UIPasteboard.withUniqueName()
        view.layoutIfNeeded()
    }

    private static func canvas(_ store: NotebookStore, _ notebook: UUID, _ defaults: UserDefaults) -> NotebookCanvasView {
        let view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        return view
    }

    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }

    private func onBoard() -> [PageElement] { store.elements(notebook: notebook, page: page) }

    /// The student draws `ink`, in the board's own space, and lifts the pencil.
    private func draw(_ ink: PKDrawing) {
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + ink.transformed(using: CGAffineTransform(translationX: Board.middle.x, y: Board.middle.y)).strokes)
        view.canvasViewDrawingDidChange(canvas)
    }

    /// The middle of the screen, in the board's own space.
    private var middle: CGPoint { CGPoint(x: view.visible.midX - Board.middle.x, y: view.visible.midY - Board.middle.y) }

    private func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 160, _ height: CGFloat = 100) -> PageElement {
        PageElement(frame: CGRect(x: x, y: y, width: width, height: height), kind: .shape(ShapeBody(form: .rectangle)))
    }

    // MARK: Growing

    @Test func aStrokeInAnyDirectionReachesTheFileAndMovesNoOther() throws {
        draw(testInk())
        view.flush()
        let first = store.drawing(notebook: notebook, page: page).strokes[0].renderBounds
        for place in [CGPoint(x: -8000, y: 200), CGPoint(x: 300, y: -9000), CGPoint(x: 12_000, y: 9000)] {
            draw(testInk(at: place))
            view.flush()
        }
        let saved = NotebookStore(directory: store.directory).drawing(notebook: notebook, page: page).strokes
        #expect(saved.count == 4 && saved[0].renderBounds == first)
        #expect(abs(saved[1].renderBounds.minX + 8000) < 5 && abs(saved[2].renderBounds.minY + 9000) < 5)
        #expect(canvas.contentSize.width >= Board.side * canvas.zoomScale - 1)
    }

    @Test func itOpensOnAllThatIsOnItAndAnEmptyOneAtItsOwnSize() throws {
        #expect(abs(canvas.zoomScale - Board.full) < 0.001)
        #expect(hypot(middle.x - Board.start.x, middle.y - Board.start.y) < 2)
        store.save(testInk(at: CGPoint(x: -4000, y: -900), to: CGPoint(x: -1500, y: 600)), notebook: notebook, page: page)
        store.save([box(-3000, 1200)], notebook: notebook, page: page)
        let other = Self.canvas(store, notebook, defaults)
        other.layoutIfNeeded()
        let seen = other.visible.offsetBy(dx: -Board.middle.x, dy: -Board.middle.y)
        #expect(seen.contains(CGRect(x: -4000, y: -900, width: 2500, height: 2200)), "\(seen)")
    }

    // MARK: Zoom, and the way back

    @Test func theZoomGoesFromATenthToFiveTimes() {
        for zoom in Board.zooms {
            view.zoom(to: zoom)
            #expect(abs(canvas.zoomScale - Board.full * zoom) < 0.001, "\(zoom)")
        }
        #expect(abs(canvas.maximumZoomScale - Board.full * 5) < 0.001 && abs(canvas.minimumZoomScale - Board.least) < 0.001)
        view.zoom(to: 1)
        view.zoom(up: false)
        #expect(abs(canvas.zoomScale - Board.full * 0.75) < 0.001)
        #expect(BoardMenu.name(of: Board.zooms[0]) == "10%" && BoardMenu.name(of: 5) == "500%")
    }

    @Test func awayFromTheInkAWayBackIsOffered() async throws {
        draw(testInk())
        view.go(to: CGPoint(x: Board.middle.x + 9000, y: Board.middle.y), zoom: Board.full)
        try await turn()
        #expect(handle.board.isAway)
        view.backToContent()
        try await turn()
        #expect(!handle.board.isAway && abs(canvas.zoomScale - Board.full) < 0.001)
        // Between two far things nothing is in sight either, though both sides of it are written on.
        draw(testInk(at: CGPoint(x: 20_000, y: 100)))
        view.go(to: CGPoint(x: Board.middle.x + 9000, y: Board.middle.y + 100), zoom: Board.full)
        try await turn()
        #expect(handle.board.isAway)
        view.backToContent()
        #expect(abs(middle.x - 200) < 5, "\(middle)") // the closer of the two
        // An empty board has nothing to go back to.
        canvas.drawing = PKDrawing()
        view.go(to: CGPoint(x: Board.middle.x + 9000, y: Board.middle.y), zoom: Board.full)
        try await turn()
        #expect(!handle.board.isAway)
    }

    @Test func theWholeBoardIsShownOrItIsSaidThatItIsTooWide() {
        draw(testInk(at: CGPoint(x: -1000, y: 0)))
        draw(testInk(at: CGPoint(x: 3000, y: 2000)))
        view.showAllAsked()
        #expect(!handle.board.isSpread && view.visible.contains(view.written ?? .infinite))
        draw(testInk(at: CGPoint(x: 25_000, y: 2000)))
        view.showAllAsked()
        #expect(handle.board.isSpread && abs(canvas.zoomScale - Board.least) < 0.001)
        #expect(abs(middle.x - 25_100) < 20) // what was written last
    }

    @Test func theKeysOfPagesDoNoHarm() {
        draw(testInk())
        for step in [-1, 1] { view.turn(step) }
        view.jump(toEnd: true)
        view.jump(toEnd: false)
        view.scroll(to: page, animated: false)
        #expect(canvas.drawing.strokes.count == 1 && view.visible.intersects(view.written ?? .null))
    }

    // MARK: Things on it

    /// A tap on the handle at a chosen figure's side puts one like it there, joined to it, in one step.
    @Test func aTouchAtAChosenFiguresSideAddsAJoinedOne() async throws {
        let first = box(100, 200)
        things.set([first], on: page)
        things.choose(first, on: page)
        manager.removeAllActions()
        try await turn()
        things.tap(at: things.onScreen(CGPoint(x: 260, y: 250), of: page))
        try #require(onBoard().count == 3)
        let line = try #require(onBoard().compactMap(\.shape).first { $0.isLine }), new = try #require(things.chosen?.element)
        #expect(new.frame.size == first.frame.size && new.frame.minX > 260 && abs(new.frame.minY - 200) < 0.5)
        #expect(line.start.hold?.id == first.id && line.end.hold?.id == new.id)
        // From the new one on, and out over what a page would end at.
        try await turn()
        things.tap(at: things.onScreen(CGPoint(x: new.frame.maxX, y: 250), of: page))
        #expect(onBoard().count == 5)
        try await turn()
        manager.undo()
        #expect(onBoard().count == 3)
        // In the middle of it the letters are meant.
        things.set([first], on: page)
        things.choose(first, on: page)
        things.tap(at: things.onScreen(CGPoint(x: 180, y: 250), of: page))
        #expect(onBoard().count(where: { $0.shape?.isLine == false }) == 1)
    }

    /// Only a board has it: at the side of a figure on a page a tap means the figure.
    @Test func onAPageTheSideAddsNothing() throws {
        let id = store.create(title: "חשבון").id, own = try #require(store.notebook(id)?.pages.first?.id)
        let other = Self.canvas(store, id, defaults)
        other.layoutIfNeeded()
        let first = box(100, 200)
        other.things.set([first], on: own)
        other.things.choose(first, on: own)
        other.things.tap(at: other.things.onScreen(CGPoint(x: 260, y: 250), of: own))
        #expect(store.elements(notebook: id, page: own).count == 1)
    }

    @Test func aThingGoesFromABoardToAPageAndBack() async throws {
        let far = box(-6000, -3000)
        things.set([far], on: page)
        view.go(to: CGPoint(x: Board.middle.x - 6000, y: Board.middle.y - 3000), zoom: Board.full)
        #expect(things.copy(far))
        let id = store.create(title: "חשבון").id, own = try #require(store.notebook(id)?.pages.first?.id)
        let other = Self.canvas(store, id, defaults)
        other.things.pasteboard = things.pasteboard
        other.layoutIfNeeded()
        other.things.paste()
        let landed = try #require(store.elements(notebook: id, page: own).first)
        #expect(CGRect(origin: .zero, size: PageGeometry.size).contains(landed.frame) && landed.frame.size == far.frame.size)
        // And back, to the place that is looked at.
        #expect(other.things.copy(landed))
        view.go(to: CGPoint(x: Board.middle.x + 7000, y: Board.middle.y - 8000), zoom: Board.full)
        things.paste()
        let back = try #require(onBoard().last)
        #expect(onBoard().count == 2 && view.visible.offsetBy(dx: -Board.middle.x, dy: -Board.middle.y).contains(back.frame), "\(back.frame)")
    }

    // MARK: What goes out

    @Test func aPDFHasOnePageAsLargeAsWhatIsOnTheBoard() async throws {
        let ink = testInk(at: CGPoint(x: -3000, y: -500)), figure = box(1500, 900)
        store.save(ink, notebook: notebook, page: page)
        store.save([figure], notebook: notebook, page: page)
        let made = try await ExportJob([try #require(store.notebook(notebook))], store: store).files()
        let url = try #require(made.urls.first)
        let file = try #require(PDFDocument(url: url))
        let part = Board.part(ink: ink, elements: [figure]), size = try #require(file.page(at: 0)).bounds(for: .mediaBox).size
        #expect(file.pageCount == 1 && made.unread.isEmpty)
        #expect(abs(size.width - part.width) < 2 && abs(size.height - part.height) < 2, "\(size) \(part)")
    }

    @Test func thePictureOfABoardShowsInkBeforeItsBeginning() throws {
        let page = try #require(store.notebook(notebook)?.pages.first)
        func ink(_ drawing: PKDrawing) throws -> Int {
            let image = try #require(PageImage.image(page, ink: drawing, source: nil, width: 200, scale: 1).cgImage)
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let context = try #require(CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            print("MEASURE board picture \(image.width)x\(image.height), darkest \(stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] }.min() ?? 0), under 90: \(stride(from: 0, to: pixels.count, by: 4).count { pixels[$0] < 90 }), under 170: \(stride(from: 0, to: pixels.count, by: 4).count { pixels[$0] < 170 })")
            return stride(from: 0, to: pixels.count, by: 4).count { pixels[$0] < 90 }
        }
        #expect(try ink(testInk(at: CGPoint(x: -5000, y: -4000))) > 40)
        #expect(try ink(PKDrawing()) == 0)
    }

    @Test func noFileJoinsABoard() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        try Data("%PDF-1.4".utf8).write(to: url)
        #expect(throws: (any Error).self) { try store.importPDF(at: url, joining: notebook, options: ImportOptions(title: "", margin: .none, blankAfterEach: false)) }
        #expect(store.notebook(notebook)?.isBoard == true)
    }

    // MARK: Speed

    /// Five thousand strokes over an area of some three hundred pages: what a stroke, a step of a
    /// scroll and the end of a movement cost, beside the same ink on the pages of a notebook.
    @Test func fiveThousandStrokesCostWhatTheyDoInANotebook() async throws {
        func many(over size: CGSize) -> PKDrawing {
            PKDrawing(strokes: (0..<5000).map { i in
                let place = CGPoint(x: CGFloat(i % 100) / 100 * size.width, y: CGFloat(i / 100) / 50 * size.height)
                return testInk(at: place, to: CGPoint(x: place.x + 30, y: place.y + 12)).strokes[0]
            })
        }
        func cost(_ view: NotebookCanvasView, _ ink: PKDrawing) -> (stroke: Double, scroll: Double, rest: Double) {
            let canvas = view.canvas
            canvas.drawing = ink
            view.canvasViewDrawingDidChange(canvas)
            view.flush()
            let stroke = LibrarySpeedTests.milliseconds {
                canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + testInk(at: CGPoint(x: view.visible.midX, y: view.visible.midY)).strokes)
                view.canvasViewDrawingDidChange(canvas)
            }
            let start = canvas.contentOffset
            let scroll = LibrarySpeedTests.milliseconds {
                for step in 0..<20 { canvas.contentOffset = CGPoint(x: start.x, y: start.y + CGFloat(step)); view.scrollViewDidScroll(canvas) }
            } / 20
            return (stroke, scroll, LibrarySpeedTests.milliseconds { view.lookForContent() })
        }
        let id = store.create(title: "חשבון").id
        for _ in 0..<9 { store.addPage(to: id) }
        let other = Self.canvas(store, id, defaults)
        other.layoutIfNeeded()
        let notebook = cost(other, many(over: CGSize(width: 700, height: 11_000)))
        let board = cost(view, many(over: CGSize(width: 30_000, height: 30_000)).transformed(using: CGAffineTransform(translationX: 15_000, y: 15_000)))
        print("MEASURE 5,000 strokes: board \(board), notebook \(notebook)")
        #expect(board.stroke < max(notebook.stroke * 1.5 + 1, 8 * pace))
        #expect(board.scroll < 4 * pace && board.rest < 16 * pace)
    }

    /// And while it is saved in the wait after a stroke, the bytes are made beside the writing.
    @Test func savingFiveThousandStrokesDoesNotHoldTheHand() async throws {
        let ink = PKDrawing(strokes: (0..<5000).map { testInk(at: CGPoint(x: CGFloat($0 % 100) * 300, y: CGFloat($0 / 100) * 300)).strokes[0] })
        canvas.drawing = ink
        view.canvasViewDrawingDidChange(canvas)
        let took = ContinuousClock().measure { view.flush(later: true) } / .milliseconds(1)
        print("MEASURE a save of 5,000 strokes holds the main thread for \(took) ms")
        #expect(took < 60 * pace)
        for _ in 0..<300 where store.hasUnsaved(in: notebook) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(NotebookStore(directory: store.directory).drawing(notebook: notebook, page: page).strokes.count == 5000)
    }
}
#endif
