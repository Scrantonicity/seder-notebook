import PDFKit
import PencilKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A notebook as one file (`NotebookFile`), as `Info.plist` tells the system of it.
    static let notebook = UTType(exportedAs: "study.seder.notebook.file")
}

/// A file the student brought: a PDF, a picture, or a file of an office suite. Open, checked, and
/// readable for as long as the sheet is up. A picture becomes a PDF of one page, as large as the
/// picture, and an office file the pages it prints on.
struct PickedFile: Identifiable {
    /// What the library takes: from the files, from another app, and dropped on it.
    static let types: [UTType] = pages + [.notebook]
    /// What can come into a notebook as pages.
    static let pages: [UTType] = papers + OfficeFile.allCases.flatMap(\.types)
    /// What can be the paper of a page.
    static let papers: [UTType] = [.pdf, .image]

    let id = UUID()
    /// The file as it came.
    let url: URL
    /// What goes into the notebook: the file itself, or the pages made from it.
    let pdf: URL
    let document: PDFDocument
    /// The kind of office file it was.
    private let office: OfficeFile?
    /// What opened the file, when it asked.
    private(set) var password: String?
    private let bytes: Int
    /// A file outside the app is read under a permission that is taken and given back.
    private let scoped: Bool
    /// A copy that was made for the app. It goes when the sheet does.
    private let ours: Bool

    /// Throws `ImportError.unreadable` for a file with nothing to show. One that is locked with
    /// a password is taken, and waits for `unlock`. An office file comes with the `pages` made of it.
    init(_ url: URL, ours: Bool = false, pages: URL? = nil) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        do {
            if let pages {
                (document, pdf) = (try PDFImportJob.open(pages), pages)
            } else if let document = PDFDocument(url: url), document.isLocked || document.pageCount > 0 {
                (self.document, pdf) = (document, url)
            } else {
                pdf = try Self.page(from: url)
                document = try PDFImportJob.open(pdf)
            }
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            if ours { try? FileManager.default.removeItem(at: url) }
            if let pages { try? FileManager.default.removeItem(at: pages) }
            throw ImportError.unreadable
        }
        (self.url, self.scoped, self.ours) = (url, scoped, ours)
        office = pages == nil ? nil : OfficeFile(url)
        bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    /// Any file the library takes. An office file is made into pages first, which takes a moment.
    static func open(_ url: URL, ours: Bool = false) async throws -> PickedFile {
        guard let office = OfficeFile(url) else { return try PickedFile(url, ours: ours) }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            return try PickedFile(url, ours: ours, pages: await office.pages(of: url))
        } catch {
            if ours { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }

    /// A picture as a page. One that is packed already goes in as it came, so that small writing
    /// in it stays as sharp as it was.
    private static func page(from url: URL) throws -> URL {
        let data = try Data(contentsOf: url)
        guard let image = UIImage(data: data), image.size.width >= 1, image.size.height >= 1 else { throw ImportError.unreadable }
        return try scanPDF([image], asIs: data.starts(with: [0xFF, 0xD8]) || data.starts(with: [0x89, 0x50]))
    }

    func release() {
        if scoped { url.stopAccessingSecurityScopedResource() }
        if pdf != url { try? FileManager.default.removeItem(at: pdf) }
        if ours { try? FileManager.default.removeItem(at: url) }
    }

    var isPicture: Bool { pdf != url && office == nil }
    var isLocked: Bool { document.isLocked }

    /// Opens a file that asks for a password. False when this is not the password.
    mutating func unlock(_ password: String) -> Bool {
        guard document.unlock(withPassword: password) else { return false }
        self.password = password
        return true
    }

    /// The first page as it will look, for each place the writing room can go.
    var previews: [Margin: UIImage] {
        var previews: [Margin: UIImage] = [:]
        for option in Margin.choices {
            guard let page = PDFImportJob.page(forSlide: 0, of: document, source: "", margin: option) else { continue }
            previews[option] = PageImage.image(page, ink: PKDrawing(), source: document, width: 160, scale: 2)
        }
        return previews
    }

    /// The file's name without its ending: the notebook's name unless the student types another.
    var name: String { url.deletingPathExtension().lastPathComponent }

    /// "קובץ PDF · 40 עמודים · 6.1 מ״ב"
    var details: String {
        let size = bytes >= 1_000_000 ? String(format: "%.1f מ״ב", Double(bytes) / 1_000_000) : "\(max(1, bytes / 1000)) ק״ב"
        if isPicture { return "תמונה · \(size)" }
        if isLocked { return "קובץ PDF · נפתח עם סיסמה · \(size)" }
        return "\(office?.words ?? "קובץ PDF") · \(document.pageCount == 1 ? "עמוד אחד" : "\(document.pageCount) עמודים") · \(size)"
    }
}

/// The files that came in together, for the import sheet.
struct PickedFiles: Identifiable {
    let id = UUID()
    var files: [PickedFile]
    /// Files that came with them and could not be opened.
    var unread = 0
    /// The notebook that was open when they came, if one was.
    var from: UUID?
    /// Notebooks that came as files, laid out in folders of ours, and the copies made for the app.
    private var notebooks: [CopyFound] = []
    private var copies: [URL] = []
    /// Why the last file that is a notebook could not be opened.
    private(set) var refusal: String?

    /// Opens the files. One that has nothing to show is counted and left out.
    /// ponytail: pictures are made into pages on the main actor, a moment for each, with a turn
    /// for the screen between them; move it off the main actor if many large photographs hold it.
    static func open(_ urls: [URL], ours: Bool, from: UUID? = nil) async -> PickedFiles {
        FilesOnTheWay.shared.count += 1
        defer { FilesOnTheWay.shared.count -= 1 }
        var picked = PickedFiles(files: [], from: from)
        for url in urls {
            if NotebookFile.reads(url) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    picked.notebooks.append(try await NotebookFile.open(url))
                    if ours { picked.copies.append(url) }
                } catch {
                    if ours, !(error is CancellationError) { try? FileManager.default.removeItem(at: url) }
                    picked.unread += 1
                    picked.refusal = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : error.localizedDescription
                }
            } else if let file = try? await PickedFile.open(url, ours: ours) { picked.files.append(file) } else { picked.unread += 1 }
            await Task.yield()
        }
        return picked
    }

    var hasNotebooks: Bool { !notebooks.isEmpty }

    /// Puts the notebooks that came as files in the library, each as a new one.
    func bring(into store: NotebookStore) async -> [UUID] {
        var made: [UUID] = []
        for notebook in notebooks {
            do {
                made.append(try await store.take(notebook, with: .shared))
            } catch {
                store.lastError = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : "המחברת לא נוספה: \(error.localizedDescription)"
            }
        }
        for url in notebooks.map(\.folder) + copies { try? FileManager.default.removeItem(at: url) }
        return made
    }

    /// Copies of what was dropped on the app, in the order it lay there. The system takes its own
    /// files back as soon as it has handed them over.
    static func dropped(_ providers: [NSItemProvider]) async -> [URL] {
        var urls: [URL] = []
        for provider in providers {
            guard let type = PickedFile.types.lazy.compactMap({ provider.registeredContentTypes(conformingTo: $0).first }).first else { continue }
            let url: URL? = await withCheckedContinuation { waiting in
                _ = provider.loadFileRepresentation(for: type) { file, _, _ in waiting.resume(returning: file.flatMap(copy)) }
            }
            if let url { urls.append(url) }
        }
        return urls
    }

    /// In a folder of its own, so the file keeps its name.
    private nonisolated static func copy(_ file: URL) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "dropped-\(UUID().uuidString)")
        let copy = folder.appending(path: file.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: file, to: copy)
            return copy
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
    }
}

/// How many times files are being opened just now, in any window.
@Observable final class FilesOnTheWay {
    static let shared = FilesOnTheWay()
    var count = 0
}

/// Says that a file is being opened when that takes more than a moment, as a long document does.
struct SaysFileOpens: ViewModifier {
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if shown {
                    ProgressView { Text("פותחים את הקובץ").font(.app(.body)) }
                        .padding(Space.s7)
                        .modifier(FloatBox())
                        .accessibilityIdentifier("import.opening")
                }
            }
            .task(id: FilesOnTheWay.shared.count > 0) {
                shown = false
                guard FilesOnTheWay.shared.count > 0, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
                shown = true
            }
    }
}
