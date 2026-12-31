#if canImport(UIKit)
import Observation
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// A page is drawn in one place, for the screen, the thumbnails and the PDF export: what the
/// student sees in the page strip and in an exported file is the page they wrote.
@MainActor
struct RenderTests {
    let dir = tempDirectory()

    /// The colour of the pixel at `point` (in the image's points) as red, green, blue in 0...1.
    private func colour(of image: UIImage, at point: CGPoint) throws -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let cg = try #require(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // The one pixel wanted, moved under the 1x1 context. Core Graphics counts rows from the bottom.
        let x = point.x * image.scale, y = point.y * image.scale
        ctx.draw(cg, in: CGRect(x: -x, y: y - CGFloat(cg.height) + 1, width: CGFloat(cg.width), height: CGFloat(cg.height)))
        return (CGFloat(pixel[0]) / 255, CGFloat(pixel[1]) / 255, CGFloat(pixel[2]) / 255)
    }

    /// The darkest pixel within 3 points of `point`: a pen line is thin.
    private func darkest(in image: UIImage, near point: CGPoint) throws -> CGFloat {
        var least: CGFloat = 1
        for dx in stride(from: -3.0, through: 3.0, by: 0.5) {
            for dy in stride(from: -3.0, through: 3.0, by: 0.5) {
                let c = try colour(of: image, at: CGPoint(x: point.x + dx, y: point.y + dy))
                least = min(least, (c.r + c.g + c.b) / 3)
            }
        }
        return least
    }

    /// Asks until the thumbnail is there: it is drawn off the main actor.
    private func thumbnail(_ thumbnails: Thumbnails, notebook: UUID, page: UUID, width: CGFloat) async throws -> UIImage {
        for _ in 0..<500 {
            if let image = thumbnails.image(notebook: notebook, page: page, width: width) { return image }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CancellationError()
    }

    private func thumbFiles(_ notebook: UUID) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.appending(path: "\(notebook.uuidString)/thumbs").path(percentEncoded: false))) ?? []).sorted()
    }

    /// A blank white page with one pen line from (100, 100) to (300, 140).
    private func notebookWithALine() -> (store: NotebookStore, notebook: UUID, page: UUID) {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א", paper: .blank)
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        return (store, notebook.id, notebook.pages[0].id)
    }

    @Test func aThumbnailOfAPageWithInkIsNotBlank() async throws {
        let (store, notebook, page) = notebookWithALine()
        let thumbnails = Thumbnails(store: store)
        #expect(thumbnails.image(notebook: notebook, page: page, width: 384) == nil) // not drawn yet

        let image = try await thumbnail(thumbnails, notebook: notebook, page: page, width: 384)
        #expect(image.size == CGSize(width: 384, height: 543))
        // The page at half size: the line's middle is at (100, 60).
        #expect(try darkest(in: image, near: CGPoint(x: 100, y: 60)) < 0.5)
        #expect(try darkest(in: image, near: CGPoint(x: 100, y: 300)) > 0.95) // paper
        #expect(thumbnails.image(notebook: notebook, page: page, width: 384) === image) // kept
    }

    /// Whoever shows a page is told when its picture comes, and has the one from before until then.
    @Test func aViewIsToldOfAPictureAndShowsTheOldOneMeanwhile() async throws {
        let (store, notebook, page) = notebookWithALine()
        let thumbnails = Thumbnails(store: store)
        let before = try await thumbnail(thumbnails, notebook: notebook, page: page, width: 200)
        store.save(testInk(at: CGPoint(x: 100, y: 600)), notebook: notebook, page: page)
        let (told, tells) = AsyncStream.makeStream(of: Void.self)
        let shown = withObservationTracking { thumbnails.shown(notebook: notebook, page: page, width: 200) } onChange: { tells.finish() }
        #expect(shown === before)
        for await _ in told {}
        let after = try await thumbnail(thumbnails, notebook: notebook, page: page, width: 200)
        #expect(after !== before)
        #expect(thumbnails.shown(notebook: notebook, page: page, width: 200) === after)
    }

    @Test func aSaveInvalidatesTheThumbnail() async throws {
        let (store, notebook, page) = notebookWithALine()
        let thumbnails = Thumbnails(store: store)
        let before = try await thumbnail(thumbnails, notebook: notebook, page: page, width: 384)
        let revision = try #require(store.notebook(notebook)?.pages[0].revision)
        #expect(thumbFiles(notebook) == ["\(page.uuidString)-\(revision)e0.png"])
        #expect(try darkest(in: before, near: CGPoint(x: 100, y: 310)) > 0.95)

        // A second line, lower on the page.
        var ink = testInk()
        ink.append(testInk(at: CGPoint(x: 100, y: 600)))
        store.save(ink, notebook: notebook, page: page)
        #expect(thumbnails.image(notebook: notebook, page: page, width: 384) == nil) // the old picture is not shown as the page
        let after = try await thumbnail(thumbnails, notebook: notebook, page: page, width: 384)
        #expect(after !== before)
        #expect(try darkest(in: after, near: CGPoint(x: 100, y: 310)) < 0.5)
        // On disk the picture of the old revision made way for the new one.
        #expect(thumbFiles(notebook) == ["\(page.uuidString)-\(revision + 1)e0.png"])

        // After a relaunch the picture comes from that file, not from a new drawing of the page.
        let file = dir.appending(path: "\(notebook.uuidString)/thumbs/\(page.uuidString)-\(revision + 1)e0.png")
        let written = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.modificationDate] as? Date
        let relaunched = Thumbnails(store: NotebookStore(directory: dir))
        let again = try await thumbnail(relaunched, notebook: notebook, page: page, width: 384)
        #expect(try darkest(in: again, near: CGPoint(x: 100, y: 310)) < 0.5)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.modificationDate] as? Date == written)

        // A page deleted for good takes its picture with it.
        let other = try #require(store.addPage(to: notebook))
        _ = try await thumbnail(thumbnails, notebook: notebook, page: other, width: 384)
        #expect(thumbFiles(notebook).count == 2)
        store.trashPages([page], in: notebook)
        store.deleteForever(page: page, in: notebook)
        #expect(thumbFiles(notebook).count == 1)
        #expect(thumbFiles(notebook).allSatisfy { $0.hasPrefix(other.uuidString) })
    }

    /// Build 0.2 named a page's small picture by its revision alone, and drew it without the
    /// page's text and pictures, which it does not know. Its file must not be taken for the
    /// page's picture here, at the same revision.
    @Test func aSmallPictureThatAnOlderBuildDrewIsNotShownAsThePage() async throws {
        let (store, notebook, page) = notebookWithALine()
        let record = try #require(store.notebook(notebook)?.pages[0])
        let blank = UIGraphicsImageRenderer(size: CGSize(width: 384, height: 543), format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            return format
        }()).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 384, height: 543))
        }
        let thumbs = dir.appending(path: "\(notebook.uuidString)/thumbs")
        try FileManager.default.createDirectory(at: thumbs, withIntermediateDirectories: true)
        try #require(blank.pngData()).write(to: thumbs.appending(path: "\(page.uuidString)-\(record.revision).png"))

        let image = try await thumbnail(Thumbnails(store: store), notebook: notebook, page: page, width: 384)
        #expect(try darkest(in: image, near: CGPoint(x: 100, y: 60)) < 0.5) // the page's line: drawn here
        // The file's name follows what is drawn behind the ink too.
        #expect(store.thumbnailURL(notebook: notebook, page: record).lastPathComponent == "\(page.uuidString)-\(record.revision)e0.png")
        store.save([PageElement(frame: CGRect(x: 80, y: 120, width: 400, height: 60), kind: .text(TextBody(string: "שונות")))],
                   notebook: notebook, page: page)
        let typed = try #require(store.notebook(notebook)?.pages[0])
        #expect(store.thumbnailURL(notebook: notebook, page: typed).lastPathComponent == "\(page.uuidString)-\(record.revision + 1)e1.png")
        _ = try await thumbnail(Thumbnails(store: store), notebook: notebook, page: page, width: 384)
        #expect(thumbFiles(notebook) == ["\(page.uuidString)-\(record.revision + 1)e1.png"]) // the older ones made way
    }

    @Test func cornellPaperHasACueColumnAndASummaryBand() throws {
        func page(_ paper: Paper) -> UIImage {
            PageImage.image(Page(id: UUID(), paper: paper, paperColor: .white), ink: PKDrawing(), source: nil, width: 768, scale: 1)
        }
        func shade(_ image: UIImage, _ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
            let c = try colour(of: image, at: CGPoint(x: x, y: y))
            return (c.r + c.g + c.b) / 3
        }
        let cornell = page(.cornell), lined = page(.lined)
        // Between two lines of the ruling (96, 128, ...): the cue column's edge, 200 points
        // from the right, where a right-to-left page starts.
        #expect(try shade(cornell, 568, 110) < 0.95)
        #expect(try shade(lined, 568, 110) > 0.98)
        #expect(try shade(cornell, 200, 110) > 0.98) // and none at the left
        // The summary band's edge, 160 points above the foot, across the page.
        #expect(try shade(cornell, 300, 926) < 0.95)
        #expect(try shade(lined, 300, 926) > 0.98)
        // The column ends where the band starts.
        #expect(try shade(cornell, 568, 1005) > 0.98)
        // The ruling is the lined paper's.
        #expect(try shade(cornell, 300, 128) < 0.95)
        #expect(try shade(cornell, 300, 128) == shade(lined, 300, 128))
    }

    @Test func exportHasOnePagePerLivePageWithItsSize() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א", paper: .grid, paperColor: .dark)
        let short = try #require(store.addPage(to: notebook.id))
        let trashed = try #require(store.addPage(to: notebook.id))
        var record = try #require(store.notebook(notebook.id))
        record.pages[1].size = CGSize(width: 768, height: 432) // a page the height of a slide
        store.update(record)
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        store.save(testInk(), notebook: notebook.id, page: trashed)
        store.trashPages([trashed], in: notebook.id)

        let current = try #require(store.notebook(notebook.id))
        let url = try PDFExport.write(current, store: store)
        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount == 2) // the page in the trash is not in the file
        #expect(pdf.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 768, height: 1086))
        #expect(pdf.page(at: 1)?.bounds(for: .mediaBox).size == CGSize(width: 768, height: 432))
        #expect(store.notebook(notebook.id)?.pages[1].id == short)

        // The first page carries its ink: dark paper, so the black line reads as white.
        let first = try #require(pdf.page(at: 0)).thumbnail(of: CGSize(width: 768, height: 1086), for: .mediaBox)
        var lightest: CGFloat = 0
        for dy in stride(from: -4.0, through: 4.0, by: 0.5) {
            let c = try colour(of: first, at: CGPoint(x: 200, y: 120 + dy))
            lightest = max(lightest, (c.r + c.g + c.b) / 3)
        }
        #expect(lightest > 0.6)
    }

    @Test func exportOfChosenPagesOnly() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let second = try #require(store.addPage(to: notebook.id))
        let third = try #require(store.addPage(to: notebook.id))
        var record = try #require(store.notebook(notebook.id))
        record.pages[2].size = CGSize(width: 768, height: 432)
        store.update(record)
        store.trashPages([second], in: notebook.id)

        // Chosen pages come out in the notebook's order; one in the trash is left out even when asked for.
        let current = try #require(store.notebook(notebook.id))
        let url = try PDFExport.write(current, pages: [third, second, notebook.pages[0].id], store: store)
        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount == 2)
        #expect(pdf.page(at: 1)?.bounds(for: .mediaBox).size == CGSize(width: 768, height: 432))

        let one = try #require(PDFDocument(url: try PDFExport.write(current, pages: [third], store: store)))
        #expect(one.pageCount == 1)
        #expect(one.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 768, height: 432))

        // Nothing to export is an error, not an empty file.
        #expect(throws: (any Error).self) { try PDFExport.write(current, pages: [second], store: store) }
    }

    /// A slide is a page of a PDF kept beside the notebook. It is drawn behind the ink, the right
    /// way up, filling the place the page gives it, also when the PDF says the page is turned.
    @Test func aSlideIsDrawnInItsPlaceTheRightWayUp() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א", paper: .blank)
        let page = notebook.pages[0].id

        // A 400x300 slide: red above, blue below. Then the same slide turned a quarter.
        let slideBounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        let slide = UIGraphicsPDFRenderer(bounds: slideBounds).pdfData { context in
            context.beginPage()
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 150))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 150, width: 400, height: 150))
        }
        let sources = dir.appending(path: "\(notebook.id.uuidString)/sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try slide.write(to: sources.appending(path: "upright.pdf"))
        let turned = try #require(PDFDocument(data: slide))
        turned.page(at: 0)?.rotation = 90
        #expect(turned.write(to: sources.appending(path: "turned.pdf")))

        var record = try #require(store.notebook(notebook.id))
        record.pages[0].background = PageBackground(source: "upright.pdf", pageIndex: 0, slideRect: CGRect(x: 0, y: 100, width: 768, height: 576))
        store.update(record)
        var shown = try #require(store.notebook(notebook.id)?.pages[0])
        var image = PageImage.image(shown, ink: testInk(at: CGPoint(x: 100, y: 800)),
                                    source: store.sourceDocument(notebook: notebook.id, source: "upright.pdf"), width: 768, scale: 1)
        var c = try colour(of: image, at: CGPoint(x: 384, y: 50))
        #expect(c.r > 0.95 && c.g > 0.95 && c.b > 0.95) // paper above the slide
        c = try colour(of: image, at: CGPoint(x: 20, y: 120))
        #expect(c.r > 0.9 && c.b < 0.1) // the slide's top is red, from its left edge
        c = try colour(of: image, at: CGPoint(x: 748, y: 660))
        #expect(c.b > 0.9 && c.r < 0.1) // its bottom is blue, to its right edge
        c = try colour(of: image, at: CGPoint(x: 384, y: 700))
        #expect(c.r > 0.95 && c.g > 0.95 && c.b > 0.95) // paper below it
        #expect(try darkest(in: image, near: CGPoint(x: 200, y: 820)) < 0.5) // and the ink over all

        // The thumbnail shows the slide too.
        let small = try await thumbnail(Thumbnails(store: store), notebook: notebook.id, page: page, width: 384)
        c = try colour(of: small, at: CGPoint(x: 192, y: 100))
        #expect(c.r > 0.9 && c.b < 0.1)

        // And the export keeps it as a slide, not as a picture of one: its red is still exact.
        let withSlide = try #require(store.notebook(notebook.id))
        let pdf = try #require(PDFDocument(url: try PDFExport.write(withSlide, store: store)))
        let exported = try #require(pdf.page(at: 0)).thumbnail(of: CGSize(width: 768, height: 1086), for: .mediaBox)
        c = try colour(of: exported, at: CGPoint(x: 384, y: 200))
        #expect(c.r > 0.9 && c.b < 0.1)

        // Turned a quarter clockwise the slide is 300x400: red is now on the right, blue on the left.
        record = try #require(store.notebook(notebook.id))
        record.pages[0].background = PageBackground(source: "turned.pdf", pageIndex: 0, slideRect: CGRect(x: 0, y: 0, width: 768, height: 1024))
        store.update(record)
        shown = try #require(store.notebook(notebook.id)?.pages[0])
        image = PageImage.image(shown, ink: PKDrawing(), source: store.sourceDocument(notebook: notebook.id, source: "turned.pdf"), width: 768, scale: 1)
        for y in [20.0, 1004.0] {
            c = try colour(of: image, at: CGPoint(x: 748, y: y))
            #expect(c.r > 0.9 && c.b < 0.1)
            c = try colour(of: image, at: CGPoint(x: 20, y: y))
            #expect(c.b > 0.9 && c.r < 0.1)
        }

        // And in a file, with what was written on it where it was written.
        store.save(testInk(at: CGPoint(x: 500, y: 600)), notebook: notebook.id, page: page)
        let written = try #require(store.notebook(notebook.id)), url = try PDFExport.write(written, store: store)
        let file = try #require(PDFDocument(url: url)?.page(at: 0)).thumbnail(of: CGSize(width: 768, height: 1086), for: .mediaBox)
        #expect(try colour(of: file, at: CGPoint(x: 748, y: 1004)).r > 0.9 && colour(of: file, at: CGPoint(x: 20, y: 1004)).b > 0.9)
        #expect(try darkest(in: file, near: CGPoint(x: 600, y: 620)) < 0.3)
    }
}
#endif
