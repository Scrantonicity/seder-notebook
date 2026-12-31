import Foundation
import PDFKit
import zlib

/// How long a file may be worked on, and how much may be in it. It can come from anywhere: past any
/// limit it is given up, and stays as it is.
nonisolated struct InkLimit {
    struct Passed: Error {}
    let end: ContinuousClock.Instant

    init(_ time: Duration) { end = .now + time }

    func check() throws {
        try Task.checkCancellation()
        try Self.hold(.now < end)
    }

    static func hold(_ isWithin: Bool) throws { if !isWithin { throw Passed() } }
}

/// The streams of a PDF, where a page's drawing orders are kept packed, by their places in the file.
/// One can be changed without moving a byte of anything else: with less in it, it is packed smaller,
/// and is written over the old one, in its place.
nonisolated struct PDFStreams: Sendable {
    private(set) var file: Data
    /// Where the streams begin, by how long they are.
    private let places: [Int: [Int]]
    /// The pages that have a stream of a length.
    private let pages: [Int: Set<Int>]

    /// ponytail: the file is held in memory, and again while a page is changed. A larger one is left as
    /// it is; map it from the disk if books of that size with handwriting are ever seen.
    private static let mostBytes = 256 << 20, mostPages = 5000
    /// Of one stream, unpacked: a few bytes of a file can unpack to gigabytes.
    static let mostUnpacked = 32 << 20

    /// Nil for a file that is no PDF, is damaged or locked, or has any password: what is encrypted
    /// can be read and not written.
    init?(_ file: Data, limit: InkLimit) {
        guard file.count <= Self.mostBytes, let document = Self.open(file), document.pageCount <= Self.mostPages else { return nil }
        self.file = file.startIndex == 0 ? file : Data(file)
        do {
            places = try Self.places(in: self.file, limit)
            var pages: [Int: Set<Int>] = [:]
            for index in 0..<document.pageCount {
                try autoreleasepool {
                    guard let page = document.page(at: index)?.pageRef else { throw InkLimit.Passed() }
                    for stream in try Self.streams(of: page, limit) { pages[Self.length(of: stream), default: []].insert(index) }
                }
            }
            self.pages = pages
        } catch { return nil }
    }

    static func open(_ file: Data) -> PDFDocument? {
        guard let document = PDFDocument(data: file), !document.isLocked, !document.isEncrypted, document.pageCount > 0 else { return nil }
        return document
    }

    // MARK: Reading

    static func length(of stream: CGPDFStreamRef) -> Int {
        var length: CGPDFInteger = 0
        if let about = CGPDFStreamGetDictionary(stream) { CGPDFDictionaryGetInteger(about, "Length", &length) }
        return length
    }

    /// Nil when it is packed in any way but the common one.
    private static func isPacked(_ stream: CGPDFStreamRef) -> Bool? {
        var filter: CGPDFObjectRef?, list: CGPDFArrayRef?, name: UnsafePointer<CChar>?
        guard let about = CGPDFStreamGetDictionary(stream) else { return nil }
        guard CGPDFDictionaryGetObject(about, "Filter", &filter), let filter else { return false }
        if CGPDFObjectGetValue(filter, .array, &list), let list {
            if CGPDFArrayGetCount(list) == 0 { return false }
            guard CGPDFArrayGetCount(list) == 1, CGPDFArrayGetName(list, 0, &name) else { return nil }
        } else if !CGPDFObjectGetValue(filter, .name, &name) { return nil }
        return name.map { ["FlateDecode", "Fl"].contains(String(cString: $0)) } == true ? true : nil
    }

    /// What a stream holds. The system unpacks it, once it is known here that it is not too much.
    func bytes(of stream: CGPDFStreamRef, _ limit: InkLimit) throws -> [UInt8] {
        let length = Self.length(of: stream), places = places[length] ?? []
        guard let isPacked = Self.isPacked(stream) else { throw InkLimit.Passed() }
        var isKnown = !isPacked && !places.isEmpty && length <= Self.mostUnpacked
        if isPacked {
            for at in places {
                try limit.check()
                if try Self.unpacked(file[at..<at + length]) != nil { isKnown = true }
            }
        }
        var format = CGPDFDataFormat.raw
        guard isKnown, let data = CGPDFStreamCopyData(stream, &format) as Data?, format == .raw else { throw InkLimit.Passed() }
        return [UInt8](data)
    }

    /// Every stream a page hangs on: its orders, forms, pictures, fonts, and what its notes look like.
    private static func streams(of page: CGPDFPage, _ limit: InkLimit) throws -> [CGPDFStreamRef] {
        guard let about = page.dictionary else { return [] }
        var streams: [CGPDFStreamRef] = [], seen: Set<Int> = [], left = [about], lists: [CGPDFArrayRef] = []
        // Which object it is: a page's objects can hang on each other in a ring.
        func isNew<Object>(_ object: Object) -> Bool { seen.insert(unsafeBitCast(object, to: Int.self)).inserted }
        _ = isNew(about)
        func look(at object: CGPDFObjectRef) {
            var dictionary: CGPDFDictionaryRef?, list: CGPDFArrayRef?, stream: CGPDFStreamRef?
            if CGPDFObjectGetValue(object, .dictionary, &dictionary), let dictionary {
                if isNew(dictionary) { left.append(dictionary) }
            } else if CGPDFObjectGetValue(object, .stream, &stream), let stream {
                guard isNew(stream) else { return }
                streams.append(stream)
                if let about = CGPDFStreamGetDictionary(stream) { left.append(about) }
            } else if CGPDFObjectGetValue(object, .array, &list), let list, isNew(list) {
                lists.append(list)
            }
        }
        // What a page does not say of itself its parents say for it.
        var parent: CGPDFDictionaryRef? = about
        for _ in 0..<32 {
            guard let here = parent else { break }
            var resources: CGPDFObjectRef?
            if CGPDFDictionaryGetObject(here, "Resources", &resources), let resources { look(at: resources) }
            parent = nil
            CGPDFDictionaryGetDictionary(here, "Parent", &parent)
        }
        while !left.isEmpty || !lists.isEmpty {
            try limit.check()
            try InkLimit.hold(seen.count < 50_000)
            if let list = lists.popLast() {
                try InkLimit.hold(CGPDFArrayGetCount(list) < 200_000)
                for i in 0..<CGPDFArrayGetCount(list) {
                    var object: CGPDFObjectRef?
                    if CGPDFArrayGetObject(list, i, &object), let object { look(at: object) }
                }
            } else if let next = left.popLast() {
                CGPDFDictionaryApplyBlock(next, { key, object, _ in
                    // Ways out of the page, to others. None is a stream: a form can have such a name too, and may be another page's as well.
                    if CGPDFObjectGetType(object) == .stream || !["Parent", "P", "Dest", "A", "AA", "B", "Popup", "IRT"].contains(String(cString: key)) { look(at: object) }
                    return true
                }, nil)
            }
        }
        return streams
    }

    // MARK: Changing

    /// Writes other bytes in place of a stream of a page. False, with nothing changed, when they do not
    /// fit there, and when another page has the same stream: that one would change with it.
    mutating func replace(_ old: [UInt8], length: Int, with new: [UInt8], on page: Int, _ limit: InkLimit) throws -> Bool {
        let near = pages[length] ?? [], was = file
        guard near.contains(page), near.count <= 50 else { return false }
        var before = try held(length, on: near, limit)
        for at in places[length] ?? [] {
            try limit.check()
            let place = was[at..<at + length], patch: Data
            if try Self.unpacked(place) == old {
                guard let packed = Self.packed(new), packed.count <= length else { break }
                patch = packed + Data(count: length - packed.count)
            } else if place.elementsEqual(old) {
                patch = Data(new) + Data(repeating: 32, count: length - new.count)
            } else { continue }
            // The same stream can stand in a file more than once: which is this page's is seen by what changed.
            let kept = file
            file.replaceSubrange(at..<at + length, with: patch)
            let after = try held(length, on: near, limit)
            guard near.allSatisfy({ $0 == page || after[$0] == before[$0] }), after[page] != before[page] else { file = kept; continue }
            if after[page]?[old] == nil { return true }
            before = after
        }
        file = was
        return false
    }

    /// What the pages have in their streams of a length, and how many times.
    private func held(_ length: Int, on pages: Set<Int>, _ limit: InkLimit) throws -> [Int: [[UInt8]: Int]] {
        guard let document = Self.open(file) else { throw InkLimit.Passed() }
        return try withExtendedLifetime(document) {
            var held: [Int: [[UInt8]: Int]] = [:]
            for index in pages {
                guard let page = document.page(at: index)?.pageRef else { throw InkLimit.Passed() }
                for stream in try Self.streams(of: page, limit) where Self.length(of: stream) == length && Self.isPacked(stream) != nil {
                    held[index, default: [:]][try bytes(of: stream, limit), default: 0] += 1
                }
            }
            return held
        }
    }

    /// Where the streams of a file begin, by how long they are.
    private static func places(in file: Data, _ limit: InkLimit) throws -> [Int: [Int]] {
        var found: [Int: [Int]] = [:], at = 0, begun: Int?, count = 0
        while let hit = file.range(of: Data("stream".utf8), in: at..<file.count) {
            count += 1
            try InkLimit.hold(count < 2_000_000)
            if count.isMultiple(of: 1000) { try limit.check() }
            at = hit.upperBound
            if hit.lowerBound >= 3, file[hit.lowerBound - 3..<hit.lowerBound].elementsEqual("end".utf8) {
                // The line's end before the closing word may be counted in or not.
                if let from = begun {
                    var to = hit.lowerBound - 3
                    found[to - from, default: []].append(from)
                    for _ in 0..<2 where to > from && (file[to - 1] == 10 || file[to - 1] == 13) { to -= 1; found[to - from, default: []].append(from) }
                }
                begun = nil
            } else {
                if at < file.count, file[at] == 13 { at += 1 }
                if at < file.count, file[at] == 10 { at += 1 }
                begun = at
            }
        }
        return found
    }

    /// Nil for what is not packed.
    private static func unpacked(_ packed: Data) throws -> [UInt8]? {
        guard packed.count > 2 else { return nil }
        var room = min(max(packed.count * 6, 1 << 16), mostUnpacked)
        while true {
            var out = [UInt8](repeating: 0, count: room), long = uLongf(room)
            let code = packed.withUnsafeBytes { uncompress(&out, &long, $0.bindMemory(to: Bytef.self).baseAddress, uLong(packed.count)) }
            if code == Z_OK { out.removeLast(room - Int(long)); return out }
            guard code == Z_BUF_ERROR else { return nil }
            try InkLimit.hold(room < mostUnpacked)
            room = min(room * 8, mostUnpacked)
        }
    }

    private static func packed(_ bytes: [UInt8]) -> Data? {
        var out = Data(count: Int(compressBound(uLong(bytes.count)))), long = uLongf(out.count)
        let code = out.withUnsafeMutableBytes { compress2($0.bindMemory(to: Bytef.self).baseAddress, &long, bytes, uLong(bytes.count), 9) }
        return code == Z_OK ? out.prefix(Int(long)) : nil
    }
}
