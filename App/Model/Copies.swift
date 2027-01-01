import Foundation

/// What a copy of a notebook says about itself, in `notebook.json` beside its files.
nonisolated struct CopyRecord: Codable, Sendable {
    static let current = 1
    static let file = "notebook.json"

    /// A file as it was when it was copied: how the next copy knows that it did not change.
    struct Stamp: Codable, Equatable, Sendable {
        var size: Int
        var date: Date
    }

    var version = CopyRecord.current
    var notebook: Notebook
    /// The subject it is under, and before it those that one is in, the outermost first.
    var subjects: [Subject]
    /// What was copied, by its path in the folder.
    var files: [String: Stamp]
}

/// A copy of a notebook that was found in a folder.
nonisolated struct CopyFound: Identifiable, Sendable {
    let folder: URL
    let record: CopyRecord
    var id: UUID { record.notebook.id }
}

/// What goes beside the files of a copy for reading it without the app, when it is asked for.
nonisolated enum CopyExtra: String, CaseIterable, Sendable {
    /// The pages, what was typed, and the recordings as files of sound.
    case pdf, text, sound

    var file: String {
        switch self {
        case .pdf: "עמודים.pdf"
        case .text: "טקסט.rtf"
        case .sound: "הקלטות.zip"
        }
    }

    enum Made: Sendable {
        /// A file that may be thrown away after.
        case file(URL)
        /// The notebook has none of it.
        case nothing
        /// Some of it did not read: a file without that does not take the place of an older one.
        case unread
    }

    /// What is said of notebooks that some of it did not read in.
    func trouble(_ titles: String) -> String {
        switch self {
        case .pdf: "בלי PDF חדש של \(titles): יש שם עמוד שלא נקרא."
        case .text: "בלי קובץ טקסט חדש של \(titles): יש שם עמוד שלא נקרא."
        case .sound: "בלי קובץ הקלטות חדש של \(titles): יש שם הקלטה שלא נקראת."
        }
    }
}

nonisolated enum CopyError: LocalizedError {
    case noFolder, noCloud, nothingFound, missing(String), newer, onItsWay

    var errorDescription: String? {
        switch self {
        case .noFolder: "התיקייה לא נמצאת. צריך לבחור אותה שוב."
        case .noCloud: "האייפד לא מחובר ל־iCloud, ולכן המחברות לא מגובות."
        case .onItsWay: "הקבצים עוד יורדים מ־iCloud. כדאי לחכות כמה דקות ולנסות שוב."
        case .nothingFound: "אין בתיקייה הזאת עותק של מחברות."
        case .missing(let title): "העותק של „\(title)” לא שלם: חסרים בו קבצים. אם הוא בענן, כדאי לפתוח את התיקייה באפליקציית הקבצים ולחכות שהכול יירד."
        case .newer: "העותק נעשה בגרסה חדשה יותר של האפליקציה. צריך לעדכן אותה קודם."
        }
    }
}

/// How far what lies in a folder has come on its way to iCloud. A file that is written there is only on
/// the iPad until the system has sent it up, and with no room in the account it never does.
nonisolated enum CloudState: Equatable, Sendable {
    /// The folder is not in iCloud.
    case none
    case sent, waiting(Int), full

    /// Of each file that is in iCloud: whether it was sent, and what stopped it.
    static func of(_ files: [(sent: Bool, error: (any Error)?)]) -> CloudState {
        guard !files.isEmpty else { return .none }
        let left = files.filter { !$0.sent }
        if left.contains(where: { ($0.error as? CocoaError)?.code == .ubiquitousFileNotUploadedDueToQuota }) { return .full }
        return left.isEmpty ? .sent : .waiting(left.count)
    }
}

/// Copies notebooks to a folder outside the app and back. In that folder:
///
///     <name> <id>/notebook.json        the notebook's record and its subject (`CopyRecord`)
///     <name> <id>/<page>.drawing …     the files of its pages, as they lie here
///     <name> <id>/media, sources, audio
///     <name> <id>/עמודים.pdf …         for reading without the app, when asked for (`CopyExtra`); not needed to come back
///
/// It goes one way: a notebook, a page or a file that is deleted here stays in the copy. The
/// record is written last, so a copy that was cut short is never taken for a whole one.
/// Earlier versions, small pictures and what is in the trash as a whole notebook are not copied.
actor Copier {
    /// The one that writes into the library: two at once would meet in the folder it writes in first.
    static let shared = Copier()
    private let fm = FileManager.default
    /// The folders beside the pages that hold what the pages show and what was recorded.
    private static let folders = ["media", "sources", "audio"]

    private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path(percentEncoded: false)) }

    // MARK: Out

    /// Brings the copy of a notebook in `target` up to date. Returns how many files were copied.
    @discardableResult
    func copy(_ notebook: Notebook, under subjects: [Subject], from folder: URL, to target: URL) throws -> Int {
        try coordinated(writing: target) { target in
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            let place = try place(for: notebook, in: target)
            let old = try? record(at: place)
            var files: [String: CopyRecord.Stamp] = [:], copied = 0
            for path in contents(of: folder) {
                try Task.checkCancellation()
                let from = folder.appending(path: path), to = place.appending(path: path)
                guard let stamp = stamp(from) else { continue } // it went since the folder was read
                if old?.files[path] != stamp || !exists(to) {
                    try put(from, at: to)
                    copied += 1
                }
                files[path] = stamp
            }
            let record = CopyRecord(notebook: notebook, subjects: subjects, files: files)
            let data = try Self.encoder.encode(record)
            if data != (try? Data(contentsOf: place.appending(path: CopyRecord.file))) {
                try data.write(to: place.appending(path: CopyRecord.file), options: .atomic)
            }
            return copied
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    /// The file takes the place of the one there only when all of it is written.
    private func put(_ from: URL, at to: URL) throws {
        let folder = to.deletingLastPathComponent(), part = folder.appending(path: ".part-\(to.lastPathComponent)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if exists(part) { try fm.removeItem(at: part) }
        do {
            try fm.copyItem(at: from, to: part)
            if exists(to) { _ = try fm.replaceItemAt(to, withItemAt: part) } else { try fm.moveItem(at: part, to: to) }
        } catch {
            try? fm.removeItem(at: part) // the half that was written takes room, and is of no use
            throw error
        }
    }

    /// A folder of that name in `picked` that was not there before: with a number after its name when
    /// there is one already.
    func newFolder(_ name: String, in picked: URL) throws -> URL {
        try coordinated(writing: picked) { picked in
            var folder = picked.appending(path: name, directoryHint: .isDirectory), next = 2
            while exists(folder) {
                folder = picked.appending(path: "\(name) \(next)", directoryHint: .isDirectory)
                next += 1
            }
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            return folder
        }
    }

    /// Puts a file that was made at `path` in `folder`: all of it or nothing, and never over what is there.
    func add(_ made: URL, at path: [String], in folder: URL) throws {
        try coordinated(writing: folder) { folder in
            // One that was thrown away, or is on a disk that was pulled out, is not made again.
            guard exists(folder) else { throw CopyError.noFolder }
            let to = path.reduce(folder) { $0.appending(path: $1) }
            guard !exists(to) else { throw CocoaError(.fileWriteFileExists) }
            try put(made, at: to)
        }
    }

    /// Takes the folder away when nothing is in it.
    func clearIfEmpty(_ folder: URL) { rmdir(folder.path(percentEncoded: false)) }

    /// Whether the copy has no such file of the notebook, or one from before `changed`.
    func wants(_ extra: CopyExtra, of notebook: Notebook, changed: Date, in target: URL) throws -> Bool {
        let file = try place(for: notebook, in: target).appending(path: extra.file)
        guard let made = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return true }
        return made < changed
    }

    func put(_ made: URL, as extra: CopyExtra, of notebook: Notebook, in target: URL) throws {
        try coordinated(writing: target) { target in try put(made, at: place(for: notebook, in: target).appending(path: extra.file)) }
    }

    /// The folder of the notebook's copy: the one there is, under the name the notebook has now.
    private func place(for notebook: Notebook, in target: URL) throws -> URL {
        let short = String(notebook.id.uuidString.prefix(8))
        var wanted = target.appending(path: Self.name(notebook.title, short), directoryHint: .isDirectory)
        let there = (try? fm.contentsOfDirectory(atPath: target.path(percentEncoded: false))) ?? []
        let mine = there.filter { $0.hasSuffix(short) || $0.hasSuffix(notebook.id.uuidString) }.map { target.appending(path: $0, directoryHint: .isDirectory) }
            .first { (try? record(at: $0))?.notebook.id == notebook.id }
        if mine?.lastPathComponent == wanted.lastPathComponent { return wanted }
        if exists(wanted), (try? record(at: wanted)).map({ $0.notebook.id != notebook.id }) == true {
            wanted = target.appending(path: Self.name(notebook.title, notebook.id.uuidString), directoryHint: .isDirectory)
        }
        guard let mine else {
            try fm.createDirectory(at: wanted, withIntermediateDirectories: true)
            return wanted
        }
        if mine.lastPathComponent != wanted.lastPathComponent, !exists(wanted), (try? fm.moveItem(at: mine, to: wanted)) != nil { return wanted }
        return mine
    }

    /// A title as the name of a folder, with what tells two of one name apart.
    static func name(_ title: String, _ id: String) -> String {
        let title = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)).joined(separator: " ")
        return "\(title.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).prefix(60)) \(id)".trimmingCharacters(in: .whitespaces)
    }

    /// What of a notebook's folder goes along, by path: the files of its pages, also those that
    /// were set aside because they could not be read, and all that is in `folders`.
    private func contents(of folder: URL) -> [String] {
        func names(_ url: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: url.path(percentEncoded: false))) ?? []).sorted() }
        return names(folder).filter { PageFiles.part(named: $0) != nil || $0.contains(".corrupt-") }
            + Self.folders.flatMap { inner in names(folder.appending(path: inner)).filter { !$0.hasPrefix(".") }.map { "\(inner)/\($0)" } }
    }

    /// Nil for what is not a plain file.
    private func stamp(_ url: URL) -> CopyRecord.Stamp? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
              values.isRegularFile == true, let size = values.fileSize, let date = values.contentModificationDate else { return nil }
        return CopyRecord.Stamp(size: size, date: date)
    }

    // MARK: Back

    private func record(at folder: URL) throws -> CopyRecord {
        let data = try Data(contentsOf: folder.appending(path: CopyRecord.file))
        struct Version: Decodable { let version: Int }
        guard try JSONDecoder().decode(Version.self, from: data).version <= CopyRecord.current else { throw CopyError.newer }
        return try JSONDecoder().decode(CopyRecord.self, from: data)
    }

    /// The copies in a folder the student chose: the folder of all of them, one that holds it,
    /// or the folder of one notebook.
    func find(in picked: URL, patience: Duration = Copier.patience) async throws -> [CopyFound] {
        try await fetch(picked, levels: 3, patience: patience) { $0 == CopyRecord.file }
        return try coordinated(reading: picked) { picked in
            func inner(_ url: URL) -> [URL] {
                ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                    .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            }
            var newer = false
            func read(_ url: URL) -> CopyFound? {
                do { return CopyFound(folder: url, record: try record(at: url)) } catch CopyError.newer { newer = true } catch {}
                return nil
            }
            if let one = read(picked) { return [one] }
            var found = inner(picked).compactMap(read)
            if found.isEmpty { found = inner(picked).flatMap(inner).compactMap(read) }
            guard !found.isEmpty else { throw newer ? CopyError.newer : CopyError.nothingFound }
            // The same notebook from two copies: the one that was written in last.
            let newest = Dictionary(grouping: found, by: \.id).compactMapValues { $0.max { $0.record.notebook.modified < $1.record.notebook.modified } }
            return newest.values.sorted { $0.record.notebook.modified > $1.record.notebook.modified }
        }
    }

    /// Writes a copy into `target`, a folder that is not there yet, its pages under the ids in
    /// `pages`. All of it is written elsewhere first and moved in one step: a copy that is not
    /// whole, or that fails in the middle, leaves nothing.
    func bring(_ item: CopyFound, to target: URL, pages: [UUID: UUID]) async throws {
        let extras = CopyExtra.allCases.map(\.file)
        try await fetch(item.folder, levels: 2) { !extras.contains($0) }
        try coordinated(reading: item.folder) { source in
            let made = target.deletingLastPathComponent().appending(path: ".bringing", directoryHint: .isDirectory)
            if exists(made) { try fm.removeItem(at: made) } // left by a run that was cut short
            defer { try? fm.removeItem(at: made) }
            try fm.createDirectory(at: made, withIntermediateDirectories: true)
            let there = Set(contents(of: source))
            guard Set(item.record.files.keys).isSubset(of: there) else { throw CopyError.missing(item.record.notebook.title) }
            for path in there.sorted() where stamp(source.appending(path: path)) != nil {
                var name = path
                if let (page, part) = PageFiles.part(named: path) {
                    guard let new = pages[page] else { continue } // of a page deleted for good since
                    name = PageFiles(folder: made, page: new).url(part).lastPathComponent
                }
                let to = made.appending(path: name)
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: source.appending(path: path), to: to)
            }
            guard !exists(target) else { throw CocoaError(.fileWriteFileExists) }
            try fm.moveItem(at: made, to: target)
        }
    }

    /// How long to wait for iCloud while nothing more comes down.
    static let patience = Duration.seconds(120)

    /// On an iPad that is new, what lies in iCloud is there by name only. Asks for the files that
    /// `takes` wants, by name, and waits until they are here. In a folder that is not in iCloud
    /// there is nothing to wait for.
    private func fetch(_ folder: URL, levels: Int, patience: Duration = Copier.patience, _ takes: (String) -> Bool) async throws {
        var left = away(in: folder, levels: levels, takes), moved = ContinuousClock.now
        for file in left { try? fm.startDownloadingUbiquitousItem(at: file) }
        while !left.isEmpty {
            try await Task.sleep(for: .milliseconds(200))
            let now = away(in: folder, levels: levels, takes)
            if now.count != left.count { moved = .now }
            // A folder that came down can hold more that did not.
            for file in Set(now).subtracting(left) { try? fm.startDownloadingUbiquitousItem(at: file) }
            left = now
            guard left.isEmpty || moved.duration(to: .now) < patience else { throw CopyError.onItsWay }
        }
    }

    /// The files that are in iCloud and not on this iPad, by their own names.
    private func away(in folder: URL, levels: Int, _ takes: (String) -> Bool) -> [URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        guard let all = fm.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return [] }
        var away: [URL] = []
        for case let url as URL in all {
            if all.level >= levels { all.skipDescendants() }
            guard let file = FolderFile.named(url), takes(file.lastPathComponent) else { continue }
            let values = try? url.resourceValues(forKeys: keys)
            if file != url || (values?.isUbiquitousItem == true && values?.isRegularFile == true && values?.ubiquitousItemDownloadingStatus == .notDownloaded) { away.append(file) }
        }
        return away
    }

    /// ponytail: asks about every file of the copies each time; ask about those just written if a
    /// folder of many thousands makes it slow.
    func cloud(in target: URL) -> CloudState {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemUploadingErrorKey]
        var files: [(sent: Bool, error: (any Error)?)] = []
        for case let url as URL in fm.enumerator(at: target, includingPropertiesForKeys: Array(keys)) ?? .init() {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true, values.isUbiquitousItem == true,
                  let sent = values.ubiquitousItemIsUploaded else { continue }
            files.append((sent, values.ubiquitousItemUploadingError))
        }
        return .of(files)
    }

    // MARK: Other apps' folders

    /// A folder in a cloud is read and written in turn with the app it belongs to.
    private func coordinated<T>(writing url: URL, _ body: (URL) throws -> T) throws -> T {
        var failure: NSError?, result: Result<T, any Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &failure) { url in result = Result { try body(url) } }
        guard let result else { throw failure ?? CocoaError(.fileWriteUnknown) }
        return try result.get()
    }

    private func coordinated<T>(reading url: URL, _ body: (URL) throws -> T) throws -> T {
        var failure: NSError?, result: Result<T, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { url in result = Result { try body(url) } }
        guard let result else { throw failure ?? CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}

extension NotebookStore {
    /// How a copy stands to what is here.
    enum Standing { case absent, same, different }

    func standing(of copy: CopyRecord) -> Standing {
        guard let here = notebook(copy.notebook.id) else { return .absent }
        func pages(_ notebook: Notebook) -> [[String]] {
            notebook.livePages.map { [$0.id.uuidString, "\($0.revision)", "\($0.elementsRevision ?? 0)", "\($0.paper)", "\($0.paperColor)"] }
        }
        return here.deletedAt == nil && pages(here) == pages(copy.notebook) ? .same : .different
    }

    /// Brings a copy back as a notebook. Nothing here is written over: one that is not here
    /// comes back as it was, and one that is here in any form comes as another beside it.
    @discardableResult
    func bringBack(_ item: CopyFound, with copier: Copier) async throws -> UUID {
        var notebook = item.record.notebook
        let isHere = self.notebook(notebook.id) != nil || FileManager.default.fileExists(atPath: folder(notebook.id).path(percentEncoded: false))
        let ids = Dictionary(notebook.pages.map { ($0.id, isHere ? UUID() : $0.id) }) { first, _ in first }
        if isHere {
            notebook = notebook.under(UUID(), pages: ids)
            (notebook.title, notebook.readOnly, notebook.textOnly) = ("\(notebook.title) (מהגיבוי)", nil, nil)
        }
        try await copier.bring(item, to: folder(notebook.id), pages: ids)
        notebook.deletedAt = nil
        notebook.isSample = false
        notebook.subject = adopt(item.record.subjects)
        add(notebook)
        return notebook.id
    }

    /// Takes a notebook that came as a file (`NotebookFile`). It is always a new one, also when the
    /// one it was made from is here: nothing is written over.
    @discardableResult
    func take(_ item: CopyFound, with copier: Copier) async throws -> UUID {
        let ids = Dictionary(uniqueKeysWithValues: item.record.notebook.pages.map { ($0.id, UUID()) })
        var notebook = item.record.notebook.under(UUID(), pages: ids)
        (notebook.deletedAt, notebook.isSample, notebook.pinned, notebook.subject, notebook.modified) = (nil, false, nil, nil, .now)
        (notebook.readOnly, notebook.textOnly) = (nil, nil)
        try await copier.bring(item, to: folder(notebook.id), pages: ids)
        add(notebook)
        return notebook.id
    }
}

nonisolated extension Notebook {
    /// The same record under another id, its pages under those they have in `pages`.
    func under(_ id: UUID, pages ids: [UUID: UUID]) -> Notebook {
        Notebook(id: id, title: title, created: created, modified: modified, pages: pages.map { $0.under(ids[$0.id] ?? $0.id) },
                 deletedAt: deletedAt, isSample: isSample, lastPage: lastPage.flatMap { ids[$0] }, pinned: pinned, subject: subject,
                 onePage: onePage, night: night, readOnly: readOnly, textOnly: textOnly, scale: scale, originals: originals)
    }
}

extension Page {
    /// The same record under another id.
    nonisolated func under(_ id: UUID) -> Page {
        guard id != self.id else { return self }
        return Page(id: id, size: size, paper: paper, paperColor: paperColor, background: background, deletedAt: deletedAt, revision: revision,
                    elementsRevision: elementsRevision, bookmarked: bookmarked, bookmarkName: bookmarkName, spacing: spacing,
                    form: form, tint: tint, sheet: sheet, narrow: narrow, night: night, waiting: waiting)
    }
}

/// The copies the student asked for: one now, or one that keeps itself up to date in a folder.
@Observable
final class CopyDesk {
    /// The name of the folder the automatic copy is kept in. Nil: there is none, and nothing is
    /// copied by itself.
    private(set) var place: String?
    /// The automatic copy is in the app's own place in the student's iCloud (`CloudPlace`), where it
    /// goes when no folder was chosen.
    private(set) var isInCloud: Bool
    /// That place was there when it was last looked for.
    private(set) var hasCloud = false
    /// When everything was last seen to be in the copy.
    private(set) var last: Date?
    /// Why the last automatic copy did not finish, in plain words. Nil when it did.
    private(set) var failure: String?
    /// How far what was copied has come on its way to iCloud, as the last run of the copy found it.
    private(set) var cloud = CloudState.none
    /// How far the copy that is running has come.
    private(set) var progress: Progress?
    /// Locked notebooks go to the copies too, where nothing hides them.
    var takesLocked: Bool { didSet { defaults.set(takesLocked, forKey: "copy.locked") } }

    /// Whether a new place for the copies waits for the password: the locked notebooks go there too. The automatic
    /// copy itself never waits, since it runs with nobody there to type it.
    var asksFirst: Bool { takesLocked && store.locks.hasPassword }

    /// The subjects the automatic copy leaves out, each with all that is inside it. Those are
    /// written down and not the others: a new subject is copied without being asked about.
    var leaving: Set<UUID> { didSet { defaults.set(leaving.map(\.uuidString), forKey: "copy.without") } }

    /// Whether the automatic copy takes what is in the subject: neither it nor one it is inside of
    /// was left out.
    func keeps(_ subject: UUID?) -> Bool { !store.chain(to: subject).contains { leaving.contains($0.id) } }

    /// What goes along with the copy of each notebook.
    var extras: Set<CopyExtra> {
        didSet {
            for extra in CopyExtra.allCases { defaults.set(extras.contains(extra), forKey: "copy.\(extra.rawValue)") }
            copied = [:] // each is looked at again
        }
    }

    /// `making`: the copies are done, and what goes along with them is being made.
    struct Progress: Equatable {
        var done: Int, of: Int, making = false
        /// Something goes along with the copies, a PDF or a text, and is made after them.
        var hasPDF = false

        /// From 0 to 1, and never back: the copies are the first half when more comes after them.
        var share: Double {
            let part = Double(done) / Double(max(of, 1))
            return hasPDF ? (making ? 0.5 : 0) + part / 2 : part
        }
    }

    @ObservationIgnored var make: ((CopyExtra, Notebook) async throws -> CopyExtra.Made)?
    /// The notebooks that did not get one in the last copy, by name.
    private var without: [CopyExtra: [String]] = [:]
    /// The notebooks that could not be copied in the last copy. The others were.
    private var missed: [Notebook] = []

    @ObservationIgnored let store: NotebookStore
    @ObservationIgnored let copier = Copier.shared
    /// Everything as files for any other app. Here, so that it goes on when its screen is closed.
    @ObservationIgnored let takeOut: TakeOut
    private let defaults: UserDefaults
    /// Nil: in a test, and in a picture.
    @ObservationIgnored let own: CloudPlace?
    /// Each notebook as it was when its copy was last seen to be whole, in this run of the app.
    @ObservationIgnored private var copied: [UUID: (record: Notebook, sound: Date?)] = [:]
    @ObservationIgnored private var again = false

    static let folder = "גיבוי המחברות"

    init(store: NotebookStore, defaults: UserDefaults = .standard, own: CloudPlace? = nil) {
        (self.store, self.defaults, self.own) = (store, defaults, own)
        takeOut = TakeOut(store: store, defaults: defaults)
        isInCloud = defaults.bool(forKey: "copy.cloud")
        place = defaults.string(forKey: "copy.place")
        last = defaults.object(forKey: "copy.last") as? Date
        failure = defaults.string(forKey: "copy.failure")
        takesLocked = defaults.bool(forKey: "copy.locked")
        leaving = Set((defaults.stringArray(forKey: "copy.without") ?? []).compactMap(UUID.init))
        extras = Set(CopyExtra.allCases.filter { defaults.bool(forKey: "copy.\($0.rawValue)") })
    }

    /// The notebooks that go to a copy.
    private var going: [Notebook] { going(locked: takesLocked) }
    /// Those that go out of the app, with the locked ones or without.
    func going(locked: Bool) -> [Notebook] { locked ? store.liveNotebooks : store.liveNotebooks.filter { !store.hasLock($0) } }
    /// What is to be said of a copy that some notebooks, or what goes along with them, are not in. Nil: nothing.
    var trouble: String? {
        if !missed.isEmpty {
            let names = missed.prefix(3).map { "„\($0.title)”" }.joined(separator: ", ")
            return "לא הועתקו: \(names)\(missed.count > 3 ? " ועוד \(missed.count - 3)" : ""). כל השאר הועתק."
        }
        let lines = CopyExtra.allCases.compactMap { extra in without[extra].map { extra.trouble($0.map { "„\($0)”" }.joined(separator: ", ")) } }
        return lines.isEmpty ? nil : "הכול הועתק, אבל \(lines.joined(separator: " "))"
    }
    /// How many stay out because they are locked.
    var leftOut: Int { store.liveNotebooks.count - going.count }

    // MARK: One copy, now

    /// A copy of everything in a folder of its own inside `folder`. Returns its name.
    func copyNow(to folder: URL) async throws -> String {
        let inside = folder.startAccessingSecurityScopedResource()
        defer { if inside { folder.stopAccessingSecurityScopedResource() } }
        let name = "עותק של המחברות \(Date.now.formatted(.iso8601.year().month().day()))"
        takeOut.settle()
        try await copy(going, to: folder.appending(path: name, directoryHint: .isDirectory))
        return name
    }

    private func copy(_ notebooks: [Notebook], to target: URL, after: (Notebook) -> Void = { _ in }) async throws {
        store.retryFailedSaves()
        let make = self.extras.isEmpty ? nil : self.make, extras = CopyExtra.allCases.filter(self.extras.contains)
        progress = Progress(done: 0, of: notebooks.count, hasPDF: make != nil)
        defer { progress = nil }
        (without, missed) = ([:], [])
        var reason: (any Error)?
        for (i, notebook) in notebooks.enumerated() {
            do {
                try await copier.copy(notebook, under: store.chain(to: notebook.subject), from: store.folder(notebook.id), to: target)
                if make == nil { after(notebook) }
            } catch where !(error is CancellationError) && !NotebookStore.isOutOfSpace(error) {
                // One notebook that cannot be copied does not keep the others out of the copy.
                missed.append(notebook)
                reason = error
            }
            progress?.done = i + 1
        }
        if let reason {
            if missed.count == notebooks.count { throw reason } // not of a notebook, then, but of the folder
            Troubles.shared.note(.backupFailed, reason, count: missed.count)
        }
        // What brings a notebook back is all there before the first of these is made.
        guard let make else { return }
        let there = notebooks.filter { notebook in !missed.contains { $0.id == notebook.id } }
        for (i, notebook) in there.enumerated() {
            progress = Progress(done: i, of: there.count, making: true, hasPDF: true)
            for extra in extras where !notebook.livePages.isEmpty {
                // Without a list of recordings there is nothing to hear.
                guard let changed = extra == .sound ? sound(notebook.id) : notebook.modified,
                      try await copier.wants(extra, of: notebook, changed: changed, in: target) else { continue }
                switch try await make(extra, notebook) {
                case .file(let made):
                    defer { try? FileManager.default.removeItem(at: made) }
                    try await copier.put(made, as: extra, of: notebook, in: target)
                case .nothing: break
                case .unread: without[extra, default: []].append(notebook.title)
                }
            }
            after(notebook)
        }
    }

    // MARK: The automatic copy

    /// From now on a copy is kept in `folder`. The first one, of everything, begins at once.
    func keep(in folder: URL) async {
        let inside = folder.startAccessingSecurityScopedResource()
        defer { if inside { folder.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try folder.bookmarkData()
            defaults.set(bookmark, forKey: "copy.bookmark")
            defaults.set(folder.lastPathComponent, forKey: "copy.place")
            for key in ["copy.last", "copy.cloud"] { defaults.removeObject(forKey: key) }
            (place, isInCloud, last, copied, cloud) = (folder.lastPathComponent, false, nil, [:], .none)
        } catch {
            return end(with: "אי אפשר לשמור בתיקייה הזאת. כדאי לבחור אחרת.")
        }
        await run()
    }

    /// No more automatic copies, in iCloud neither, until the student asks. What was copied stays where it is.
    func stop() {
        defaults.set(true, forKey: "copy.off")
        for key in ["copy.bookmark", "copy.cloud", "copy.place", "copy.last", "copy.failure"] { defaults.removeObject(forKey: key) }
        (place, isInCloud, last, failure, copied, cloud) = (nil, false, nil, nil, [:], .none)
    }

    /// From now on the copy is kept in iCloud, after it was stopped.
    func keepInCloud() async {
        defaults.removeObject(forKey: "copy.off")
        await run()
    }

    /// Whether there is a place in iCloud now.
    func lookForCloud() async { hasCloud = await own?.root() != nil }

    /// The copies in iCloud, of this iPad and of others.
    func findInCloud() async throws -> (root: URL, copies: [CopyFound]) {
        guard let root = await own?.root() else { throw CopyError.noCloud }
        return (root, try await copier.find(in: root))
    }

    /// Copies what changed since the last time. Called when a notebook is left, when the app
    /// leaves the screen, and as it opens.
    func run() async {
        guard let bookmark = defaults.data(forKey: "copy.bookmark") else { return await runInCloud() }
        guard progress == nil else { return again = true }
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else { return lost() }
        let inside = folder.startAccessingSecurityScopedResource()
        defer { if inside { folder.stopAccessingSecurityScopedResource() } }
        guard (try? folder.checkResourceIsReachable()) == true else { return lost() }
        if stale, let fresh = try? folder.bookmarkData() { defaults.set(fresh, forKey: "copy.bookmark") }
        await run(to: folder.appending(path: Self.folder, directoryHint: .isDirectory))
    }

    /// With no folder chosen, the copy goes to iCloud by itself, unless it was stopped.
    private func runInCloud() async {
        guard let own, !defaults.bool(forKey: "copy.off") else { return }
        let root = await own.root()
        hasCloud = root != nil
        // While it was looked for a folder may have been chosen, or the copy stopped.
        guard defaults.data(forKey: "copy.bookmark") == nil, !defaults.bool(forKey: "copy.off") else { return }
        guard let root else { return isInCloud ? lost(.noCloud) : () }
        guard progress == nil else { return again = true }
        if !isInCloud {
            (place, isInCloud) = ("iCloud", true)
            defaults.set(place, forKey: "copy.place")
            defaults.set(true, forKey: "copy.cloud")
        }
        await run(to: root.appending(path: own.mine, directoryHint: .isDirectory))
    }

    private func run(to target: URL) async {
        do {
            repeat {
                again = false
                takeOut.settle()
                let changed = going.filter { keeps($0.subject) }.filter { copied[$0.id]?.record != $0 || copied[$0.id]?.sound != sound($0.id) }
                try await copy(changed, to: target) { copied[$0.id] = ($0, sound($0.id)) }
            } while again
            end(with: missed.isEmpty ? nil : trouble)
            failure = trouble
            cloud = await copier.cloud(in: target)
            if cloud == .full { Troubles.shared.note(.backupFailed, detail: "cloud full") }
        } catch is CancellationError {
        } catch {
            Troubles.shared.note(.backupFailed, error)
            end(with: NotebookStore.isOutOfSpace(error) ? isInCloud ? "אין מספיק מקום באייפד בשביל הגיבוי." : "אין מספיק מקום בתיקייה שנבחרה." : "הגיבוי לא הסתיים: \(error.localizedDescription)")
        }
    }

    private func lost(_ what: CopyError = .noFolder) {
        Troubles.shared.note(.backupFailed, detail: isInCloud ? "no cloud" : "no folder")
        end(with: what.localizedDescription)
    }

    /// Whether there is an automatic copy, and it has not kept up: nothing reached iCloud for want of
    /// room, or for a day it did not end well or did not run at all while the notebooks changed.
    func isBehind(now: Date = .now) -> Bool {
        guard place != nil, progress == nil else { return false }
        if cloud == .full { return true }
        guard last.map({ now.timeIntervalSince($0) > 24 * 3600 }) ?? true else { return false }
        return failure != nil || going.contains { keeps($0.subject) && $0.modified > last ?? .distantPast }
    }

    /// The recordings change without the notebook's record: their list does.
    private func sound(_ notebook: UUID) -> Date? {
        (try? store.audioFolder(notebook).appending(path: "recordings.json").resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private func end(with failure: String?) {
        self.failure = failure
        defaults.set(failure, forKey: "copy.failure")
        guard failure == nil else { return }
        last = .now
        defaults.set(last, forKey: "copy.last")
    }
}
