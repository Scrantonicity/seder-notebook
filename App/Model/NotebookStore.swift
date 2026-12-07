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
///     <directory>/.trash/<notebook>/        deleted notebooks, never removed by the app
///
/// The rule this type keeps: a stroke the student wrote is never lost by the app.
/// A corrupt index is set aside, not overwritten; deleting moves to `.trash`.
@Observable
final class NotebookStore {
    private(set) var notebooks: [Notebook] = []
    /// The last storage failure, in Hebrew, for the UI to show. Nil when all is well.
    var lastError: String?

    let directory: URL
    /// The clock, injected so tests can move it.
    private let now: () -> Date
    private var indexURL: URL { directory.appending(path: "notebooks.json") }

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
    }

    /// The notebooks that are not in the trash.
    var liveNotebooks: [Notebook] { notebooks.filter { $0.deletedAt == nil } }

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

    /// Appends a blank page after `page` (or at the end) and returns its id.
    @discardableResult
    func addPage(to id: UUID, after page: UUID? = nil) -> UUID? {
        guard let notebook = notebook(id) else { return nil }
        let newPage = Page(id: UUID(), paper: notebook.pages.last?.paper ?? .lined,
                           paperColor: notebook.pages.last?.paperColor ?? .white)
        let at = page.flatMap { id in notebook.pages.firstIndex { $0.id == id } }.map { $0 + 1 } ?? notebook.pages.endIndex
        mutate(id) { $0.pages.insert(newPage, at: at) }
        return newPage.id
    }

    /// Moves the notebook's folder to `.trash` and drops it from the index.
    func delete(_ id: UUID) {
        let fm = FileManager.default
        let folder = directory.appending(path: id.uuidString, directoryHint: .isDirectory)
        if fm.fileExists(atPath: folder.path()) {
            let trash = directory.appending(path: ".trash", directoryHint: .isDirectory)
            do {
                try fm.createDirectory(at: trash, withIntermediateDirectories: true)
                try fm.moveItem(at: folder, to: trash.appending(path: "\(id.uuidString)-\(Int(now().timeIntervalSince1970))"))
            } catch {
                lastError = "המחברת לא נמחקה: \(error.localizedDescription)"
                return
            }
        }
        notebooks.removeAll { $0.id == id }
        persistIndex()
    }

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

    /// Writes the page atomically. ponytail: one synchronous write per save on the main
    /// thread (a page is tens of KB); move to a background writer if saves show up in traces.
    func save(_ drawing: PKDrawing, notebook: UUID, page: UUID) {
        let url = pageURL(notebook: notebook, page: page)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try drawing.dataRepresentation().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            lastError = "הדף לא נשמר: \(error.localizedDescription)"
            return
        }
        mutate(notebook) { notebook in
            if let i = notebook.pages.firstIndex(where: { $0.id == page }) { notebook.pages[i].revision += 1 }
        }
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

    private func pageURL(notebook: UUID, page: UUID) -> URL {
        directory.appending(path: notebook.uuidString, directoryHint: .isDirectory)
            .appending(path: "\(page.uuidString).drawing")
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
