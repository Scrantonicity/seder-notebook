#if canImport(UIKit)
import ImageIO
import PencilKit
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SederNotebook

/// Pictures and what is like them on the real canvas: each act is one step to take back.
@MainActor
struct MediaLayerTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let page: UUID
    let manager = UndoManager()
    let view: NotebookCanvasView
    let canvas: PKCanvasView
    let handle = CanvasHandle()

    var things: ElementLayer { view.things }
    var objects: PageObjects { handle.objects }

    init() throws {
        let made = store.create(title: "פיזיקה")
        (notebook, page) = (made.id, made.pages[0].id)
        let name = "media-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        view.history = { [manager] _ in manager }
        view.handle = handle
        view.things.pasteboard = .withUniqueName()
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
    }

    /// The step of the event that just passed closes, and the screen around has heard of it.
    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }

    private func onPage() -> [PageElement] { store.elements(notebook: notebook, page: page) }

    /// A picture on the page of what `draw` draws on white, and chosen.
    @discardableResult
    private func picture(_ frame: CGRect, angle: CGFloat = 0, _ draw: @escaping (CGContext) -> Void) throws -> PageElement {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200), format: format).pngData {
            UIColor.white.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
            draw($0.cgContext)
        }
        let file = try store.addPicture(PictureFile(data), notebook: notebook)
        let element = PageElement(frame: frame, kind: .picture(PictureBody(file: file)), angle: angle)
        things.put([element], on: page)
        return element
    }

    /// Its lines are found after the notebook was closed, when no one keeps what comes to the canvas.
    @Test func aPictureStaysOneWhenItsNotebookIsClosedMeanwhile() async throws {
        let was = try picture(CGRect(x: 100, y: 200, width: 400, height: 200)) { $0.stroke(CGRect(x: 40, y: 50, width: 300, height: 100), width: 5) }
        try await turn()
        objects.perform(.toInk)
        view.close()
        try await until { objects.arriving == 0 }
        view.flush()
        #expect(onPage() == [was] && store.drawing(notebook: notebook, page: page).strokes.isEmpty)
    }

    @Test func aPictureBecomesInkInItsPlace() async throws {
        try picture(CGRect(x: 100, y: 200, width: 400, height: 200)) {
            $0.setLineWidth(5)
            $0.move(to: CGPoint(x: 40, y: 50))
            $0.addLine(to: CGPoint(x: 360, y: 50))
            $0.strokePath()
        }
        try await turn()
        objects.perform(.toInk)
        try await until { !canvas.drawing.strokes.isEmpty }
        let origin = try #require(view.layout.frame(of: page)?.origin), box = canvas.drawing.bounds.offsetBy(dx: -origin.x, dy: -origin.y)
        #expect(canvas.drawing.strokes.count == 1 && onPage().isEmpty)
        #expect(abs(box.midX - 300) < 6 && abs(box.midY - 250) < 6 && (305...345).contains(box.width))
        try await turn()
        manager.undo()
        #expect(canvas.drawing.strokes.isEmpty && onPage().count == 1)
        manager.redo()
        #expect(canvas.drawing.strokes.count == 1 && onPage().isEmpty)
    }

    @Test func aPictureWithNoLinesStays() async throws {
        try picture(CGRect(x: 100, y: 200, width: 400, height: 200)) { _ in }
        objects.perform(.toInk)
        try await until { objects.trouble != nil }
        #expect(onPage().count == 1 && canvas.drawing.strokes.isEmpty)
    }

    // MARK: Moving pictures

    /// Two moments, red and blue.
    private func film() throws -> Data {
        let data = NSMutableData()
        let file = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil))
        for colour in [UIColor.red, .blue] {
            let moment = photo(80, 40) {
                $0.setFillColor(colour.cgColor)
                $0.fill(CGRect(x: 0, y: 0, width: 80, height: 40))
            }
            let time = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary
            CGImageDestinationAddImage(file, try #require(moment.cgImage), time)
        }
        #expect(CGImageDestinationFinalize(file))
        return data as Data
    }

    /// It plays over the page's picture, stands still under another thing, and goes with its page's change.
    @Test func aMovingPicturePlaysOnThePage() async throws {
        let file = try store.addPicture(PictureFile(film()), notebook: notebook)
        #expect(file.hasSuffix(".gif"))
        let moving = PageElement(frame: CGRect(x: 100, y: 200, width: 160, height: 80), kind: .picture(PictureBody(file: file)))
        things.put([moving], on: page)
        things.letGo()
        try await turn()
        view.behind.refresh()
        #expect(view.behind.films.playing == (MovingPictures.areWanted ? [moving.id] : []))
        let over = PageElement(frame: CGRect(x: 120, y: 220, width: 50, height: 50), kind: .picture(PictureBody(file: file)), z: 5)
        things.set([moving, over], on: page)
        #expect(!view.behind.films.playing.contains(moving.id))
        things.set([], on: page)
        #expect(view.behind.films.playing.isEmpty && view.behind.films.superview == nil)
    }

    // MARK: Links

    /// A card leads where it should, keeps its place and look when another part of the site is
    /// taken, and each is one step to take back.
    @Test func aLinkIsAPictureThatOpens() async throws {
        let url = try #require(WebLink.url(typed: "example.com/a")), video = try #require(WebLink.url(typed: "youtu.be/abc"))
        let data = try #require(LinkCard(title: "דף", isVideo: false).drawn())
        await things.add(data, leadingTo: url, title: " דף ", for: LinkAsk(url: url))
        let card = try #require(onPage().first)
        #expect(card.picture?.url == url && card.picture?.look?.caption == "דף")
        #expect(ElementAction.keys(for: card).first == .open && ElementAction.more(for: card).contains(.relink))
        var opened: [URL] = []
        things.openLink = { opened.append($0) }
        things.choose(card, on: page)
        objects.perform(.open)
        #expect(opened == [url] && objects.watching == nil)
        try await turn()

        let other = try #require(photo(300, 300).pngData())
        await things.add(other, leadingTo: video, title: "הרצאה", for: LinkAsk(url: video, changing: (page, card)))
        let now = try #require(onPage().first)
        #expect(onPage().count == 1 && now.id == card.id && now.picture?.url == video && now.frame.width == card.frame.width)
        objects.perform(.open)
        #expect(opened == [url] && objects.watching == video)
        try await turn()
        manager.undo()
        #expect(onPage().first?.picture == card.picture)
    }

    /// What was written and typed becomes one picture that lies on a page as large as it was.
    @Test func theChoiceBecomesASticker() async throws {
        let text = PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 40), kind: .text(TextBody(string: "שלום")))
        let points = [CGPoint(x: 80, y: 180), CGPoint(x: 340, y: 180)].map {
            PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let ink = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))])
        #expect(things.makeSticker(of: []) == nil)
        let sticker = try #require(things.makeSticker(of: [text], ink: ink, named: "ברכה"))
        #expect(objects.stickers == .pack(StickerShelf.mine) && store.stickers.all == [sticker])
        #expect(onPage().isEmpty)

        things.add([sticker], at: .init(page: page, at: CGPoint(x: 300, y: 300)))
        try await turn()
        let put = try #require(onPage().first)
        #expect(abs(put.frame.width - (sticker.width ?? 0)) < 0.5 && put.frame.width > 250 && put.frame.height < 120)
        #expect(store.stickers.recent.map(\.id) == [sticker.id])
        manager.undo()
        #expect(onPage().isEmpty)
    }

    @Test func theAppComesWithStickers() {
        objects.openStickers()
        objects.openStickers()
        #expect(store.stickers.packs.map(\.stickers.count) == [12, 9, 12])
        #expect(objects.stickers == store.stickers.packs.first.map { .pack($0.id) })
    }

    // MARK: On their way

    private func photo(_ width: CGFloat, _ height: CGFloat, _ draw: (CGContext) -> Void = { _ in }) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image {
            UIColor.white.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: width, height: height))
            draw($0.cgContext)
        }
    }

    /// Ten photos at the most, in the order the student set, and one that cannot be read is told.
    @Test func aTrayKeepsTheirOrder() async throws {
        let shots = PictureTray(shoots: true)
        for _ in 0..<12 { shots.add(photo(40, 20)) }
        #expect(shots.items.count == PictureTray.most && !shots.hasRoom)

        let data = [photo(300, 100), photo(100, 300)].compactMap { $0.pngData() }
        let tray = PictureTray([{ data[0] }, { Data("no".utf8) }, { data[1] }])
        await tray.look()
        #expect(tray.items.map(\.isBroken) == [false, true, false])
        tray.items.remove(at: 1)
        tray.items.move(fromOffsets: [1], toOffset: 0)
        things.bring(tray.items.map(\.read))
        try await until { onPage().count == 2 }
        let shapes = onPage().sorted { $0.z < $1.z }.map { $0.frame.width > $0.frame.height }
        #expect(shapes == [false, true])
    }

    /// The first scanned page is ink on the page that is open, each of the next on a page after it.
    /// Once the notebook is closed the first has a page of its own too: no one keeps that canvas.
    @Test(arguments: [false, true]) func aScanBecomesInk(_ isClosed: Bool) async throws {
        let scans = [0, 1, 2].map { i in
            photo(600, 800) {
                $0.setLineWidth(6)
                $0.move(to: CGPoint(x: 100, y: 200 + 200 * i))
                $0.addLine(to: CGPoint(x: 500, y: 200 + 200 * i))
                $0.strokePath()
            }
        }
        let before = store.notebook(notebook)?.livePages.map(\.id) ?? []
        things.trace(scans) { view.flush() }
        if isClosed { view.close() }
        for left in [2, 1, 0] { try await until { objects.arriving <= left } } // each has its own time
        view.flush()
        let pages = store.notebook(notebook)?.livePages.map(\.id) ?? []
        #expect(pages.count == before.count + (isClosed ? 3 : 2) && pages.first == page && objects.trouble == nil)
        #expect(pages.prefix(4).map { store.drawing(notebook: notebook, page: $0).strokes.count } == (isClosed ? [0, 1, 1, 1] : [1, 1, 1]))
    }

    /// Ink that is put on the canvas under a stroke would cost that stroke, and what an eraser took
    /// in hand comes back without it. So a picture, or a scan, becomes ink once the hand is free.
    @Test(arguments: [false, true], [false, true]) func inkComesOnceTheHandIsFree(scanned: Bool, erases: Bool) async throws {
        func line(_ ctx: CGContext, _ line: CGRect) {
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(line)
        }
        let was = try picture(CGRect(x: 100, y: 200, width: 400, height: 200)) { line($0, CGRect(x: 40, y: 50, width: 320, height: 5)) }
        try await turn()
        let isBusy = things.isBusy
        var asked = 0
        things.isBusy = {
            asked += 1
            return isBusy()
        }
        if erases { view.eraser.go(on: [.zero]) } else { view.canvasViewDidBeginUsingTool(canvas) }
        if scanned {
            things.trace([photo(120, 800) { line($0, CGRect(x: 20, y: 400, width: 80, height: 6)) }]) { view.flush() }
        } else {
            things.trace(was, on: page)
        }
        try await until { asked > 1 }
        #expect(objects.arriving == 1 && canvas.drawing.strokes.isEmpty && onPage() == [was])
        if erases { view.eraser.end() } else { view.canvasViewDidEndUsingTool(canvas) }
        try await until { objects.arriving == 0 }
        #expect(canvas.drawing.strokes.count == 1 && onPage().isEmpty == !scanned)
    }

    /// A board has no pages to add and no edge to fit a scan to: there they lie one under the other,
    /// the first in the middle of what the student sees.
    @Test func scansBecomeInkOnABoard() async throws {
        let id = store.createBoard(title: "לוח").id, board = try #require(store.notebook(id)?.pages.first?.id)
        let view = NotebookCanvasView(store: store, notebookID: id, settings: things.settings), handle = CanvasHandle()
        view.handle = handle
        view.frame = self.view.frame
        view.layoutIfNeeded()
        let middle = try #require(view.things.landing()).at, sheet = PageGeometry.size
        // A line across the middle of the paper.
        let scan = photo(600, 800) {
            $0.setLineWidth(6)
            $0.move(to: CGPoint(x: 100, y: 400))
            $0.addLine(to: CGPoint(x: 500, y: 400))
            $0.strokePath()
        }
        view.things.trace([scan, scan]) { view.flush() }
        for left in [1, 0] { try await until { handle.objects.arriving <= left } }
        view.flush()
        let lines = store.drawing(notebook: id, page: board).strokes.map(\.renderBounds).sorted { $0.minY < $1.minY }
        try #require(lines.count == 2)
        #expect(abs(lines[0].midX - middle.x) < 6 && abs(lines[0].midY - middle.y) < 6)
        #expect(abs(lines[1].midX - middle.x) < 6 && abs(lines[1].midY - middle.y - sheet.height) < 6)
        #expect(handle.objects.trouble == nil && store.notebook(id)?.livePages.count == 1)
    }
}
#endif
