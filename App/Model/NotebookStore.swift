import Foundation
import Observation
import PencilKit

/// A notebook: an ordered list of pages, each with its own paper.
struct Notebook: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var created: Date
    var modified: Date
    /// Every page, in order. Pages in the trash stay here, in place.
    var pages: [Page]
    /// Set while the notebook is in the trash.
    var deletedAt: Date?
    var isSample = false
    /// The page the student was on, to open there next time.
    var lastPage: UUID?

    var livePages: [Page] { pages.filter { $0.deletedAt == nil } }
}

/// Local-first storage. Everything lives on the device:
///
///     <directory>/notebooks.json            the index: {"schemaVersion": 2, "notebooks": [...]}
///     <directory>/notebooks.v1.json         the index build 0.1 wrote, kept when it was migrated
///     <directory>/<notebook>/<page>.drawing PencilKit data per page
///     <directory>/<notebook>/sources/       the PDFs its slide pages show
///     <directory>/.trash/                   notebooks deleted in build 0.1; left as they are
///
/// The rule this type keeps: a stroke the student wrote is never lost by the app.
/// A corrupt index is set aside, not overwritten. Deleting only marks the record (`deletedAt`):
/// the page or notebook stays where it is with its ink, and a restore returns it to its place.
/// The one permitted loss is purge: 30 days after something went to the trash, or when the
/// student deletes it for good ("מחיקה לצמיתות", "ריקון הסל"), which the UI asks to hold for.
@Observable
final class NotebookStore {
    private(set) var notebooks: [Notebook] = []
    /// The last storage failure, in Hebrew, for the UI to show. Nil when all is well.
    var lastError: String?

    let directory: URL
    /// The clock, injected so tests can move it.
    private let now: () -> Date
    private var indexURL: URL { directory.appending(path: "notebooks.json") }

    /// How long the trash keeps a page or a notebook.
    static let trashLifetime: TimeInterval = 30 * 24 * 3600

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Notebooks", directoryHint: .isDirectory)
    }

    init(directory: URL, now: @escaping () -> Date = Date.init) {
        self.directory = directory
        self.now = now
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            lastError = "אין גישה לתיקיית המחברות: \(error.localizedDescription)"
            return
        }
        guard fm.fileExists(atPath: indexURL.path()) else { return }
        do {
            let data = try Data(contentsOf: indexURL)
            if let index = try? Self.decoder.decode(Index.self, from: data), index.schemaVersion == Index.current {
                notebooks = index.notebooks
            } else {
                // Build 0.1's index. Nothing is written here: the first change writes schema v2,
                // and what 0.1 wrote stays beside it.
                notebooks = try Self.decoder.decode([NotebookV1].self, from: data).map(\.migrated)
                let kept = directory.appending(path: "notebooks.v1.json")
                if !fm.fileExists(atPath: kept.path()) { try? fm.copyItem(at: indexURL, to: kept) }
            }
        } catch {
            // Keep the unreadable index for recovery; the drawings next to it stay untouched.
            // An index from a newer schema lands here too, so this build never rewrites it.
            let aside = directory.appending(path: "notebooks.json.corrupt-\(Int(now().timeIntervalSince1970))")
            try? fm.moveItem(at: indexURL, to: aside)
            lastError = "רשימת המחברות לא נקראה ונשמרה בצד. הדפים עצמם לא נמחקו."
        }
        purge() // a store is made once, at launch
    }

    /// The notebooks that are not in the trash.
    var liveNotebooks: [Notebook] { notebooks.filter { $0.deletedAt == nil } }
    var trashedNotebooks: [Notebook] { notebooks.filter { $0.deletedAt != nil } }
    /// Pages in the trash whose notebook is not: a notebook in the trash holds its own pages.
    var trashedPages: [(notebook: Notebook, page: Page)] {
        liveNotebooks.flatMap { notebook in
            notebook.pages.filter { $0.deletedAt != nil }.map { (notebook: notebook, page: $0) }
        }
    }

    func notebook(_ id: UUID) -> Notebook? {
        notebooks.first { $0.id == id }
    }

    @discardableResult
    func create(title: String, paper: Paper = .lined, paperColor: PaperColor = .white) -> Notebook {
        let notebook = Notebook(id: UUID(), title: title, created: now(), modified: now(),
                                pages: [Page(id: UUID(), paper: paper, paperColor: paperColor)])
        notebooks.append(notebook)
        persistIndex()
        return notebook
    }

    /// Replaces the whole record. Pass a copy read from the store just now: an older copy
    /// would put back its older page list.
    func update(_ notebook: Notebook) {
        mutate(notebook.id) { $0 = notebook }
    }

    // MARK: Pages

    /// Adds a blank A4 page after `page` (or at the end) and returns its id. It takes the paper
    /// and colour of `page`, or of the last page that is not in the trash.
    @discardableResult
    func addPage(to id: UUID, after page: UUID? = nil) -> UUID? {
        guard let notebook = notebook(id) else { return nil }
        let before = notebook.pages.firstIndex { $0.id == page }
        let model = before.map { notebook.pages[$0] } ?? notebook.livePages.last
        let newPage = Page(id: UUID(), paper: model?.paper ?? .lined, paperColor: model?.paperColor ?? .white)
        mutate(id) { $0.pages.insert(newPage, at: before.map { $0 + 1 } ?? $0.pages.endIndex) }
        return newPage.id
    }

    /// A blank page right after each of `pages`; returns the new ids in the same order.
    /// ponytail: one index write per page; one write for all if a caller ever adds dozens.
    @discardableResult
    func addBlankPages(to id: UUID, after pages: [UUID]) -> [UUID] {
        pages.compactMap { addPage(to: id, after: $0) }
    }

    /// A copy of each live page in `ids`, with its ink, right after its original.
    /// The ink is copied from disk: a canvas showing the page flushes first.
    func duplicatePages(_ ids: [UUID], in id: UUID) {
        mutate(id) { notebook in
            for original in notebook.livePages where ids.contains(original.id) {
                let copy = Page(id: UUID(), size: original.size, paper: original.paper,
                                paperColor: original.paperColor, background: original.background)
                let ink = pageURL(notebook: id, page: original.id)
                do {
                    if FileManager.default.fileExists(atPath: ink.path()) {
                        try FileManager.default.copyItem(at: ink, to: pageURL(notebook: id, page: copy.id))
                    }
                } catch {
                    lastError = "הדף לא שוכפל: \(error.localizedDescription)"
                    continue
                }
                guard let at = notebook.pages.firstIndex(where: { $0.id == original.id }) else { continue }
                notebook.pages.insert(copy, at: at + 1)
            }
        }
    }

    /// Moves the live pages in `ids`, in their order, to `toLiveIndex`: a place among the live
    /// pages as they stand before the move (what SwiftUI's `onMove` gives). A page in the trash
    /// keeps its index in `pages`; the live pages are reordered around it.
    func movePages(_ ids: [UUID], in id: UUID, toLiveIndex: Int) {
        mutate(id) { notebook in
            let live = notebook.livePages
            let moving = live.filter { ids.contains($0.id) }
            var order = live.filter { !ids.contains($0.id) }
            order.insert(contentsOf: moving, at: live.prefix(max(0, toLiveIndex)).filter { !ids.contains($0.id) }.count)
            var next = order.makeIterator()
            notebook.pages = notebook.pages.map { $0.deletedAt == nil ? next.next() ?? $0 : $0 }
        }
    }

    /// Sets the paper of `pages`, or of every page when nil (pages in the trash too, so a
    /// restored page matches). A page whose look changed gets a new revision.
    func setPaper(_ paper: Paper, color: PaperColor, pages: [UUID]?, in id: UUID) {
        mutate(id) { notebook in
            for i in notebook.pages.indices where pages?.contains(notebook.pages[i].id) ?? true {
                guard notebook.pages[i].paper != paper || notebook.pages[i].paperColor != color else { continue }
                notebook.pages[i].paper = paper
                notebook.pages[i].paperColor = color
                notebook.pages[i].revision += 1
            }
        }
    }

    /// Remembers where the student is. Not a change to the notebook, so `modified` stays.
    /// ponytail: one index write per page change; debounce in the caller if scrolling shows it.
    func setLastPage(_ page: UUID, in id: UUID) {
        guard notebook(id)?.lastPage != page else { return }
        mutate(id, touch: false) { $0.lastPage = page }
    }

    // MARK: Trash

    /// Marks the pages as deleted. They keep their place in `pages` and their ink. A page
    /// already in the trash keeps its date, so its 30 days do not start again.
    func trashPages(_ ids: [UUID], in id: UUID) {
        let date = now()
        mutate(id) { notebook in
            for i in notebook.pages.indices where ids.contains(notebook.pages[i].id) && notebook.pages[i].deletedAt == nil {
                notebook.pages[i].deletedAt = date
            }
        }
    }

    func restorePage(_ page: UUID, in id: UUID) {
        mutate(id) { notebook in
            if let i = notebook.pages.firstIndex(where: { $0.id == page }) { notebook.pages[i].deletedAt = nil }
        }
    }

    /// Marks the notebook as deleted. Its folder and ink stay where they are.
    func trashNotebook(_ id: UUID) {
        guard notebook(id)?.deletedAt == nil else { return }
        mutate(id, touch: false) { $0.deletedAt = now() }
    }

    func restoreNotebook(_ id: UUID) {
        mutate(id, touch: false) { $0.deletedAt = nil }
    }

    /// Removes a page that is in the trash: its ink, its record, and its slide's PDF if no
    /// other page shows it. Does nothing to a live page.
    func deleteForever(page: UUID, in id: UUID) {
        guard let notebook = notebook(id), let record = notebook.pages.first(where: { $0.id == page }),
              record.deletedAt != nil else { return }
        do {
            try remove(pageURL(notebook: id, page: page))
        } catch {
            lastError = "הדף לא נמחק: \(error.localizedDescription)"
            return
        }
        mutate(id, touch: false) { notebook in
            notebook.pages.removeAll { $0.id == page }
            if notebook.lastPage == page { notebook.lastPage = nil }
        }
        // After the record, so a failure here leaves a spare file and never a page without its slide.
        if let source = record.background?.source,
           !notebook.pages.contains(where: { $0.id != page && $0.background?.source == source }) {
            try? remove(folder(id).appending(path: "sources").appending(path: source))
        }
    }

    /// Removes a notebook that is in the trash, with its folder. Does nothing to a live notebook.
    func deleteForever(notebook id: UUID) {
        guard notebook(id)?.deletedAt != nil else { return }
        do {
            try remove(folder(id))
        } catch {
            lastError = "המחברת לא נמחקה: \(error.localizedDescription)"
            return
        }
        notebooks.removeAll { $0.id == id }
        persistIndex()
    }

    /// ponytail: one index write per item; batch if a trash ever holds hundreds.
    func emptyTrash() {
        for notebook in trashedNotebooks { deleteForever(notebook: notebook.id) }
        for (notebook, page) in trashedPages { deleteForever(page: page.id, in: notebook.id) }
    }

    /// Deletes for good whatever went to the trash more than 30 days ago. Runs at launch.
    func purge() {
        let cutoff = now().addingTimeInterval(-Self.trashLifetime)
        for notebook in notebooks {
            if let date = notebook.deletedAt, date < cutoff {
                deleteForever(notebook: notebook.id)
            } else {
                for page in notebook.pages {
                    if let date = page.deletedAt, date < cutoff { deleteForever(page: page.id, in: notebook.id) }
                }
            }
        }
    }

    // MARK: Ink

    func drawing(notebook: UUID, page: UUID) -> PKDrawing {
        let url = pageURL(notebook: notebook, page: page)
        guard let data = try? Data(contentsOf: url) else { return PKDrawing() }
        do {
            return try PKDrawing(data: data)
        } catch {
            lastError = "דף אחד לא נקרא. הקובץ שלו נשאר במקומו."
            return PKDrawing()
        }
    }

    /// Writes the page atomically. False when the write failed: the ink is then only in memory,
    /// and the caller keeps it and tries again. ponytail: one synchronous write per save on the main
    /// thread (a page is tens of KB); move to a background writer if saves show up in traces.
    @discardableResult
    func save(_ drawing: PKDrawing, notebook: UUID, page: UUID) -> Bool {
        let url = pageURL(notebook: notebook, page: page)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try drawing.dataRepresentation().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            lastError = "הדף לא נשמר: \(error.localizedDescription)"
            return false
        }
        mutate(notebook) { notebook in
            if let i = notebook.pages.firstIndex(where: { $0.id == page }) { notebook.pages[i].revision += 1 }
        }
        return true
    }

    /// Every change to a notebook's record goes through here: the record in memory, then the
    /// index on disk. `touch` marks it as changed now, which is what the library sorts by.
    private func mutate(_ id: UUID, touch: Bool = true, _ change: (inout Notebook) -> Void) {
        guard let i = notebooks.firstIndex(where: { $0.id == id }) else { return }
        var notebook = notebooks[i]
        change(&notebook)
        if touch { notebook.modified = now() }
        notebooks[i] = notebook
        persistIndex()
    }

    private func folder(_ notebook: UUID) -> URL {
        directory.appending(path: notebook.uuidString, directoryHint: .isDirectory)
    }

    private func pageURL(notebook: UUID, page: UUID) -> URL {
        folder(notebook).appending(path: "\(page.uuidString).drawing")
    }

    private func remove(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path()) { try FileManager.default.removeItem(at: url) }
    }

    private func persistIndex() {
        do {
            try Self.encoder.encode(Index(notebooks: notebooks))
                .write(to: indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            lastError = "רשימת המחברות לא נשמרה: \(error.localizedDescription)"
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

/// The index file. A bare array instead of this wrapper is build 0.1's index.
private struct Index: Codable {
    static let current = 2
    var schemaVersion = Index.current
    var notebooks: [Notebook]
}

/// A notebook as build 0.1 stored it: one paper for the notebook, pages as ids.
private struct NotebookV1: Decodable {
    let id: UUID
    let title: String
    let created: Date
    let modified: Date
    let paper: Paper
    let paperColor: PaperColor
    let pages: [UUID]

    var migrated: Notebook {
        Notebook(id: id, title: title, created: created, modified: modified,
                 pages: pages.map { Page(id: $0, paper: paper, paperColor: paperColor) })
    }
}
