import Foundation
import Observation
import PencilKit

/// A notebook: an ordered list of pages that share one paper.
struct Notebook: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var created: Date
    var modified: Date
    var paper: Paper
    var paperColor: PaperColor
    var pages: [UUID]
}

/// The logical page, in canvas points (A4 proportions). Ink is stored in this space,
/// so a page looks the same on every screen size and zoom.
enum PageGeometry {
    static let size = CGSize(width: 768, height: 1086)
}

/// Local-first storage. Everything lives on the device:
///
///     <directory>/notebooks.json            the index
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
    private var indexURL: URL { directory.appending(path: "notebooks.json") }

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Notebooks", directoryHint: .isDirectory)
    }

    init(directory: URL) {
        self.directory = directory
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            lastError = "אין גישה לתיקיית המחברות: \(error.localizedDescription)"
            return
        }
        guard fm.fileExists(atPath: indexURL.path()) else { return }
        do {
            notebooks = try Self.decoder.decode([Notebook].self, from: Data(contentsOf: indexURL))
        } catch {
            // Keep the unreadable index for recovery; the drawings next to it stay untouched.
            let aside = directory.appending(path: "notebooks.json.corrupt-\(Int(Date.now.timeIntervalSince1970))")
            try? fm.moveItem(at: indexURL, to: aside)
            lastError = "רשימת המחברות לא נקראה ונשמרה בצד. הדפים עצמם לא נמחקו."
        }
    }

    func notebook(_ id: UUID) -> Notebook? {
        notebooks.first { $0.id == id }
    }

    @discardableResult
    func create(title: String, paper: Paper = .lined, paperColor: PaperColor = .white) -> Notebook {
        let notebook = Notebook(id: UUID(), title: title, created: .now, modified: .now,
                                paper: paper, paperColor: paperColor, pages: [UUID()])
        notebooks.append(notebook)
        persistIndex()
        return notebook
    }

    func update(_ notebook: Notebook) {
        guard let i = notebooks.firstIndex(where: { $0.id == notebook.id }) else { return }
        notebooks[i] = notebook
        notebooks[i].modified = .now
        persistIndex()
    }

    /// Appends a blank page after `page` (or at the end) and returns its id.
    @discardableResult
    func addPage(to id: UUID, after page: UUID? = nil) -> UUID? {
        guard var notebook = notebook(id) else { return nil }
        let newPage = UUID()
        let at = page.flatMap { notebook.pages.firstIndex(of: $0) }.map { $0 + 1 } ?? notebook.pages.endIndex
        notebook.pages.insert(newPage, at: at)
        update(notebook)
        return newPage
    }

    /// Moves the notebook's folder to `.trash` and drops it from the index.
    func delete(_ id: UUID) {
        let fm = FileManager.default
        let folder = directory.appending(path: id.uuidString, directoryHint: .isDirectory)
        if fm.fileExists(atPath: folder.path()) {
            let trash = directory.appending(path: ".trash", directoryHint: .isDirectory)
            do {
                try fm.createDirectory(at: trash, withIntermediateDirectories: true)
                try fm.moveItem(at: folder, to: trash.appending(path: "\(id.uuidString)-\(Int(Date.now.timeIntervalSince1970))"))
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
        if let i = notebooks.firstIndex(where: { $0.id == notebook }) {
            notebooks[i].modified = .now
            persistIndex()
        }
    }

    private func pageURL(notebook: UUID, page: UUID) -> URL {
        directory.appending(path: notebook.uuidString, directoryHint: .isDirectory)
            .appending(path: "\(page.uuidString).drawing")
    }

    private func persistIndex() {
        do {
            try Self.encoder.encode(notebooks).write(to: indexURL, options: .atomic)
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
