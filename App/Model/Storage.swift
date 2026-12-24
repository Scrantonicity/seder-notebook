import Foundation

/// What the notebooks take on the iPad: by what it is, and by notebook.
nonisolated struct Storage: Equatable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case writing, pictures, slides, recordings, history, trash, other

        var id: Self { self }

        var title: String {
            switch self {
            case .writing: "כתב וטקסט"
            case .pictures: "תמונות"
            case .slides: "מצגות וקבצים"
            case .recordings: "הקלטות"
            case .history: "גרסאות קודמות"
            case .trash: "סל מחזור"
            case .other: "תמונות ממוזערות ורשימות"
            }
        }
    }

    /// A notebook as its files are read: off the main actor, away from the store.
    struct Book: Hashable, Sendable {
        let id: UUID
        let inTrash: Bool
        /// The pages of it that are in the trash.
        let trashedPages: Set<UUID>

        init(_ notebook: Notebook) {
            id = notebook.id
            inTrash = notebook.deletedAt != nil
            trashedPages = Set(notebook.pages.filter { $0.deletedAt != nil }.map(\.id))
        }
    }

    private(set) var kinds: [Kind: Int] = [:]
    /// The notebooks that are not in the trash, by their ids.
    private(set) var notebooks: [UUID: Int] = [:]

    var total: Int { kinds.values.reduce(0, +) }

    /// Adds up the files under `directory`, where each notebook has a folder named by its id.
    /// What is in no notebook's folder, and in the folder of one the index does not know, is
    /// counted too, so that the sum is what the app really takes.
    init(of books: [Book], in directory: URL) {
        let known = Dictionary(books.map { ($0.id, $0) }) { first, _ in first }
        let root = directory.resolvingSymlinksInPath().pathComponents.count
        let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        while let url = files?.nextObject() as? URL {
            guard !Task.isCancelled else { return }
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { continue }
            let size = values.fileSize ?? 0
            let path = Array(url.resolvingSymlinksInPath().pathComponents.dropFirst(root))
            let book = path.count > 1 ? UUID(uuidString: path[0]).flatMap { known[$0] } : nil
            kinds[Self.kind(path, of: book), default: 0] += size
            if let book, !book.inTrash { notebooks[book.id, default: 0] += size }
        }
    }

    /// `path`: from the folder of all the notebooks on.
    private static func kind(_ path: [String], of book: Book?) -> Kind {
        guard let book else { return .other }
        if book.inTrash { return .trash }
        if path.count == 2, let page = PageFiles.part(named: path[1])?.page { return book.trashedPages.contains(page) ? .trash : .writing }
        return switch path[1] {
        case "media": .pictures
        case "sources": .slides
        case "audio": .recordings
        case "history": .history
        default: .other
        }
    }

    /// Off the main actor: a library of some hundreds of notebooks is many thousands of files.
    @concurrent
    static func measure(_ books: [Book], in directory: URL) async -> Storage { Storage(of: books, in: directory) }

    // MARK: Room on the iPad

    /// Under this the library says that room is running out: while there is still room for days
    /// of writing, and before versions are no longer kept (`History.room`).
    static let low = 500_000_000

    /// What is left on the iPad for what the student makes, with what the system would clear for
    /// it. Nil when the system does not say.
    @concurrent
    static func room(at directory: URL) async -> Int? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        let values = try? directory.resourceValues(forKeys: keys)
        // On some disks the first is always 0.
        if let left = values?.volumeAvailableCapacityForImportantUsage, left > 0 { return Int(left) }
        return values?.volumeAvailableCapacity
    }

    /// Whether to say that room is running out. Not when nobody knows.
    static func isLow(_ room: Int?) -> Bool { room.map { $0 < low } ?? false }
}

extension Words {
    /// "320 MB", "1.4 GB"
    nonisolated static func weight(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
