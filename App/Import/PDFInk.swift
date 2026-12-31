import CoreGraphics
import Foundation

/// What a page of a PDF draws, read from its own drawing orders, and where each order stands, so that
/// what is ink can be taken out of the page and everything else stays byte for byte.
nonisolated struct PDFInk {
    /// One line of a path, from where the pen is put down until it is put down again.
    struct Contour {
        let path: CGMutablePath
        /// Its bytes in the stream, orders and numbers.
        var bytes: Range<Int>
        /// `l`, `c` or `h` for each piece of it.
        var pieces: [UInt8] = []
        /// Its corners and the handles of its curves, in the page's space.
        var places: [CGPoint]
        /// Its edge as short straight pieces.
        var edge: [CGPoint]
    }

    struct Paint {
        var contours: [Contour]
        /// The painting order itself.
        var order: Range<Int>
        var stream: Int
        var colour: CGColor?
        var alpha: CGFloat
        var blend: String
        var evenOdd: Bool
        var clip: CGRect
        /// Clips that are no upright rectangle: one, or two when there are more.
        var clips: [CGPath]
        /// False when more than one simple filling or line comes of the path: then nothing is taken of it.
        var isPlain: Bool
        /// Its width when the path is drawn along and not filled.
        var line: CGFloat?
        /// Its line ends round, as a pen's does. A program that draws a chart ends it flat, unless told.
        var isRound = true
        /// Its turn among all that the page draws.
        var number: Int
    }

    private struct State {
        var ctm = CGAffineTransform.identity
        var fill: CGColor? = CGColor(gray: 0, alpha: 1), stroke: CGColor? = CGColor(gray: 0, alpha: 1)
        var fillSpace: CGColorSpace? = CGColorSpaceCreateDeviceGray(), strokeSpace: CGColorSpace? = CGColorSpaceCreateDeviceGray()
        var alpha: CGFloat = 1, strokeAlpha: CGFloat = 1, blend = "Normal"
        /// Seen through something that is not read here.
        var isSoft = false
        var isDashed = false, isRound = false
        var clip = CGRect.infinite, clips: [CGPath] = []
        var width: CGFloat = 1
    }

    private(set) var paints: [Paint] = []
    /// Where pictures, text and shadings are drawn: the turn of each, and its box where that is known.
    private(set) var others: [(number: Int, box: CGRect?)] = []
    /// The page's streams in the order they are drawn: a form that is drawn twice is here twice.
    private(set) var streams: [(length: Int, bytes: [UInt8])] = []

    private let source: PDFStreams, limit: InkLimit
    private var number = 0, pieces = 0, unpacked = 0
    private var known: [CGPDFStreamRef: [UInt8]] = [:], spaces: [CGPDFStreamRef: CGColorSpace?] = [:]

    /// A path of more pieces is not cut or joined with another: that takes too long.
    static let mostJoined = 5000
    private static let mostPieces = 400_000, mostPaints = 100_000, mostContours = 2000, mostStreams = 2000

    init(page: CGPDFPage, in source: PDFStreams, _ limit: InkLimit) throws {
        (self.source, self.limit) = (source, limit)
        let content = CGPDFContentStreamCreateWithPage(page)
        defer { CGPDFContentStreamRelease(content) }
        guard let list = CGPDFContentStreamGetStreams(content) else { return }
        let refs = (0..<CFArrayGetCount(list)).map { unsafeBitCast(CFArrayGetValueAtIndex(list, $0), to: CGPDFStreamRef.self) }
        try read(refs, content, State(), depth: 0)
    }

    /// A form on its own: what a note on the page looks like.
    init(form: CGPDFStreamRef, placed: CGAffineTransform, on page: CGPDFPage, in source: PDFStreams, _ limit: InkLimit) throws {
        (self.source, self.limit) = (source, limit)
        let content = CGPDFContentStreamCreateWithPage(page)
        defer { CGPDFContentStreamRelease(content) }
        var state = State()
        state.ctm = placed
        try read(form: form, content, state, depth: 0)
    }

    /// Lines alone: a note that has no look of its own.
    init(lines: [[CGPoint]], colour: CGColor, alpha: CGFloat, width: CGFloat, in source: PDFStreams, _ limit: InkLimit) throws {
        (self.source, self.limit) = (source, limit)
        let contours = try lines.filter { !$0.isEmpty }.map { line in
            try InkLimit.hold(line.allSatisfy(Self.isPlace))
            let path = CGMutablePath()
            path.addLines(between: line.count > 1 ? line : [line[0], CGPoint(x: line[0].x + 0.1, y: line[0].y)])
            return Contour(path: path, bytes: 0..<0, pieces: line.map { _ in UInt8(ascii: "l") }, places: line, edge: line)
        }
        guard !contours.isEmpty else { return }
        paints = [Paint(contours: contours, order: 0..<0, stream: 0, colour: colour, alpha: alpha, blend: "Normal", evenOdd: false, clip: .infinite, clips: [], isPlain: true, line: width, number: 0)]
    }

    /// The bytes of each of the page's streams that go out of it with some shapes.
    func bytes(of shapes: [InkShape]) -> [Int: [Range<Int>]] {
        var taken: [Int: Set<Int>] = [:], gone: [Int: [Range<Int>]] = [:]
        for shape in shapes { taken[shape.paint, default: []].formUnion(shape.contours) }
        for (at, some) in taken {
            let paint = paints[at]
            // What draws nothing goes too: when all that is left is such, the whole paint does.
            let all = some.union(paint.contours.indices.filter { paint.contours[$0].pieces.isEmpty })
            gone[paint.stream, default: []] += all.map { paint.contours[$0].bytes }
            if all.count == paint.contours.count { gone[paint.stream, default: []].append(paint.order) }
        }
        return gone.mapValues { $0.sorted { $0.lowerBound < $1.lowerBound } }
    }

    // MARK: The file's words for things

    static func numbers(_ list: CGPDFArrayRef) -> [CGFloat] {
        (0..<CGPDFArrayGetCount(list)).compactMap { var number: CGPDFReal = 0; return CGPDFArrayGetNumber(list, $0, &number) ? number : nil }
    }

    static func numbers(_ about: CGPDFDictionaryRef, _ key: String) -> [CGFloat] {
        var list: CGPDFArrayRef?
        return CGPDFDictionaryGetArray(about, key, &list) ? list.map(numbers) ?? [] : []
    }

    static func matrix(_ n: [CGFloat]) -> CGAffineTransform? {
        n.count >= 6 ? CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5]) : nil
    }

    /// Two corners, in any order.
    static func box(_ n: [CGFloat]) -> CGRect? {
        n.count == 4 ? CGRect(x: min(n[0], n[2]), y: min(n[1], n[3]), width: abs(n[2] - n[0]), height: abs(n[3] - n[1])) : nil
    }

    /// Far out of any page there is nothing to draw, and numbers stop being numbers.
    private static func isPlace(_ p: CGPoint) -> Bool { abs(p.x) < 1e7 && abs(p.y) < 1e7 }

    /// The way it goes around matters: a width or a height can be less than nothing.
    private static func corners(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ ctm: CGAffineTransform) throws -> [CGPoint] {
        let all = [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y), CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)].map { $0.applying(ctm) }
        try InkLimit.hold(all.allSatisfy(isPlace))
        return all
    }

    private static func clip(_ state: inout State, to path: CGPath) {
        // Whether it is an upright rectangle. `isRect` does not see one that is made of lines.
        var p = InkRules.flat(path)
        if p.count == 5, p[0].distance(to: p[4]) < 0.001 { p.removeLast() }
        func isEven(_ i: Int, _ way: KeyPath<CGPoint, CGFloat>) -> Bool { abs(p[i][keyPath: way] - p[(i + 1) % 4][keyPath: way]) < 0.001 }
        if p.count == 4, isEven(0, \.x) && isEven(1, \.y) && isEven(2, \.x) && isEven(3, \.y) || p.count == 4 && isEven(0, \.y) && isEven(1, \.x) && isEven(2, \.y) && isEven(3, \.x) {
            state.clip = state.clip.intersection(path.boundingBoxOfPath)
            return
        }
        state.clip = state.clip.intersection(path.boundingBoxOfPath)
        if state.clips.count < 2 { state.clips.append(path) }
    }

    private static func colour(_ space: CGColorSpace?, _ numbers: [CGFloat]) -> CGColor? {
        guard let space, numbers.count >= space.numberOfComponents else { return nil }
        return CGColor(colorSpace: space, components: numbers.prefix(space.numberOfComponents).map { min(max($0, 0), 1) } + [1])
    }

    private mutating func space(_ name: String, _ content: CGPDFContentStreamRef) -> CGColorSpace? {
        switch name {
        case "DeviceGray": return CGColorSpaceCreateDeviceGray()
        case "DeviceRGB": return CGColorSpaceCreateDeviceRGB()
        case "DeviceCMYK": return CGColorSpaceCreateDeviceCMYK()
        default: break
        }
        var list: CGPDFArrayRef?, stream: CGPDFStreamRef?, kind: UnsafePointer<CChar>?
        guard let object = CGPDFContentStreamGetResource(content, "ColorSpace", name), CGPDFObjectGetValue(object, .array, &list), let list,
              CGPDFArrayGetName(list, 0, &kind), let kind, String(cString: kind) == "ICCBased", CGPDFArrayGetStream(list, 1, &stream), let stream else { return nil }
        if let known = spaces[stream] { return known }
        let made = (try? source.bytes(of: stream, limit)).flatMap { CGColorSpace(iccData: Data($0) as CFData) }
        spaces[stream] = .some(made)
        return made
    }

    private func look(_ name: String, _ content: CGPDFContentStreamRef, _ state: inout State) {
        var look: CGPDFDictionaryRef?, number: CGPDFReal = 0, word: UnsafePointer<CChar>?, mask: CGPDFDictionaryRef?, list: CGPDFArrayRef?
        guard let object = CGPDFContentStreamGetResource(content, "ExtGState", name), CGPDFObjectGetValue(object, .dictionary, &look), let look else { return }
        if CGPDFDictionaryGetNumber(look, "ca", &number) { state.alpha = min(max(number, 0), 1) }
        if CGPDFDictionaryGetNumber(look, "CA", &number) { state.strokeAlpha = min(max(number, 0), 1) }
        if CGPDFDictionaryGetNumber(look, "LW", &number) { state.width = number }
        if CGPDFDictionaryGetNumber(look, "LC", &number) { state.isRound = number == 1 }
        if CGPDFDictionaryGetName(look, "BM", &word) || CGPDFDictionaryGetArray(look, "BM", &list) && list.map({ CGPDFArrayGetName($0, 0, &word) }) == true {
            state.blend = word.map { String(cString: $0) } ?? "Normal"
        }
        if CGPDFDictionaryGetDictionary(look, "SMask", &mask) { state.isSoft = true } else if CGPDFDictionaryGetName(look, "SMask", &word) { state.isSoft = false }
    }

    // MARK: Reading

    private mutating func read(form: CGPDFStreamRef, _ parent: CGPDFContentStreamRef, _ start: State, depth: Int) throws {
        guard let about = CGPDFStreamGetDictionary(form) else { return }
        var state = start, resources: CGPDFDictionaryRef?
        if let own = Self.matrix(Self.numbers(about, "Matrix")) { state.ctm = own.concatenating(state.ctm) }
        if let box = Self.box(Self.numbers(about, "BBox")) {
            let path = CGMutablePath()
            path.addLines(between: try Self.corners(box.minX, box.minY, box.width, box.height, state.ctm))
            path.closeSubpath()
            Self.clip(&state, to: path)
        }
        CGPDFDictionaryGetDictionary(about, "Resources", &resources)
        let own = resources.map { CGPDFContentStreamCreateWithStream(form, $0, parent) }
        defer { if let own { CGPDFContentStreamRelease(own) } }
        try read([form], own ?? parent, state, depth: depth)
    }

    private mutating func read(_ refs: [CGPDFStreamRef], _ content: CGPDFContentStreamRef, _ start: State, depth: Int) throws {
        // ponytail: a path that begins in one stream of a page and is painted in the next stays in the page.
        var state = start, saved: [State] = []
        for ref in refs {
            try InkLimit.hold(depth < 6 && streams.count < Self.mostStreams)
            let bytes = try known[ref] ?? source.bytes(of: ref, limit)
            if known.updateValue(bytes, forKey: ref) == nil { unpacked += bytes.count }
            try InkLimit.hold(unpacked <= 2 * PDFStreams.mostUnpacked)
            streams.append((PDFStreams.length(of: ref), bytes))
            try read(stream: streams.count - 1, content, &state, &saved, depth: depth)
        }
    }

    private mutating func read(stream at: Int, _ content: CGPDFContentStreamRef, _ state: inout State, _ saved: inout [State], depth: Int) throws {
        var words = PDFWords(streams[at].bytes), turn = 0
        var contours: [Contour] = [], here = CGPoint.zero, begun = CGPoint.zero, pendingClip: Bool?, isNewText = false

        while let order = words.next() {
            turn += 1
            if turn.isMultiple(of: 256) { try limit.check() }
            let numbers = words.numbers, bytes = words.start..<words.at, ctm = state.ctm
            func place(_ k: Int) throws -> CGPoint {
                let place = CGPoint(x: numbers[k], y: numbers[k + 1]).applying(ctm)
                try InkLimit.hold(Self.isPlace(place))
                return place
            }
            func add(_ piece: UInt8, _ places: [CGPoint]) throws {
                guard let last = contours.indices.last else { return }
                pieces += 1
                try InkLimit.hold(pieces <= Self.mostPieces)
                contours[last].bytes = contours[last].bytes.lowerBound..<bytes.upperBound
                contours[last].pieces.append(piece)
                contours[last].places += places
                switch places.count {
                case 1:
                    contours[last].path.addLine(to: places[0])
                    contours[last].edge.append(places[0])
                case 3:
                    contours[last].path.addCurve(to: places[2], control1: places[0], control2: places[1])
                    let long = here.distance(to: places[0]) + places[0].distance(to: places[1]) + places[1].distance(to: places[2])
                    contours[last].edge += curve(here, places[0], places[1], places[2], parts: Int(min(24, max(2, long / 0.7))))
                default: contours[last].path.closeSubpath()
                }
                here = places.last ?? begun
            }

            switch order {
            // Paths
            case "m" where numbers.count >= 2:
                pieces += 1
                try InkLimit.hold(pieces <= Self.mostPieces)
                here = try place(0)
                begun = here
                let path = CGMutablePath()
                path.move(to: here)
                contours.append(Contour(path: path, bytes: bytes, places: [here], edge: [here]))
            case "l" where numbers.count >= 2: try add(UInt8(ascii: "l"), [place(0)])
            case "c" where numbers.count >= 6: try add(UInt8(ascii: "c"), [place(0), place(2), place(4)])
            case "v" where numbers.count >= 4: try add(UInt8(ascii: "c"), [here, place(0), place(2)])
            case "y" where numbers.count >= 4: try add(UInt8(ascii: "c"), [place(0), place(2), place(2)])
            case "h": try add(UInt8(ascii: "h"), [])
            case "re" where numbers.count >= 4:
                pieces += 4
                try InkLimit.hold(pieces <= Self.mostPieces)
                let corners = try Self.corners(numbers[0], numbers[1], numbers[2], numbers[3], ctm), path = CGMutablePath()
                path.addLines(between: corners)
                path.closeSubpath()
                contours.append(Contour(path: path, bytes: bytes, pieces: Array("lllh".utf8), places: corners, edge: corners))
                (here, begun) = (corners[0], corners[0])
            case "W": pendingClip = false
            case "W*": pendingClip = true

            // Paints
            case "f", "F", "f*", "S", "s", "B", "B*", "b", "b*", "n":
                if order != "n", !contours.isEmpty {
                    let isLine = order == "S" || order == "s", isBoth = order.hasPrefix("B") || order.hasPrefix("b"), colour = isLine ? state.stroke : state.fill
                    try InkLimit.hold(paints.count < Self.mostPaints)
                    paints.append(Paint(contours: contours, order: words.word..<words.at, stream: at, colour: colour, alpha: isLine ? state.strokeAlpha : state.alpha,
                                        blend: state.blend, evenOdd: order.hasSuffix("*"), clip: state.clip, clips: state.clips,
                                        isPlain: pendingClip == nil && !isBoth && !state.isSoft && !(isLine && state.isDashed) && colour != nil && contours.count <= Self.mostContours,
                                        line: isLine ? state.width * abs(ctm.a * ctm.d - ctm.b * ctm.c).squareRoot() : nil, isRound: state.isRound, number: number))
                    number += 1
                }
                if let evenOdd = pendingClip {
                    if contours.reduce(0, { $0 + $1.pieces.count }) > Self.mostJoined { state.isSoft = true } else {
                        let path = CGMutablePath()
                        for contour in contours { path.addPath(contour.path) }
                        Self.clip(&state, to: evenOdd ? path.normalized(using: .evenOdd) : path)
                    }
                }
                (contours, pendingClip) = ([], nil)

            // How things look
            case "q":
                try InkLimit.hold(saved.count < 1000)
                saved.append(state)
            case "Q": if let last = saved.popLast() { state = last }
            case "cm": if let more = Self.matrix(numbers) { state.ctm = more.concatenating(ctm) }
            case "w" where numbers.count >= 1: state.width = numbers[0]
            case "J" where numbers.count >= 1: state.isRound = numbers[0] == 1
            case "d": state.isDashed = numbers.count > 1
            case "gs": look(words.name, content, &state)
            case "g": (state.fillSpace, state.fill) = Self.device(1, numbers)
            case "G": (state.strokeSpace, state.stroke) = Self.device(1, numbers)
            case "rg": (state.fillSpace, state.fill) = Self.device(3, numbers)
            case "RG": (state.strokeSpace, state.stroke) = Self.device(3, numbers)
            case "k": (state.fillSpace, state.fill) = Self.device(4, numbers)
            case "K": (state.strokeSpace, state.stroke) = Self.device(4, numbers)
            case "cs":
                state.fillSpace = space(words.name, content)
                state.fill = Self.colour(state.fillSpace, [0, 0, 0, 0])
            case "CS":
                state.strokeSpace = space(words.name, content)
                state.stroke = Self.colour(state.strokeSpace, [0, 0, 0, 0])
            case "sc", "scn": state.fill = Self.colour(state.fillSpace, numbers)
            case "SC", "SCN": state.stroke = Self.colour(state.strokeSpace, numbers)

            // What is no path
            case "BT": isNewText = true
            case "Tj", "TJ", "'", "\"":
                // Where a word lies is not worked out: what is drawn under it is told by the page's look, afterwards.
                if isNewText { try other(nil) }
                isNewText = false
            case "sh": try other(state.clip)
            case "BI":
                words.skipPicture()
                try other(CGRect(x: 0, y: 0, width: 1, height: 1).applying(ctm))
            case "Do":
                var stream: CGPDFStreamRef?, kind: UnsafePointer<CChar>?
                guard let object = CGPDFContentStreamGetResource(content, "XObject", words.name), CGPDFObjectGetValue(object, .stream, &stream), let stream,
                      let about = CGPDFStreamGetDictionary(stream), CGPDFDictionaryGetName(about, "Subtype", &kind), let kind else { continue }
                if String(cString: kind) == "Form" { try read(form: stream, content, state, depth: depth + 1) } else {
                    try other(CGRect(x: 0, y: 0, width: 1, height: 1).applying(ctm).intersection(state.clip))
                }
            default: break
            }
        }
    }

    private mutating func other(_ box: CGRect?) throws {
        try InkLimit.hold(others.count < Self.mostPaints)
        others.append((number, box))
        number += 1
    }

    private static func device(_ parts: Int, _ numbers: [CGFloat]) -> (CGColorSpace, CGColor?) {
        let space = parts == 1 ? CGColorSpaceCreateDeviceGray() : parts == 3 ? CGColorSpaceCreateDeviceRGB() : CGColorSpaceCreateDeviceCMYK()
        return (space, colour(space, numbers))
    }
}

/// The places along a curve, without its first.
nonisolated func curve(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, parts: Int) -> [CGPoint] {
    (1...parts).map { k in
        let t = CGFloat(k) / CGFloat(parts), u = 1 - t
        let (p, q, r, s) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
        return CGPoint(x: p * a.x + q * b.x + r * c.x + s * d.x, y: p * a.y + q * b.y + r * c.y + s * d.y)
    }
}

nonisolated extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
}

/// The words of a drawing stream, one order at a time with the numbers and the name before it.
private nonisolated struct PDFWords {
    private let bytes: [UInt8]
    private(set) var at = 0
    /// Where what belongs to the order begins, and the order itself.
    private(set) var start = 0, word = 0
    private(set) var numbers: [CGFloat] = [], name = ""

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    private static func isSpace(_ c: UInt8) -> Bool { c == 32 || c == 10 || c == 13 || c == 9 || c == 0 || c == 12 }
    /// One of ( ) < > [ ] { } / %, which end the word before them.
    private static func isMark(_ c: UInt8) -> Bool {
        switch c {
        case 0x28, 0x29, 0x3C, 0x3E, 0x5B, 0x5D, 0x7B, 0x7D, 0x2F, 0x25: true
        default: false
        }
    }

    mutating func next() -> String? {
        numbers.removeAll(keepingCapacity: true)
        name = ""
        var first: Int?
        while at < bytes.count {
            let c = bytes[at], from = at
            if Self.isSpace(c) { at += 1; continue }
            if c == UInt8(ascii: "%") {
                while at < bytes.count, bytes[at] != 10, bytes[at] != 13 { at += 1 }
                continue
            }
            if first == nil { first = at }
            at += 1
            if c == UInt8(ascii: "(") { skipText(); continue }
            if c == UInt8(ascii: "<"), at < bytes.count, bytes[at] != c { // text too, its bytes written as numbers
                while at < bytes.count, bytes[at] != UInt8(ascii: ">") { at += 1 }
                continue
            }
            if c != UInt8(ascii: "/"), Self.isMark(c) { continue }
            while at < bytes.count, !Self.isSpace(bytes[at]), !Self.isMark(bytes[at]) { at += 1 }
            switch c {
            case UInt8(ascii: "/"): name = String(decoding: bytes[from + 1..<at], as: UTF8.self)
            // A line of text can come with thousands of them; no order that is read here needs more than six.
            case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "+"), UInt8(ascii: "."): if numbers.count < 64 { numbers.append(number(from)) }
            default:
                (start, word) = (first ?? from, from)
                return String(decoding: bytes[from..<at], as: UTF8.self)
            }
        }
        return nil
    }

    private mutating func skipText() {
        var deep = 1
        while at < bytes.count, deep > 0 {
            switch bytes[at] {
            case UInt8(ascii: "\\"): at += 1
            case UInt8(ascii: "("): deep += 1
            case UInt8(ascii: ")"): deep -= 1
            default: break
            }
            at += 1
        }
        at = min(at, bytes.count)
    }

    /// Over a picture that stands inside the orders, to the end of its bytes.
    mutating func skipPicture() {
        func isWord(_ word: String, _ i: Int) -> Bool {
            bytes[i..<i + 2].elementsEqual(word.utf8) && Self.isSpace(bytes[i - 1]) && (i + 2 == bytes.count || Self.isSpace(bytes[i + 2]))
        }
        for word in ["ID", "EI"] {
            while at + 2 <= bytes.count, !isWord(word, at) { at += 1 }
            at = min(at + 2, bytes.count)
        }
    }

    private func number(_ from: Int) -> CGFloat {
        var whole = 0.0, part = 0.1, i = from
        let isMinus = bytes[i] == UInt8(ascii: "-")
        if isMinus || bytes[i] == UInt8(ascii: "+") { i += 1 }
        while i < at, let digit = digit(i) { whole = whole * 10 + digit; i += 1 }
        if i < at, bytes[i] == UInt8(ascii: ".") {
            i += 1
            while i < at, let digit = digit(i) { whole += digit * part; part /= 10; i += 1 }
        }
        return isMinus ? -whole : whole
    }

    private func digit(_ i: Int) -> Double? { (48...57).contains(bytes[i]) ? Double(bytes[i] - 48) : nil }
}
