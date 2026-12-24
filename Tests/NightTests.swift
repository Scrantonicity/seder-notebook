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
