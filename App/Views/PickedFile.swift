import PDFKit
import PencilKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A notebook as one file (`NotebookFile`), as `Info.plist` tells the system of it.
    static let notebook = UTType(exportedAs: "study.seder.notebook.file")
    static let markdown = UTType(importedAs: "net.daringfireball.markdown")
}

/// A file the student brought: a PDF, a picture, or a file of an office suite. Open, checked, and
/// readable for as long as the sheet is up. A picture becomes a PDF of one page, as large as the
/// picture, and an office file the pages it prints on.
struct PickedFile: Identifiable {
    /// What the library takes: from the files, from another app, and dropped on it.
    static let types: [UTType] = files + [.folder]
    /// What it takes out of a folder.
    static let files: [UTType] = pages + [.notebook, .markdown]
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
    /// The folders it lay in, the outermost first, when it came in one; and the one that was chosen.
    fileprivate(set) var folders: [String] = []
    fileprivate var folder: OpenFolder?

    /// Throws an `ImportError` for a file with nothing to show. One that is locked with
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
            throw NotebookStore.isOutOfSpace(error) ? ImportError.noSpace : FolderFile.isOf(Self.files, url) ? .unreadable : .notTaken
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

    /// As it goes in to be a notebook of its own.
    var coming: ComingFile {
        ComingFile(url: url, pdf: pdf, password: password, isLocked: isLocked, name: name, folders: folders)
    }

    /// The file's name without its ending: the notebook's name unless the student types another.
    var name: String { url.deletingPathExtension().lastPathComponent }

    /// "קובץ PDF · 40 עמודים · 6.1 מ״ב". The mark behind the kind keeps the number after "PDF"
    /// in its place: digits behind Latin letters are read along with them.
    var details: String {
        let size = bytes >= 1_000_000 ? String(format: "%.1f מ״ב", Double(bytes) / 1_000_000) : "\(max(1, bytes / 1000)) ק״ב"
        let place = folders.dropFirst().last.map { "\($0) · " } ?? ""
        if isPicture { return "\(place)תמונה · \(size)" }
        if isLocked { return "\(place)קובץ PDF · נפתח עם סיסמה · \(size)" }
        let isCut = office != nil && document.pageCount == OfficeFile.mostPages // what is past them was left out
        return "\(place)\(office?.words ?? "קובץ PDF")\u{200F} · \(document.pageCount == 1 ? "עמוד אחד" : isCut ? "\(document.pageCount) העמודים הראשונים" : "\(document.pageCount) עמודים") · \(size)"
    }
}

/// A folder that was chosen. What is in it can be read for as long as something holds this.
private nonisolated final class OpenFolder: Sendable {
    private let url: URL
    private let scoped: Bool
    /// A copy that was made for the app.
    private let ours: Bool

    init(_ url: URL, ours: Bool) {
        (self.url, self.ours) = (url, ours)
        scoped = url.startAccessingSecurityScopedResource()
    }

    deinit {
        if scoped { url.stopAccessingSecurityScopedResource() }
        if ours { try? FileManager.default.removeItem(at: url) }
    }
}

/// The files that came in together, for the import sheet.
struct PickedFiles: Identifiable {
    let id = UUID()
    var files: [PickedFile]
    /// Files that came with them and stay out, each with the reason in the words the student reads.
    private(set) var refused: [ImportNote] = []
    /// The notebook that was open when they came, if one was.
    var from: UUID?
    /// Notebooks that came as files, laid out in folders of ours, with the student's folders they
    /// lay in, and the copies made for the app.
    private var notebooks: [(copy: CopyFound, folders: [String])] = []
    private var copies: [URL] = []

    var unread: Int { refused.count }

    /// A line for each reason that occurred: the names, or how many when they are more than three,
    /// and what can be done.
    var reasons: [String] {
        var said: Set<String> = []
        return refused.map(\.why).filter { said.insert($0).inserted }.map { why in
            let names = refused.filter { $0.why == why }.map { "\u{2068}\($0.name)\u{2069}" }
            return "\(names.count > 3 ? "\(names.count) קבצים" : names.joined(separator: ", ")): \(why)"
        }
    }

    /// What is said when none of the files opened, or only notebooks did. Nil when none was refused.
    var refusal: String? {
        // One that came alone needs no name, and beside others that came in it does.
        refused.count > 1 ? (["\(refused.count) קבצים לא נפתחו."] + reasons).joined(separator: "\n") : hasNotebooks ? reasons.first : refused.first?.why
    }

    private mutating func refuse(_ name: String, _ error: any Error) {
        refused.append(ImportNote(name, error))
    }

    /// Opens the files, and those in the folders. One that has nothing to show is left out, with the reason.
    /// `before`: those that came just before these, which are shown together with them.
    /// ponytail: pictures are made into pages on the main actor, a moment for each, with a turn
    /// for the screen between them; move it off the main actor if many large photographs hold it.
    static func open(_ urls: [URL], ours: Bool, from: UUID? = nil, after before: PickedFiles? = nil) async -> PickedFiles {
        FilesOnTheWay.shared.count += 1
        defer { FilesOnTheWay.shared.count -= 1 }
        var picked = before ?? PickedFiles(files: [])
        picked.from = from
        for url in urls {
            guard FolderFile.isFolder(url) else {
                await picked.take(url, ours: ours)
                continue
            }
            let folder = OpenFolder(url, ours: ours)
            let found = await FolderFile.all(in: url, of: PickedFile.files)
            for left in found.left { picked.refuse(left.url.lastPathComponent, left.why) }
            for file in found.files { await picked.take(file.url, ours: false, in: folder, file.folders) }
            // One that waits for its password is seen before the rest.
            picked.files = picked.files.filter(\.isLocked) + picked.files.filter { !$0.isLocked }
        }
        return picked
    }

    private mutating func take(_ url: URL, ours: Bool, in folder: OpenFolder? = nil, _ folders: [String] = []) async {
        do {
            if NotebookFile.reads(url) || MarkdownFile.reads(url) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                notebooks.append((try await NotebookFile.reads(url) ? NotebookFile.open(url) : MarkdownFile.open(url), folders))
                if ours { copies.append(url) }
            } else {
                var file = try await PickedFile.open(url, ours: ours)
                (file.folder, file.folders) = (folder, folders)
                files.append(file)
            }
        } catch {
            if ours { try? FileManager.default.removeItem(at: url) }
            refuse(url.lastPathComponent, error)
        }
        await Task.yield()
    }

    var hasNotebooks: Bool { !notebooks.isEmpty }

    /// Puts the notebooks that came as files in the library, each as a new one: in `subject`, or in
    /// one there for each folder it lay in.
    func bring(into store: NotebookStore, under subject: UUID? = nil) async -> [Notebook] {
        var made: [Notebook] = []
        for (notebook, folders) in notebooks {
            do {
                let id = try await store.take(notebook, with: .shared)
                if let subject { store.setSubject(subject, notebooks: [id]) }
                store.goInside(folders, notebook: id)
                if let one = store.notebook(id) { made.append(one) }
            } catch {
                store.lastError = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : "המחברת לא נוספה: \(error.localizedDescription)"
            }
        }
        for url in notebooks.map(\.copy.folder) + copies { try? FileManager.default.removeItem(at: url) }
        return made
    }

    /// Opens what was dropped on the app, in the order it lay there, from copies: the system takes
    /// its own files back as soon as it has handed them over. One it did not hand over stays out too.
    static func dropped(_ providers: [NSItemProvider]) async -> PickedFiles {
        var urls: [URL] = [], left: [(name: String, why: ImportError)] = []
        for provider in providers {
            let name = provider.suggestedName ?? "קובץ בלי שם"
            // Only what holds one of these types is handed over by `onDrop`.
            guard let type = PickedFile.types.lazy.compactMap({ provider.registeredContentTypes(conformingTo: $0).first }).first else { continue }
            do {
                urls.append(try await withCheckedThrowingContinuation { (waiting: CheckedContinuation<URL, any Error>) in
                    _ = provider.loadFileRepresentation(for: type) { file, _, error in
                        do {
                            guard let file else { throw error ?? ImportError.unreadable }
                            waiting.resume(returning: try copy(file))
                        } catch { waiting.resume(throwing: error) }
                    }
                })
            } catch {
                left.append((name, NotebookStore.isOutOfSpace(error) ? .noSpace : .unreadable))
            }
        }
        var picked = await open(urls, ours: true)
        for one in left { picked.refuse(one.name, one.why) }
        return picked
    }

    /// In a folder of its own, so the file keeps its name.
    private nonisolated static func copy(_ file: URL) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "dropped-\(UUID().uuidString)")
        let copy = folder.appending(path: file.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: file, to: copy)
            return copy
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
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
