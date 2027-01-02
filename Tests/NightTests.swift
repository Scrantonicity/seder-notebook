import Foundation
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Night: the app's look, and the page's, which is only ever on the screen.
struct NightTests {
    @Test func theHoursMayGoPastMidnight() {
        let night = { (minute: Int) in AppLook.hours.isDark(at: minute, from: 19 * 60, to: 7 * 60) }
        #expect(night(19 * 60) == true)
        #expect(night(0) == true)
        #expect(night(7 * 60 - 1) == true)
        #expect(night(7 * 60) == false)
        #expect(night(12 * 60) == false)
        let day = { (minute: Int) in AppLook.hours.isDark(at: minute, from: 8 * 60, to: 10 * 60) }
        #expect(day(9 * 60) == true)
        #expect(day(10 * 60) == false)
        #expect(AppLook.system.isDark(at: 0, from: 0, to: 0) == nil)
        #expect(AppLook.light.isDark(at: 0, from: 0, to: 1) == false)
        #expect(AppLook.dark.isDark(at: 0, from: 0, to: 0) == true)
    }

    @Test func aLightPageIsShownDarkAndADarkOneAsItIs() {
        var light = Page(id: UUID(), paper: .lined, paperColor: .white)
        light.tint = "sky"
        let shown = light.shown(night: true)
        #expect(shown.paperColor.isDark)
        #expect(shown.tint == nil)
        #expect(shown.night == true)
        #expect(shown.look != light.look)
        #expect(light.shown(night: false) == light)
        let dark = Page(id: UUID(), paper: .lined, paperColor: .dark)
        #expect(dark.shown(night: true) == dark)
    }

    /// PencilKit can leave a square of ink in the colours it had before the turn, so the look is set
    /// once more when all the ink is drawn (`TurnedInkTests` sees it). Never under a stroke.
    @Test func theLookIsSetOnceMoreWhenNoStrokeIsUnderWay() async throws {
        let store = NotebookStore(directory: .temporaryDirectory.appending(path: "night-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let view = NotebookCanvasView(store: store, notebookID: store.create(title: "לילה").id)
        defer { view.close() }
        let paper = try #require(view.paper as? InkCanvas)
        #expect(!paper.turned)
        view.night = true
        view.reload()
        #expect(paper.turned)
        view.canvasViewDidBeginUsingTool(view.paper)
        view.canvasViewDidFinishRendering(view.paper)
        #expect(paper.turned)
        view.canvasViewDidEndUsingTool(view.paper)
        try await Task.sleep(for: .milliseconds(300)) // it is not on its way any more
        view.canvasViewDidFinishRendering(view.paper)
        #expect(!paper.turned)
        #expect(view.paper.overrideUserInterfaceStyle == .dark)

        let stage = AudienceView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        stage.canvas.overrideUserInterfaceStyle = .light
        stage.canvas.overrideUserInterfaceStyle = .dark
        stage.canvas.delegate?.canvasViewDidFinishRendering?(stage.canvas)
        #expect(!stage.canvas.turned)
        #expect(stage.canvas.overrideUserInterfaceStyle == .dark)
    }

    /// The canvas shows the notebook at night, is written in, and is put away: what is on disk
    /// has the paper the student chose, and nothing of the night.
    @Test func whatIsOnDiskKeepsItsOwnColours() throws {
        let store = NotebookStore(directory: .temporaryDirectory.appending(path: "night-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let id = store.create(title: "לילה").id
        let page = try #require(store.notebook(id)?.livePages.first)
        let view = NotebookCanvasView(store: store, notebookID: id)
        view.night = true
        view.reload()
        #expect(view.livePages.first?.paperColor.isDark == true)
        #expect(view.paper.overrideUserInterfaceStyle == .dark)
        #expect(view.things.isDark(page.id))
        view.paper.drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: [
            PKStrokePoint(location: CGPoint(x: 100, y: 100), timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1),
            PKStrokePoint(location: CGPoint(x: 200, y: 100), timeOffset: 0.1, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1),
        ], creationDate: .now))])
        view.canvasViewDrawingDidChange(view.paper)
        view.close()
        let kept = try #require(store.notebook(id)?.livePages.first)
        #expect(kept.paperColor == page.paperColor)
        #expect(kept.tint == page.tint)
        #expect(kept.night == nil)
        #expect(store.drawing(notebook: id, page: page.id).strokes.count == 1)
    }

    /// The white of a slide becomes the page's dark, and its black white.
    @Test func aSlideChangesItsLightAndDarkOver() throws {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { pdf in
            pdf.beginPage()
            UIColor.black.setFill()
            pdf.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        }
        let source = try #require(PDFDocument(data: data))
        var page = Page(id: UUID(), size: CGSize(width: 768, height: 384), paper: .blank, paperColor: .white)
        page.background = PageBackground(source: "a.pdf", pageIndex: 0, slideRect: CGRect(x: 0, y: 0, width: 768, height: 384))
        #expect(try lightness(of: page, source, at: CGPoint(x: 100, y: 200)) < 0.1)
        #expect(try lightness(of: page, source, at: CGPoint(x: 600, y: 200)) > 0.9)
        #expect(try lightness(of: page.shown(night: true), source, at: CGPoint(x: 100, y: 200)) > 0.9)
        #expect(try abs(lightness(of: page.shown(night: true), source, at: CGPoint(x: 600, y: 200)) - 0.12) < 0.05)
    }

    private func lightness(of page: Page, _ source: PDFDocument, at point: CGPoint) throws -> Double {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // The page starts at the top left, and the one pixel is the point.
        context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -point.x, ty: point.y + 1))
        PageImage.drawBackground(page, source: source, in: context)
        return Double(pixel[0]) / 255
    }
}

/// What is shown, and where: only read, only the typed text, the corner of the one key, the page's number.
struct ShownTests {
    @Test func theKeyLandsInTheNearestCorner() {
        let size = CGSize(width: 800, height: 1000)
        #expect(FocusCorner(nearest: CGPoint(x: 10, y: 10), in: size) == .topLeft)
        #expect(FocusCorner(nearest: CGPoint(x: 500, y: 400), in: size) == .topRight)
        #expect(FocusCorner(nearest: CGPoint(x: 300, y: 600), in: size) == .bottomLeft)
        #expect(FocusCorner(nearest: CGPoint(x: 790, y: 990), in: size) == .bottomRight)
    }

    @Test func aNumberIsAPageOrTheNearestOne() {
        #expect(PageCounter.page("3", of: 6) == 3)
        #expect(PageCounter.page(" 60 ", of: 6) == 6)
        #expect(PageCounter.page("0", of: 6) == 1)
        #expect(PageCounter.page("שלוש", of: 6) == nil)
    }

    @Test func theSizeIsSaidOnlyOfAPageThatIsNotAsWideAsTheScreen() {
        #expect(PageCounter.size(1.2, fit: 0.8) == "150%")
        #expect(PageCounter.size(0.4, fit: 0.8) == "50%")
        #expect(PageCounter.size(0.801, fit: 0.8).isEmpty)
        #expect(PageCounter.size(1, fit: 0).isEmpty, "a size was said before there is a page")
    }

    @Test func typedTextIsReadFromTheTopAndFromTheRight() {
        let text = { (string: String, x: CGFloat, y: CGFloat) in
            PageElement(frame: CGRect(x: x, y: y, width: 200, height: 30), kind: .text(TextBody(string: string)))
        }
        let first = Page(id: UUID(), paper: .lined, paperColor: .white), second = Page(id: UUID(), paper: .lined, paperColor: .white)
        var notebook = Notebook(id: UUID(), title: "", created: .now, modified: .now, pages: [first, second])
        notebook.textOnly = true
        let parts = TextOnly.parts(of: notebook) { page in
            page == second.id ? [text("שלישי", 400, 300), text("שני", 100, 102), text("  ", 0, 0), text("ראשון", 400, 100)] : []
        }
        #expect(parts.map(\.number) == [2])
        #expect(parts.first?.texts.compactMap { if case .text(let text) = $0.kind { text.string } else { nil } } == ["ראשון", "שני", "שלישי"])
    }

    /// While a notebook is only read the canvas takes no ink, nothing is pasted and nothing is
    /// taken back; after it, the steps are there again.
    @Test func aNotebookThatIsOnlyReadTakesNoInk() throws {
        let store = NotebookStore(directory: .temporaryDirectory.appending(path: "read-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let id = store.create(title: "קריאה").id
        let page = try #require(store.notebook(id)?.livePages.first)
        let view = NotebookCanvasView(store: store, notebookID: id)
        defer { view.close() }
        let handle = CanvasHandle()
        view.handle = handle
        view.tools = ToolState(defaults: try #require(UserDefaults(suiteName: "read-\(UUID().uuidString)")))
        view.frame = CGRect(x: 0, y: 0, width: 820, height: 1000)
        view.layoutIfNeeded()
        view.things.pasteboard = .withUniqueName()
        view.things.pasteboard.string = "טקסט"
        let steps = try #require(view.paper.undoManager)
        steps.groupsByEvent = false
        /// How many texts the page has, after one more is asked to be pasted when `pasting`.
        func texts(pasting: Bool = false) -> Int {
            if pasting {
                steps.beginUndoGrouping()
                view.things.paste()
                view.things.letGo()
                steps.endUndoGrouping()
            }
            return view.things.elements(on: page.id).count
        }
        #expect(texts(pasting: true) == 1)
        #expect(view.pencilWrites)
        #expect(steps.canUndo)

        view.isReading = true
        #expect(!view.pencilWrites)
        #expect(!steps.canUndo)
        steps.undo()
        #expect(texts(pasting: true) == 1)

        view.isReading = false
        #expect(view.pencilWrites)
        #expect(steps.canUndo)
        #expect(texts(pasting: true) == 2)
    }
}
