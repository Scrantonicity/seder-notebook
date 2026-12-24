import Foundation
import Testing
@testable import SederNotebook

struct PageRangeTests {
    @Test func pagesAreAskedForAsAPersonWritesThem() {
        #expect(PageRange.places("1-5, 8, 11-13", of: 13) == [0, 1, 2, 3, 4, 7, 10, 11, 12])
        // Out of order, twice, and with every sign that says "to" or "and".
        #expect(PageRange.places("3,1-2,2", of: 3) == [0, 1, 2])
        #expect(PageRange.places("2–3; 5־6", of: 6) == [1, 2, 4, 5])
        #expect(PageRange.places("5-3", of: 6) == [2, 3, 4])
        #expect(PageRange.places(" 4 ,", of: 6) == [3])
        // What is not a page of the file is said, not guessed at.
        for wrong in ["", " , ", "0", "7", "2-9", "1-2-3", "-3", "3-", "שלוש", "99999999999999999999"] {
            #expect(PageRange.places(wrong, of: 6) == nil, "\(wrong)")
        }
    }

    @MainActor @Test func pagesThatDidNotReadAreSaid() {
        #expect(Words.unread([3], ofOne: true) == "עמוד 3 לא נקרא, והוא בקובץ בלי הכתב. במחברת לא השתנה כלום.")
        #expect(Words.unread([3, 7], ofOne: true).hasPrefix("עמודים 3, 7 לא נקראו"))
        #expect(Words.unread([3, 3], ofOne: false).hasPrefix("2 עמודים לא נקראו"))
    }
}

#if canImport(UIKit)
import AVFoundation
import PDFKit
import PencilKit
import UIKit

/// What goes out of the app: every page that was asked for, as it was written, in files that
/// do not cover one another.
@MainActor
struct ExportTests {
    let dir = tempDirectory()

    /// Three pages: ink and typed text on the first, ink on the others, a photo's weight in it.
    /// Three pages with ink, and on the first a text and a picture: a photo, or `drawn` in flat colours.
    private func lecture(_ store: NotebookStore, title: String = "הסתברות", drawn: Bool = false) throws -> Notebook {
        let notebook = store.create(title: title, paper: .lined)
        for _ in 0..<2 { store.addPage(to: notebook.id) }
        let made = try #require(store.notebook(notebook.id))
        for page in made.pages { store.save(testInk(), notebook: made.id, page: page.id) }
        let file = try store.addPicture(drawn ? Self.blocks() : Self.photo(), notebook: made.id)
        store.save([PageElement(frame: CGRect(x: 100, y: 500, width: 400, height: 40), kind: .text(TextBody(string: "Central limit theorem"))),
                    PageElement(frame: CGRect(x: 100, y: 600, width: 450, height: 300), kind: .picture(PictureBody(file: file)))],
                   notebook: made.id, page: made.pages[0].id)
        return made
    }

    /// Light that changes slowly, with a little noise in every pixel, as a camera sees it.
    private static func photo(_ width: Int = 900, _ height: Int = 600) throws -> Data {
        var seed: UInt32 = 7
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let noise = Int(seed >> 28)
                let at = (y * width + x) * 4
                pixels[at] = UInt8(60 + x * 120 / width + noise)
                pixels[at + 1] = UInt8(80 + y * 100 / height + noise)
                pixels[at + 2] = UInt8(150 - x * 60 / width + noise)
            }
        }
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let image = try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
        return try #require(UIImage(cgImage: image).pngData())
    }

    /// Flat colours with sharp edges, as in a screenshot or a chart: heavier as a JPEG.
    private static func blocks() throws -> Data {
        try #require(UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600)).image { context in
            for x in stride(from: 0, to: 900, by: 60) {
                for y in stride(from: 0, to: 600, by: 60) {
                    UIColor(hue: CGFloat((x * 7 + y * 3) % 256) / 255, saturation: 0.5, brightness: 0.8, alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: 60, height: 60))
                }
            }
        }.pngData())
    }

    /// Asked to be lighter, a file is never heavier.
    @Test func aPictureOfFlatColoursIsNotPackedIntoAHeavierOne() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = try lecture(store, drawn: true)
        var sizes: [Int] = []
        for weight in [ExportOptions.Weight.full, .medium, .small] {
            sizes.append(try bytes(try await ExportJob([notebook], options: ExportOptions(weight: weight), store: store).files().urls[0]))
        }
        #expect(sizes[1] <= sizes[0] && sizes[2] <= sizes[0], "\(sizes)")
    }

    private func bytes(_ url: URL) throws -> Int { try #require(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize) }

    @Test func aLighterPDFKeepsEveryPageAndTheTypedText() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = try lecture(store)
        var sizes: [Int] = []
        for weight in [ExportOptions.Weight.full, .medium, .small] {
            let made = try await ExportJob([notebook], options: ExportOptions(weight: weight), store: store).files()
            #expect(made.urls.map(\.lastPathComponent) == ["הסתברות.pdf"])
            #expect(made.unread.isEmpty)
            let pdf = try #require(PDFDocument(url: made.urls[0]))
            #expect(pdf.pageCount == 3)
            #expect(pdf.page(at: 0)?.string?.contains("Central limit theorem") == true, "\(weight)")
            #expect(pdf.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 768, height: 1086))
            // The ink is in it: the page is darker where the pen went.
            let picture = try #require(pdf.page(at: 1)).thumbnail(of: CGSize(width: 768, height: 1086), for: .mediaBox)
            #expect(try darkest(picture, CGRect(x: 195, y: 110, width: 10, height: 20)) < 0.5, "\(weight)")
            sizes.append(try bytes(made.urls[0]))
        }
        #expect(sizes[0] > sizes[1] && sizes[1] > sizes[2], "\(sizes)")
    }

    /// Lighter is only the pictures: a page of ink alone is the same file in every size.
    @Test func theInkIsNeverMadeLighter() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = try lecture(store)
        var pages: [Data] = []
        for weight in ExportOptions.Weight.allCases {
            let made = try await ExportJob([notebook], pages: [notebook.pages[1].id], options: ExportOptions(weight: weight), store: store).files()
            let page = try #require(PDFDocument(url: made.urls[0])?.page(at: 0))
            pages.append(try #require(page.thumbnail(of: CGSize(width: 1536, height: 2172), for: .mediaBox).pngData()))
        }
        #expect(Set(pages).count == 1)
    }

    /// The border takes nothing off the page and leaves the sheet as large as it was.
    @Test func aPageInAWhiteBorderIsWholeOnTheSameSheet() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "שוליים", paper: .grid)
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        func picture(edges: Bool) async throws -> UIImage {
            let made = try await ExportJob([notebook], options: ExportOptions(edges: edges), store: store).files()
            let page = try #require(PDFDocument(url: made.urls[0])?.page(at: 0))
            #expect(page.bounds(for: .mediaBox).size == PageGeometry.size)
            return page.thumbnail(of: PageGeometry.size, for: .mediaBox)
        }
        let whole = try await picture(edges: false), bordered = try await picture(edges: true)
        let corner = CGRect(x: 2, y: 2, width: 34, height: 50), ink = CGRect(x: 195, y: 110, width: 10, height: 20)
        #expect(try darkest(whole, corner) < 0.98 && darkest(bordered, corner) > 0.99)
        // The same ink, nine tenths of the way out from the middle.
        let moved = ink.applying(CGAffineTransform(translationX: PageGeometry.size.width * 0.05, y: PageGeometry.size.height * 0.05).scaledBy(x: 0.9, y: 0.9))
        #expect(try darkest(whole, ink) < 0.5 && darkest(bordered, moved) < 0.5)
    }

    @Test func whatWasTypedGoesOutToBeEdited() async throws {
        let store = NotebookStore(directory: dir)
        let typed = store.create(title: "מושגים"), empty = store.create(title: "ריק")
        store.addPage(to: typed.id)
        let pages = try #require(store.notebook(typed.id)).pages
        func text(_ string: String, y: CGFloat) -> PageElement {
            PageElement(frame: CGRect(x: 60, y: y, width: 600, height: 60), kind: .text(TextBody(string: string, rightToLeft: true)))
        }
        // Read from the top down, whatever was typed first.
        store.save([text("גמישות הביקוש", y: 400), text("עודף הצרכן", y: 100)], notebook: typed.id, page: pages[0].id)
        store.save([text("שיווי משקל", y: 100)], notebook: typed.id, page: pages[1].id)
        store.save(testInk(), notebook: empty.id, page: empty.pages[0].id)

        let made = try await ExportJob([typed, empty], options: ExportOptions(kind: .text), store: store).files()
        #expect(made.urls.map(\.lastPathComponent) == ["מושגים.rtf"] && made.untyped == [empty.id] && made.unread.isEmpty)
        let read = try NSAttributedString(url: made.urls[0], options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        #expect(read.string.split(whereSeparator: \.isNewline) == ["עודף הצרכן", "גמישות הביקוש", "שיווי משקל"], "\(read.string)")
        #expect((read.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.baseWritingDirection == .rightToLeft)
    }

    @Test func theRecordingsGoWithThePDFInOneZip() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = try lecture(store), silent = try lecture(store, title: "בלי הקלטה")
        let folder = store.audioFolder(notebook.id), sound = RecordingBook.Sound(id: UUID(), file: "one.caf", seconds: 1)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try autoreleasepool {
            let second = tone(frames: 48_000)
            try AVAudioFile(forWriting: folder.appending(path: sound.file), settings: second.format.settings).write(from: second)
        }
        let recording = RecordingBook.Recording(title: "שיעור 1", made: .now, clips: [.init(sound: sound.id, from: 0, to: 1)])
        try JSONEncoder().encode(RecordingBook(recordings: [recording], sounds: [sound])).write(to: folder.appending(path: "recordings.json"))

        let made = try await ExportJob([notebook, silent], options: ExportOptions(recordings: true), store: store).files()
        // A notebook without recordings stays the PDF it is.
        #expect(made.urls.map(\.lastPathComponent) == ["הסתברות.zip", "בלי הקלטה.pdf"])
        let zip = try Data(contentsOf: made.urls[0])
        #expect(zip.starts(with: Data("PK".utf8)))
        for name in ["הסתברות.pdf", "שיעור 1.m4a"] { #expect(zip.range(of: Data(name.utf8)) != nil || zip.range(of: Data(name.decomposedStringWithCanonicalMapping.utf8)) != nil, "\(name)") }
        // Without the recordings, the PDF alone.
        #expect(try await ExportJob([notebook], store: store).files().urls.map(\.lastPathComponent) == ["הסתברות.pdf"])
    }

    @Test func aPDFWithAPasswordOpensOnlyWithIt() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = try lecture(store)
        let made = try await ExportJob([notebook], options: ExportOptions(password: "exam-2025"), store: store).files()
        let pdf = try #require(PDFDocument(url: made.urls[0]))
        #expect(pdf.isLocked)
        #expect(!pdf.unlock(withPassword: "exam"))
        #expect(pdf.unlock(withPassword: "exam-2025"))
        #expect(pdf.pageCount == 3 && pdf.page(at: 0)?.string?.contains("Central limit theorem") == true)
        // One that a PDF cannot hold makes no file, rather than one that nothing opens.
        for wrong in ["סיסמה", "a b", String(repeating: "a", count: 33)] {
            #expect(!ExportOptions.takes(wrong))
            #expect(throws: (any Error).self) { try ExportJob([notebook], options: ExportOptions(password: wrong), store: store).write() }
        }
    }

    @Test func picturesAreOneForEachPageUnderThePagesOwnNumbers() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = try lecture(store)
        let two = [notebook.pages[2].id, notebook.pages[0].id]
        for (kind, end) in [(ExportOptions.Kind.png, "png"), (.jpeg, "jpg")] {
            let made = try await ExportJob([notebook], pages: two, options: ExportOptions(kind: kind), store: store).files()
            #expect(made.urls.map(\.lastPathComponent) == ["הסתברות – עמוד 1.\(end)", "הסתברות – עמוד 3.\(end)"])
            let picture = try #require(UIImage(contentsOfFile: made.urls[0].path(percentEncoded: false))?.cgImage)
            #expect(picture.width == 2304 && picture.height == 3258)
        }
        // One page alone needs no number.
        let one = try await ExportJob([notebook], pages: [two[1]], options: ExportOptions(kind: .png), store: store).files()
        #expect(one.urls.map(\.lastPathComponent) == ["הסתברות.png"])
    }

    @Test func thePapersLinesStayHomeWhenAsked() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "ריק", paper: .grid)
        func marks(_ lines: Bool) async throws -> CGFloat {
            let made = try await ExportJob([notebook], options: ExportOptions(kind: .png, lines: lines), store: store).files()
            return try darkest(try #require(UIImage(contentsOfFile: made.urls[0].path(percentEncoded: false))), CGRect(x: 300, y: 1200, width: 200, height: 200))
        }
        #expect(try await marks(true) < 0.98)
        #expect(try await marks(false) > 0.99)
        // The notebook's own paper is as it was.
        #expect(store.notebook(notebook.id)?.pages[0].paper == .grid)
    }

    /// An open strip leaves a frame and shows the ink under it; a covering one hides it.
    @Test(arguments: [(ExportOptions.Tapes.asIs, false), (.asIs, true), (.covered, true), (.open, false)])
    func aStripGoesOutAsAsked(tapes: ExportOptions.Tapes, openOnPage: Bool) async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "הסתברות", paper: .blank)
        let page = notebook.pages[0].id
        store.save(testInk(), notebook: notebook.id, page: page)
        // The test's ink runs by (200, 120).
        var strip = try #require(TapeBody.laid(along: [CGPoint(x: 120, y: 120), CGPoint(x: 320, y: 120)], width: 60, colour: [1, 0.9, 0.5, 1], pattern: .plain))
        strip = PageElements.opened([strip], openOnPage)[0]
        store.save([strip], notebook: notebook.id, page: page)
        let made = try await ExportJob([notebook], options: ExportOptions(kind: .png, tapes: tapes), store: store).files()
        #expect(made.taped)
        let picture = try #require(UIImage(contentsOfFile: made.urls[0].path(percentEncoded: false)))
        let place = CGRect(x: 195, y: 110, width: 10, height: 20).applying(CGAffineTransform(scaleX: picture.size.width / 768, y: picture.size.width / 768))
        let shows = switch tapes { case .asIs: openOnPage; case .covered: false; case .open: true }
        let inkIsSeen = try darkest(picture, place) < 0.5
        #expect(inkIsSeen == shows, "\(tapes) \(openOnPage)")
    }

    @Test func notebooksOfOneNameAreFilesOfTheirOwn() async throws {
        let store = NotebookStore(directory: dir)
        let notebooks = [store.create(title: "אלגברה: א/ב"), store.create(title: "אלגברה: א/ב"), store.create(title: " ")]
        let job = ExportJob(notebooks, store: store)
        #expect(job.count == 3)
        let made = try await job.files()
        #expect(made.urls.map(\.lastPathComponent) == ["אלגברה אב.pdf", "אלגברה אב 2.pdf", "מחברת.pdf"])
        #expect(Set(made.urls).count == 3)
        // Made again while the first ones are still being sent: they are not written over.
        let again = try await job.files()
        #expect(Set(again.urls).isDisjoint(with: made.urls))
        #expect(FileManager.default.fileExists(atPath: made.urls[0].path(percentEncoded: false)))
    }

    /// A page whose file is damaged goes out without its ink, and is never passed over in silence.
    @Test func aPageThatDoesNotReadIsReported() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = try lecture(store)
        let ink = store.files(notebook: notebook.id, page: notebook.pages[1].id).url(.ink)
        let damaged = Data(repeating: 7, count: 4000)
        try damaged.write(to: ink)
        let made = try await ExportJob([notebook], store: store).files()
        #expect(made.unread == [2])
        #expect(PDFDocument(url: made.urls[0])?.pageCount == 3)
        #expect(try Data(contentsOf: ink) == damaged) // its file stays as it was
        _ = try PDFExport.write(notebook, store: store)
        #expect(store.lastError == Words.unread([2], ofOne: true))
    }

    @Test func anExportThatWasLeftStops() async throws {
        let store = NotebookStore(directory: dir)
        let job = ExportJob([try lecture(store)], store: store)
        let work = Task { try await job.files() }
        work.cancel()
        await #expect(throws: CancellationError.self) { try await work.value }
        #expect(throws: (any Error).self) { try ExportJob([], store: store).write() }
    }

    /// How dark the darkest pixel in `area` of the image's pixels is, from 0 to 1.
    private func darkest(_ image: UIImage, _ area: CGRect) throws -> CGFloat {
        let scaled = CGRect(x: area.minX * image.scale, y: area.minY * image.scale, width: area.width * image.scale, height: area.height * image.scale)
        let cut = try #require(image.cgImage?.cropping(to: scaled))
        var pixels = [UInt8](repeating: 0, count: cut.width * cut.height * 4)
        let context = try #require(CGContext(data: &pixels, width: cut.width, height: cut.height, bitsPerComponent: 8, bytesPerRow: cut.width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cut, in: CGRect(x: 0, y: 0, width: cut.width, height: cut.height))
        let sums: [Int] = stride(from: 0, to: pixels.count, by: 4).map { i in Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2]) }
        return CGFloat(sums.min() ?? 765) / 765
    }
}
#endif
