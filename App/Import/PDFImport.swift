import CryptoKit
import Foundation
import Observation
import PDFKit

/// How the slides of a file become a notebook.
struct ImportOptions: Codable, Equatable {
    var title: String
    /// Where the writing room goes on every slide's page.
    var margin: Margin
    /// A blank page of the notebook's paper after each slide.
    var blankAfterEach: Bool
    var isSample = false
}

/// Why an import did not start, in the words the student is shown. They hold for one file, and
/// after the names of several.
nonisolated enum ImportError: LocalizedError {
    /// Not a PDF, damaged, locked with a password, or without pages.
    case unreadable
    /// An office file that is closed with a password, for certain.
    case locked
    /// An office file over `OfficeFile.mostBytes`.
    case tooLarge
    /// An office file that was not read within `OfficeFile.patience`.
    case tooSlow
    /// A file of a kind the app does not read.
    case notTaken
    /// Past the `FolderFile.most` files of a folder.
    case tooMany
    /// Said of a folder: there is no file in it, or in the folders in it.
    case emptyFolder
    case noSpace
    /// Pages are still coming into the notebook that was to be joined.
    case busy
    /// The chosen pages could not be written as one file.
    case notPrepared
    /// The student closed the import before this file's turn.
    case stopped

    var errorDescription: String? {
        switch self {
        case .unreadable: "הקובץ לא נפתח"
        case .locked: "יש סיסמה על הקובץ. אפשר לשמור עותק בלי סיסמה באפליקציה שבה הוא נוצר, ולייבא את העותק."
        case .tooLarge: "הקובץ גדול מ-\(OfficeFile.mostBytes / 1_000_000) מ״ב, הגבול לקובצי Word, PowerPoint ו-Excel. אפשר לשמור אותו כ-PDF, או לחלק אותו לכמה קבצים."
        case .tooSlow: "פתיחת הקובץ ארכה יותר מדי זמן. אפשר לשמור אותו כ-PDF באפליקציה שבה הוא נוצר, ולייבא את ה-PDF."
        case .notTaken: "קובץ מהסוג הזה לא נפתח כאן. אפשר לייבא PDF, תמונה או קובץ Word, PowerPoint ו-Excel."
        case .tooMany: "מתיקייה אחת נכנסים עד \(FolderFile.most) קבצים. אפשר להעביר את השאר לתיקייה אחרת ולייבא גם אותה."
        case .emptyFolder: "לא נמצאו קבצים בתיקייה."
        case .noSpace: NotebookStore.noSpace
        case .busy: "עוד נכנסים עמודים למחברת הזאת. אפשר לייבא אליה שוב כשהם יגיעו כולם."
        case .notPrepared: "הקובץ לא מוכן לייבוא. כדאי לבדוק שיש מקום פנוי באייפד ולנסות שוב."
        case .stopped: "הייבוא הופסק לפני הקובץ הזה."
        }
    }

    /// The old office formats do not say for certain that they are locked, so it is only a guess here.
    var recoverySuggestion: String? {
        self == .unreadable ? "אולי הוא ריק, פגום או נעול בסיסמה. כדאי לפתוח אותו באפליקציה שבה הוא נוצר, ולשמור עותק חדש." : nil
    }
}

/// One file on its way into one notebook. The first slide is in the notebook when the job is
/// handed out; the rest follow a few at a time, so the student can already write.
///
/// The notebook's folder holds `import.json` until the last slide is in. If the app is killed
/// before that, `NotebookStore.resumeImports` goes on from there, and a slide that is already
/// in the notebook is never added a second time.
@Observable
final class PDFImportJob {
    enum State: Equatable {
        /// `done` of the file's `total` slides were gone through.
        case running(done: Int, total: Int)
        /// Every slide was gone through; `skipped` of them could not be read.
        case finished(skipped: Int)
        case failed(String)
    }

    private(set) var state: State
    let notebookID: UUID
    /// The slides in the file.
    let total: Int
    /// The slides that could not be read, by their place in the file.
    /// ponytail: kept in memory only. After the app is closed the student is no longer offered
    /// another try, and slides skipped before a kill are not counted after the resume.
    private(set) var skipped: [Int] = []
    /// Ends when the last slide was gone through. Nil when there was nothing left to do.
    @ObservationIgnored private(set) var task: Task<Void, Never>?

    @ObservationIgnored private weak var store: NotebookStore?
    @ObservationIgnored private var document: PDFDocument
    /// The file's name in the notebook's sources.
    private let source: String
    private let options: ImportOptions
    /// Pages that showed the same file before this import began, in a notebook that was joined.
    private let before: Set<UUID>
    /// The page the slides follow. Nil: they come at the end.
    private let after: UUID?

    /// The fewest slides added between two turns of everything else on the main actor. Each time the
    /// list of all the pages is written whole, so the more slides are in, the more are added at once:
    /// a book of five hundred pages came in with a hundred such writings, and does with thirty.
    private static let batch = 5, most = 50
    /// A wait between two batches. None in the app; a UI test that closes the app in the middle
    /// of an import sets one, to have a middle to close it in (`Launch.importForTest`).
    static var pause = Duration.zero

    /// "מייבא עמודים · 12 מתוך 40"
    var progress: String {
        if case .running(let done, let total) = state { "מייבא עמודים · \(done) מתוך \(total)" } else { "" }
    }

    /// What to tell the student when slides were left out: "38 מתוך 40 עמודים נכנסו · 2 לא נקראו".
    var summary: String {
        "\(total - skipped.count) מתוך \(total) עמודים נכנסו · " + (skipped.count == 1 ? "אחד לא נקרא" : "\(skipped.count) לא נקראו")
    }

    /// Opens a PDF whose pages can be shown. Throws for anything else: not a PDF, damaged,
    /// locked with a password, or without pages. On any thread.
    nonisolated static func open(_ url: URL) throws -> PDFDocument {
        guard let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 else {
            throw ImportError.unreadable
        }
        return document
    }

    /// Goes through the slides from the marker's next one on. One slide is added before this
    /// returns; the others follow a few at a time.
    fileprivate init(store: NotebookStore, notebookID: UUID, marker: Marker, document: PDFDocument) {
        self.store = store
        self.notebookID = notebookID
        self.document = document
        source = marker.source
        options = marker.options
        before = marker.before ?? []
        after = marker.after
        total = document.pageCount
        let start = min(max(0, marker.nextIndex), total)
        state = .running(done: start, total: total)
        // At once, so the notebook opens on its first slide.
        guard let first = step(from: start, count: 1), first < total else {
            finish()
            return
        }
        task = Task {
            var next = first
            while next < total {
                await Task.yield() // a turn for the pen and the screen between batches
                if Self.pause > .zero { try? await Task.sleep(for: Self.pause) }
                guard let after = step(from: next, count: min(max(Self.batch, next / 4), Self.most)) else { break }
                next = after
            }
            finish()
        }
    }

    /// A job that could not go on.
    fileprivate init(failed message: String, notebookID: UUID, document: PDFDocument = PDFDocument()) {
        self.notebookID = notebookID
        self.document = document
        (source, options, before, after, total) = ("", ImportOptions(title: "", margin: .none, blankAfterEach: false), [], nil, 0)
        state = .failed(message)
    }

    /// Tries once more the slides that could not be read, from the file as it is now. A slide
    /// that reads goes to its place among the others. A canvas showing the notebook saves first.
    func retrySkipped() {
        guard case .finished = state, let store, var notebook = store.notebook(notebookID),
              let fresh = PDFDocument(url: store.sourceURL(notebook: notebookID, source: source)) else { return }
        document = fresh
        let again = skipped
        skipped = []
        for index in again {
            let pages = self.pages(forSlide: index)
            guard !pages.isEmpty else { continue }
            notebook.pages.insert(contentsOf: pages, at: place(ofSlide: index, in: notebook))
        }
        store.update(notebook)
        finish()
    }

    /// Where slide `index` goes among the pages: after the slide before it, and after the blank page
    /// that follows that slide. With none before it, ahead of the first that came in after it, and
    /// else after the page they were asked for at, or at the end.
    private func place(ofSlide index: Int, in notebook: Notebook) -> Int {
        guard let last = notebook.pages.lastIndex(where: { slide(on: $0).map { $0 < index } ?? false }) else {
            return notebook.pages.firstIndex { slide(on: $0) != nil }
                ?? after.flatMap { after in notebook.pages.firstIndex { $0.id == after && !$0.isWaiting } }.map { $0 + 1 } ?? notebook.end
        }
        let at = last + 1
        let follows = options.blankAfterEach && at < notebook.pages.count && notebook.pages[at].background == nil && !notebook.pages[at].isWaiting
        return follows ? at + 1 : at
    }

    /// Adds `count` slides from `next` on and moves the marker on. Returns the slide after
    /// them, or nil when the notebook is gone.
    private func step(from next: Int, count: Int) -> Int? {
        guard let store, var notebook = store.notebook(notebookID) else { return nil }
        let end = min(next + count, total)
        // The marker is written after the pages, so it can be a batch behind what is in the
        // notebook. A slide the notebook holds, in the trash too, is not added again.
        let held = Set(notebook.pages.compactMap(slide(on:)))
        for index in next..<end where !held.contains(index) {
            // The page that waits stays the last.
            notebook.pages.insert(contentsOf: pages(forSlide: index), at: after == nil ? notebook.end : place(ofSlide: index, in: notebook))
        }
        store.update(notebook)
        try? Marker(source: source, options: options, nextIndex: end, before: before.isEmpty ? nil : before, after: after).write(to: store.importMarker(notebookID))
        state = .running(done: end, total: total)
        return end
    }

    /// The slide of this import that `page` shows, if it shows one.
    private func slide(on page: Page) -> Int? {
        page.background?.source == source && !before.contains(page.id) ? page.background?.pageIndex : nil
    }

    /// The page of slide `index`, with a blank page after it when asked for. Empty, and the
    /// slide counted as skipped, when it cannot be shown.
    private func pages(forSlide index: Int) -> [Page] {
        guard let page = Self.page(forSlide: index, of: document, source: source, margin: options.margin) else {
            skipped.append(index)
            return []
        }
        return options.blankAfterEach ? [page, Page(id: UUID(), paper: .lined, paperColor: .white)] : [page]
    }

    /// The page that shows slide `index` of `document` with its writing room. Nil when there is
    /// nothing to show: no such page in the file, or a page without a size.
    static func page(forSlide index: Int, of document: PDFDocument, source: String, margin: Margin) -> Page? {
        guard let slide = document.page(at: index) else { return nil }
        let box = slide.bounds(for: .cropBox)
        // The size the slide is seen at: a page turned a quarter is as wide as it was tall.
        let seen = slide.rotation % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
        // A page a fiftieth as wide as it is tall, or the other way, is not something to write beside.
        guard seen.width >= 1, seen.height >= 1, (0.02...50).contains(seen.width / seen.height) else { return nil }
        let place = PageGeometry.slidePage(seen, margin: margin)
        // The room beside the slide is the notebook's usual paper.
        return Page(id: UUID(), size: place.size, paper: .lined, paperColor: .white,
                    background: PageBackground(source: source, pageIndex: index, slideRect: place.slideRect))
    }

    private func finish() {
        guard let store else { return }
        try? FileManager.default.removeItem(at: store.importMarker(notebookID))
        state = .finished(skipped: skipped.count)
        // With nothing left out there is nothing to say.
        if skipped.isEmpty, store.imports[notebookID] === self { store.imports[notebookID] = nil }
    }

    /// `<notebook>/import.json`: what an import that did not finish needs to go on.
    struct Marker: Codable {
        var source: String
        var options: ImportOptions
        /// The first slide not gone through yet.
        var nextIndex: Int
        /// The pages that showed this file already: they are not slides this import has brought.
        var before: Set<UUID>?
        /// The page they follow. Nil, and in the markers of earlier builds: the last one.
        var after: UUID?

        init(source: String, options: ImportOptions, nextIndex: Int, before: Set<UUID>? = nil, after: UUID? = nil) {
            (self.source, self.options, self.nextIndex, self.before, self.after) = (source, options, nextIndex, before, after)
        }

        init?(at url: URL) {
            guard let data = try? Data(contentsOf: url), let marker = try? JSONDecoder().decode(Marker.self, from: data) else { return nil }
            self = marker
        }

        func write(to url: URL) throws {
            try JSONEncoder().encode(self).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}

extension NotebookStore {
    /// Starts a notebook from the slides of the PDF at `url`. Throws when the file cannot be
    /// read (not a PDF, damaged, locked with a password, no pages) or cannot be copied, and then
    /// nothing was created. Otherwise the notebook is there with its first slide, and the job
    /// tells how the rest is coming along.
    /// `name`: what `sourceName` says of the file, when it was asked before; `original`: what it says of
    /// the file the student picked, when this one was made from it.
    /// The notebook is in its place from its first moment: in `subject`, or in one for each of `folders` there.
    @discardableResult
    func importPDF(at url: URL, name: String? = nil, options: ImportOptions, under subject: UUID? = nil, folders: [String] = [], original: String? = nil) throws -> PDFImportJob {
        _ = try PDFImportJob.open(url)
        let id = UUID()
        let marker: PDFImportJob.Marker
        let document: PDFDocument
        do {
            marker = PDFImportJob.Marker(source: try keepSource(url, in: id, name: name), options: options, nextIndex: 0)
            // The notebook's own copy: the student's file may move or change.
            document = try PDFImportJob.open(sourceURL(notebook: id, source: marker.source))
            try marker.write(to: importMarker(id))
        } catch {
            try? FileManager.default.removeItem(at: folder(id)) // of a notebook that never was
            throw Self.isOutOfSpace(error) ? ImportError.noSpace : ImportError.unreadable
        }
        // Asked only now: a file that did not come in leaves no empty subject behind.
        createEmpty(id: id, title: options.title, isSample: options.isSample, subject: place(of: folders, in: subject),
                    originals: original.flatMap { $0 == marker.source ? nil : [marker.source: $0] })
        // Registered before it starts: a job that has nothing left to say takes itself out.
        return start(PDFImportJob(store: self, notebookID: id, marker: marker, document: document))
    }

    /// Adds the slides of the PDF at `url` to a notebook that is there already: after `page`, or
    /// after its last one. Throws as `importPDF(at:options:)` does, and while pages are still on their way
    /// into the notebook; the notebook is then as it was.
    @discardableResult
    func importPDF(at url: URL, name: String? = nil, joining id: UUID, after page: UUID? = nil, options: ImportOptions) throws -> PDFImportJob {
        guard let notebook = notebook(id), !notebook.isBoard else { throw ImportError.unreadable }
        // A marker belongs to one import. Another one must not take its place.
        if case .running = imports[id]?.state { throw ImportError.busy }
        guard PDFImportJob.Marker(at: importMarker(id)) == nil else { throw ImportError.busy }
        _ = try PDFImportJob.open(url)
        do {
            let source = try keepSource(url, in: id, name: name)
            let document = try PDFImportJob.open(sourceURL(notebook: id, source: source))
            let before = Set(notebook.pages.filter { $0.background?.source == source }.map(\.id))
            let marker = PDFImportJob.Marker(source: source, options: options, nextIndex: 0, before: before.isEmpty ? nil : before, after: page)
            try marker.write(to: importMarker(id))
            return start(PDFImportJob(store: self, notebookID: id, marker: marker, document: document))
        } catch {
            // What was copied stays: it is the notebook's folder, and nothing in it is thrown out here.
            throw Self.isOutOfSpace(error) ? ImportError.noSpace : ImportError.unreadable
        }
    }

    /// Goes on with every import the app was closed in the middle of, and returns their jobs.
    /// The file is the copy the notebook already has; nothing is copied again.
    /// ponytail: a folder whose notebook never reached the index (killed in the instant between
    /// the copy and the index) is left on disk; sweep such folders if they are ever seen.
    @discardableResult
    func resumeImports() -> [PDFImportJob] {
        notebooks.map(\.id).compactMap { id in
            guard imports[id] == nil, let marker = PDFImportJob.Marker(at: importMarker(id)) else { return nil }
            guard let document = try? PDFImportJob.open(sourceURL(notebook: id, source: marker.source)) else {
                // Its file is gone or damaged: there is nothing to go on with.
                try? FileManager.default.removeItem(at: importMarker(id))
                let job = PDFImportJob(failed: ImportError.unreadable.localizedDescription, notebookID: id)
                imports[id] = job
                return job
            }
            return start(PDFImportJob(store: self, notebookID: id, marker: marker, document: document))
        }
    }

    /// True when an import into this notebook was cut short and nothing is going on with it.
    func importWaits(in notebook: UUID) -> Bool {
        imports[notebook] == nil && PDFImportJob.Marker(at: importMarker(notebook)) != nil
    }

    /// Puts the file among the notebook's sources as `<sha256>.pdf` and returns that name.
    /// A file the notebook already has is not copied again.
    /// Without a `name` the whole file is read here, on the main actor: a moment for a lecture's
    /// slides or a scan, and too long for a book, whose `sourceName` is asked for before.
    func keepSource(_ url: URL, in notebook: UUID, name: String? = nil) throws -> String {
        let name = try name ?? Self.name(of: url)
        let copy = sourceURL(notebook: notebook, source: name)
        let fm = FileManager.default
        if !fm.fileExists(atPath: copy.path(percentEncoded: false)) {
            try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: url, to: copy)
        }
        return name
    }

    /// The name the file at `url` has among a notebook's sources, found away from the main actor.
    @concurrent nonisolated static func sourceName(of url: URL) async throws -> String { try name(of: url) }

    private nonisolated static func name(of url: URL) throws -> String {
        // Mapped, not read: a deck can be hundreds of megabytes.
        let digest = SHA256.hash(data: try Data(contentsOf: url, options: .mappedIfSafe))
        return digest.map { String(format: "%02x", $0) }.joined() + ".pdf"
    }

    func importMarker(_ notebook: UUID) -> URL {
        folder(notebook).appending(path: "import.json")
    }

    /// Keeps the job where the screens find it, unless it has already ended with nothing to say.
    private func start(_ job: PDFImportJob) -> PDFImportJob {
        if job.state != .finished(skipped: 0) { imports[job.notebookID] = job }
        return job
    }
}

#if canImport(UIKit)
import UIKit

/// The pictures a scan of paper pages took, as a file to import: a page for each picture, as
/// large as the picture, in the order they were taken.
/// With `asIs` a picture goes in as it came, for one that is packed already.
func scanPDF(_ images: [UIImage], asIs: Bool = false) throws -> URL {
    guard let first = images.first else { throw ImportError.unreadable }
    let url = FileManager.default.temporaryDirectory.appending(path: "scan-\(UUID().uuidString).pdf")
    try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: first.size)).writePDF(to: url) { context in
        for image in images {
            // The packed copy of a page is let go of before the next page is packed.
            autoreleasepool {
                let page = CGRect(origin: .zero, size: image.size)
                context.beginPage(withBounds: page, pageInfo: [:])
                // Packed as a photograph is: drawn as it comes from the camera, a picture is put
                // into the file pixel by pixel, tens of megabytes a page.
                ((asIs ? nil : image.jpegData(compressionQuality: 0.8)).flatMap { UIImage(data: $0) } ?? image).draw(in: page)
            }
        }
    }
    return url
}
#endif
