#if canImport(UIKit)
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// A picture's pixels as red, green, blue and alpha bytes, row by row from the top.
nonisolated struct Pixels {
    let width: Int
    let height: Int
    /// Pixels to the point.
    let scale: CGFloat
    let bytes: [UInt8]

    init(_ image: UIImage) throws {
        try self.init(try #require(image.cgImage), scale: image.scale)
    }

    init(_ image: CGImage, scale: CGFloat = 1) throws {
        (width, height, self.scale) = (image.width, image.height, scale)
        let ctx = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        bytes = Array(UnsafeBufferPointer(start: try #require(ctx.data).assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    /// Red, green and blue in 0...1 at a place given in points.
    func colour(_ x: CGFloat, _ y: CGFloat) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let at = (min(height - 1, max(0, Int(y * scale))) * width + min(width - 1, max(0, Int(x * scale)))) * 4
        return (CGFloat(bytes[at]) / 255, CGFloat(bytes[at + 1]) / 255, CGFloat(bytes[at + 2]) / 255)
    }

    func shade(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        let c = colour(x, y)
        return (c.r + c.g + c.b) / 3
    }

    /// How many pixels in `rect` (in points) are far from `paper`'s shade: something is drawn there.
    func marks(in rect: CGRect, paper: CGFloat = 1) -> Int {
        let (left, right) = (max(0, Int(rect.minX * scale)), min(width, Int(rect.maxX * scale)))
        let (top, bottom) = (max(0, Int(rect.minY * scale)), min(height, Int(rect.maxY * scale)))
        let (paper, far) = (Int(paper * 765), 230) // three bytes summed; 0.3 of their range
        return bytes.withUnsafeBufferPointer { bytes in
            var count = 0
            for y in top..<bottom {
                var at = (y * width + left) * 4
                for _ in left..<right {
                    if abs(Int(bytes[at]) + Int(bytes[at + 1]) + Int(bytes[at + 2]) - paper) > far { count += 1 }
                    at += 4
                }
            }
            return count
        }
    }

    /// How many pixels differ from `other`'s, of the same size, by more than a shade in any colour.
    func differing(from other: Pixels) -> Int {
        bytes.withUnsafeBufferPointer { mine in
            other.bytes.withUnsafeBufferPointer { theirs in
                var count = 0
                for at in stride(from: 0, to: min(mine.count, theirs.count), by: 4)
                where abs(Int(mine[at]) - Int(theirs[at])) > 40 || abs(Int(mine[at + 1]) - Int(theirs[at + 1])) > 40
                    || abs(Int(mine[at + 2]) - Int(theirs[at + 2])) > 40 { count += 1 }
                return count
            }
        }
    }
}

/// Typed text and pictures are part of how a page looks, wherever a page is drawn: behind the
/// ink on screen, in the small pictures, in an exported PDF. A page that has none looks as it
/// always did.
///
/// A page is drawn off the main actor too, and so are these, but for the tests that go through
/// the store: a test that holds the main actor while it draws would keep the canvas' own
/// timers, in the tests beside it, from running.
nonisolated struct ElementsRenderTests {
    let dir = tempDirectory()
    let box = CGRect(x: 100, y: 200, width: 400, height: 40)

    private func blank(_ color: PaperColor = .white) -> Page { Page(id: UUID(), paper: .blank, paperColor: color) }
    private func text(_ string: String, rightToLeft: Bool? = nil, in frame: CGRect? = nil, z: Int = 0) -> PageElement {
        PageElement(frame: frame ?? box, kind: .text(TextBody(string: string, size: 22, rightToLeft: rightToLeft)), z: z)
    }
    /// The page at its own size, a pixel to the point.
    private func picture(of page: Page, _ elements: [PageElement], ink: PKDrawing = PKDrawing(), media: URL? = nil) throws -> Pixels {
        try Pixels(PageImage.image(page, ink: ink, source: nil, elements: elements, media: media, width: 768, scale: 1))
    }

    /// A folder of pictures, each of one colour, and their names.
    private func media(_ reds: CGFloat...) throws -> (folder: URL, names: [String]) {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let names = try reds.map { red in
            let file = try PictureFile(testPicture(60, 30, red: red))
            try file.data.write(to: dir.appending(path: file.name))
            return file.name
        }
        return (dir, names)
    }

    @MainActor private func thumbnail(_ thumbnails: Thumbnails, notebook: UUID, page: UUID, width: CGFloat) async throws -> UIImage {
        for _ in 0..<500 {
            if let image = thumbnails.image(notebook: notebook, page: page, width: width) { return image }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CancellationError()
    }

    // MARK: A page without elements

    @Test func aPageWithoutElementsIsDrawnAsItAlwaysWas() async throws {
        let ink = await testInk()
        for color in [PaperColor.cream, .dark] {
            let page = Page(id: UUID(), paper: .lined, paperColor: color)
            // The page as it was drawn before there were elements: its paper, and its ink over it.
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            format.opaque = true
            let before = UIGraphicsImageRenderer(size: CGSize(width: 384, height: 543), format: format).image { context in
                let ctx = context.cgContext
                ctx.setFillColor(color.fill.cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: 384, height: 543))
                ctx.scaleBy(x: 0.5, y: 0.5)
                PaperRenderer.draw(page.paper, color: color, in: ctx, size: page.size)
                let rect = CGRect(origin: .zero, size: page.size)
                var strokes = UIImage()
                UITraitCollection(userInterfaceStyle: color.isDark ? .dark : .light).performAsCurrent { strokes = ink.image(from: rect, scale: 1) }
                strokes.draw(in: rect)
            }
            let expected = try Pixels(before).bytes
            #expect(try Pixels(PageImage.image(page, ink: ink, source: nil, width: 384, scale: 2)).bytes == expected)
            #expect(try Pixels(PageImage.image(page, ink: ink, source: nil, elements: [], media: dir, width: 384, scale: 2)).bytes == expected)
        }
    }

    @MainActor @Test func anEmptyElementsFileChangesNothingInTheSmallPicture() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let (plain, emptied) = (notebook.pages[0].id, try #require(store.addPage(to: notebook.id)))
        for page in [plain, emptied] { store.save(testInk(), notebook: notebook.id, page: page) }
        store.save([text("נמחק")], notebook: notebook.id, page: emptied)
        store.save([], notebook: notebook.id, page: emptied)

        let thumbnails = Thumbnails(store: store)
        let first = try await thumbnail(thumbnails, notebook: notebook.id, page: plain, width: 384)
        let second = try await thumbnail(thumbnails, notebook: notebook.id, page: emptied, width: 384)
        #expect(try Pixels(first).bytes == Pixels(second).bytes)
    }

    // MARK: Text

    @Test func aTextIsDrawnInItsBoxFromItsSide() throws {
        let (left, right) = (CGRect(x: 100, y: 200, width: 150, height: 40), CGRect(x: 350, y: 200, width: 150, height: 40))
        let hebrew = try picture(of: blank(), [text("שלום")])
        #expect(hebrew.marks(in: right) > 20)
        #expect(hebrew.marks(in: left) == 0)
        let english = try picture(of: blank(), [text("Hello")])
        #expect(english.marks(in: left) > 20)
        #expect(english.marks(in: right) == 0)
        // The student's choice of side stands against the letters.
        #expect(try picture(of: blank(), [text("שלום", rightToLeft: false)]).marks(in: right) == 0)
        #expect(try picture(of: blank(), [text("Hello", rightToLeft: true)]).marks(in: left) == 0)
        // Nothing is drawn anywhere else on the page.
        for drawn in [hebrew, english] {
            #expect(drawn.marks(in: CGRect(x: 0, y: 0, width: 768, height: 195)) == 0)
            #expect(drawn.marks(in: CGRect(x: 0, y: 245, width: 768, height: 841)) == 0)
            #expect(drawn.marks(in: CGRect(x: 0, y: 195, width: 98, height: 50)) == 0)
            #expect(drawn.marks(in: CGRect(x: 502, y: 195, width: 266, height: 50)) == 0)
        }
    }

    @Test func hebrewEnglishAndDigitsInOneLineTakeTheirPlaces() throws {
        func places(_ string: String, rightToLeft: Bool, _ parts: String...) -> [CGRect] {
            let layout = TextLayout(TextBody(string: string, size: 22, rightToLeft: rightToLeft), width: 400)
            return parts.map { layout.rect(of: (string as NSString).range(of: $0)) }
        }
        // From the right: the Hebrew word first, and the English with its number after it
        // reads on to the left as one piece, left to right inside.
        var r = places("שלום abc 123", rightToLeft: true, "שלום", "abc", "123")
        #expect(r[0].minX > r[2].maxX - 1 && r[2].minX > r[1].maxX - 1)
        #expect(abs(r[0].maxX - 400) < 1) // flush at the right
        // From the left: the same order of reading, begun at the left edge.
        r = places("שלום abc 123", rightToLeft: false, "שלום", "abc", "123")
        #expect(r[0].maxX < r[1].minX + 1 && r[1].maxX < r[2].minX + 1)
        #expect(abs(r[0].minX) < 1)

        // A number inside a Hebrew sentence stays between its words, whichever side the lines start at.
        for side in [true, false] {
            r = places("מחיר 12 שקלים", rightToLeft: side, "מחיר", "12", "שקלים")
            #expect(r[0].minX > r[1].maxX - 1 && r[1].minX > r[2].maxX - 1)
            #expect(side ? abs(r[0].maxX - 400) < 1 : abs(r[2].minX) < 1)
        }
        // An English sentence with a Hebrew word in it, begun at the left.
        r = places("mean of מדגם is 4.5", rightToLeft: false, "mean", "מדגם", "4.5")
        #expect(r[0].maxX < r[1].minX + 1 && r[1].maxX < r[2].minX + 1)
        // And begun at the right: the English still reads left to right, piece by piece from the right.
        r = places("mean of מדגם is 4.5", rightToLeft: true, "mean", "מדגם", "4.5")
        #expect(r[0].minX > r[1].maxX - 1 && r[1].minX > r[2].maxX - 1)
        // All of these are one line.
        #expect(Set(r.map(\.minY)).count == 1)
    }

    @Test func aLongTextWrapsInItsBoxAndIsNeverCutAtItsFoot() throws {
        let long = String(repeating: "משפט הגבול המרכזי ", count: 12)
        let layout = TextLayout(TextBody(string: long, size: 22), width: 400)
        #expect(layout.height > 100)
        #expect(TextLayout(TextBody(string: "שורה", size: 22), width: 400).height < 40)
        #expect(TextLayout(TextBody(string: "שורה", size: 32), width: 400).height > TextLayout(TextBody(string: "שורה", size: 16), width: 400).height)
        // The box is 40 high and the text much more: every line is drawn, inside the box's width.
        let drawn = try picture(of: blank(), [text(long)])
        #expect(drawn.marks(in: CGRect(x: 100, y: 200 + layout.height - 30, width: 400, height: 30)) > 20)
        #expect(drawn.marks(in: CGRect(x: 0, y: 0, width: 98, height: 1086)) == 0)
        #expect(drawn.marks(in: CGRect(x: 502, y: 0, width: 266, height: 1086)) == 0)
    }

    @Test func onDarkPaperBlackTextIsLightAsInkIs() throws {
        let dark = try picture(of: blank(.dark), [text("שלום")])
        #expect(dark.shade(10, 10) < 0.2)
        #expect(dark.marks(in: box, paper: 0) > 20) // light letters
        // A colour of its own stays a colour: red on light paper is still mostly red on dark.
        let red = PageImage.colour([0.9, 0.1, 0.1, 1], dark: true)
        var (r, g, b): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        red.getRed(&r, green: &g, blue: &b, alpha: nil)
        #expect(r > g + 0.3 && r > b + 0.3)
        #expect(PageImage.colour([0.9, 0.1, 0.1, 1], dark: false) == UIColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1))
        _ = PageImage.colour([], dark: false) // a list cut short is black, not a crash
    }

    // MARK: Pictures

    @Test func picturesAreDrawnInTheirOrderUnderTheInk() async throws {
        let (folder, names) = try media(0.9, 0.1)
        let low = PageElement(frame: CGRect(x: 100, y: 300, width: 200, height: 100), kind: .picture(PictureBody(file: names[0])), z: 0)
        let high = PageElement(frame: CGRect(x: 200, y: 350, width: 200, height: 100), kind: .picture(PictureBody(file: names[1])), z: 1)
        // A pen line across the first picture.
        let ink = await testInk(at: CGPoint(x: 110, y: 320), to: CGPoint(x: 190, y: 320))

        // Given in either order, the higher one lies over the lower.
        for elements in [[low, high], [high, low]] {
            let drawn = try picture(of: blank(), elements, ink: ink, media: folder)
            #expect(abs(drawn.colour(150, 340).r - 0.9) < 0.08 && abs(drawn.colour(150, 340).b - 0.7) < 0.08)
            #expect(abs(drawn.colour(250, 375).r - 0.1) < 0.08) // where they overlap
            #expect(abs(drawn.colour(350, 425).r - 0.1) < 0.08)
            #expect(drawn.shade(50, 340) > 0.98 && drawn.shade(150, 420) > 0.98) // paper around them
            #expect((317...323).contains { drawn.shade(150, CGFloat($0)) < 0.35 }) // the ink is on top
        }
        // A text over a picture is read on it.
        let caption = text("כיתוב", in: CGRect(x: 100, y: 330, width: 200, height: 40), z: 5)
        #expect(try picture(of: blank(), [caption, low], media: folder).marks(in: CGRect(x: 200, y: 330, width: 100, height: 40), paper: 0.667) > 20)
    }

    @Test func aPictureWhoseFileIsGoneShowsItsPlace() throws {
        let missing = PageElement(frame: CGRect(x: 100, y: 300, width: 200, height: 100), kind: .picture(PictureBody(file: "ab12.png")))
        for folder in [dir, nil] {
            let drawn = try picture(of: blank(), [missing], media: folder)
            #expect(drawn.shade(200, 350) < 0.98)
            #expect(drawn.shade(50, 350) > 0.98)
        }
    }

    // MARK: Wherever a page is drawn

    /// What lies behind the canvas is drawn into a plain bitmap turned to page space, off the
    /// main actor. It must come out as the small pictures do: upright, each thing in its place.
    @Test func theBackgroundBehindTheCanvasShowsTheElements() async throws {
        let (folder, names) = try media(0.9)
        let page = blank()
        let elements = [text("שלום abc 123"), text("Second line", in: CGRect(x: 100, y: 600, width: 400, height: 40)),
                        PageElement(frame: CGRect(x: 100, y: 300, width: 200, height: 100), kind: .picture(PictureBody(file: names[0])))]
        let expected = try picture(of: page, elements, media: folder)

        let behind = try await Task.detached {
            let ctx = try #require(CGContext(data: nil, width: 768, height: 1086, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
            ctx.translateBy(x: 0, y: 1086)
            ctx.scaleBy(x: 1, y: -1)
            PageImage.drawBackground(page, source: nil, elements: elements, media: folder, in: ctx)
            return try #require(ctx.makeImage())
        }.value
        let drawn = try Pixels(behind)
        #expect(abs(drawn.colour(200, 350).r - 0.9) < 0.08)
        #expect(drawn.marks(in: box) > 50 && drawn.marks(in: CGRect(x: 100, y: 600, width: 400, height: 40)) > 50)
        // Pixel for pixel the same picture, but for a few along the edges of letters.
        #expect(drawn.differing(from: expected) < 50)
        // Without the elements the same call draws the bare page, as it did.
        #expect(expected.marks(in: CGRect(x: 0, y: 0, width: 768, height: 1086)) > 1000)
    }

    @MainActor @Test func theSmallPictureOfAPageShowsItsTextAndPictures() async throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א", paper: .blank)
        let page = notebook.pages[0].id
        let thumbnails = Thumbnails(store: store)
        let bare = try Pixels(try await thumbnail(thumbnails, notebook: notebook.id, page: page, width: 384))
        #expect(bare.marks(in: CGRect(x: 0, y: 0, width: 384, height: 543)) == 0)

        // A save of elements gives the page a new revision, and with it a new picture.
        let name = try store.addPicture(testPicture(60, 30, red: 0.9), notebook: notebook.id)
        store.save([text("שלום"), PageElement(frame: CGRect(x: 100, y: 300, width: 200, height: 100), kind: .picture(PictureBody(file: name)))],
                   notebook: notebook.id, page: page)
        #expect(thumbnails.image(notebook: notebook.id, page: page, width: 384) == nil)
        let drawn = try Pixels(try await thumbnail(thumbnails, notebook: notebook.id, page: page, width: 384))
        // The page at half size.
        #expect(drawn.marks(in: CGRect(x: 175, y: 100, width: 75, height: 20)) > 10)
        #expect(abs(drawn.colour(100, 175).r - 0.9) < 0.08)
    }

    @MainActor @Test func anExportedPDFHoldsTheTextAsTextAndThePicture() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "ייצוא", paper: .blank)
        let page = notebook.pages[0].id
        let name = try store.addPicture(testPicture(60, 30, red: 0.9), notebook: notebook.id)
        store.save(testInk(), notebook: notebook.id, page: page)
        store.save([text("Central limit theorem 2026"), text("משפט הגבול המרכזי", in: CGRect(x: 100, y: 500, width: 400, height: 40)),
                    PageElement(frame: CGRect(x: 100, y: 300, width: 200, height: 100), kind: .picture(PictureBody(file: name)))],
                   notebook: notebook.id, page: page)

        let url = try PDFExport.write(try #require(store.notebook(notebook.id)), store: store)
        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount == 1)
        // Text, not a picture of text: it can be selected and searched.
        let words = try #require(pdf.page(at: 0)?.string)
        #expect(words.contains("Central limit theorem 2026"))
        for word in ["משפט", "הגבול", "המרכזי"] { #expect(words.contains(word) || words.contains(String(word.reversed())), "\(word) in \(words)") }
        #expect(!pdf.findString("theorem", withOptions: []).isEmpty)

        let shown = try Pixels(try #require(pdf.page(at: 0)).thumbnail(of: CGSize(width: 768, height: 1086), for: .mediaBox))
        let scale = CGFloat(shown.width) / 768 / shown.scale
        #expect(abs(shown.colour(200 * scale, 350 * scale).r - 0.9) < 0.1)
        #expect(store.lastError == nil)
    }
}
#endif
