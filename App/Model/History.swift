import CryptoKit
import Foundation

/// A notebook as it was at one moment: its pages in their order, and the files each one had.
nonisolated struct Version: Codable, Identifiable, Hashable, Sendable {
    /// One page of it. The files are named by what follows the page's id in their name
    /// (`PageFiles.Part`), each with the name it has in the history.
    struct Leaf: Codable, Hashable, Sendable, Identifiable {
        let page: Page
        var files: [String: String]
        /// The pictures and the PDF the page shows.
        var beside: [String]
        var id: UUID { page.id }

        /// Whether both show the same thing. How often a page was written to is not part of it,
        /// and neither is its mark, which is about the page and not on it.
        func shows(_ other: Leaf) -> Bool {
            func plain(_ page: Page) -> Page {
                var page = page
                (page.revision, page.elementsRevision, page.bookmarked, page.bookmarkName) = (0, nil, nil, nil)
                return page
            }
            return files == other.files && plain(page) == plain(other.page)
        }
    }

    let id: UUID
    let date: Date
    /// The name the notebook had.
    let title: String
    let pages: [Leaf]
    /// Kept a moment before an earlier version took its place.
    var beforeRestore: Bool?

    func shows(_ other: Version) -> Bool {
        pages.count == other.pages.count && zip(pages, other.pages).allSatisfy { $0.shows($1) }
    }
}

/// The versions of a notebook, kept in its own folder:
///
///     <notebook>/history/<seconds>-<id>.json   one version (`Version`)
///     <notebook>/history/files/                the files of its pages, each named by the hash of
///                                              what it holds, so that a page that did not change
///                                              is kept once however many versions have it
///
/// A version is only ever added or removed, never changed, and nothing here writes to a page of
/// the notebook: a restore makes new pages out of a version and leaves the old ones in the trash.
/// Recordings are not in it. They are heavy, and nothing that is done to a page changes them.
///
/// One actor for all the notebooks, so that keeping, reading and clearing wait for each other.
actor History {
    static let shared = History()

    /// What the student is told is kept.
    static let days = 90
    static let whole = 2
    static let weight = 200_000_000
    /// With less than this free on the iPad no version is added: the room is for the writing.
    static let room = 300_000_000

    static func folder(_ notebook: URL) -> URL { notebook.appending(path: "history", directoryHint: .isDirectory) }
    /// The files of every version of the notebook. It stands for the notebook's `media` and
    /// `sources` when a page of a version is drawn.
    static func files(_ notebook: URL) -> URL { folder(notebook).appending(path: "files", directoryHint: .isDirectory) }

    private let fm = FileManager.default
    private let limit: Int

    init(weight: Int = History.weight) { limit = weight }

    // MARK: Reading

    /// Every version that can be read, the newest first.
    func versions(in notebook: URL) -> [Version] { names(notebook).reversed().compactMap { read($0, in: notebook) } }

    /// The files of the versions' records, the oldest first.
    private func names(_ notebook: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: Self.folder(notebook).path(percentEncoded: false))) ?? [])
            .filter { $0.hasSuffix(".json") }.sorted()
    }

    private func read(_ name: String, in notebook: URL) -> Version? {
        (try? Data(contentsOf: Self.folder(notebook).appending(path: name))).flatMap { try? JSONDecoder().decode(Version.self, from: $0) }
    }

    // MARK: Keeping

    /// Keeps the notebook as it is now, and returns the version that stands for it: the newest
    /// one there is when nothing changed since. Nil for a notebook with nothing in it yet.
    /// ponytail: reads and hashes every page each time; go by the pages' revisions if a notebook
    /// of many hundreds of pages makes it slow.
    @discardableResult
    func keep(title: String, pages: [Page], in notebook: URL, at date: Date, beforeRestore: Bool = false) throws -> Version? {
        let names = names(notebook), files = Self.files(notebook)
        guard hasRoom(at: notebook) else { throw CocoaError(.fileWriteOutOfSpace) }
        try fm.createDirectory(at: files, withIntermediateDirectories: true)
        let leaves = try pages.map { try leaf($0, in: notebook, to: files) }
        let version = Version(id: UUID(), date: date, title: title, pages: leaves, beforeRestore: beforeRestore ? true : nil)
        if let last = names.last.flatMap({ read($0, in: notebook) }), last.shows(version) { return last }
        guard !names.isEmpty || leaves.contains(where: { !$0.files.isEmpty }) else { return nil }
        try JSONEncoder().encode(version).write(to: Self.folder(notebook).appending(path: Self.name(version)), options: Self.writing)
        clear(notebook, now: date)
        return version
    }

    private static let writing: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]

    /// By its time, so that the names lie in the order of the versions.
    private static func name(_ version: Version) -> String {
        String(format: "%011d-", Int(version.date.timeIntervalSince1970)) + version.id.uuidString + ".json"
    }

    private func leaf(_ page: Page, in notebook: URL, to files: URL) throws -> Version.Leaf {
        let source = PageFiles(folder: notebook, page: page.id)
        var leaf = Version.Leaf(page: page, files: [:], beside: [])
        for part in PageFiles.Part.allCases where exists(source.url(part)) {
            let data = try Data(contentsOf: source.url(part))
            // A page that was opened and left empty has files too, with nothing in them.
            guard data.count > part.empty else { continue }
            let name = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() + "." + part.rawValue
            if !exists(files.appending(path: name)) { try data.write(to: files.appending(path: name), options: Self.writing) }
            leaf.files[part.rawValue] = name
            if part == .elements { leaf.beside += (PageElements.decode(data) ?? []).compactMap(\.pictureFile).filter(PageElements.isFileName) }
        }
        if let pdf = page.background?.source, PageElements.isFileName(pdf) { leaf.beside.append(pdf) }
        // Named by their content already. A copy on the same disk takes no room until the notebook drops its own.
        for name in leaf.beside where !exists(files.appending(path: name)) {
            if let own = own(name, in: notebook) { try fm.copyItem(at: own, to: files.appending(path: name)) }
        }
        return leaf
    }

    /// The notebook's own file of a picture or a PDF, when it has one.
    private func own(_ name: String, in notebook: URL) -> URL? {
        ["media", "sources"].map { notebook.appending(path: $0).appending(path: name) }.first(where: exists)
    }

    private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path(percentEncoded: false)) }

    private func hasRoom(at url: URL) -> Bool {
        guard let free = (try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity else { return true }
        return free > Self.room
    }

    // MARK: Clearing

    /// The versions that have had their time: those older than `days`, and of each day before
    /// the last `whole` ones all but its last. What was kept before a restore stays its `days`,
    /// and the newest version stays always.
    nonisolated static func past(_ versions: [Version], now: Date, calendar: Calendar = .current) -> Set<UUID> {
        let versions = versions.sorted { $0.date > $1.date }
        var seen: Set<Date> = [], past: Set<UUID> = []
        for version in versions.dropFirst() {
            let age = now.timeIntervalSince(version.date) / (24 * 3600)
            if age > Double(days) { past.insert(version.id); continue }
            guard age > Double(whole), version.beforeRestore != true else { continue }
            if !seen.insert(calendar.startOfDay(for: version.date)).inserted { past.insert(version.id) }
        }
        return past
    }

    /// Removes the versions that have had their time, then the oldest while all of them weigh
    /// more than the limit, and then the files no version names. While one record cannot be
    /// read, nothing is known of what it names, and every file stays.
    private func clear(_ notebook: URL, now: Date) {
        let folder = Self.folder(notebook), files = Self.files(notebook)
        let read = names(notebook).map { (name: $0, version: self.read($0, in: notebook)) }
        guard !read.contains(where: { $0.version == nil }) else { return }
        var left = read.compactMap { name, version in version.map { (name: name, version: $0) } }
        func drop(_ gone: (String, Version) -> Bool) {
            for item in left where gone(item.name, item.version) { try? fm.removeItem(at: folder.appending(path: item.name)) }
            left.removeAll { gone($0.name, $0.version) }
        }
        let past = Self.past(left.map(\.version), now: now)
        drop { past.contains($1.id) }

        func used(_ version: Version) -> Set<String> { Set(version.pages.flatMap { $0.files.values + $0.beside }) }
        var sizes: [String: Int] = [:]
        // From the newest back: a version is kept while what it adds still fits.
        var held: Set<String> = [], total = 0, full = false, over: Set<UUID> = []
        for (index, item) in left.reversed().enumerated() {
            let added = used(item.version).subtracting(held)
            for name in added where sizes[name] == nil { sizes[name] = size(name, in: files, of: notebook) }
            let more = added.reduce(0) { $0 + (sizes[$1] ?? 0) }
            full = full || (index > 0 && total + more > limit)
            if full { over.insert(item.version.id) } else { held.formUnion(added); total += more }
        }
        drop { over.contains($1.id) }
        for name in (try? fm.contentsOfDirectory(atPath: files.path(percentEncoded: false))) ?? [] where !held.contains(name) {
            try? fm.removeItem(at: files.appending(path: name))
        }
    }

    /// What a file takes. One the notebook still has its own copy of takes nothing more.
    private func size(_ name: String, in files: URL, of notebook: URL) -> Int {
        guard own(name, in: notebook) == nil else { return 0 }
        return (try? files.appending(path: name).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    }

    /// What the versions of a notebook take on the iPad.
    func weight(of notebook: URL) -> Int {
        let files = Self.files(notebook)
        return ((try? fm.contentsOfDirectory(atPath: files.path(percentEncoded: false))) ?? []).reduce(0) { $0 + size($1, in: files, of: notebook) }
    }

    // MARK: Giving back

    /// Writes pages of a version into a notebook's folder, each under the id of a new page. A
    /// page is whole or nothing of it is there, and a file that is missing is an error.
    func write(_ leaves: [(leaf: Version.Leaf, page: UUID)], from notebook: URL, to target: URL) throws {
        let files = Self.files(notebook)
        var made: [PageFiles] = []
        do {
            for (leaf, page) in leaves {
                for name in leaf.beside where own(name, in: target) == nil {
                    guard exists(files.appending(path: name)) else { continue } // it was not there when the version was kept
                    let folder = target.appending(path: name.hasSuffix(".pdf") ? "sources" : "media", directoryHint: .isDirectory)
                    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                    try fm.copyItem(at: files.appending(path: name), to: folder.appending(path: name))
                }
                let new = PageFiles(folder: target, page: page)
                made.append(new)
                for part in PageFiles.Part.allCases {
                    if let name = leaf.files[part.rawValue] { try fm.copyItem(at: files.appending(path: name), to: new.url(part)) }
                }
            }
        } catch {
            for page in made { try? page.remove() }
            throw error
        }
    }
}

extension NotebookStore {
    /// Keeps the notebook as it is now (`History.keep`). What waits on the canvas is written by
    /// the caller first.
    @discardableResult
    func keepVersion(of id: UUID, beforeRestore: Bool = false) async throws -> Version? {
        guard let notebook = notebook(id), notebook.deletedAt == nil else { return nil }
        retryFailedSaves()
        return try await History.shared.keep(title: notebook.title, pages: notebook.livePages, in: folder(id), at: Date.now, beforeRestore: beforeRestore)
    }

    /// Brings a version back in the notebook's place: all of it, or one page. What is there now
    /// is first kept as a version of its own. Then only the pages that differ change: a new page
    /// is made from the version, and the one it takes the place of goes to the trash. One step
    /// takes it all back.
    func putBack(_ version: Version, page only: UUID? = nil, in id: UUID) async throws {
        retryFailedSaves()
        guard !hasUnsaved(in: id) else { throw HistoryError.unsaved }
        let now = try await keepVersion(of: id, beforeRestore: true)
        guard let notebook = notebook(id), notebook.deletedAt == nil else { return }
        var made: [(leaf: Version.Leaf, page: UUID)] = []
        func page(_ leaf: Version.Leaf) -> Page {
            if let there = notebook.livePages.first(where: { $0.id == leaf.id }), now?.pages.contains(where: { $0.id == leaf.id && $0.shows(leaf) }) == true { return there }
            let new = leaf.page.again()
            made.append((leaf, new.id))
            return new
        }
        var wanted: [Page]
        if let only {
            guard let place = version.pages.firstIndex(where: { $0.id == only }) else { return }
            let back = page(version.pages[place])
            wanted = notebook.livePages
            if let at = wanted.firstIndex(where: { $0.id == only }) { wanted[at] = back } else { wanted.insert(back, at: min(place, wanted.count)) }
        } else {
            wanted = version.pages.map(page)
        }
        try await History.shared.write(made, from: folder(id), to: folder(id))
        arrange(wanted, in: id, saying: only == nil ? "המחברת חזרה לגרסה קודמת" : "הדף חזר לגרסה קודמת")
    }

    /// A version as a notebook of its own, beside the one it is of, which stays as it is. Its
    /// name says when the version is from. The recordings come along.
    func takeOut(_ version: Version, of id: UUID) async throws -> UUID? {
        guard let original = notebook(id) else { return nil }
        let copy = UUID(), fm = FileManager.default
        let pages = version.pages.map { (leaf: $0, new: $0.page.again()) }
        do {
            try fm.createDirectory(at: folder(copy), withIntermediateDirectories: true)
            try await History.shared.write(pages.map { ($0.leaf, $0.new.id) }, from: folder(id), to: folder(copy))
            if fm.fileExists(atPath: audioFolder(id).path(percentEncoded: false)) { try fm.copyItem(at: audioFolder(id), to: audioFolder(copy)) }
        } catch {
            try? fm.removeItem(at: folder(copy)) // made here a moment ago, of copies alone
            throw error
        }
        add(Notebook(id: copy, title: "\(version.title), \(Words.day(version.date)) \(SaveState.time(version.date))", created: version.date, modified: Date.now,
                     pages: pages.map(\.new), subject: original.subject, onePage: original.onePage, night: original.night, scale: original.scale), after: id)
        locks.carry(from: id, to: copy)
        lastTrashed = .made(copy, "הגרסה נפתחה כמחברת נפרדת")
        return copy
    }
}

enum HistoryError: LocalizedError {
    case unsaved
    var errorDescription: String? { "יש במחברת כתיבה שעדיין לא נשמרה. כדאי לנסות שוב בעוד רגע." }
}

extension Page {
    /// The page once more, under an id of its own, with everything its record says.
    nonisolated func again() -> Page {
        var page = copy()
        (page.elementsRevision, page.bookmarked, page.bookmarkName) = (elementsRevision, bookmarked, bookmarkName)
        return page
    }
}

extension Words {
    /// "12 בדצמבר", and with the year when it is not this one.
    static func day(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "he"), calendar: calendar, timeZone: calendar.timeZone).day().month(.wide)
        return date.formatted(calendar.isDate(date, equalTo: now, toGranularity: .year) ? style : style.year())
    }

    /// The head of the versions of a day: "היום", "אתמול" or its date.
    static func dayHead(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "היום" }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: before) { return "אתמול" }
        return day(date, now: now, calendar: calendar)
    }

    /// What is kept, said where the versions are shown.
    static let historyKept = "גרסה נשמרת מעצמה בזמן הכתיבה ובסגירת המחברת. מהיומיים האחרונים נשמרות כולן, ומכל יום לפניהם האחרונה, עד \(History.days) יום ועד \(History.weight / 1_000_000) מ״ב למחברת. כשהמקום מתמלא, הישנות נמחקות קודם."
}
