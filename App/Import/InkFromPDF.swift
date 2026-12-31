#if canImport(UIKit)
import PDFKit
import PencilKit
import UIKit

/// The handwriting in a PDF, page by page, as ink that can be written on, rubbed out and moved, and the PDF
/// without it. A page in doubt gives nothing and stays as it is, and so does a file that is damaged, or has
/// a password, or takes too long. Heavy work: never on the main actor, and one page at a time, whatever file
/// it is of: PencilKit stands still for good when it draws first on every thread there is.
nonisolated struct InkFromPDF: Sendable {
    /// Off: a PDF comes in as it always did, its writing a part of its pages.
    static let isOn = false

    struct Taken {
        /// On the page as it is seen, its corner at the top left.
        let strokes: [PKStroke]
        /// The page keeps ink as notes on it too, and they are among the strokes: they are not to be drawn any more.
        let hidesNotes: Bool
    }

    private var streams: PDFStreams
    /// The PDF, without the ink that was taken.
    var file: Data { streams.file }

    /// Nil when nothing is to be looked for in the file.
    init?(_ file: Data, isOn: Bool = isOn, within time: Duration = .seconds(30)) {
        guard isOn, let streams = autoreleasepool(invoking: { PDFStreams(file, limit: InkLimit(time)) }) else { return nil }
        self.streams = streams
    }

    /// Takes the ink out of a page, counted from 0. Nil when there is none that is sure: then the file is as it was.
    mutating func take(page index: Int, within time: Duration = .seconds(30)) -> Taken? {
        let limit = InkLimit(time)
        guard let (taken, left) = autoreleasepool(invoking: { try? take(index, limit) }) else { return nil }
        streams = left
        return taken
    }

    private typealias Found = (shape: InkShape, stroke: PKStroke)

    private func take(_ index: Int, _ limit: InkLimit) throws -> (Taken, PDFStreams)? {
        guard let document = PDFStreams.open(file), 0..<document.pageCount ~= index, let page = document.page(at: index),
              let ref = page.pageRef, let (size, place) = Self.seen(ref) else { return nil }
        // A page does not keep its document.
        defer { withExtendedLifetime(document) {} }
        // Every stroke of the file has a time of its own, long before any that is written here.
        var made = 0
        func stroke(_ shape: InkShape) throws -> PKStroke? {
            made += 1
            return try InkBuild.stroke(shape, place: place, date: Date(timeIntervalSince1970: 1_600_000_000 + Double(index) * 100 + Double(made) * 0.001), limit)
        }
        let read = try PDFInk(page: ref, in: streams, limit), box = ref.getBoxRect(.cropBox)
        let shapes = try InkRules.ink(in: read, page: box, limit)
        var found = try (shapes.filter(\.isUnder) + shapes.filter { !$0.isUnder }).compactMap { shape in try stroke(shape).map { Found(shape, $0) } }
        // Notes are taken whole, and all of them or none: they are hidden together.
        let noted = try InkNotes.shapes(on: ref, in: streams, box, limit) ?? []
        var notes = try noted.compactMap { shape in try stroke(shape).map { Found(shape, $0) } }
        if notes.count < noted.count { notes = [] }

        // What cannot be taken out of the file stays in the page, and what does not look as it did goes back to it.
        var left = streams
        for turn in 1... {
            left = try without(&found, read, on: index, limit)
            if found.isEmpty, notes.isEmpty { break }
            guard let changed = PDFStreams.open(left.file), let after = changed.page(at: index) else { return nil }
            if !notes.isEmpty { Self.hideNotes(of: after) }
            var all = found + notes
            let unlike = try withExtendedLifetime(changed) { try InkLook.unlike(page, after, &all, size: size, limit) }
            (found, notes) = (Array(all[..<found.count]), Array(all[found.count...]))
            if unlike.isEmpty { break }
            guard turn < 4 else { return nil }
            if unlike.contains(where: { $0 >= found.count }) { notes = [] }
            found = found.indices.filter { !unlike.contains($0) }.map { found[$0] }
        }
        let strokes = InkLook.strokes(found + notes)
        return strokes.isEmpty ? nil : (Taken(strokes: strokes, hidesNotes: !notes.isEmpty), left)
    }

    /// The file without what was found, and only what could be taken out of it left in `found`.
    private func without(_ found: inout [Found], _ read: PDFInk, on page: Int, _ limit: InkLimit) throws -> PDFStreams {
        while true {
            let gone = read.bytes(of: found.map(\.shape))
            var left = streams, stays = Set<Int>()
            // One stream can be drawn in more than one place of the page: it changes in all of them.
            for uses in Dictionary(grouping: read.streams.indices, by: { read.streams[$0].bytes }).values {
                let ranges = gone[uses[0]] ?? [], (length, bytes) = read.streams[uses[0]]
                if ranges.isEmpty, uses.allSatisfy({ gone[$0] == nil }) { continue }
                var rest: [UInt8] = [], at = 0
                for range in ranges where range.lowerBound >= at { rest += bytes[at..<range.lowerBound]; at = range.upperBound }
                rest += bytes[at...]
                if try !uses.allSatisfy({ gone[$0] == ranges && read.streams[$0].length == length }) || !left.replace(bytes, length: length, with: rest, on: page, limit) { stays.formUnion(uses) }
            }
            if stays.isEmpty { return left }
            found.removeAll { stays.contains(read.paints[$0.shape.paint].stream) }
        }
    }

    /// The page as the app shows it: upright, cut to its crop box, its corner at the top left.
    private static func seen(_ page: CGPDFPage) -> (size: CGSize, place: CGAffineTransform)? {
        let box = page.getBoxRect(.cropBox), isTurned = page.rotationAngle % 180 != 0
        guard box.minX.isFinite, box.minY.isFinite, box.width >= 1, box.height >= 1, box.width * box.height <= InkLook.mostPixels else { return nil }
        let size = isTurned ? CGSize(width: box.height, height: box.width) : box.size
        let up = page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true)
        return (size, up.concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height)))
    }

    static func hideNotes(of page: PDFPage) {
        for note in page.annotations where note.type == "Ink" { note.shouldDisplay = false }
    }
}

/// Ink that a file keeps as notes on its page (`/Subtype /Ink`). It says of itself that it is ink.
private nonisolated enum InkNotes {
    /// The ink of all of a page's notes; nil when some of it cannot be read.
    static func shapes(on page: CGPDFPage, in source: PDFStreams, _ box: CGRect, _ limit: InkLimit) throws -> [InkShape]? {
        var list: CGPDFArrayRef?, shapes: [InkShape] = []
        guard let about = page.dictionary, CGPDFDictionaryGetArray(about, "Annots", &list), let list else { return nil }
        try InkLimit.hold(CGPDFArrayGetCount(list) <= 5000)
        for i in 0..<CGPDFArrayGetCount(list) {
            var note: CGPDFDictionaryRef?, kind: UnsafePointer<CChar>?, flags: CGPDFInteger = 0
            guard CGPDFArrayGetDictionary(list, i, &note), let note, CGPDFDictionaryGetName(note, "Subtype", &kind), let kind, String(cString: kind) == "Ink" else { continue }
            CGPDFDictionaryGetInteger(note, "F", &flags)
            if flags & (2 | 32) != 0 { continue } // hidden, or not to be seen on a screen
            guard let read = try look(of: note, on: page, source, limit) ?? lines(of: note, source, limit), let some = try InkRules.all(of: read, page: box, limit) else { return nil }
            shapes += some
        }
        return shapes
    }

    /// As it is seen: its form, laid so that its box fills the note's.
    private static func look(of note: CGPDFDictionaryRef, on page: CGPDFPage, _ source: PDFStreams, _ limit: InkLimit) throws -> PDFInk? {
        var looks: CGPDFDictionaryRef?, form: CGPDFStreamRef?
        guard CGPDFDictionaryGetDictionary(note, "AP", &looks), let looks, CGPDFDictionaryGetStream(looks, "N", &form), let form, let about = CGPDFStreamGetDictionary(form),
              let to = PDFInk.box(PDFInk.numbers(note, "Rect")), let own = PDFInk.box(PDFInk.numbers(about, "BBox")) else { return nil }
        let from = own.applying(PDFInk.matrix(PDFInk.numbers(about, "Matrix")) ?? .identity)
        guard from.width > 0, from.height > 0 else { return nil }
        let (x, y) = (to.width / from.width, to.height / from.height)
        let read = try PDFInk(form: form, placed: CGAffineTransform(a: x, b: 0, c: 0, d: y, tx: to.minX - from.minX * x, ty: to.minY - from.minY * y), on: page, in: source, limit)
        return read.paints.isEmpty ? nil : read
    }

    private static func lines(of note: CGPDFDictionaryRef, _ source: PDFStreams, _ limit: InkLimit) throws -> PDFInk? {
        var list: CGPDFArrayRef?, style: CGPDFDictionaryRef?, width: CGPDFReal = 1, alpha: CGPDFReal = 1
        guard CGPDFDictionaryGetArray(note, "InkList", &list), let list else { return nil }
        try InkLimit.hold(CGPDFArrayGetCount(list) <= 5000)
        if CGPDFDictionaryGetDictionary(note, "BS", &style), let style { CGPDFDictionaryGetNumber(style, "W", &width) } else if let border = PDFInk.numbers(note, "Border").dropFirst(2).first { width = border }
        CGPDFDictionaryGetNumber(note, "CA", &alpha)
        let c = PDFInk.numbers(note, "C"), colour = c.count == 3 ? CGColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1) : CGColor(gray: c.count == 1 ? c[0] : 0, alpha: 1)
        let lines = (0..<CGPDFArrayGetCount(list)).compactMap { i -> [CGPoint]? in
            var one: CGPDFArrayRef?
            guard CGPDFArrayGetArray(list, i, &one), let one else { return nil }
            let n = PDFInk.numbers(one)
            return (0..<n.count / 2).map { CGPoint(x: n[2 * $0], y: n[2 * $0 + 1]) }
        }
        return try PDFInk(lines: lines, colour: colour, alpha: min(max(alpha, 0), 1), width: width, in: source, limit)
    }
}

/// Whether a page looks as it did, with its ink over it and no more in it.
nonisolated enum InkLook {
    /// Of one picture of a page: a larger page is not looked at, and keeps its ink.
    static let mostPixels: CGFloat = 8_000_000
    /// A highlighter lies over the page's text now, and not under it. No more of its colour than this lies on
    /// what is dark: the text turns lighter, and is still read. Its colour on paper is then paler.
    private static let mostOver: CGFloat = 0.5
    /// By how much a pixel may differ, of 255, before it is another.
    private static let far = 64

    /// The strokes in the order they lie on each other: a highlighter that darkens goes under the pens, from a note too.
    static func strokes(_ found: [(shape: InkShape, stroke: PKStroke)]) -> [PKStroke] {
        (found.filter(\.shape.isUnder) + found.filter { !$0.shape.isUnder }).map(\.stroke)
    }

    /// What does not look as it did, of what was found: by the pixels in each that are of another colour and are no soft edge.
    /// Throws when it is not the ink alone that changed.
    static func unlike(_ page: PDFPage, _ rest: PDFPage, _ found: inout [(shape: InkShape, stroke: PKStroke)], size: CGSize, _ limit: InkLimit) throws -> Set<Int> {
        let scale = min(2, (mostPixels / (size.width * size.height)).squareRoot())
        let before = try Picture(size, scale), after = try Picture(size, scale), ours = try Picture(size, scale, isClear: true), theirs = try Picture(size, scale, isClear: true)
        for (page, picture) in [(page, before), (rest, after)] {
            picture.ctx.saveGState()
            picture.ctx.scaleBy(x: scale, y: scale)
            page.draw(with: .cropBox, to: picture.ctx)
            picture.ctx.restoreGState()
            try limit.check()
        }
        for i in found.indices where found[i].shape.isMarker {
            guard let mask = found[i].stroke.mask?.cgPath else { continue }
            let was = found[i].stroke.ink.color
            if was.cgColor.alpha > mostOver, after.isDark(under: mask) {
                found[i].stroke = PKStroke(ink: PKInk(.marker, color: lighter(was)), path: found[i].stroke.path, transform: .identity, mask: found[i].stroke.mask)
            }
            theirs.fill(mask, was)
            ours.fill(mask, found[i].stroke.ink.color)
        }
        // Black ink turns white in the dark: always the light look.
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let ink = PKDrawing(strokes: strokes(found)).image(from: CGRect(origin: .zero, size: size), scale: scale)
            if let image = ink.cgImage { after.ctx.draw(image, in: CGRect(x: 0, y: 0, width: after.width, height: after.height)) }
        }
        try limit.check()

        let (w, h) = (before.width, before.height), row = before.ctx.bytesPerRow
        func off(_ a: Picture, _ i: Int, _ b: Picture, _ j: Int) -> Int { (0..<3).reduce(0) { max($0, abs(Int(a.bytes[i + $1]) - Int(b.bytes[j + $1]))) } }
        /// Under a highlighter what is dark may turn lighter, by as much as its colour lays over it; paper stays as it was.
        func isMarked(_ i: Int) -> Bool {
            let (over, own) = (Int(ours.bytes[i + 3]), Int(theirs.bytes[i + 3]))
            return over > 0 && (0..<3).allSatisfy { k in
                let was = Int(before.bytes[i + k]), onPaper = max(1, 255 - own + Int(theirs.bytes[i + k])), colour = Int(ours.bytes[i + k])
                let lightens = colour * max(0, onPaper - was) / onPaper + max(0, 255 - over + colour - onPaper)
                return (-far...lightens + far).contains(Int(after.bytes[i + k]) - was)
            }
        }
        var wrong: [CGPoint] = []
        for y in 1..<h - 1 {
            for x in 1..<w - 1 {
                let i = y * row + x * 4
                guard off(before, i, after, i) > far, !isMarked(i) else { continue }
                // An edge moved by less than a pixel leaves one of the two pictures with the other's value next door.
                let around = [-row - 4, -row, -row + 4, -4, 4, row - 4, row, row + 4].map { i + $0 }
                if around.contains(where: { off(before, i, after, $0) < 48 || off(after, i, before, $0) < 48 }) { continue }
                wrong.append(CGPoint(x: (CGFloat(x) + 0.5) / scale, y: (CGFloat(y) + 0.5) / scale))
            }
            if y.isMultiple(of: 64) { try limit.check(); try InkLimit.hold(wrong.count < 200_000) }
        }
        guard !wrong.isEmpty else { return [] }
        var unlike = Set<Int>(), elsewhere = Set(wrong.indices)
        for i in found.indices {
            try limit.check()
            guard let mask = found[i].stroke.mask?.cgPath else { continue }
            let box = mask.boundingBoxOfPath, near = wrong.indices.filter { box.insetBy(dx: -1, dy: -1).contains(wrong[$0]) }
            elsewhere.subtract(near)
            let bad = near.count { mask.contains(wrong[$0]) }
            if bad > 8, CGFloat(bad) > 0.02 * found[i].shape.width * found[i].shape.length * scale * scale { unlike.insert(i) }
        }
        try InkLimit.hold(elsewhere.count <= 8)
        return unlike
    }

    /// A colour that is no more than `mostOver` over what it lies on, and on paper as near to what it was as it can be.
    private static func lighter(_ colour: UIColor) -> UIColor {
        guard let c = colour.cgColor.components, c.count == 4 else { return colour }
        let k = (0..<3).map { max(0, 1 - c[3] * (1 - c[$0]) / mostOver) }
        return UIColor(red: k[0], green: k[1], blue: k[2], alpha: mostOver)
    }
}

/// A page's picture, and its pixels: red, green, blue and how much is seen of them.
private nonisolated struct Picture {
    let ctx: CGContext, bytes: UnsafeMutablePointer<UInt8>
    private let scale: CGFloat
    var width: Int { ctx.width }
    var height: Int { ctx.height }

    init(_ size: CGSize, _ scale: CGFloat, isClear: Bool = false) throws {
        let (w, h) = (max(3, Int((size.width * scale).rounded())), max(3, Int((size.height * scale).rounded())))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { throw InkLimit.Passed() }
        (self.ctx, self.scale, bytes) = (ctx, scale, data.bindMemory(to: UInt8.self, capacity: w * h * 4))
        if !isClear {
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
    }

    /// Fills a shape of the page's space, whose corner is at the top left.
    func fill(_ shape: CGPath, _ colour: UIColor) {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.addPath(shape)
        ctx.setFillColor(colour.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// Whether text or anything else that is dark is there: more than one pixel of a hundred.
    func isDark(under shape: CGPath) -> Bool {
        let box = shape.boundingBoxOfPath.applying(CGAffineTransform(scaleX: scale, y: scale)).integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !box.isEmpty else { return false }
        var dark = 0, all = 0
        for y in stride(from: Int(box.minY), to: Int(box.maxY), by: 2) {
            for x in stride(from: Int(box.minX), to: Int(box.maxX), by: 2) where shape.contains(CGPoint(x: (CGFloat(x) + 0.5) / scale, y: (CGFloat(y) + 0.5) / scale)) {
                let i = y * ctx.bytesPerRow + x * 4
                all += 1
                if Int(bytes[i]) + Int(bytes[i + 1]) + Int(bytes[i + 2]) < 380 { dark += 1 }
            }
        }
        return dark * 100 > all
    }
}
#endif
