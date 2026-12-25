import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The words seen in pictures: which of them are seen, and where they lie on the page.
struct PictureWordsTests {
    private let words = PictureWords(words: [
        .init(string: "supply", frame: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.1)),
        .init(string: "and", frame: CGRect(x: 0.4, y: 0.1, width: 0.1, height: 0.1)),
        .init(string: "demand", frame: CGRect(x: 0.6, y: 0.8, width: 0.3, height: 0.1))
    ])

    @Test func lettersAreFoundInTheWordsTheyAreIn() throws {
        #expect(words.text == "supply and demand")
        let found = try #require(FoldedText(words.text).ranges(of: FoldedText("AND DEM")).first)
        #expect(words.frames(of: found) == words.words.dropFirst().map(\.frame))
        #expect(words.frames(of: NSRange(location: 0, length: 6)) == [words.words[0].frame])
        #expect(words.inside(CGRect(x: 0, y: 0, width: 1, height: 0.5)).text == "supply and")
        #expect(words.inside(nil) == words)
    }

    @Test func thePlaceOfAWordFollowsWhatWasDoneToThePicture() {
        let part = CGRect(x: 0.6, y: 0.8, width: 0.2, height: 0.1)
        func box(_ body: PictureBody, angle: CGFloat = 0) -> CGRect {
            var element = PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 200), kind: .picture(body))
            element.angle = angle
            let box = ElementGeometry.box(of: part, in: body, of: element)
            return CGRect(x: box.minX.rounded(), y: box.minY.rounded(), width: box.width.rounded(), height: box.height.rounded())
        }
        var body = PictureBody(file: "a.png")
        #expect(box(body) == CGRect(x: 220, y: 260, width: 40, height: 20))
        // A quarter clockwise: what was at the bottom is at the left.
        #expect(box(body, angle: 90) == CGRect(x: 120, y: 220, width: 20, height: 40))
        // Only the right half is shown, twice as wide; and then turned over from side to side.
        body.crop = CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        #expect(box(body) == CGRect(x: 140, y: 260, width: 80, height: 20))
        body.look = PictureLook()
        body.look?.mirrored = true
        #expect(box(body) == CGRect(x: 180, y: 260, width: 80, height: 20))
    }
}

#if canImport(UIKit)
import UIKit

extension PictureWordsTests {
    /// A notebook whose one page is a PDF with no text in it, and a picture that lies on the page.
    @MainActor private func notebook(drawing word: String? = nil) async throws -> (store: NotebookStore, notebook: Notebook, picture: PageElement, root: URL) {
        let root = tempDirectory(), into = root.appending(path: "in"), pdf = into.appending(path: "scan.pdf")
        let size = CGSize(width: 800, height: 400)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let seen = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            ((word ?? "") as NSString).draw(at: CGPoint(x: 80, y: 280), withAttributes: [.font: UIFont.systemFont(ofSize: 60)])
        }
        try FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).writePDF(to: pdf) { context in
            context.beginPage()
            seen.draw(at: .zero)
        }
        let store = NotebookStore(directory: root)
        let job = try store.importPDF(at: pdf, options: ImportOptions(title: "סריקה", margin: .none, blankAfterEach: false))
        await job.task?.value
        let made = try #require(store.notebook(job.notebookID))
        let file = try PictureFile(try #require(seen.pngData()))
        _ = try store.addPicture(file, notebook: made.id)
        let picture = PageElement(frame: CGRect(x: 40, y: 40, width: 400, height: 200), kind: .picture(PictureBody(file: file.name)))
        store.save([picture], notebook: made.id, page: made.pages[0].id)
        return (store, try #require(store.notebook(made.id)), picture, root)
    }

    /// Found from the moment they were read, never waited for, and read once.
    @MainActor @Test func wordsInAPictureAndOnAScannedPageAreFound() async throws {
        let (store, notebook, picture, root) = try await notebook()
        let place = FindNotebook(notebook, in: store.folder(notebook.id)), page = notebook.pages[0]
        let cache = root.appending(path: "find", directoryHint: .isDirectory), words = words
        let finder = Finder(cache: cache) { _ in words }
        #expect(await finder.hits("demand", in: place).isEmpty)
        #expect(await finder.look(through: place))
        #expect(await finder.look(through: place) == false)

        let hits = await finder.hits("demand", in: place)
        #expect(hits.map(\.piece) == [.scan, .picture(picture.id)])
        #expect(await finder.notebooks(with: "supply and", in: [place]) == [notebook.id])
        let rects = await finder.rects(of: hits, on: page, in: place.folder)
        let slide = try #require(page.background?.slideRect)
        let onPage = try #require(rects.first?.first), inPicture = try #require(rects.last?.first)
        #expect(abs(onPage.minX - (slide.minX + 0.6 * slide.width)) < 1 && abs(onPage.minY - (slide.minY + 0.8 * slide.height)) < 1)
        #expect(abs(inPicture.minX - 280) < 1 && abs(inPicture.minY - 200) < 1)

        // The app opened again reads them from the disk.
        let next = Finder(cache: cache) { _ in nil }
        #expect(await next.hits("demand", in: place) == hits)

        // What is cut off is not found, and the words under a picture are.
        var cut = picture, body = try #require(picture.picture)
        body.crop = CGRect(x: 0, y: 0, width: 1, height: 0.5)
        body.look = PictureLook()
        body.look?.caption = "עקומת הביקוש"
        cut.kind = .picture(body)
        store.save([cut], notebook: notebook.id, page: page.id)
        let later = FindNotebook(try #require(store.notebook(notebook.id)), in: place.folder)
        #expect(await finder.hits("demand", in: later).map(\.piece) == [.scan])
        #expect(await finder.hits("ביקוש", in: later).map(\.piece) == [.text(picture.id)])
        #expect(await finder.hits("supply", in: later).count == 2)
    }

    /// The simulator has no reader of its own on every machine.
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMULATOR_UDID"] == nil))
    func theSystemReadsAPicture() async throws {
        let (store, notebook, _, root) = try await notebook(drawing: "Elasticity")
        let place = FindNotebook(notebook, in: store.folder(notebook.id))
        let finder = Finder(cache: root.appending(path: "find", directoryHint: .isDirectory))
        await finder.prepare(place)
        let hits = await finder.hits("elasticity", in: place)
        #expect(hits.count == 2)
        let rect = try #require(await finder.rects(of: hits, on: notebook.pages[0], in: place.folder).last?.first)
        // Drawn from 80, 280 in 800 by 400, and the picture is half that size from 40, 40.
        #expect(abs(rect.minX - 80) < 10 && rect.minY > 170 && rect.maxY < 225)
    }
}
#endif
