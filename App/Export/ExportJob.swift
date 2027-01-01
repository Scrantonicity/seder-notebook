import PDFKit
import PencilKit
import UIKit

/// How notebooks go out of the app. Kept from one time to the next; which pages go is not.
nonisolated struct ExportOptions: Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case pdf, notebook, text, png, jpeg

        var title: String {
            switch self {
            case .notebook: "מחברת"
            case .text: "טקסט"
            case .pdf, .png, .jpeg: rawValue.uppercased()
            }
        }
        /// The pages are drawn for it, so how they look can be chosen.
        var isDrawn: Bool { self != .notebook && self != .text }
        /// The recordings can go along: inside a notebook, and in one ZIP with a PDF or a text.
        var takesRecordings: Bool { self == .notebook || isPacked }
        fileprivate var isPacked: Bool { self == .pdf || self == .text }
    }

    /// How heavy a PDF may be. The writing, the words and the slides are as sharp in all three:
    /// only the pictures the student put on the pages are packed tighter.
    enum Weight: String, CaseIterable, Sendable {
        case small, medium, full

        var title: String {
            switch self {
            case .small: "קטן"
            case .medium: "בינוני"
            case .full: "מלא"
            }
        }

        var packing: PageImage.Packing? {
            switch self {
            case .small: PageImage.Packing(pictures: 1, quality: 0.5)
            case .medium: PageImage.Packing(pictures: 2, quality: 0.75)
            case .full: nil
            }
        }
    }

    /// What becomes of the strips of tape: as each is on its page, or all covering, or all open.
    enum Tapes: String, CaseIterable, Sendable {
        case asIs, covered, open

        var title: String {
            switch self {
            case .asIs: "כמו בדף"
            case .covered: "סגורים"
            case .open: "פתוחים"
            }
        }

        func laid(_ elements: [PageElement]) -> [PageElement] {
            self == .asIs ? elements : PageElements.opened(elements, self == .open)
        }
    }

    var kind = Kind.pdf
    var weight = Weight.full
    /// The lines, squares and dots of the paper. Its colour goes out either way.
    var lines = true
    var tapes = Tapes.asIs
    /// Each page of a PDF a little smaller, in a white border: for a printer, for a binder's holes.
    var edges = false
    /// What opens the PDF. Empty: it opens without one. Never kept for the next time.
    var password = ""
    /// The recordings go along. Nothing in a notebook that has none.
    var recordings = false

    /// A PDF takes a password of up to 32 letters without accents, digits and signs. One in
    /// Hebrew would make a file that nothing opens.
    static func takes(_ password: String) -> Bool { password.count <= 32 && password.utf8.allSatisfy { (0x21...0x7E).contains($0) } }

    /// "PDF · גודל מלא · בלי שורות הדף"
    var summary: String {
        var parts = [kind.title]
        if kind == .pdf { parts.append("גודל \(weight.title)") }
        if kind.isDrawn, !lines { parts.append("בלי שורות הדף") }
        if kind.isDrawn, tapes != .asIs { parts.append("סרטי כיסוי \(tapes.title)") }
        if kind == .pdf, edges { parts.append("עם שוליים") }
        if kind == .pdf, !password.isEmpty { parts.append("עם סיסמה") }
        return parts.joined(separator: " · ")
    }
}

/// Notebooks on their way to files. What they are made of is gathered on the main actor, from
/// the store; the files are written off it, so a long notebook does not hold up the screen.
nonisolated struct ExportJob: Sendable {
    struct Sheet: Sendable {
        let page: Page
        /// The page's place in its notebook, from 1.
        let number: Int
        let files: PageFiles
        let source: URL?
        /// Ink and elements that wait to be written to the page's files.
        var waiting: (ink: Data, elements: [PageElement])?
    }

    struct Part: Sendable {
        let notebook: Notebook
        let folder: URL
        let sheets: [Sheet]
        var title: String { notebook.title }
        var media: URL { folder.appending(path: "media", directoryHint: .isDirectory) }
    }

    /// What was written, and the pages with ink or text that could not be read: they go out
    /// without it, and the student is told.
    struct Files: Sendable, Equatable {
        var urls: [URL] = []
        var unread: [Int] = []
        /// The pages whose slide could not be read: they go out without it.
        var bare: [Int] = []
        /// A strip of tape is on one of the pages.
        var taped = false
        /// The notebooks without a typed word, which made no file of text.
        var untyped: [UUID] = []
    }

    var parts: [Part]
    var options = ExportOptions()
    /// The ink of a PDF as one picture of each page: for paper, which is no file to keep.
    var inkIsPicture = false

    /// Every sheet of every notebook.
    var count: Int { parts.reduce(0) { $0 + $1.sheets.count } }

    /// The live pages of `notebooks`, or those of them in `pages`, each notebook's in its order.
    @MainActor
    init(_ notebooks: [Notebook], pages: [UUID]? = nil, options: ExportOptions = ExportOptions(), store: NotebookStore) {
        // Only a store that could not write holds ink that is not in the files.
        let unsaved = if case .saved = store.saveState { false } else { true }
        let asked = pages.map(Set.init)
        parts = notebooks.map { notebook in
            Part(notebook: notebook, folder: store.folder(notebook.id), sheets: notebook.livePages.enumerated().compactMap { place, page in
                // The empty pages at the end are there to write on, and are no pages of the notebook yet.
                // One of them asked for alone is what the student wants.
                let waits = place >= notebook.ownPages.count && !store.isWritten(page.id, in: notebook.id)
                guard asked.map({ $0.contains(page.id) && (!waits || $0.count == 1) }) ?? !waits else { return nil }
                return Sheet(page: page, number: place + 1, files: store.files(notebook: notebook.id, page: page.id),
                             source: page.background.map { store.sourceURL(notebook: notebook.id, source: $0.source) },
                             waiting: unsaved ? (store.drawing(notebook: notebook.id, page: page.id).dataRepresentation(),
                                               store.elements(notebook: notebook.id, page: page.id)) : nil)
            })
        }
        .filter { !$0.sheets.isEmpty }
        self.options = options
    }

    /// Writes the files off the main actor. `wrote` is told how many sheets are done.
    @concurrent
    func files(wrote: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> Files {
        var made = try write(wrote: wrote)
        guard options.recordings, options.kind.isPacked else { return made }
        for (place, part) in parts.filter({ !made.untyped.contains($0.notebook.id) }).enumerated() {
            made.urls[place] = try await SoundExport.pack(made.urls[place], withSoundOf: part.folder.appending(path: "audio"))
        }
        return made
    }

    /// The files in a folder of their own, so that two notebooks of one name, or one that is
    /// still being sent, are never written over.
    func write(wrote: (Int) -> Void = { _ in }) throws -> Files {
        // Without a page the renderer writes a file that is no PDF.
        guard count > 0, ExportOptions.takes(options.password) else { throw CocoaError(.fileWriteUnknown) }
        let folder = try Self.freshFolder()
        var isWhole = false
        // What was cut short, or did not fit, is of no use to anyone.
        defer { if !isWhole { try? FileManager.default.removeItem(at: folder) } }
        var made = Files()
        var done = 0
        var names: Set<String> = []
        for part in parts {
            let name = Self.unused(Self.fileName(part.title), names: &names)
            // The files of the notebook's slides, each opened once.
            var open: [URL: PDFDocument] = [:]
            func draw(_ sheet: Sheet, with drawing: (Page, PKDrawing, PDFDocument?, [PageElement]) -> Void) {
                // A page's ink can be a picture of some megabytes: let go of it before the next page.
                autoreleasepool {
                    let ink = Self.ink(of: sheet)
                    let elements = Self.elements(of: sheet)
                    if ink == nil || elements == nil { made.unread.append(sheet.number) }
                    if let url = sheet.source, open[url] == nil { open[url] = PDFDocument(url: url) }
                    if let url = sheet.source, open[url] == nil { made.bare.append(sheet.number) }
                    var page = sheet.page
                    if !options.lines {
                        page.paper = .blank
                        // A form is what the page is, and a ruling only helps the hand.
                        if page.known?.isRuling == true { page.form = nil }
                    }
                    if elements?.contains(where: { $0.tape != nil }) == true { made.taped = true }
                    drawing(page, ink ?? PKDrawing(), sheet.source.flatMap { open[$0] }, options.tapes.laid(elements ?? []))
                }
                done += 1
                wrote(done)
            }
            switch options.kind {
            case .pdf:
                let url = folder.appending(path: "\(name).pdf")
                // A notebook with a sheet of a named size is printed on its real sheets, all its
                // pages in one measure. Any other keeps the page as large as the canvas counts.
                let real = part.sheets.contains { $0.page.sheet != nil }
                let format = UIGraphicsPDFRendererFormat()
                if !options.password.isEmpty {
                    format.documentInfo = [kCGPDFContextUserPassword as String: options.password, kCGPDFContextOwnerPassword as String: options.password,
                                           kCGPDFContextEncryptionKeyLength as String: 128]
                }
                try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: PageGeometry.size), format: format).writePDF(to: url) { context in
                    for sheet in part.sheets where !Task.isCancelled {
                        draw(sheet) { page, ink, source, elements in
                            // A board is one sheet as large as what is on it, as far as a PDF's sheet goes.
                            let shown = PageImage.part(of: page, ink: ink, elements: elements)
                            let zoom = page.isBoard ? min(1, 14_400 / max(shown.width, shown.height)) : real ? page.printedWidth / page.size.width : 1
                            context.beginPage(withBounds: CGRect(x: 0, y: 0, width: shown.width * zoom, height: shown.height * zoom), pageInfo: [:])
                            context.cgContext.scaleBy(x: zoom, y: zoom)
                            if options.edges {
                                let edge = (1 - Self.insideEdges) / 2
                                context.cgContext.translateBy(x: shown.width * edge, y: shown.height * edge)
                                context.cgContext.scaleBy(x: Self.insideEdges, y: Self.insideEdges)
                            }
                            PageImage.draw(page, ink: ink, source: source, elements: elements, media: part.media,
                                           packing: options.weight.packing, strokes: !inkIsPicture, in: context.cgContext)
                        }
                    }
                }
                try Task.checkCancellation()
                made.urls.append(url)
            case .notebook:
                let url = folder.appending(path: "\(name).\(NotebookFile.ending)")
                var notebook = part.notebook, waiting: [String: Data] = [:]
                notebook.pages = part.sheets.map(\.page)
                for sheet in part.sheets {
                    guard let new = sheet.waiting else { continue }
                    waiting[sheet.files.url(.ink).lastPathComponent] = new.ink
                    waiting[sheet.files.url(.elements).lastPathComponent] = try PageElements.encode(new.elements)
                }
                try NotebookFile.write(notebook, from: part.folder, waiting: waiting, recordings: options.recordings, to: url)
                done += part.sheets.count
                wrote(done)
                made.urls.append(url)
            case .text:
                var pages: [[PageElement]] = []
                for sheet in part.sheets {
                    let elements = Self.elements(of: sheet)
                    if elements == nil { made.unread.append(sheet.number) }
                    pages.append(elements ?? [])
                    done += 1
                    wrote(done)
                }
                guard let data = try TypedText.rtf(pages) else {
                    made.untyped.append(part.notebook.id)
                    continue
                }
                let url = folder.appending(path: "\(name).rtf")
                try data.write(to: url)
                made.urls.append(url)
            case .png, .jpeg:
                for sheet in part.sheets {
                    try Task.checkCancellation()
                    var data: Data?
                    draw(sheet) { page, ink, source, elements in
                        let picture = PageImage.image(page, ink: ink, source: source, elements: elements, media: part.media,
                                                      width: page.size.width, scale: Self.pixels)
                        data = options.kind == .png ? picture.pngData() : picture.jpegData(compressionQuality: 0.9)
                    }
                    let place = part.sheets.count == 1 ? "" : " – עמוד \(sheet.number)"
                    let url = folder.appending(path: "\(name)\(place).\(options.kind == .png ? "png" : "jpg")")
                    guard let data else { throw CocoaError(.fileWriteUnknown) }
                    try data.write(to: url)
                    made.urls.append(url)
                }
            }
        }
        isWhole = true
        return made
    }

    /// Pixels for each point of a page in a picture: enough to print a page of notes.
    private static let pixels: CGFloat = 3
    /// How much of a sheet its page takes when it has a border: some 10 mm at each side of an A4,
    /// more than a printer leaves white by itself.
    private static let insideEdges: CGFloat = 0.9

    /// The page's ink. Nil when its file is there and does not read, also when it holds more
    /// than it shows.
    private static func ink(of sheet: Sheet) -> PKDrawing? {
        if let waiting = sheet.waiting { return try? PKDrawing(data: waiting.ink) }
        let url = sheet.files.url(.ink)
        guard let data = try? Data(contentsOf: url) else {
            return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? nil : PKDrawing() // never written on
        }
        guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty || data.count <= 128 else { return nil }
        return drawing
    }

    /// The page's text and pictures. Nil when their file is there and does not read.
    private static func elements(of sheet: Sheet) -> [PageElement]? {
        if let waiting = sheet.waiting { return waiting.elements }
        let url = sheet.files.url(.elements)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return [] }
        return (try? Data(contentsOf: url)).flatMap(PageElements.decode)
    }

    /// The notebook's name without what a file's name cannot hold.
    static func fileName(_ title: String) -> String {
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines)).joined()
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        // A name in Hebrew takes two bytes a letter, and a file's name has 255.
        return name.isEmpty ? "מחברת" : String(name.prefix(80))
    }

    private static func unused(_ name: String, names: inout Set<String>) -> String {
        var free = name
        var next = 2
        while !names.insert(free.lowercased()).inserted {
            free = "\(name) \(next)"
            next += 1
        }
        return free
    }

    private static func freshFolder() throws -> URL {
        let fm = FileManager.default
        let all = fm.temporaryDirectory.appending(path: "export", directoryHint: .isDirectory)
        // What was sent yesterday is of no more use; what was made a moment ago may still be on its way.
        for old in (try? fm.contentsOfDirectory(at: all, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            if let made = try? old.resourceValues(forKeys: [.creationDateKey]).creationDate, made < .now.addingTimeInterval(-86_400) {
                try? fm.removeItem(at: old)
            }
        }
        let folder = all.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
