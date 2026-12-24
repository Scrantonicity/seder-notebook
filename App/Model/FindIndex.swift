import Foundation
import PDFKit

/// One page as the search sees it: the slide under it, and the typed text and the pictures on it.
/// Handwriting is not here, because it is not searched.
nonisolated struct FindPage: Sendable, Equatable {
    let id: UUID
    /// The PDF the slide comes from, by its name in the notebook's sources, and the slide's place in it.
    var source: String?
    var slide = 0
    /// The number of the page's text and pictures as they are on disk; nil when it has none.
    var elements: Int?
}

/// What of a notebook is searched: only the pages that can hold text, in their order.
nonisolated struct FindNotebook: Sendable, Equatable {
    let id: UUID
    let folder: URL
    let pages: [FindPage]

    init(_ notebook: Notebook, in folder: URL) {
        self.id = notebook.id
        self.folder = folder
        pages = notebook.pages.compactMap { page in
            guard page.deletedAt == nil, page.background != nil || page.elementsRevision != nil else { return nil }
            return FindPage(id: page.id, source: page.background?.source, slide: page.background?.pageIndex ?? 0,
                            elements: page.elementsRevision)
        }
    }
}

/// One place where the words are: on which page, in what of it, and which characters of that text
/// (as UTF-16).
nonisolated struct FindHit: Sendable, Equatable {
    /// The slide's own text; what is seen on a slide that has none, as on a scanned page; a text
    /// box, or the words under a picture; and what is seen in a picture.
    enum Piece: Sendable, Equatable { case slide, scan, text(UUID), picture(UUID) }
    let page: UUID
    let piece: Piece
    let range: NSRange
}

/// A text as the search compares it, with the way back from each of its characters to the text
/// as it is written. The rules are the library's (`Library.folded`): a word is found with or
/// without its vowel marks, with a final or a regular letter at its end, over the end of a line,
/// and by any part of it.
nonisolated struct FoldedText: Sendable {
    private var units: [UInt16] = []
    /// For each unit, where the character it came from starts in the original.
    private var places: [Int32] = []

    init(_ text: String) {
        units.reserveCapacity(text.utf16.count)
        places.reserveCapacity(text.utf16.count)
        var at: Int32 = 0
        var gap = false
        func isLetter(_ value: UInt32) -> Bool {
            (0x61...0x7A).contains(value) || (0x5D0...0x5EA).contains(value) || (0x30...0x39).contains(value)
        }
        for scalar in text.unicodeScalars {
            var value = scalar.value
            if (0x41...0x5A).contains(value) { value += 0x20 }
            if isLetter(value), let plain = Unicode.Scalar(value) {
                append(Library.finalLetters[plain] ?? plain, at, &gap)
            } else if value < 0x80, scalar != "\"", scalar != "'" {
                gap = true
            } else {
                // Rare: a letter with its marks in one, a sign that stands for letters, a mark.
                for part in String(scalar).decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
                    let properties = part.properties
                    if properties.generalCategory == .nonspacingMark || properties.generalCategory == .enclosingMark { continue }
                    if Library.shortFormMarks.contains(part) { continue }
                    if properties.isAlphabetic || properties.numericType != nil {
                        append(Library.finalLetters[part] ?? part, at, &gap)
                    } else {
                        gap = true
                    }
                }
            }
            at += Int32(UTF16.width(scalar))
        }
    }

    private mutating func append(_ scalar: Unicode.Scalar, _ place: Int32, _ gap: inout Bool) {
        if gap, !units.isEmpty {
            units.append(0x20)
            places.append(place)
        }
        gap = false
        for unit in UTF16.encode(scalar)! {
            units.append(unit)
            places.append(place)
        }
    }

    var isEmpty: Bool { units.isEmpty }
    var string: String { String(decoding: units, as: UTF16.self) }

    func contains(_ words: FoldedText) -> Bool { place(of: words, from: 0) != nil }

    /// The places of `words` in the original text, in order, none over another.
    func ranges(of words: FoldedText) -> [NSRange] {
        var found: [NSRange] = []
        var from = 0
        while let start = place(of: words, from: from) {
            from = start + words.units.count
            let first = Int(places[start])
            // To the start of the last letter; whoever marks it takes the letter whole.
            found.append(NSRange(location: first, length: Int(places[from - 1]) - first + 1))
        }
        return found
    }

    /// The first place of `words` at `from` or after it.
    private func place(of words: FoldedText, from: Int) -> Int? {
        guard !words.units.isEmpty, from + words.units.count <= units.count else { return nil }
        return units.withUnsafeBytes { all in
            words.units.withUnsafeBytes { part in
                var from = from * 2
                while let base = all.baseAddress, from + part.count <= all.count,
                      let hit = memmem(base + from, all.count - from, part.baseAddress!, part.count) {
                    let offset = base.distance(to: UnsafeRawPointer(hit))
                    if offset % 2 == 0 { return offset / 2 }
                    from = offset + 1 // half of one letter and half of the next
                }
                return nil
            }
        }
    }
}

/// Finds words in the typed text of the notebooks and in the text of the PDFs behind their
/// pages, off the main actor. The text of a PDF is read once, a page at a time, and kept on disk
/// among the files the system may clear: a file that is not there is made again from the PDF.
/// A PDF is named by the hash of its bytes, so its text never grows old. So is a picture, whose
/// words are seen once: that takes about a second, so a search never waits for it, and finds in
/// pictures what was seen until then.
/// ponytail: the text of every PDF searched stays in memory, about 6 bytes a letter: 8 MB for a
/// thousand full pages. Drop the ones not used lately if a library passes that by much.
actor Finder {
    static let shared = Finder(cache: URL.cachesDirectory.appending(path: "find-1", directoryHint: .isDirectory))

    private let cache: URL
    private var slides: [String: [FoldedText]] = [:]
    private var reading: [String: Task<[FoldedText], Never>] = [:]
    private var typed: [UUID: (number: Int, boxes: [Box])] = [:]
    /// What was seen in pictures and on scanned pages, by `name(of:)` or the picture's file.
    private var seen: [String: Seen] = [:]
    private var looking: [String: Task<PictureWords?, Never>] = [:]
    private let reader: PictureWords.Reader
    /// The PDF whose words were marked last, open to mark the next ones.
    private var open: (source: String, document: PDFDocument)?

    /// A text on the page, or a picture with the words under it.
    private nonisolated struct Box { let id: UUID, text: FoldedText, picture: PictureBody? }
    private nonisolated struct Seen { let words: PictureWords, text: FoldedText }

    init(cache: URL, reader: @escaping PictureWords.Reader = PictureWords.read) {
        self.cache = cache
        self.reader = reader
    }

    /// Reads what a search of the notebook will need, so that the first one is not slower than the rest.
    func prepare(_ notebook: FindNotebook) async {
        for page in notebook.pages where !Task.isCancelled {
            _ = await slide(of: page, in: notebook.folder)
            _ = boxes(of: page, in: notebook.folder)
        }
        await look(through: notebook)
    }

    /// Reads the pictures and the scanned pages that were not read yet, one after the other.
    /// Whether there were any.
    @discardableResult func look(through notebook: FindNotebook) async -> Bool {
        var any = false
        for page in notebook.pages {
            if let source = page.source, let slide = await slide(of: page, in: notebook.folder), slide.isEmpty, !Task.isCancelled {
                any = await look(at: .page(Self.url(source, in: notebook.folder), page.slide), Self.name(of: page)) || any
            }
            for case let picture? in boxes(of: page, in: notebook.folder).map(\.picture) where !Task.isCancelled {
                any = await look(at: .file(notebook.folder.appending(path: "media").appending(path: picture.file)), picture.file) || any
            }
            if Task.isCancelled { break }
        }
        return any
    }

    /// Every place in the notebook where the words are: page after page, on each page first in
    /// its slide and then in its text boxes from the top down.
    func hits(_ query: String, in notebook: FindNotebook) async -> [FindHit] {
        let words = FoldedText(query)
        guard !words.isEmpty else { return [] }
        var hits: [FindHit] = []
        for page in notebook.pages {
            if Task.isCancelled { return [] }
            if let slide = await slide(of: page, in: notebook.folder) {
                hits += slide.ranges(of: words).map { FindHit(page: page.id, piece: .slide, range: $0) }
                if slide.isEmpty, let seen = known(Self.name(of: page)) {
                    hits += seen.text.ranges(of: words).map { FindHit(page: page.id, piece: .scan, range: $0) }
                }
            }
            for box in boxes(of: page, in: notebook.folder) {
                hits += box.text.ranges(of: words).map { FindHit(page: page.id, piece: .text(box.id), range: $0) }
                if let seen = box.picture.flatMap({ text(in: $0) }) {
                    hits += seen.ranges(of: words).map { FindHit(page: page.id, piece: .picture(box.id), range: $0) }
                }
            }
        }
        return hits
    }

    /// The notebooks whose pages hold the words.
    func notebooks(with query: String, in notebooks: [FindNotebook]) async -> Set<UUID> {
        let words = FoldedText(query)
        guard !words.isEmpty else { return [] }
        var found: Set<UUID> = []
        for notebook in notebooks {
            for page in notebook.pages {
                if Task.isCancelled { return found }
                let slide = await slide(of: page, in: notebook.folder)
                if slide?.contains(words) == true
                    || (slide?.isEmpty == true && known(Self.name(of: page))?.text.contains(words) == true)
                    || boxes(of: page, in: notebook.folder).contains(where: {
                        $0.text.contains(words) || $0.picture.flatMap({ text(in: $0) })?.contains(words) == true
                    }) {
                    found.insert(notebook.id)
                    break
                }
            }
        }
        return found
    }

    /// The PDF behind a page, open for this actor alone.
    func document(_ source: String, in folder: URL) -> PDFDocument? {
        if let open, open.source == source { return open.document }
        guard let document = PDFDocument(url: Self.url(source, in: folder)) else { return nil }
        open = (source, document)
        return document
    }

    /// The search is over: nothing holds a PDF open.
    func close() { open = nil }

    private static func url(_ source: String, in folder: URL) -> URL {
        folder.appending(path: "sources", directoryHint: .isDirectory).appending(path: source)
    }

    private func slide(of page: FindPage, in folder: URL) async -> FoldedText? {
        guard let source = page.source else { return nil }
        let texts: [FoldedText]
        if let known = slides[source] {
            texts = known
        } else if let task = reading[source] {
            texts = await task.value // another search asked first
        } else {
            let task = Task { await read(source, in: folder) }
            reading[source] = task
            texts = await task.value
            reading[source] = nil
        }
        return texts.indices.contains(page.slide) ? texts[page.slide] : nil
    }

    private func read(_ source: String, in folder: URL) async -> [FoldedText] {
        let kept = cache.appending(path: source + ".json")
        if let data = try? Data(contentsOf: kept), let texts = try? JSONDecoder().decode([String].self, from: data) {
            let folded = texts.map(FoldedText.init)
            slides[source] = folded
            return folded
        }
        // Not remembered when there is no PDF to read: it may still be on its way.
        guard let document = PDFDocument(url: Self.url(source, in: folder)) else { return [] }
        var texts: [String] = []
        for number in 0..<document.pageCount {
            texts.append(autoreleasepool { document.page(at: number)?.string ?? "" })
            await Task.yield() // a search of another notebook goes on between two pages
        }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try? JSONEncoder().encode(texts).write(to: kept, options: .atomic)
        let folded = texts.map(FoldedText.init)
        slides[source] = folded
        return folded
    }

    // MARK: Pictures

    /// The words on a page that is a picture, or in the picture `file`, when they were seen already.
    func words(on page: PageBackground) -> PictureWords? {
        known(Self.name(source: page.source, slide: page.pageIndex))?.words
    }

    func words(in picture: PictureBody) -> PictureWords? { known(picture.file)?.words.inside(picture.crop) }

    private static func name(of page: FindPage) -> String { name(source: page.source ?? "", slide: page.slide) }
    private static func name(source: String, slide: Int) -> String { "\(source)-\(slide)" }

    private func text(in picture: PictureBody) -> FoldedText? {
        guard let seen = known(picture.file) else { return nil }
        return picture.crop == nil ? seen.text : FoldedText(seen.words.inside(picture.crop).text)
    }

    private func known(_ name: String) -> Seen? {
        if let known = seen[name] { return known }
        guard let data = try? Data(contentsOf: kept(name)), let words = try? JSONDecoder().decode(PictureWords.self, from: data) else { return nil }
        return keep(words, name)
    }

    private func kept(_ name: String) -> URL { cache.appending(path: name + ".words.json") }

    @discardableResult private func keep(_ words: PictureWords, _ name: String) -> Seen {
        let new = Seen(words: words, text: FoldedText(words.text))
        seen[name] = new
        return new
    }

    /// Whether the picture was not known before.
    private func look(at place: PictureWords.Place, _ name: String) async -> Bool {
        if known(name) != nil { return false }
        if let task = looking[name] { return await task.value != nil } // someone else looks at it now
        let task = Task { [reader] in await PictureWords.look(at: place, with: reader) }
        looking[name] = task
        let words = await task.value
        looking[name] = nil
        // One that could not be read is tried again when the app opens, not at every search.
        keep(words ?? PictureWords(), name)
        guard let words else { return false }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try? JSONEncoder().encode(words).write(to: kept(name), options: .atomic)
        return true
    }

    private func boxes(of page: FindPage, in folder: URL) -> [Box] {
        guard let number = page.elements else { return [] }
        if let known = typed[page.id], known.number == number { return known.boxes }
        let elements = PageElements.read(PageFiles(folder: folder, page: page.id).url(.elements))
        let boxes = elements.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            .compactMap { element -> Box? in
                guard let text = element.letters?.string ?? element.picture.map({ $0.look?.caption ?? "" }) else { return nil }
                return Box(id: element.id, text: FoldedText(text), picture: element.picture)
            }
        typed[page.id] = (number, boxes)
        return boxes
    }
}
