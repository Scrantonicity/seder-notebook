#if canImport(UIKit)
import PDFKit
import Testing
import UIKit
@testable import SederNotebook

/// The pages behind the ink on the real view: each page on screen is shown from a picture made
/// once, scrolling only moves the pictures, and what is kept stays bounded.
/// One at a time: a memory warning is for every view in the process.
@MainActor
@Suite(.serialized)
struct UnderlayTests {
    let store = NotebookStore(directory: tempDirectory())

    /// A notebook of `count` slides, each dark blue over its upper half and white below, on
    /// pages as large as the slide (768 by 432, a gap of 24 between them).
    private func deck(_ count: Int) async throws -> [Page] {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        var box = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let ctx = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<count {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(CGColor(red: 0.05, green: 0.24, blue: 0.37, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 360, width: 1280, height: 360)) // a PDF counts from the bottom
            ctx.endPDFPage()
        }
        ctx.closePDF()
        let job = try store.importPDF(at: url, options: ImportOptions(title: "מבוא לכלכלה", margin: .none, blankAfterEach: false))
        await job.task?.value
        return try #require(store.notebook(job.notebookID)).livePages
    }

    /// The pages on a screen 768 points wide, where a page fills the width at zoom 1.
    private func show(_ pages: [Page], notebook: UUID? = nil, height: CGFloat = 900) -> PageUnderlay {
        let underlay = PageUnderlay(frame: CGRect(x: 0, y: 0, width: 768, height: height))
        if let notebook {
            underlay.source = { [store] in store.sourceDocument(notebook: notebook, source: $0) }
            underlay.sourceURL = { [store] in store.sourceURL(notebook: notebook, source: $0) }
        }
        underlay.show(pages, layout: NotebookLayout(pages: pages))
        underlay.sync(contentOffset: .zero, zoomScale: 1, fit: 1)
        return underlay
    }

    /// Waits until no picture is being made: they are made off the main actor.
    private func settle(_ underlay: PageUnderlay) async throws {
        for _ in 0..<1000 {
            if underlay.making.isEmpty { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("the pictures were never made")
    }

    private func layers(_ underlay: PageUnderlay) -> [CALayer] {
        // The pages' own: not the marks of a search, not what a finger holds, and not the paper above.
        (underlay.layer.sublayers ?? []).filter { $0 !== underlay.above && !($0 is CAShapeLayer) && $0.delegate == nil }.sorted { $0.frame.minY < $1.frame.minY }
    }

    private func picture(_ layer: CALayer) throws -> CGImage {
        try #require(layer.contents.map { $0 as! CGImage })
    }

    /// Red, green and blue of a picture at a place given in parts of its width and of its
    /// height from the top.
    private func colour(of image: CGImage, x: CGFloat, y: CGFloat) throws -> [Int] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let width = CGFloat(image.width), height = CGFloat(image.height)
        ctx.draw(image, in: CGRect(x: -(x * width).rounded(), y: -((1 - y) * height).rounded(), width: width, height: height))
        return pixel.prefix(3).map { Int($0) }
    }

    @Test func aPageOnScreenIsShownFromAPictureAndItsNeighboursAreMadeReady() async throws {
        let pages = try await deck(8)
        let underlay = show(pages, notebook: store.liveNotebooks[0].id)
        // Until the pictures are made the pages are drawn as they are: nothing is shown late.
        #expect(layers(underlay).isEmpty)
        try await settle(underlay)

        // Two pages are on screen; the two after them are ready for the scroll.
        #expect(Set(underlay.held) == Set(pages.prefix(4).map { PageUnderlay.Key(page: $0.id, bucket: 1) }))
        let shown = layers(underlay)
        #expect(shown.map(\.frame) == [CGRect(x: 0, y: 0, width: 768, height: 432), CGRect(x: 0, y: 456, width: 768, height: 432)])

        // The picture has the screen's pixels, and the slide stands upright in it.
        let image = try picture(shown[0])
        #expect(image.width == Int(768 * underlay.traitCollection.displayScale))
        let top = try colour(of: image, x: 0.5, y: 0.25), bottom = try colour(of: image, x: 0.5, y: 0.75)
        #expect(top[0] < 40 && top[2] > 70 && top[2] < 120, "\(top)")
        #expect(bottom.allSatisfy { $0 > 245 }, "\(bottom)")
    }

    @Test func scrollingMovesThePicturesAndMakesNoneAnew() async throws {
        let pages = try await deck(8)
        let underlay = show(pages, notebook: store.liveNotebooks[0].id)
        try await settle(underlay)
        let before = try layers(underlay).map(picture)

        // A little further down the same pages are on screen.
        underlay.sync(contentOffset: CGPoint(x: 0, y: 10), zoomScale: 1, fit: 1)
        #expect(underlay.making.isEmpty)
        #expect(layers(underlay).map(\.frame.minY) == [-10, 446])
        #expect(try layers(underlay).map(picture) == before)

        // The third page comes into view with its picture ready.
        underlay.sync(contentOffset: CGPoint(x: 0, y: 100), zoomScale: 1, fit: 1)
        #expect(layers(underlay).map(\.frame.minY) == [-100, 356, 812])

        // Far down: the pictures of the pages left behind are let go.
        underlay.sync(contentOffset: CGPoint(x: 0, y: 6 * 456), zoomScale: 1, fit: 1)
        try await settle(underlay)
        #expect(Set(underlay.held.map(\.page)) == Set(pages.suffix(4).map(\.id)))
    }

    /// Under what floats over the first page there is its own paper, not the desk.
    @Test func thePaperOfTheFirstPageReachesTheTopOfTheScreen() async throws {
        let underlay = show(try await deck(3), notebook: store.liveNotebooks[0].id)
        underlay.sync(contentOffset: CGPoint(x: 0, y: -66), zoomScale: 1, fit: 1)
        #expect(!underlay.above.isHidden && underlay.above.frame == CGRect(x: 0, y: 0, width: 768, height: 67))
        #expect(underlay.above.backgroundColor == PaperColor.white.fill.cgColor)
        // Scrolled on, or with a page smaller than the screen, there is none.
        underlay.sync(contentOffset: CGPoint(x: 0, y: 40), zoomScale: 1, fit: 1)
        #expect(underlay.above.isHidden)
        underlay.sync(contentOffset: CGPoint(x: -100, y: -66), zoomScale: 0.7, fit: 1)
        #expect(underlay.above.isHidden)
    }

    /// A page that begins above the screen's top edge has a picture that begins there too.
    /// What is around the canvas (the bar above it) is not painted over.
    @Test func aPictureThatReachesPastTheCanvasIsCutAtItsEdge() async throws {
        let pages = try await deck(8)
        let underlay = show(pages, notebook: store.liveNotebooks[0].id)
        underlay.sync(contentOffset: CGPoint(x: 0, y: 100), zoomScale: 1, fit: 1)
        try await settle(underlay)
        #expect(layers(underlay).first?.frame.minY == -100)
        #expect(underlay.clipsToBounds)
    }

    @Test func zoomingInShowsTheOldPictureUntilASharperOneIsMade() async throws {
        let pages = try await deck(3)
        let underlay = show(pages, notebook: store.liveNotebooks[0].id)
        try await settle(underlay)
        let scale = underlay.traitCollection.displayScale

        underlay.sync(contentOffset: .zero, zoomScale: 1.5, fit: 1)
        // At once: the picture there is, drawn larger.
        #expect(layers(underlay).first?.frame == CGRect(x: 0, y: 0, width: 1152, height: 648))
        #expect(try picture(layers(underlay)[0]).width == Int(768 * scale))
        try await settle(underlay)
        // Then one with the pixels of the next zoom step, and the old ones are let go.
        #expect(try picture(layers(underlay)[0]).width == Int(768 * scale * 2))
        #expect(underlay.held.allSatisfy { $0.bucket == 2 })
    }

    @Test func aChangeOfPaperIsShownAndAPageTooLargeForAPictureIsDrawnAsItIs() async throws {
        let notebook = store.create(title: "סטטיסטיקה א")
        let underlay = show(notebook.pages)
        try await settle(underlay)
        #expect(try colour(of: picture(layers(underlay)[0]), x: 0.5, y: 0.02).allSatisfy { $0 > 245 })

        store.setPaper(.blank, color: .dark, pages: nil, in: notebook.id)
        let pages = try #require(store.notebook(notebook.id)).livePages
        underlay.show(pages, layout: NotebookLayout(pages: pages))
        #expect(underlay.held.isEmpty) // the white picture is of no more use
        try await settle(underlay)
        #expect(try colour(of: picture(layers(underlay)[0]), x: 0.5, y: 0.5).allSatisfy { $0 < 80 })

        // Zoomed all the way in, the whole page is more than one picture may hold.
        underlay.sync(contentOffset: .zero, zoomScale: 8, fit: 1)
        #expect(underlay.making.isEmpty)
        #expect(underlay.held.isEmpty)
        #expect(layers(underlay).isEmpty)
    }

    /// The page that waits at the end is pale, and is as the others once a stroke landed on it.
    @Test func thePageThatWaitsIsPaleUntilItIsWrittenOn() async throws {
        let notebook = store.create(title: "סטטיסטיקה א")
        store.addWaitingPage(to: notebook.id)
        let pages = try #require(store.notebook(notebook.id)).livePages
        let underlay = show(pages, height: 2400)
        try await settle(underlay)
        #expect(layers(underlay).map(\.opacity) == [1, Float(Motion.waitingPage)])

        underlay.fill(pages[1].id)
        #expect(layers(underlay).map(\.opacity) == [1, 1])
        // It does not go pale again before the notebook has it as a page like the others.
        underlay.show(pages, layout: NotebookLayout(pages: pages))
        #expect(layers(underlay).map(\.opacity) == [1, 1])
    }

    /// A mark on a page is drawn by the strip, not on the page: the page's picture stays.
    @Test func aBookmarkLeavesThePagesPictureAsItIs() async throws {
        let notebook = store.create(title: "סטטיסטיקה א")
        let underlay = show(notebook.pages)
        try await settle(underlay)
        let before = try picture(layers(underlay)[0])

        store.setBookmark(true, page: notebook.pages[0].id, in: notebook.id)
        let pages = try #require(store.notebook(notebook.id)).livePages
        #expect(pages[0].isBookmarked)
        #expect(pages[0].look == notebook.pages[0].look)
        underlay.show(pages, layout: NotebookLayout(pages: pages))
        #expect(underlay.making.isEmpty) // nothing is drawn anew
        #expect(try picture(#require(layers(underlay).first)) === before)
    }

    /// Text and pictures lie on the page behind the ink, on the canvas as in the small pictures:
    /// drawn as the page is until its picture is made, then in the picture, and gone from it
    /// when they are taken off the page.
    @Test func whatLiesOnAPageIsShownBehindTheInkAndFollowsAChange() async throws {
        let notebook = store.create(title: "סטטיסטיקה א", paper: .blank)
        let page = notebook.pages[0].id
        let name = try store.addPicture(testPicture(60, 30, red: 0.9), notebook: notebook.id)
        store.save([PageElement(frame: CGRect(x: 100, y: 300, width: 200, height: 100), kind: .picture(PictureBody(file: name)))],
                   notebook: notebook.id, page: page)

        // The notebook's own canvas, a page filling its width: it hands the page's elements on.
        let view = NotebookCanvasView(store: store, notebookID: notebook.id)
        view.frame = CGRect(x: 0, y: 0, width: 768, height: 900)
        view.layoutIfNeeded()
        // The paper sits inside the view the canvas zooms, so it is looked for at any depth.
        func paper(in view: UIView) -> PageUnderlay? {
            (view as? PageUnderlay) ?? view.subviews.lazy.compactMap { paper(in: $0) }.first
        }
        let underlay = try #require(paper(in: view))
        let zoom = 1.0 // the page runs from side to side
        // The middle of the picture, in parts of the page.
        let (x, y) = (200.0 / 768, 350.0 / 1086)

        // Before the page's picture is made, the page is drawn as it is, the element with it.
        let asItIs = UIGraphicsImageRenderer(bounds: underlay.bounds).image { _ in underlay.draw(underlay.bounds) }
        let place = CGPoint(x: 200 * zoom / 768, y: 350 * zoom / 900)
        let drawn = try colour(of: #require(asItIs.cgImage), x: place.x, y: place.y)
        #expect(drawn[0] > 200 && drawn[1] < 140, "\(drawn)")

        try await settle(underlay)
        let red = try colour(of: picture(layers(underlay)[0]), x: x, y: y)
        #expect(red[0] > 200 && red[1] < 140, "\(red)")

        store.save([], notebook: notebook.id, page: page)
        view.reload()
        try await settle(underlay)
        #expect(try colour(of: picture(layers(underlay)[0]), x: x, y: y).allSatisfy { $0 > 245 })
    }

    /// A scanned page is long to draw: what the pen waits for is only its paper.
    @Test func aSlideIsNotDrawnWhileItsPictureIsBeingMade() async throws {
        let pages = try await deck(1)
        let underlay = show(pages, notebook: store.liveNotebooks[0].id)
        underlay.source = { _ in Issue.record("the slide was read on the main thread"); return nil }
        try #require(!underlay.making.isEmpty)
        let now = UIGraphicsImageRenderer(bounds: underlay.bounds).image { _ in underlay.draw(underlay.bounds) }
        #expect(try colour(of: #require(now.cgImage), x: 0.5, y: 0.05).allSatisfy { $0 > 245 }) // white paper, no lines
        try await settle(underlay)
        let blue = try colour(of: picture(layers(underlay)[0]), x: 0.5, y: 0.1)
        #expect(blue[2] > blue[0] + 40, "\(blue)")
    }

    @Test func whenMemoryIsShortEveryPictureGoesAndOnlyTheScreenGetsOneAgain() async throws {
        let pages = try await deck(8)
        let underlay = show(pages, notebook: store.liveNotebooks[0].id)
        try await settle(underlay)
        #expect(underlay.held.count == 4)

        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        #expect(underlay.held.isEmpty)
        try await settle(underlay)
        #expect(Set(underlay.held.map(\.page)) == Set(pages.prefix(2).map(\.id)))
    }
}
#endif
