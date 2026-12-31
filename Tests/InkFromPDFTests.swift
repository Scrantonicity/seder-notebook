#if canImport(UIKit)
import CoreText
import PDFKit
import PencilKit
import Testing
import UIKit
import zlib
@testable import SederNotebook

/// Handwriting in a PDF becomes strokes that look as it did, and the page keeps all the rest. Every page
/// here is made up on the spot. One at a time, as `InkFromPDF` asks for.
@Suite(.serialized)
nonisolated struct InkFromPDFTests {
    init() async { await MainActor.run { _ = macTestHostHasBundleID } }

    // MARK: What is taken

    /// What is hard to find the middle of: a closed letter, a line that crosses itself, a dot, a slanted line, a dash.
    @Test func everyKindOfStrokeLooksAsItWasDrawn() throws {
        var hand = MadeHand(1)
        let hard: [[CGPoint]] = [
            [(300, 60), (270, 75), (268, 100), (290, 118), (315, 102), (318, 78), (300, 60)],
            [(360, 60), (400, 110), (380, 130), (365, 100), (420, 55)],
            [(450, 90), (450.3, 90.2)], [(470, 60), (520, 110)], [(540, 90), (556, 91)],
        ].map { $0.map { CGPoint(x: $0.0, y: $0.1) } }
        let lines = hand.writing(lines: 3) + hard
        let taken = try take(Paper.pdf { ctx in Paper.slide(ctx); Paper.ink(lines, on: ctx) })
        #expect(taken.strokes.count == lines.count)
        // In the order they were drawn, each with a time of its own.
        let times = taken.strokes.map(\.path.creationDate)
        #expect(zip(times, times.dropFirst()).allSatisfy(<))
        #expect(taken.strokes.allSatisfy { $0.ink.inkType == .pen })
        // Each stroke is the line it was drawn from, and together they look as the lines do.
        #expect(zip(lines, taken.strokes).allSatisfy { Paper.edge($0).boundingBoxOfPath.insetBy(dx: -1, dy: -1).contains($1.mask?.cgPath.boundingBoxOfPath ?? .infinite) })
        let (drawn, shape) = (Paper.picture { Paper.draw(taken.strokes, on: $0) }, Paper.picture { Paper.ink(lines, on: $0) })
        #expect(Paper.unlike(drawn, shape) == 0)
    }

    @Test(arguments: [false, true]) func aTurnedPageGivesItsInkUpright(isCut: Bool) throws {
        var hand = MadeHand(2)
        let lines = hand.writing(lines: 4), orders = lines.map(Paper.orders).joined()
        let turned = try take(Paper.raw([orders], page: "/Rotate 90" + (isCut ? " /CropBox [240 160 860 540]" : "")))
        #expect(isCut ? 12..<lines.count ~= turned.strokes.count : turned.strokes.count == lines.count)
        // The page is taller than it is wide now, and all its ink is on it.
        let seen = CGRect(x: 0, y: 0, width: isCut ? 380 : 540, height: isCut ? 620 : 960)
        #expect(turned.strokes.allSatisfy { $0.renderBounds.intersects(seen) })
    }

    enum Mark: CaseIterable { case over, multiplied, under, faintUnder, line, lineUnder }

    /// It is a highlighter of ours then, and the text under it is still read.
    @Test(arguments: Mark.allCases) func aHighlighterIsInkOverTextAndUnderIt(_ mark: Mark) throws {
        var hand = MadeHand(3)
        let lines = hand.writing(lines: 4), marks = (0..<2).map { hand.mark(line: $0) }
        let isUnder = [.under, .faintUnder, .lineUnder].contains(mark), yellow = CGColor(srgbRed: 1, green: 0.9, blue: 0.2, alpha: 1)
        func draw(_ ctx: CGContext) {
            ctx.saveGState()
            if mark == .multiplied { ctx.setBlendMode(.multiply) } else if [.over, .faintUnder, .line].contains(mark) { ctx.setAlpha(0.4) }
            if [.line, .lineUnder].contains(mark) { Paper.lines(marks, on: ctx, width: 16, yellow) } else { Paper.ink(marks, on: ctx, width: 16, yellow) }
            ctx.restoreGState()
        }
        let before = Paper.pdf { ctx in
            if isUnder { draw(ctx) }
            Paper.slide(ctx)
            if !isUnder { draw(ctx) }
            Paper.ink(lines, on: ctx)
        }
        var ink = try #require(InkFromPDF(before, isOn: true))
        let taken = try take(from: &ink), markers = taken.strokes.filter { $0.ink.inkType == .marker }
        #expect(markers.count == 2)
        #expect(taken.strokes.count == lines.count + 2)
        #expect(markers.allSatisfy { $0.ink.color.cgColor.alpha <= 0.51 })
        // Its text is where it was, and dark enough on the marker's colour.
        let after = Paper.picture { try? Paper.page(ink.file, on: $0); Paper.draw(taken.strokes, on: $0) }
        let line = Paper.brightness(after, in: CGRect(x: 380, y: 88, width: 300, height: 12))
        #expect(line.darkest < 0.5)
        #expect(line.lightest > 0.8)
    }

    /// Pen lines that the page draws along, and does not fill.
    @Test func writingThatIsDrawnAsLinesIsInk() throws {
        var hand = MadeHand(4)
        let lines = hand.writing(lines: 5)
        let taken = try take(Paper.pdf { ctx in Paper.slide(ctx); Paper.lines(lines, on: ctx) })
        #expect(taken.strokes.count == lines.count)
        #expect(taken.strokes.allSatisfy { $0.ink.inkType == .pen })
    }

    @Test func highlightersAloneAreInkWhenAHandLedThem() throws {
        var hand = MadeHand(5)
        let marks = (0..<3).map { hand.mark(line: $0) }
        let taken = try take(Paper.pdf { ctx in Paper.slide(ctx); ctx.setAlpha(0.4); Paper.ink(marks, on: ctx, width: 16) })
        #expect(taken.strokes.count == 3)
        #expect(taken.strokes.allSatisfy { $0.ink.inkType == .marker })
    }

    /// Ink that is kept as notes on the page: with looks of its own, or as places alone.
    @Test func notesOfInkAreTaken() throws {
        var hand = MadeHand(6)
        let lines = hand.writing(lines: 1), list = lines.map { "[" + $0.map { "\($0.x) \(540 - $0.y)" }.joined(separator: " ") + "]" }.joined(separator: " ")
        let file = Paper.raw([""], page: "/Annots [<< /Type /Annot /Subtype /Ink /Rect [0 0 960 540] /C [1 0 0] /BS << /W 3 >> /InkList [\(list)] >>]")
        var ink = try #require(InkFromPDF(file, isOn: true))
        let taken = try take(from: &ink)
        #expect(taken.strokes.count == lines.count)
        #expect(taken.hidesNotes)
        #expect(ink.file.elementsEqual(file))
    }

    /// A highlighter that a note lays over text in full colour, darkening it: ours lies flat on the page, and must not hide the text.
    @Test func aHighlighterInANoteDoesNotHideTheText() throws {
        var hand = MadeHand(12)
        let bar = "0.1 g 380 442 300 8 re f\n", form = Paper.Form(orders: "/M gs 1 0.9 0.2 rg " + Paper.orders(hand.mark(line: 0), width: 16))
        let taken = try take(Paper.raw([bar], page: "/Annots [<< /Type /Annot /Subtype /Ink /Rect [0 0 960 540] /AP << /N 5 0 R >> >>]", forms: [form]))
        #expect(taken.hidesNotes)
        #expect(taken.strokes.map(\.ink.inkType) == [.marker])
        #expect(taken.strokes.allSatisfy { $0.ink.color.cgColor.alpha <= 0.51 })
        let after = Paper.picture { try? Paper.page(Paper.raw([bar]), on: $0); Paper.draw(taken.strokes, on: $0) }
        #expect(Paper.brightness(after, in: CGRect(x: 400, y: 91, width: 250, height: 6)).lightest < 0.55)
    }

    // MARK: What stays

    /// Slides, a table, a chart, a highlighted line, and text whose letters are shapes: byte for byte as they came.
    @Test func aPageWithNoWritingStaysAsItIs() throws {
        let file = Paper.pdf(
            { Paper.slide($0) },
            { Paper.slide($0); Paper.chart($0) },
            { ctx in Paper.chart(ctx); Paper.text("When the price goes up the demand goes down, and the other way around", 20, CGPoint(x: 40, y: 80), on: ctx, asShapes: true) },
            { ctx in
                for y in stride(from: 20, to: 540, by: 24) { Paper.lines([[CGPoint(x: 0, y: y), CGPoint(x: 960, y: y)]], on: ctx, width: 0.7) }
            })
        var ink = try #require(InkFromPDF(file, isOn: true))
        for page in 0..<4 { isLeft(page, by: &ink) }
        #expect(ink.file.elementsEqual(file))
    }

    /// Round letters of a font, the same ones again and again, as shapes and as lines; and lines that a program worked out.
    @Test(arguments: [false, true]) func whatAProgramDrewIsNotWriting(asLines: Bool) throws {
        let letters = MadeHand.font(lines: 6)
        let coils = (0..<20).map { k in
            (0...60).map { i -> CGPoint in
                let (turn, far) = (Double(i) / 6 + Double(k), 4 + Double(i) * (0.3 + 0.01 * Double(k)))
                return CGPoint(x: 60 + Double(k % 10) * 90 + far * cos(turn), y: 330 + Double(k / 10) * 90 + far * sin(turn))
            }
        }
        for drawn in [letters, coils] where asLines || drawn == letters {
            let file = Paper.pdf { ctx in
                Paper.slide(ctx)
                if asLines { Paper.lines(drawn, on: ctx) } else { Paper.ink(drawn, on: ctx) }
            }
            var ink = try #require(InkFromPDF(file, isOn: true))
            isLeft(0, by: &ink)
            #expect(ink.file.elementsEqual(file))
        }
    }

    /// Without the ink the page is what it was before anyone wrote on it: its text, its pictures, its chart and its highlighted line.
    @Test func thePageUnderTheInkIsWhole() throws {
        var hand = MadeHand(7)
        let lines = hand.writing(lines: 5)
        let clean = Paper.pdf { Paper.slide($0); Paper.chart($0) }
        let written = Paper.pdf { Paper.slide($0); Paper.chart($0); Paper.ink(lines, on: $0) }
        var ink = try #require(InkFromPDF(written, isOn: true))
        let taken = try take(from: &ink)
        #expect(taken.strokes.count == lines.count)
        #expect(ink.file.count == written.count)
        #expect(Paper.lookAlike(clean, ink.file, page: 0))
        if isInTheApp { #expect(PDFDocument(data: ink.file)?.string == PDFDocument(data: written)?.string) }
        // It was taken: there is no more of it.
        isLeft(0, by: &ink)
    }

    @Test func aStreamOfTwoPagesIsLeftAlone() throws {
        var hand = MadeHand(8)
        let file = Paper.raw([hand.writing(lines: 3).map(Paper.orders).joined(), hand.writing(lines: 3).map(Paper.orders).joined()], pages: [[0], [0, 1]])
        var ink = try #require(InkFromPDF(file, isOn: true))
        isLeft(0, by: &ink)
        #expect(ink.file.elementsEqual(file))
        // The second page's own stream gives its ink, and the shared one stays there too.
        let own = try take(from: &ink, page: 1)
        #expect(!own.strokes.isEmpty)
        #expect(Paper.lookAlike(file, ink.file, page: 0))
    }

    /// The second page calls the shared form by a name that is also a word for a way out of a page.
    @Test func aFormThatAnotherPageCallsByAnotherNameIsLeft() throws {
        var hand = MadeHand(13)
        var file = Paper.raw(["/F0 Do", "/A Do"], pages: [[0], [1]], forms: [.init(orders: hand.writing(lines: 3).map(Paper.orders).joined())])
        let first = try #require(file.range(of: Data("<< /F0 ".utf8)))
        let second = try #require(file.range(of: Data("<< /F0 ".utf8), in: first.upperBound..<file.count))
        file.replaceSubrange(second, with: Data("<< /A  ".utf8))
        var ink = try #require(InkFromPDF(file, isOn: true))
        for page in [0, 1] { isLeft(page, by: &ink) }
        #expect(ink.file.elementsEqual(file))
        #expect(!Paper.lookAlike(file, Paper.raw([""]), page: 0))
    }

    /// Two pages with the same writing, each in a stream of its own: only the page that was asked for changes.
    @Test func theSameStreamTwiceInAFileChangesInOnePage() throws {
        var hand = MadeHand(9)
        let lines = hand.writing(lines: 3), orders = lines.map(Paper.orders).joined(), file = Paper.raw([orders, orders], pages: [[0], [1]])
        let empty = Paper.raw(["", ""], pages: [[0], [1]])
        var ink = try #require(InkFromPDF(file, isOn: true))
        for (page, other) in [(1, 0), (0, 1)] {
            let before = ink.file, taken = try take(from: &ink, page: page)
            #expect(taken.strokes.count == lines.count)
            #expect(Paper.lookAlike(before, ink.file, page: other))
            #expect(Paper.lookAlike(empty, ink.file, page: page))
        }
    }

    @Test func aStreamThatAPageDrawsInTwoPlacesGivesBoth() throws {
        var hand = MadeHand(10)
        let lines = hand.writing(lines: 3), few = Array(lines.prefix(5))
        let file = Paper.raw([lines.dropFirst(5).map(Paper.orders).joined(), few.map(Paper.orders).joined(), "1 0 0 1 0 -120 cm\n"], pages: [[0, 1, 2, 1]])
        let taken = try take(file)
        #expect(taken.strokes.count == lines.count + few.count)
    }

    // MARK: Files that are not as they should be

    @Test func aFileThatCannotBeReadOrWrittenIsLeft() throws {
        var hand = MadeHand(10)
        let lines = hand.writing(lines: 3), whole = Paper.pdf { Paper.ink(lines, on: $0) }
        for about in [[kCGPDFContextUserPassword: "1234", kCGPDFContextOwnerPassword: "5678"], [kCGPDFContextOwnerPassword: "1234"]] {
            let locked = Paper.pdf(about: about) { Paper.ink(lines, on: $0) }
            #expect(PDFDocument(data: locked)?.isEncrypted == true)
            #expect(InkFromPDF(locked, isOn: true) == nil)
        }
        for file in [Data(), Data("not a PDF".utf8), whole.prefix(whole.count / 2)] {
            guard var ink = InkFromPDF(file, isOn: true) else { continue }
            isLeft(0, by: &ink)
        }
        // Bytes that are wrong inside the page's orders: whatever comes of it, the file is whole or as it was.
        var random = MadeHand(11)
        for _ in 0..<20 {
            var hurt = whole
            for _ in 0..<8 { hurt[200 + Int(random.next() * Double(whole.count - 400))] = UInt8(random.next() * 255) }
            guard var ink = InkFromPDF(hurt, isOn: true) else { continue }
            let taken = ink.take(page: 0)?.strokes.count
            #expect(taken != nil || ink.file.elementsEqual(hurt))
            #expect(ink.file.count == hurt.count)
        }
        var ink = try #require(InkFromPDF(whole, isOn: true))
        for page in [-1, 1, .max] { isLeft(page, by: &ink) }
    }

    enum Trap: CaseIterable { case deep, broad, itself, saved, far, endless, notNumbers, packed, clips, pieces, words }

    /// Files made to hold whoever reads them: each is let go in a moment, and stays as it was.
    @Test(arguments: Trap.allCases) func aTrapIsLetGo(_ trap: Trap) throws {
        var hand = MadeHand(12)
        let writing = hand.writing(lines: 3).map(Paper.orders).joined()
        let nested = { (n: Int, times: Int) in (0..<n).map { Paper.Form(orders: String(repeating: "/F\($0 + 1) Do ", count: times) + writing) } }
        let file = switch trap {
        case .deep: Paper.raw(["/F0 Do"], forms: nested(200, 1))
        case .broad: Paper.raw(["/F0 Do"], forms: nested(9, 10))
        case .itself: Paper.raw(["/F0 Do"], forms: [Paper.Form(orders: "/F0 Do /F0 Do")])
        case .saved: Paper.raw([String(repeating: "q ", count: 200_000) + writing])
        case .far: Paper.raw([writing + "1e9 0 0 1e9 0 0 cm 99999999999 0 0 99999999999 0 0 cm " + writing])
        case .endless: Paper.raw([String(repeating: "9", count: 100_000) + " 0 m 5 5 l f " + writing])
        case .notNumbers: Paper.raw([". - + -. m 1 l l 3 re c h f ( ( \\ << [ /" + writing])
        case .packed: Paper.raw([String(repeating: "0 0 m ", count: 20 << 20 / 3)], isPacked: true)
        case .clips: Paper.raw([String(repeating: "0 0 m 300 9 l 9 300 l h W n ", count: 20_000) + writing])
        case .pieces: Paper.raw(["0 0 m " + String(repeating: "1 2 l 3 4 5 6 7 8 c ", count: 300_000) + "f " + writing])
        case .words: Paper.raw([String(repeating: "BT (a) Tj ET ", count: 150_000) + writing])
        }
        let start = ContinuousClock.now
        var ink = InkFromPDF(file, isOn: true, within: .seconds(5))
        let taken = ink?.take(page: 0, within: .seconds(5))?.strokes.count
        #expect(ContinuousClock.now - start < .seconds(12 * pace))
        #expect(taken != nil || (ink?.file ?? file).elementsEqual(file))
        if ![.notNumbers, .far, .clips, .endless].contains(trap) { #expect(taken == nil) }
    }

    @Test func aPageThatTakesTooLongIsLeft() throws {
        var hand = MadeHand(13)
        let lines = hand.writing(lines: 3), file = Paper.pdf { Paper.ink(lines, on: $0) }
        #expect(InkFromPDF(file, isOn: true, within: .zero) == nil)
        var ink = try #require(InkFromPDF(file, isOn: true))
        let late = ink.take(page: 0, within: .zero)?.strokes.count
        #expect(late == nil)
        #expect(ink.file.elementsEqual(file))
        let taken = try take(from: &ink)
        #expect(taken.strokes.count == lines.count)
    }

    @Test func itIsOff() {
        var hand = MadeHand(14)
        let lines = hand.writing(lines: 3)
        #expect(InkFromPDF(Paper.pdf { Paper.ink(lines, on: $0) }) == nil)
    }

    private func take(_ file: Data) throws -> InkFromPDF.Taken {
        var ink = try #require(InkFromPDF(file, isOn: true))
        return try take(from: &ink)
    }

    private func take(from ink: inout InkFromPDF, page: Int = 0) throws -> InkFromPDF.Taken {
        let taken = ink.take(page: page, within: .seconds(30 * pace))
        return try #require(taken)
    }

    private func isLeft(_ page: Int, by ink: inout InkFromPDF, at place: SourceLocation = #_sourceLocation) {
        let strokes = ink.take(page: page)?.strokes.count
        #expect(strokes == nil, sourceLocation: place)
    }
}

/// Writing that is nobody's: the same each time it is asked for with the same number.
private nonisolated struct MadeHand {
    private var random: UInt64
    init(_ seed: UInt64) { random = seed }

    mutating func next() -> Double {
        random = random &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(random >> 33) / Double(1 << 31)
    }

    /// The lines of each letter, in a box of 1 by 1.
    private static let letters: [[[(Double, Double)]]] = [
        [[(0.5, 0), (0.15, 0.15), (0.05, 0.55), (0.4, 0.95), (0.85, 0.7), (0.9, 0.25), (0.55, 0.03)]],
        [[(0.1, 0.05), (0.85, 0.05), (0.9, 0.9), (0.12, 0.92), (0.1, 0.2)]],
        [[(0.1, 0.1), (0.8, 0.9)], [(0.85, 0.05), (0.6, 0.45)], [(0.3, 0.4), (0.12, 0.95)]],
        [[(0.0, 0.1), (0.35, 0.8), (0.75, 1.3), (0.55, 1.5), (0.35, 1.1), (0.95, 0.0)]],
        [[(0.0, 0.1), (0.2, 0.9), (0.55, 0.5), (0.8, 0.95), (1.0, 0.0)]],
    ]

    /// Lines of twelve letters under the slide's text, right to left, each stroke by its places.
    mutating func writing(lines: Int) -> [[CGPoint]] {
        var out: [[CGPoint]] = []
        for line in 0..<lines {
            for column in 0..<12 {
                for stroke in Self.letters[(column + line) % Self.letters.count] {
                    let (x, y) = (440 - Double(column) * 24, 280 + Double(line) * 36)
                    let bent = stroke.map { CGPoint(x: x + ($0.0 + next() * 0.08) * 16, y: y + ($0.1 + next() * 0.08) * 16) }
                    out.append(Paper.places(Paper.smooth(bent)))
                }
            }
        }
        return out
    }

    /// The same letters, each just as it was the last time, at steps of their own.
    static func font(lines: Int) -> [[CGPoint]] {
        (0..<lines).flatMap { line in
            (0..<30).flatMap { column -> [[CGPoint]] in
                let at = CGPoint(x: 40 + Double(column) * 24 + Double(column * column % 7), y: 280 + Double(line) * 36)
                return letters[(column * 3 + line) % letters.count].map { $0.map { CGPoint(x: at.x + $0.0 * 16, y: at.y + $0.1 * 16) } }
            }
        }
    }

    /// A highlighter led over one of the slide's lines of text.
    mutating func mark(line: Int) -> [CGPoint] {
        (0...18).map { CGPoint(x: 340 + Double($0) * 22, y: 94 + Double(line) * 32 + sin(Double($0) / 3) * 2.5 + next()) }
    }
}

/// Pages and pictures of them, 960 wide and 540 high, their corner at the top left.
private nonisolated enum Paper {
    static let size = CGSize(width: 960, height: 540)
    private static let black = CGColor(srgbRed: 0.1, green: 0.1, blue: 0.1, alpha: 1)

    // MARK: Files

    static func pdf(about: [CFString: String] = [:], _ pages: ((CGContext) -> Void)...) -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data), let ctx = CGContext(consumer: consumer, mediaBox: &box, about as CFDictionary) else { return Data() }
        for draw in pages {
            ctx.beginPDFPage(nil)
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            draw(ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    struct Form { let orders: String }

    /// A file written word by word: its streams, and which of them each page draws.
    static func raw(_ streams: [String], pages: [[Int]] = [[0]], page: String = "", forms: [Form] = [], isPacked: Bool = false) -> Data {
        // The catalogue, the list of pages, the pages, the streams, the forms.
        let firstStream = 3 + pages.count, firstForm = firstStream + streams.count
        let resources = "/Resources << /XObject << " + forms.indices.map { "/F\($0) \(firstForm + $0) 0 R " }.joined() + ">> /ExtGState << /M << /BM /Multiply >> >> >>"
        let kids = pages.indices.map { "\(3 + $0) 0 R" }.joined(separator: " ")
        var objects = [Data("<< /Type /Catalog /Pages 2 0 R >>".utf8), Data("<< /Type /Pages /Count \(pages.count) /Kids [\(kids)] >>".utf8)]
        for one in pages {
            objects.append(Data("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 960 540] /Contents [\(one.map { "\(firstStream + $0) 0 R" }.joined(separator: " "))] \(resources) \(page) >>".utf8))
        }
        func stream(_ orders: String, _ about: String = "") -> Data {
            var bytes = Data(orders.utf8), about = about
            if isPacked {
                var packed = [UInt8](repeating: 0, count: Int(compressBound(uLong(bytes.count)))), long = uLongf(packed.count)
                compress(&packed, &long, Array(bytes), uLong(bytes.count))
                (bytes, about) = (Data(packed.prefix(Int(long))), about + " /Filter /FlateDecode")
            }
            return Data("<< /Length \(bytes.count)\(about) >>\nstream\n".utf8) + bytes + Data("\nendstream".utf8)
        }
        objects += streams.map { stream($0) }
        objects += forms.map { stream($0.orders, " /Type /XObject /Subtype /Form /BBox [0 0 960 540] \(resources)") }
        var file = Data("%PDF-1.7\n".utf8), places: [Int] = []
        for (i, object) in objects.enumerated() {
            places.append(file.count)
            file += Data("\(i + 1) 0 obj\n".utf8) + object + Data("\nendobj\n".utf8)
        }
        let end = file.count
        func ten(_ n: Int) -> String { String(repeating: "0", count: 10 - String(n).count) + String(n) }
        file += Data("xref\n0 \(objects.count + 1)\n0000000000 65535 f \n\(places.map { ten($0) + " 00000 n \n" }.joined())trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(end)\n%%EOF\n".utf8)
        return file
    }

    // MARK: Drawing

    static func smooth(_ p: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.move(to: p[0])
        for i in 0..<p.count - 1 {
            let (a, b, c, d) = (p[max(i - 1, 0)], p[i], p[i + 1], p[min(i + 2, p.count - 1)])
            path.addCurve(to: c, control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6), control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
        }
        return path
    }

    /// Places along a path, near each other as a pencil gives them.
    static func places(_ path: CGPath) -> [CGPoint] {
        var out: [CGPoint] = []
        for p in InkRules.flat(path) where out.last.map({ $0.distance(to: p) > 1.5 }) ?? true { out.append(p) }
        return out.count > 1 ? out : Array(InkRules.flat(path).suffix(2))
    }

    /// The edge of a line drawn with a round nib.
    static func edge(_ line: [CGPoint], width: CGFloat = 2.4) -> CGPath {
        smooth(line).copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2).normalized(using: .winding)
    }

    /// Ink as a notebook writes it to a PDF: the shape of each stroke, filled.
    static func ink(_ lines: [[CGPoint]], on ctx: CGContext, width: CGFloat = 2.4, _ colour: CGColor = black) {
        ctx.setFillColor(colour)
        for line in lines { ctx.addPath(edge(line, width: width)); ctx.fillPath() }
    }

    static func lines(_ lines: [[CGPoint]], on ctx: CGContext, width: CGFloat = 2, _ colour: CGColor = black) {
        ctx.setStrokeColor(colour)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for line in lines { ctx.addPath(smooth(line)); ctx.strokePath() }
    }

    static func orders(_ line: [CGPoint]) -> String { orders(line, width: 2.4) }

    /// The same shape in a page's own words.
    static func orders(_ line: [CGPoint], width: CGFloat) -> String {
        var out = ""
        func at(_ p: CGPoint) -> String { "\(Double((p.x * 100).rounded()) / 100) \(Double(((540 - p.y) * 100).rounded()) / 100) " }
        edge(line, width: width).applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: out += at(p[0]) + "m "
            case .addLineToPoint: out += at(p[0]) + "l "
            case .addCurveToPoint: out += at(p[0]) + at(p[1]) + at(p[2]) + "c "
            case .addQuadCurveToPoint: out += at(p[0]) + at(p[1]) + "y "
            default: out += "h "
            }
        }
        return out + "f\n"
    }

    static func text(_ words: String, _ height: CGFloat, _ at: CGPoint, on ctx: CGContext, asShapes: Bool = false) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [.font: UIFont.systemFont(ofSize: height), .foregroundColor: UIColor(cgColor: black)]))
        ctx.saveGState()
        ctx.translateBy(x: at.x, y: at.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        if asShapes {
            let all = CGMutablePath()
            for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                let count = CTRunGetGlyphCount(run), font = UIFont.systemFont(ofSize: height) as CTFont
                var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(), &glyphs)
                CTRunGetPositions(run, CFRange(), &places)
                for (glyph, place) in zip(glyphs, places) {
                    if let shape = CTFontCreatePathForGlyph(font, glyph, nil) { all.addPath(shape, transform: CGAffineTransform(translationX: place.x, y: place.y)) }
                }
            }
            ctx.addPath(all)
            ctx.setFillColor(black)
            ctx.fillPath()
        } else { CTLineDraw(line, ctx) }
        ctx.restoreGState()
    }

    static func slide(_ ctx: CGContext) {
        ctx.setFillColor(CGColor(srgbRed: 0.85, green: 0.9, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 960, height: 60))
        text("Supply and demand in a closed market", 28, CGPoint(x: 40, y: 42), on: ctx)
        for i in 0..<4 { text("When the price goes up the demand goes down, part \(i)", 18, CGPoint(x: 340, y: 100 + CGFloat(i) * 32), on: ctx) }
    }

    /// Bars, a drawn curve, a filled one, a table, a highlighted line and a picture.
    static func chart(_ ctx: CGContext) {
        ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.3, blue: 0.7, alpha: 1))
        for i in 0..<6 { ctx.fill(CGRect(x: 500 + CGFloat(i) * 30, y: 300 + CGFloat(i * 37 % 90), width: 20, height: 440 - CGFloat(300 + i * 37 % 90))) }
        for i in 0..<8 { ctx.fillEllipse(in: CGRect(x: 500 + i * 22, y: 270 - i * 13 % 30, width: 8, height: 8)) }
        for i in 0...4 {
            let (across, down) = (300 + i * 30, 700 + i * 50)
            lines([[CGPoint(x: 700, y: across), CGPoint(x: 900, y: across)], [CGPoint(x: down, y: 300), CGPoint(x: down, y: 420)]], on: ctx, width: 0.8)
        }
        let curves = (0..<14).map { k in
            (0...30).map { i -> CGPoint in
                let wave = 40 * sin(Double(i + k * 3) / 5)
                return CGPoint(x: 500 + Double(i) * 5, y: 330 + wave + Double(k))
            }
        }
        lines(curves, on: ctx, width: 1.5)
        ink([curves[3].map { CGPoint(x: $0.x, y: $0.y + 90) }], on: ctx, width: 3)
        ctx.saveGState()
        ctx.setBlendMode(.multiply)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0.95, blue: 0.3, alpha: 0.6))
        ctx.fill(CGRect(x: 340, y: 118, width: 400, height: 20))
        ctx.restoreGState()
        if let picture = picture({ $0.setFillColor(CGColor(srgbRed: 0.4, green: 0.7, blue: 0.5, alpha: 1)); $0.fillEllipse(in: CGRect(x: 100, y: 50, width: 700, height: 400)) }).image {
            ctx.draw(picture, in: CGRect(x: 40, y: 90, width: 180, height: 110))
        }
    }

    static func page(_ file: Data, _ index: Int = 0, on ctx: CGContext) throws {
        let document = try #require(PDFDocument(data: file)), page = try #require(document.page(at: index))
        ctx.saveGState()
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        withExtendedLifetime(document) { page.draw(with: .cropBox, to: ctx) }
        ctx.restoreGState()
    }

    /// Strokes as PencilKit draws them, by day.
    static func draw(_ strokes: [PKStroke], on ctx: CGContext) {
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            guard let image = PKDrawing(strokes: strokes).image(from: CGRect(origin: .zero, size: size), scale: 2).cgImage else { return }
            ctx.saveGState()
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: CGRect(origin: .zero, size: size))
            ctx.restoreGState()
        }
    }

    // MARK: Pictures

    struct Picture { var width = 0, bytes: [UInt8] = [], image: CGImage? }

    /// Whether a page of two files is the same to the last pixel.
    static func lookAlike(_ a: Data, _ b: Data, page: Int) -> Bool {
        picture { try? Self.page(a, page, on: $0) }.bytes == picture { try? Self.page(b, page, on: $0) }.bytes
    }

    /// White paper with something on it, two pixels to a point.
    static func picture(_ draw: (CGContext) -> Void) -> Picture {
        let (w, h) = (Int(size.width) * 2, Int(size.height) * 2)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data else { return Picture() }
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 2, y: -2)
        draw(ctx)
        return Picture(width: w, bytes: Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: w * h * 4)), image: ctx.makeImage())
    }

    /// Pixels that are dark in one picture and have nothing dark at or next to them in the other.
    static func unlike(_ a: Picture, _ b: Picture) -> Int {
        guard a.width == b.width, !a.bytes.isEmpty, a.bytes.count == b.bytes.count else { return .max }
        func isDark(_ p: Picture, _ i: Int, below: UInt8) -> Bool { p.bytes[i] < below }
        let row = a.width * 4, around = [-row - 4, -row, -row + 4, -4, 0, 4, row - 4, row, row + 4]
        return stride(from: row + 4, to: a.bytes.count - row - 4, by: 4).count { i in
            isDark(a, i, below: 100) && !around.contains { isDark(b, i + $0, below: 170) } || isDark(b, i, below: 100) && !around.contains { isDark(a, i + $0, below: 170) }
        }
    }

    static func brightness(_ p: Picture, in box: CGRect) -> (darkest: Double, lightest: Double) {
        var all: [Double] = []
        for y in Int(box.minY * 2)..<Int(box.maxY * 2) {
            for x in Int(box.minX * 2)..<Int(box.maxX * 2) {
                let i = y * p.width * 4 + x * 4
                all.append((0.3 * Double(p.bytes[i]) + 0.59 * Double(p.bytes[i + 1]) + 0.11 * Double(p.bytes[i + 2])) / 255)
            }
        }
        return (all.min() ?? 1, all.max() ?? 0)
    }
}
#endif
