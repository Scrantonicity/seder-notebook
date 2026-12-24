import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#endif

/// Slides from a PDF become pages to write on. What must hold: a file that cannot be read
/// leaves nothing behind, every slide arrives once and in order, also after the app was killed
/// midway, and the student can write from the first slide on.
@MainActor
struct ImportTests {
    /// The notebooks.
    let dir = tempDirectory()
    /// Where the student's own files are.
    let files = tempDirectory()
    static let slide = CGSize(width: 1280, height: 720)

    init() throws {
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
    }

    /// A PDF with a page of each size, every page filled with one colour.
    private func pdf(_ sizes: [CGSize], name: String = "מבוא לכלכלה הרצאה 4.pdf") throws -> URL {
        let url = files.appending(path: name)
        var first = CGRect(origin: .zero, size: sizes[0])
        let ctx = try #require(CGContext(url as CFURL, mediaBox: &first, nil))
        for size in sizes {
            var box = CGRect(origin: .zero, size: size)
            ctx.beginPDFPage([kCGPDFContextMediaBox: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary)
            ctx.setFillColor(CGColor(red: 0.05, green: 0.24, blue: 0.37, alpha: 1))
            ctx.fill(box)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    private func slides(_ count: Int) throws -> URL { try pdf(Array(repeating: Self.slide, count: count)) }
    private func options(_ margin: Margin = .side, blank: Bool = false) -> ImportOptions {
        ImportOptions(title: "מבוא לכלכלה הרצאה 4", margin: margin, blankAfterEach: blank)
    }

    private func names(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []).sorted()
    }
    private func folder(_ notebook: UUID) -> URL { dir.appending(path: notebook.uuidString) }
    private func slideIndexes(_ store: NotebookStore, _ notebook: UUID) -> [Int?] {
        store.notebook(notebook)?.pages.map { $0.background?.pageIndex } ?? []
    }
    private func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01 && abs(a.width - b.width) < 0.01 && abs(a.height - b.height) < 0.01
    }

    @Test func importCreatesOnePagePerSlideWithMarginGeometry() async throws {
        let store = NotebookStore(directory: dir)
        let file = try slides(3)
        // A 16:9 slide on a page 768 wide: the slide's place, and the page's height.
        let expected: [(Margin, CGRect, CGFloat)] = [
            (.none, CGRect(x: 0, y: 0, width: 768, height: 432), 432),
            // The page is as high as its slide, and wider than it by half a slide, or by three tenths at each side.
            (.left, CGRect(x: 256, y: 0, width: 512, height: 288), 288),
            (.right, CGRect(x: 0, y: 0, width: 512, height: 288), 288),
            (.both, CGRect(x: 144, y: 0, width: 480, height: 270), 270),
            // As an earlier build began it: 62% of the width, at the right, never shorter than 432.
            (.side, CGRect(x: 291.84, y: 0, width: 476.16, height: 267.84), 432),
            (.bottom, CGRect(x: 0, y: 0, width: 768, height: 432), 864),
        ]
        for (margin, slideRect, height) in expected {
            let job = try store.importPDF(at: file, options: options(margin))
            await job.task?.value
            #expect(job.state == .finished(skipped: 0))
            let notebook = try #require(store.notebook(job.notebookID))
            #expect(notebook.title == "מבוא לכלכלה הרצאה 4")
            #expect(!notebook.isSample)
            #expect(notebook.livePages.count == 3)
            #expect(notebook.pages.map { $0.background?.pageIndex } == [0, 1, 2])
            for page in notebook.pages {
                let background = try #require(page.background)
                #expect(near(background.slideRect, slideRect), "\(margin): \(background.slideRect)")
                #expect(abs(page.size.height - height) < 0.01, "\(margin): \(page.size.height)")
                #expect(page.size.width == 768)
                #expect(page.paper == .lined) // the writing room beside the slide
                // The slide is shown from the notebook's own copy of the file.
                #expect(PDFDocument(url: store.sourceURL(notebook: notebook.id, source: background.source))?.pageCount == 3)
            }
        }
        #expect(store.liveNotebooks.count == expected.count)
        // A relaunch finds the same notebooks, and no import left to go on with.
        let relaunched = NotebookStore(directory: dir)
        #expect(relaunched.liveNotebooks.map(\.pages.count) == expected.map { _ in 3 })
        #expect(relaunched.resumeImports().isEmpty)
    }

    @Test func aSlideKeepsItsShapeWhateverItIs() {
        // A tall slide beside its margin: the page is as tall as the slide.
        let tall = PageGeometry.slidePage(CGSize(width: 600, height: 800), margin: .side)
        #expect(near(tall.slideRect, CGRect(x: 291.84, y: 0, width: 476.16, height: 634.88)))
        #expect(abs(tall.size.height - 634.88) < 0.01)
        // 4:3 with the writing room below: the page is twice the slide.
        let below = PageGeometry.slidePage(CGSize(width: 1024, height: 768), margin: .bottom)
        #expect(near(below.slideRect, CGRect(x: 0, y: 0, width: 768, height: 576)))
        #expect(below.size == CGSize(width: 768, height: 1152))
    }

    @Test func aTurnedSlideIsMeasuredAsItIsSeen() async throws {
        // Stored upright as 720×1280 and turned a quarter: on screen it is a 16:9 slide.
        let file = try pdf([CGSize(width: 720, height: 1280)])
        let turned = try #require(PDFDocument(url: file))
        turned.page(at: 0)?.rotation = 90
        #expect(turned.write(to: file))

        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: file, options: options(.none))
        await job.task?.value
        let page = try #require(store.notebook(job.notebookID)?.pages.first)
        #expect(abs(page.size.height - 432) < 0.01)
    }

    @Test func theFirstSlideIsThereAtOnceAndTheRestArriveInOrder() async throws {
        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: try slides(12), options: options())
        // Before anything else runs: a notebook with its first slide, ready to write on.
        #expect(store.notebook(job.notebookID)?.livePages.count == 1)
        #expect(job.state == .running(done: 1, total: 12))
        #expect(store.imports[job.notebookID] === job)
        #expect(names(in: folder(job.notebookID)).contains("import.json"))

        await job.task?.value
        #expect(job.state == .finished(skipped: 0))
        #expect(slideIndexes(store, job.notebookID) == Array(0..<12))
        #expect(!names(in: folder(job.notebookID)).contains("import.json"))
        #expect(store.imports.isEmpty) // nothing left to tell the student
    }

    @Test func blankAfterEachInterleavesBlankPages() async throws {
        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: try slides(3), options: options(blank: true))
        await job.task?.value
        let pages = try #require(store.notebook(job.notebookID)).pages
        #expect(pages.count == 6)
        #expect(pages.map { $0.background?.pageIndex } == [0, nil, 1, nil, 2, nil])
        // A blank page is a full page of the notebook's paper.
        #expect(pages[1].size == PageGeometry.size)
        #expect(pages[1].paper == .lined)
    }

    @Test func reimportingTheSameFileReusesItsSource() async throws {
        let store = NotebookStore(directory: dir)
        let file = try slides(3)
        let job = try store.importPDF(at: file, options: options())
        await job.task?.value
        let sources = folder(job.notebookID).appending(path: "sources")
        let kept = names(in: sources)
        #expect(kept.count == 1)
        // Named by what is in it: 64 hex digits of SHA-256.
        #expect(kept[0].count == 68 && kept[0].hasSuffix(".pdf") && kept[0].dropLast(4).allSatisfy { "0123456789abcdef".contains($0) })
        let written = try FileManager.default.attributesOfItem(atPath: sources.appending(path: kept[0]).path(percentEncoded: false))[.modificationDate] as? Date

        // The same file for the same notebook again, under another name: the copy it has serves.
        let renamed = files.appending(path: "copy.pdf")
        try FileManager.default.copyItem(at: file, to: renamed)
        #expect(try store.keepSource(renamed, in: job.notebookID) == kept[0])
        #expect(names(in: sources) == kept)
        #expect(try FileManager.default.attributesOfItem(atPath: sources.appending(path: kept[0]).path(percentEncoded: false))[.modificationDate] as? Date == written)

        // Imported once more it is a second notebook, with its own one copy under the same name.
        let second = try store.importPDF(at: renamed, options: options())
        await second.task?.value
        #expect(second.notebookID != job.notebookID)
        #expect(names(in: folder(second.notebookID).appending(path: "sources")) == kept)
        #expect(names(in: sources) == kept)
    }

    @Test func anUnreadablePDFCreatesNothing() throws {
        let store = NotebookStore(directory: dir)
        store.create(title: "סטטיסטיקה א")
        let before = (notebooks: store.notebooks, files: names(in: dir))

        let garbage = files.appending(path: "garbage.pdf")
        try Data("not a PDF, whatever its name says".utf8).write(to: garbage)
        let locked = files.appending(path: "locked.pdf")
        #expect(try #require(PDFDocument(url: try slides(3))).write(to: locked, withOptions: [.userPasswordOption: "1234", .ownerPasswordOption: "5678"]))
        let noPages = files.appending(path: "no pages.pdf")
        try Data("""
        %PDF-1.4
        1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
        2 0 obj << /Type /Pages /Kids [] /Count 0 >> endobj
        trailer << /Root 1 0 R >>
        %%EOF
        """.utf8).write(to: noPages)
        let missing = files.appending(path: "gone.pdf")

        for file in [garbage, locked, noPages, missing] {
            let error = #expect(throws: (any Error).self) { try store.importPDF(at: file, options: options()) }
            #expect(error?.localizedDescription == "הקובץ לא נפתח", "\(file.lastPathComponent)")
            #expect(store.liveNotebooks == before.notebooks)
            #expect(store.notebooks == before.notebooks)
            #expect(names(in: dir) == before.files) // no folder, no half notebook
            #expect(store.imports.isEmpty)
        }
        // A relaunch finds the one notebook that was there.
        #expect(NotebookStore(directory: dir).notebooks.map(\.pages) == before.notebooks.map(\.pages))
    }

    @Test func aKilledImportResumesWithoutDuplicates() async throws {
        // The app as it was killed: the file copied, two of three slides in, and the marker
        // saying the third is next.
        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: try slides(3), options: options())
        await job.task?.value
        var notebook = try #require(store.notebook(job.notebookID))
        let source = try #require(notebook.pages[0].background?.source)
        let firstTwo = Array(notebook.pages.prefix(2))
        notebook.pages = firstTwo
        store.update(notebook)
        let marker = folder(notebook.id).appending(path: "import.json")
        func leaveMarker(next: Int) throws {
            try Data("""
            {"nextIndex": \(next), "source": "\(source)",
             "options": {"title": "מבוא לכלכלה הרצאה 4", "margin": "side", "blankAfterEach": false, "isSample": false}}
            """.utf8).write(to: marker)
        }
        try leaveMarker(next: 2)

        // Relaunch. The notebook holds what had arrived, and is known to have more to come.
        let relaunched = NotebookStore(directory: dir)
        #expect(relaunched.notebook(notebook.id)?.pages == firstTwo)
        #expect(relaunched.importWaits(in: notebook.id))
        let resumed = relaunched.resumeImports()
        #expect(resumed.map(\.notebookID) == [notebook.id])
        #expect(relaunched.resumeImports().isEmpty) // asked twice, it runs once
        await resumed[0].task?.value
        #expect(resumed[0].state == .finished(skipped: 0))
        #expect(slideIndexes(relaunched, notebook.id) == [0, 1, 2])
        #expect(relaunched.notebook(notebook.id)?.pages.prefix(2) == firstTwo[...]) // the same two pages, with whatever is written on them
        #expect(!FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)))
        #expect(!relaunched.importWaits(in: notebook.id))
        #expect(names(in: folder(notebook.id).appending(path: "sources")) == [source]) // not copied again

        // Killed between writing the pages and writing the marker: the marker is a batch behind.
        // The slides it names are already there, and are not added twice.
        try leaveMarker(next: 0)
        let again = NotebookStore(directory: dir)
        let jobs = again.resumeImports()
        await jobs.first?.task?.value
        #expect(slideIndexes(again, notebook.id) == [0, 1, 2])
        #expect(!FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)))
    }

    /// Not a state made up for the test: an import of forty slides that the app is closed in
    /// the middle of, and what the next launch finds and does with it.
    @Test func anImportStoppedHalfWayGoesOnAndEverySlideArrivesOnce() async throws {
        var store: NotebookStore? = NotebookStore(directory: dir)
        let job = try #require(store).importPDF(at: try slides(40), options: options())
        let id = job.notebookID
        // The student already writes on the first slide.
        let first = try #require(store?.notebook(id)?.pages.first)
        #expect(store?.save(testInk(), notebook: id, page: first.id) == true)
        while case .running(let done, _) = job.state, done < 11 { await Task.yield() }
        // The app is gone. Nothing more is written, and nothing is tidied up.
        store = nil
        await job.task?.value

        let relaunched = NotebookStore(directory: dir)
        let arrived = slideIndexes(relaunched, id)
        #expect(arrived.count >= 11 && arrived.count < 40, "\(arrived.count) slides: not stopped half way")
        #expect(arrived == Array(0..<arrived.count))
        #expect(relaunched.importWaits(in: id))

        let resumed = relaunched.resumeImports()
        await resumed.first?.task?.value
        #expect(resumed.map(\.state) == [.finished(skipped: 0)])
        #expect(slideIndexes(relaunched, id) == Array(0..<40))
        #expect(!relaunched.importWaits(in: id))
        #expect(names(in: folder(id).appending(path: "sources")).count == 1) // the file was copied once
        // The slides that had arrived are the same pages, with what was written on them.
        #expect(relaunched.notebook(id)?.pages.first?.id == first.id)
        #expect(relaunched.drawing(notebook: id, page: first.id).strokes.count == 1)
        // And a launch after that finds a whole notebook.
        #expect(slideIndexes(NotebookStore(directory: dir), id) == Array(0..<40))
    }

    @Test func aSlideThatCannotBeReadIsCountedAndCanBeTriedAgain() async throws {
        // The middle page has no size: there is nothing to show.
        let file = try pdf([Self.slide, .zero, Self.slide])
        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: file, options: options(blank: true))
        await job.task?.value
        #expect(job.state == .finished(skipped: 1))
        #expect(job.summary == "2 מתוך 3 עמודים נכנסו · אחד לא נקרא")
        #expect(slideIndexes(store, job.notebookID) == [0, nil, 2, nil])
        #expect(store.imports[job.notebookID] === job) // stays, to tell the student
        #expect(!names(in: folder(job.notebookID)).contains("import.json"))

        // Another try reads the file anew. Nothing changed: the same answer, and no page twice.
        job.retrySkipped()
        #expect(job.state == .finished(skipped: 1))
        #expect(slideIndexes(store, job.notebookID) == [0, nil, 2, nil])

        // This time the slide reads. It goes to its place between its neighbours, after the
        // blank page that follows the first slide.
        let source = try #require(store.notebook(job.notebookID)?.pages[0].background?.source)
        let copy = store.sourceURL(notebook: job.notebookID, source: source)
        try FileManager.default.removeItem(at: copy)
        try FileManager.default.copyItem(at: try slides(3), to: copy)
        job.retrySkipped()
        #expect(job.state == .finished(skipped: 0))
        #expect(slideIndexes(store, job.notebookID) == [0, nil, 1, nil, 2, nil])
        #expect(store.imports.isEmpty)
    }

    @Test func theWordsForSlidesLeftOut() async throws {
        let file = try pdf([Self.slide, .zero, .zero, Self.slide])
        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: file, options: options())
        #expect(job.progress == "מייבא עמודים · 1 מתוך 4")
        await job.task?.value
        #expect(job.summary == "2 מתוך 4 עמודים נכנסו · 2 לא נקראו")
    }

    @Test func aNotebookDeletedForGoodStopsItsImport() async throws {
        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: try slides(12), options: options())
        store.trashNotebook(job.notebookID)
        store.deleteForever(notebook: job.notebookID)
        await job.task?.value
        #expect(store.notebooks.isEmpty)
        #expect(names(in: dir) == ["notebooks.earlier.json", "notebooks.json"]) // the import did not bring the folder back
        #expect(store.imports.isEmpty)
    }

    #if canImport(UIKit)
    /// Paper pages come in through the camera as pictures: each becomes a page of its own
    /// shape, in the order it was scanned.
    @Test func scannedImagesBecomeOnePagePerImage() async throws {
        func picture(_ size: CGSize) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                UIColor.darkGray.setFill()
                context.fill(CGRect(x: size.width / 4, y: size.height / 4, width: size.width / 2, height: 40))
            }
        }
        let sizes = [CGSize(width: 1240, height: 1754), CGSize(width: 1754, height: 1240), CGSize(width: 1000, height: 1000)]
        let file = try scanPDF(sizes.map(picture))
        let document = try #require(PDFDocument(url: file))
        #expect((0..<document.pageCount).map { document.page(at: $0)?.bounds(for: .mediaBox).size } == sizes)
        // Kept as photographs are kept, not pixel by pixel: a scan of a lecture is many pages.
        #expect(try Data(contentsOf: file).range(of: Data("DCTDecode".utf8)) != nil)

        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: file, options: ImportOptions(title: "סריקה 8.12", margin: .none, blankAfterEach: false))
        await job.task?.value
        let pages = try #require(store.notebook(job.notebookID)).livePages
        #expect(pages.map(\.background?.pageIndex) == [0, 1, 2])
        #expect(pages.map { $0.size.height.rounded() } == [1086, 543, 768]) // every page 768 across
        #expect(pages.allSatisfy { $0.background?.slideRect.size == $0.size })

        // Nothing scanned is nothing to import.
        #expect(throws: ImportError.self) { try scanPDF([]) }
    }

    @Test func theSheetShowsTheFileAsItIs() throws {
        let file = try PickedFile(try slides(3))
        defer { file.release() }
        #expect(file.name == "מבוא לכלכלה הרצאה 4") // the notebook's name, unless another is typed
        #expect(file.details.hasPrefix("קובץ PDF\u{200F} · 3 עמודים · "))
        #expect(file.details.hasSuffix(" ק״ב"))
        // The first slide on its page, for each place the writing room can go.
        #expect(Set(file.previews.keys) == Set(Margin.choices))
        let alone = try #require(file.previews[Margin.none]), left = try #require(file.previews[.left])
        #expect(abs(alone.size.height / alone.size.width - 432.0 / 768) < 0.01)
        #expect(abs(left.size.height / left.size.width - 288.0 / 768) < 0.01) // half as wide again, and as high
        #expect(try PickedFile(pdf([Self.slide], name: "אחד.pdf")).details.hasPrefix("קובץ PDF\u{200F} · עמוד אחד · "))

        let garbage = files.appending(path: "garbage.pdf")
        try Data("not a PDF".utf8).write(to: garbage)
        let error = #expect(throws: (any Error).self) { try PickedFile(garbage) }
        #expect(error?.localizedDescription == "הקובץ לא נפתח")
    }

    @Test func slidesArrivingWhileTheStudentWritesLeaveTheInkAlone() async throws {
        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: try slides(12), options: options())
        let first = try #require(store.notebook(job.notebookID)?.pages.first?.id)

        // The student opens the notebook on its first slide and writes in the margin.
        let view = NotebookCanvasView(store: store, notebookID: job.notebookID)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        let canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        canvas.drawing = testInk(at: CGPoint(x: 40, y: 100))
        view.canvasViewDrawingDidChange(canvas)
        let stroke = canvas.drawing.strokes[0].renderBounds

        // The other slides arrive under the pen.
        await job.task?.value
        view.reload()
        #expect(canvas.drawing.strokes.count == 1)
        #expect(canvas.drawing.strokes[0].renderBounds == stroke) // where it was drawn
        #expect(abs(canvas.contentSize.height / canvas.zoomScale - (12 * 432 + 11 * 24)) < 1) // twelve slides to scroll; the page that waits comes when the end is near
        view.leave()
        let fresh = NotebookStore(directory: dir)
        #expect(fresh.notebook(job.notebookID)?.pages.map { fresh.drawing(notebook: job.notebookID, page: $0.id).strokes.count }
                == [1] + Array(repeating: 0, count: 11))
        #expect(fresh.notebook(job.notebookID)?.pages.first?.id == first)
    }

    @Test func aSlidePageIsDrawnWithItsSlideBesideTheWritingRoom() async throws {
        let store = NotebookStore(directory: dir)
        let job = try store.importPDF(at: try slides(1), options: options(.side))
        await job.task?.value
        let page = try #require(store.notebook(job.notebookID)?.pages.first)
        let background = try #require(page.background)
        let source = try #require(store.sourceDocument(notebook: job.notebookID, source: background.source))
        let image = PageImage.image(page, ink: PKDrawing(), source: source, width: 768, scale: 1)
        let cg = try #require(image.cgImage)
        func blue(atX x: Int, y: Int) throws -> CGFloat {
            var pixel = [UInt8](repeating: 0, count: 4)
            let ctx = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(cg, in: CGRect(x: -x, y: y - cg.height + 1, width: cg.width, height: cg.height))
            return CGFloat(pixel[2]) / 255
        }
        // The slide (dark blue) is at the right, where a right-to-left page starts; the margin
        // to its left, and the page under the slide, are paper.
        #expect(try blue(atX: 600, y: 100) < 0.5)
        #expect(try blue(atX: 150, y: 100) > 0.9)
        #expect(try blue(atX: 600, y: 400) > 0.9)
    }
    #endif
}
