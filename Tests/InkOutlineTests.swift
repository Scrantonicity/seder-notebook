#if canImport(UIKit)
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Writing in a file that goes out: each stroke a shape of its own, that looks as it did on the page.
@MainActor
struct InkOutlineTests {
    let dir = tempDirectory()

    /// A wavy line, as a hand makes it: wider here and narrower there.
    private func wave(_ ink: PKInk.InkType, _ colour: UIColor = .black, size: CGFloat, y: CGFloat = 120, from x: CGFloat = 100, long: CGFloat = 400,
                      mask: UIBezierPath? = nil, transform: CGAffineTransform = .identity) -> PKStroke {
        _ = macTestHostHasBundleID
        let points = (0...80).map { i in
            let part = CGFloat(i) / 80
            return PKStrokePoint(location: CGPoint(x: x + long * part, y: y + 10 * sin(part * 40)), timeOffset: Double(part),
                                 size: CGSize(width: size * (1 + 0.15 * sin(part * 9)), height: size), opacity: 1, force: 1, azimuth: 0.6, altitude: 1)
        }
        return PKStroke(ink: PKInk(ink, color: colour), path: PKStrokePath(controlPoints: points, creationDate: .now), transform: transform, mask: mask)
    }

    /// A straight line of an even colour.
    private func band(_ ink: PKInk.InkType, _ colour: UIColor, size: CGFloat, y: CGFloat) -> PKStroke {
        _ = macTestHostHasBundleID
        let points = (0...20).map { i in
            PKStrokePoint(location: CGPoint(x: 100 + CGFloat(i) * 20, y: y), timeOffset: Double(i) / 20, size: CGSize(width: size, height: size),
                          opacity: 1, force: 1, azimuth: 0.6, altitude: 1)
        }
        return PKStroke(ink: PKInk(ink, color: colour), path: PKStrokePath(controlPoints: points, creationDate: .now))
    }

    private struct Seen {
        let wide: Int, high: Int
        let pixels: [UInt8]

        init(_ image: CGImage) throws {
            (wide, high) = (image.width, image.height)
            var pixels = [UInt8](repeating: 0, count: wide * high * 4)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try #require(CGContext(data: &pixels, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4,
                                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
            self.pixels = pixels
        }

        func at(_ x: CGFloat, _ y: CGFloat) -> [Int] { // of a page 768 wide
            let scale = CGFloat(wide) / 768, i = (Int(y * scale) * wide + Int(x * scale)) * 4
            return pixels[i..<(i + 3)].map(Int.init)
        }

        /// How far all of it is from the paper, in each colour.
        func ink(on paper: [Int]) -> [Double] {
            (0..<3).map { c in stride(from: c, to: pixels.count, by: 4).reduce(0.0) { $0 + Double(abs(Int(pixels[$1]) - paper[c])) } }
        }
    }

    private func page(_ strokes: [PKStroke], _ colour: PaperColor = .white, asShapes: Bool) throws -> Seen {
        let page = Page(id: UUID(), paper: .blank, paperColor: colour), format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: PageGeometry.size, format: format).image {
            PageImage.draw(page, ink: PKDrawing(strokes: strokes), source: nil, strokes: asShapes, in: $0.cgContext)
        }
        return try Seen(try #require(image.cgImage))
    }

    private func near(_ a: [Int], _ b: [Int], _ by: Int) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= by } }

    // MARK: As it was on the page

    nonisolated enum Pen: CaseIterable { case fine, broad, even, fountain, marker, broadMarker }

    @Test(arguments: Pen.allCases, [PaperColor.white, .dark])
    func everyPenLooksAsPencilKitDrawsIt(_ pen: Pen, _ paper: PaperColor) throws {
        let (ink, size): (PKInk.InkType, CGFloat) = switch pen {
        case .fine: (.pen, 2.8)
        case .broad: (.pen, 5)
        case .even: (.monoline, 3)
        case .fountain: (.fountainPen, 5)
        case .marker: (.marker, 10)
        case .broadMarker: (.marker, 24)
        }
        let colour: UIColor = ink == .marker ? UIColor(red: 1, green: 0.8, blue: 0, alpha: 0.4) : .black
        let strokes = [wave(ink, colour, size: size)], ground = try page([], paper, asShapes: true).at(5, 5)
        let picture = try page(strokes, paper, asShapes: false).ink(on: ground), shapes = try page(strokes, paper, asShapes: true).ink(on: ground)
        let most = try #require(picture.max())
        #expect(most > 100_000)
        print("MEASURE \(pen) on \(paper): shape to picture \(zip(shapes, picture).map { $1 > 0 ? ($0 / $1 * 1000).rounded() / 1000 : 0 })")
        for (shape, picture) in zip(shapes, picture) { #expect(abs(shape - picture) < 0.06 * most, "\(shapes) \(picture)") }
    }

    /// Ink that was there before the marker is seen through it, and ink after it lies on it.
    @Test(arguments: [PaperColor.white, .cream, .dark]) func aMarkerLiesInItsPlaceAmongTheInk(_ paper: PaperColor) throws {
        let yellow = UIColor(red: 1, green: 0.8, blue: 0, alpha: 0.4)
        let strokes = [band(.pen, .blue, size: 8, y: 200), band(.marker, yellow, size: 24, y: 200), band(.marker, yellow, size: 24, y: 300), band(.pen, .blue, size: 8, y: 300),
                       band(.pen, .red, size: 8, y: 400)]
        let picture = try page(strokes, paper, asShapes: false), shapes = try page(strokes, paper, asShapes: true)
        for y in [200.0, 300, 400] { #expect(near(shapes.at(300, y), picture.at(300, y), 14), "\(y): \(shapes.at(300, y)), was \(picture.at(300, y))") }
        for y in [195.0, 295] { #expect(near(shapes.at(300, y), picture.at(300, y), 20), "beside \(y): \(shapes.at(300, y)), was \(picture.at(300, y))") }
        #expect(shapes.at(300, 200) != shapes.at(300, 300))
    }

    /// What has no shape, as a pencil's grain, is still there, and in its place among the others.
    @Test func aTexturedInkStaysInItsOrder() throws {
        let strokes = [band(.pen, .red, size: 12, y: 200), band(.pencil, .black, size: 12, y: 200), band(.pencil, .black, size: 12, y: 300), band(.pen, .red, size: 12, y: 300)]
        let shapes = try page(strokes, asShapes: true)
        #expect(near(shapes.at(300, 300), [255, 0, 0], 3) && !near(shapes.at(300, 200), [255, 0, 0], 40), "\(shapes.at(300, 200))")
    }

    // MARK: The shape itself

    /// A letter of a few points, closed: its inside is paper.
    @Test(arguments: [1.5, 4, 40]) func aClosedLetterStaysHollow(_ radius: CGFloat) throws {
        _ = macTestHostHasBundleID
        let middle = CGPoint(x: 200, y: 200)
        let ring = (0...40).map { i in
            let turn = CGFloat(i) / 40 * 2.05 * .pi
            return PKStrokePoint(location: CGPoint(x: middle.x + radius * cos(turn), y: middle.y + radius * sin(turn)), timeOffset: Double(i) / 40,
                                 size: CGSize(width: 2.4, height: 2.4), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let shape = try #require(InkOutline(PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: ring, creationDate: .now)))).path
        #expect(!shape.contains(middle))
        for turn in stride(from: 0.0, to: 2 * .pi, by: 0.3) {
            #expect(shape.contains(CGPoint(x: middle.x + radius * cos(turn), y: middle.y + radius * sin(turn))), "\(turn)")
        }
    }

    /// What was erased is not in the file at all, and not only out of sight.
    @Test func whatWasErasedIsNotInTheShape() throws {
        let kept = UIBezierPath(rect: CGRect(x: 0, y: 0, width: 250, height: 1000))
        kept.append(UIBezierPath(rect: CGRect(x: 350, y: 0, width: 400, height: 1000)))
        let whole = try #require(InkOutline(wave(.pen, size: 5))).path, cut = try #require(InkOutline(wave(.pen, size: 5, mask: kept))).path
        let hole = CGRect(x: 251, y: 50, width: 98, height: 200)
        #expect(!whole.intersection(CGPath(rect: hole, transform: nil)).isEmpty)
        #expect(cut.intersection(CGPath(rect: hole, transform: nil)).isEmpty)
        #expect(cut.contains(CGPoint(x: 100, y: 120)) && cut.boundingBox.maxX > 490)
        // All of it erased: no shape, and nothing to draw.
        #expect(InkOutline(wave(.pen, size: 5, mask: UIBezierPath(rect: CGRect(x: 0, y: 900, width: 5, height: 5)))) == nil)
        let strokes = [wave(.pen, size: 5, mask: kept)]
        let picture = try page(strokes, asShapes: false).ink(on: [255, 255, 255])[0], shapes = try page(strokes, asShapes: true).ink(on: [255, 255, 255])[0]
        #expect(abs(shapes / picture - 1) < 0.06, "\(shapes) \(picture)")
    }

    @Test func aStrokeThatWasMovedAndMadeLargerIsWhereItIs() throws {
        let moved = CGAffineTransform(translationX: 60, y: 200).scaledBy(x: 1.5, y: 1.5)
        let whole = try #require(InkOutline(wave(.pen, size: 4, long: 200))).path.boundingBox.applying(moved)
        let shape = try #require(InkOutline(wave(.pen, size: 4, long: 200, transform: moved))).path.boundingBox
        #expect(abs(shape.minX - whole.minX) < 0.5 && abs(shape.maxX - whole.maxX) < 0.5 && abs(shape.minY - whole.minY) < 0.5 && abs(shape.maxY - whole.maxY) < 0.5, "\(shape) \(whole)")
    }

    @Test func aDotIsThere() throws {
        let dot = try #require(testInk(at: CGPoint(x: 100, y: 100), to: CGPoint(x: 100.2, y: 100)).strokes.first)
        let shape = try #require(InkOutline(dot)).path
        #expect(shape.contains(CGPoint(x: 100, y: 100)))
    }

    // MARK: The file

    private nonisolated final class Count { var shapes = 0 }

    /// How many shapes the page itself is made of, and whether it holds a picture.
    private func content(_ url: URL) throws -> (shapes: Int, pictures: Int, notes: Int) {
        let page = try #require(CGPDFDocument(url as CFURL)?.page(at: 1))
        let count = Count(), stream = CGPDFContentStreamCreateWithPage(page)
        let table = try #require(CGPDFOperatorTableCreate())
        for name in ["f", "f*"] { CGPDFOperatorTableSetCallback(table, name) { _, info in Unmanaged<Count>.fromOpaque(info!).takeUnretainedValue().shapes += 1 } }
        let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(count).toOpaque())
        #expect(CGPDFScannerScan(scanner))
        var resources: CGPDFDictionaryRef?, objects: CGPDFDictionaryRef?, notes: CGPDFArrayRef?
        let dictionary = try #require(page.dictionary)
        if CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources { _ = CGPDFDictionaryGetDictionary(resources, "XObject", &objects) }
        let hasNotes = CGPDFDictionaryGetArray(dictionary, "Annots", &notes)
        return (count.shapes, objects.map(CGPDFDictionaryGetCount) ?? 0, hasNotes ? notes.map(CGPDFArrayGetCount) ?? 0 : 0)
    }

    private func file(_ strokes: [PKStroke], paper: PaperColor = .white, _ change: (inout ExportJob) -> Void = { _ in }) async throws -> URL {
        let store = NotebookStore(directory: tempDirectory()), notebook = store.create(title: "אלגברה ליניארית", paper: .blank, paperColor: paper)
        store.save(PKDrawing(strokes: strokes), notebook: notebook.id, page: notebook.pages[0].id)
        let made = try #require(store.notebook(notebook.id))
        var job = ExportJob([made], store: store)
        change(&job)
        let files = try await job.files()
        return try #require(files.urls.first)
    }

    /// In every weight, each stroke is a shape in the page itself: no picture, and no note laid on it,
    /// which a program that takes the page out of the file would leave behind.
    @Test func everyStrokeIsAShapeOfThePage() async throws {
        let strokes = (0..<7).map { wave(.pen, size: 3, y: 100 + CGFloat($0) * 60) }
        for weight in ExportOptions.Weight.allCases {
            let few = try content(try await file(Array(strokes.prefix(3))) { $0.options.weight = weight })
            let all = try content(try await file(strokes) { $0.options.weight = weight })
            #expect(all.shapes - few.shapes == 4 && few.shapes >= 3, "\(weight): \(few) \(all)")
            #expect(all.pictures == 0 && all.notes == 0, "\(weight): \(all)")
        }
        // On paper it is the picture it always was.
        let printed = try content(try await file(strokes) { $0.inkIsPicture = true })
        #expect(printed.pictures > 0)
    }

    /// The colours of the file are those of the ink, also on a page with a marker on it.
    @Test func theColoursInTheFileAreTheInksOwn() async throws {
        let yellow = UIColor(red: 1, green: 0.8, blue: 0, alpha: 0.4)
        let strokes = [band(.pen, .red, size: 8, y: 200), band(.pen, .blue, size: 8, y: 300), band(.marker, yellow, size: 24, y: 300), band(.marker, yellow, size: 24, y: 400)]
        func seen(_ url: URL) throws -> Seen {
            try Seen(try #require(PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: 1536, height: 2172), for: .mediaBox).cgImage))
        }
        for paper in [PaperColor.white, .dark] {
            let shapes = try seen(try await file(strokes, paper: paper)), picture = try seen(try await file(strokes, paper: paper) { $0.inkIsPicture = true })
            for y in [200.0, 300, 400] { #expect(near(shapes.at(300, y), picture.at(300, y), 20), "\(paper) \(y): \(shapes.at(300, y)), was \(picture.at(300, y))") }
        }
    }

    @Test func aStripCoversTheShapesToo() async throws {
        let store = NotebookStore(directory: dir), notebook = store.create(title: "הסתברות", paper: .blank), page = notebook.pages[0].id
        store.save(PKDrawing(strokes: [wave(.pen, size: 5)]), notebook: notebook.id, page: page)
        let strip = try #require(TapeBody.laid(along: [CGPoint(x: 220, y: 120), CGPoint(x: 380, y: 120)], width: 60, colour: [1, 0.9, 0.5, 1], pattern: .plain))
        store.save([strip], notebook: notebook.id, page: page)
        let made = try await ExportJob([notebook], store: store).files()
        let seen = try Seen(try #require(PDFDocument(url: made.urls[0])?.page(at: 0)?.thumbnail(of: CGSize(width: 768, height: 1086), for: .mediaBox).cgImage))
        func darkest(_ xs: Range<Int>) -> Int { xs.flatMap { x in (100..<140).map { seen.at(CGFloat(x), CGFloat($0))[0] } }.min() ?? 255 }
        #expect(darkest(260..<340) > 180 && darkest(420..<480) < 60, "\(darkest(260..<340)) \(darkest(420..<480))")
    }

    @Test func aBoardGoesOutInShapes() async throws {
        let store = NotebookStore(directory: dir), board = store.createBoard(title: "מפת מושגים")
        store.save(PKDrawing(strokes: [wave(.pen, size: 5, y: -400, from: -3000), wave(.marker, .yellow, size: 20, y: 500, from: 900)]), notebook: board.id, page: board.pages[0].id)
        let written = try #require(store.notebook(board.id))
        var job = ExportJob([written], store: store)
        let made = try await job.files()
        job.inkIsPicture = true
        let picture = try await job.files()
        func ink(_ url: URL) throws -> Double {
            let page = try #require(PDFDocument(url: url)?.page(at: 0)), size = page.bounds(for: .mediaBox).size
            return try Seen(try #require(page.thumbnail(of: CGSize(width: size.width / 2, height: size.height / 2), for: .mediaBox).cgImage)).ink(on: [255, 255, 255]).reduce(0, +)
        }
        let (shapes, was) = (try ink(made.urls[0]), try ink(picture.urls[0]))
        #expect(shapes > 100_000 && abs(shapes / was - 1) < 0.1, "\(shapes) \(was)")
    }

    /// What a term's notebook takes: the time and the weight are printed, and only what never ends fails.
    @Test func aHundredFullPagesGoOut() async throws {
        let store = NotebookStore(directory: dir), notebook = store.create(title: "חדו״א")
        for _ in 0..<99 { store.addPage(to: notebook.id) }
        let made = try #require(store.notebook(notebook.id))
        // Three hundred marks a page, as large as letters.
        let strokes = (0..<300).map { wave(.pen, size: 3, y: 60 + CGFloat($0 / 20) * 65, from: 40 + CGFloat($0 % 20) * 35, long: 22) }
        for page in made.pages { store.save(PKDrawing(strokes: strokes), notebook: made.id, page: page.id) }
        for picture in [false, true] {
            var job = ExportJob([made], store: store)
            job.inkIsPicture = picture
            let start = ContinuousClock.now
            let files = try await job.files(), url = try #require(files.urls.first)
            let took = ContinuousClock.now - start, weight = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            print("MEASURE 100 full pages \(picture ? "as pictures" : "in shapes"): \(took), \(weight / 1_000_000) MB")
            #expect(took < .seconds(60 * pace) && PDFDocument(url: url)?.pageCount == 100)
        }
    }
}
#endif
