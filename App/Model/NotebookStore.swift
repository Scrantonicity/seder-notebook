import Foundation
import Observation
import PencilKit

/// A notebook: an ordered list of pages, each with its own paper.
nonisolated struct Notebook: Codable, Identifiable, Hashable, Sendable {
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
    /// True for a notebook the student keeps at the head of the library. Absent for any other,
    /// and in an index an earlier build wrote.
    var pinned: Bool?
    /// The subject the student put it under (`Subject.id`). Absent: under none. An id that
    /// is no longer among the subjects counts as none, and is left as it is.
    /// Kept with the subjects in `subjects.json`, not in the index (`NotebookStore`).
    var subject: UUID?
    /// How this notebook shows its pages: one at a time, or as one scroll. Absent: as the
    /// settings say for every notebook.
    var onePage: Bool?
    /// Whether its light pages are shown dark. Nil for a notebook that does as the settings say.
    var night: Bool?
    /// True while it is only read: no touch writes on its pages.
    var readOnly: Bool?
    /// True while only its typed text is shown.
    var textOnly: Bool?
    /// What a point of its pages stands for, set once by a known length. Absent: nothing was measured here.
    var scale: Measure?
    /// Of a source that is not the very file the student picked, but was made from it (a document, a
    /// picture, a file that had a password): the name that file has, as `sourceName` says it. By the
    /// name of the source. Absent: every source is a file as it was picked.
    var originals: [String: String]?
    /// The assignment it answers, and what went out of it. Absent for any other notebook, and in an
    /// index an earlier build wrote. A copy of the notebook does not have it, nor one that is sent.
    var handIn: HandIn?

    var livePages: [Page] { pages.filter { $0.deletedAt == nil } }
    /// The live pages without the empty ones the app keeps at the end: what is counted, chosen,
    /// printed and sent.
    var ownPages: [Page] { Array(livePages.prefix((livePages.lastIndex { !$0.isWaiting } ?? -1) + 1)) }
    /// How many pages the student is told of.
    var pageCount: Int { max(ownPages.count, min(1, livePages.count)) }
    /// Where a page that goes at the end is put: before those empty ones.
    var end: Int { (pages.lastIndex { !$0.isWaiting } ?? -1) + 1 }
    var isPinned: Bool { pinned ?? false }
}

/// A subject: the library's order. The student names it and puts notebooks and other subjects in it.
nonisolated struct Subject: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    /// One of `palette`, by name. Nil, or a name this build does not know: no colour.
    var colour: String?
    var created: Date
    /// The subject it is in. Absent: it stands by itself, as every subject did in earlier builds.
    var parent: UUID?
    /// One of the `Shade`s, in place of `colour`, which is then the nearest name to it. Absent: `colour`.
    var shade: Int?
    /// A small picture in place of a colour. Absent: none.
    var emoji: String?

    /// The colours a subject can have. The names are what is stored; the screen gives each its colour.
    static let palette = ["red", "orange", "yellow", "green", "teal", "blue", "purple", "pink"]
    /// The name of a subject that was given none.
    static let unnamed = "נושא חדש"
}

/// What the student is told about their writing: on disk and since when, on its way, or not
/// saved, with the reason in Hebrew.
enum SaveState: Equatable {
    case saved(Date), saving, failed(String)

    /// The words in the top bar. The time is on a 24-hour clock.
    var label: String {
        switch self {
        case .saved(let date): "נשמר · \(Self.time(date))"
        case .saving: "שומר…"
        // What is not tried again does not say that it will be.
        case .failed(let reason):
            reason == NotebookStore.notKept ? "השינוי לא נשמר"
                : reason.hasPrefix(NotebookStore.pictureNotAdded) ? "התמונה לא נוספה" : "לא נשמר · ננסה שוב"
        }
    }

    static func time(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

/// What was just done that can be taken back, for the line that offers it: what went to the
/// trash, or another change to a notebook's pages.
enum Trashed: Equatable {
    case pages([UUID], in: UUID), notebook(UUID), notebooks([UUID]), changed(PageChange)
    /// A notebook that was made out of another, and what is said about it.
    case made(UUID, String)

    var message: String {
        switch self {
        case .pages(let ids, _): ids.count == 1 ? "הדף הועבר לסל" : "\(ids.count) דפים הועברו לסל"
        case .notebook: "המחברת הועברה לסל"
        case .notebooks(let ids): "\(ids.count) מחברות הועברו לסל"
        case .changed(let change): change.message
        case .made(_, let message): message
        }
    }
}

/// A change to a notebook's pages that is taken back in one step (`NotebookStore.takeBack`).
/// No page is written over: a page that is cleared or turned goes to the trash as it was, and
/// another stands in its place.
struct PageChange: Equatable {
    let notebook: UUID
    /// What was done, in the words the student is shown.
    let message: String
    /// The pages that went to the trash with it.
    var gone: [UUID] = []
    /// The pages it made, each with its revision as it was made.
    var made: [UUID: Int] = [:]
    /// The live pages in the order they had, when the order is what changed.
    var order: [UUID]?
    /// Pages as they were, when their paper is what changed.
    var looks: [UUID: Page] = [:]
}

/// Pages that were copied, for a paste into the same notebook or another. They are named, not
/// held: the paste copies their files.
struct PageClipboard: Equatable {
    let notebook: UUID
    let pages: [UUID]
}

/// Local-first storage. Everything lives on the device:
///
///     <directory>/locks.json                what asks for a password (`Locks`)
///     <directory>/lessons.json              the notebook of each lesson, by its name (`LessonDesk`)
///     <directory>/timetable.json            the lessons added by hand and the links of timetables, once there are any
///     <directory>/timetables/               the last file each link gave; a cache, safe to delete
///     <directory>/connection/               who is connected to the learning platform, and what it said (`SederDesk`), once someone was
///     <directory>/notebooks.json            the index: {"schemaVersion": 2, "notebooks": [...]}
///     <directory>/subjects.json             the subjects and each notebook's subject, once the student made one:
///                                           {"version": 1, "subjects": [...], "of": {"<notebook>": "<subject>"}}
///     <directory>/notebooks.v1.json         the index build 0.1 wrote, kept when it was migrated
///     <directory>/notebooks.earlier.json    the index as it was up to an hour ago, for a day the index is lost
///     <directory>/<notebook>/<page>.drawing PencilKit data per page (the files of a page: `PageFiles`)
///     <directory>/<notebook>/<page>.elements.json  the page's typed text and pictures (`PageElement`)
///     <directory>/<notebook>/<page>.<…>.corrupt-<time>  a page file that could not be read, set aside
///     <directory>/<notebook>/media/         the pictures on its pages, each named by its SHA-256; one
///                                           that no page names goes when the store next opens
///     <directory>/<notebook>/sources/       the PDFs its slide pages show, each named by its SHA-256
///     <directory>/<notebook>/history/       earlier versions of the notebook (`History`)
///     <directory>/<notebook>/import.json    while slides are still being added: which file, how, and the next slide
///     <directory>/<notebook>/thumbs/<page>-<revision>e<elementsRevision>.png   small pictures of pages; a
///                                           cache, safe to delete
///     <directory>/.trash/                   notebooks deleted in build 0.1; left as they are, and never recovered
///
/// The rule this type keeps: what the student put on a page (a stroke, a text, a picture) is
/// never lost by the app.
/// A corrupt index is set aside, not overwritten, and so is a page file that cannot be read:
/// it stays in place until something of its kind is written on that page, and is then kept
/// beside the new file. A save that fails is shown (`saveState`), and the store keeps what was
/// to be written and tries again every few seconds until it is, whether or not the notebook
/// is still open. Ink and elements wait in one line, and are written in the order they came.
/// Deleting only marks the record (`deletedAt`):
/// the page or notebook stays where it is with its ink, and a restore returns it to its place.
/// The one permitted loss is purge: 30 days after something went to the trash, or when the
/// student deletes it for good ("מחיקה לצמיתות", "ריקון הסל"), which the UI asks to hold for.
///
/// Opening the store writes nothing, with one exception: a notebook's folder that holds ink and
/// that the index does not list is put back in the list (`recoverUnlisted`), and so is a page of
/// a listed notebook (`recoverUnlistedPages`), and the index is then written. Build 0.1 could drop
/// a notebook from its index and leave its ink on disk. Its name, order and slides come from an
/// earlier index that knew it, when there is one (`earlierRecords`).
/// It removes what went to the trash more than 30 days ago (`purge`), and the pictures that no
/// page names any more (`removeUnusedPictures`).
///
/// The index is a file that every build since 0.2.0 reads, and writes back whole with only
/// what that build knows. So what the student typed does not go into it: the subjects have a
/// file of their own, which an older build leaves alone. (A page's mark and a notebook's pin
/// are in the index: an older build that writes it drops them, and that is accepted.)
/// Some builds wrote the subjects into the index. Those are read from it once and moved to the
/// file, and the index then written without them.
@Observable
final class NotebookStore {
    private(set) var notebooks: [Notebook] = []
    /// The subjects, in the order the student set.
    private(set) var subjects: [Subject] = []
    /// The last storage failure, in Hebrew, for the UI to show. Nil when all is well.
    var lastError: String?
    /// Whether the ink is on disk. The canvas reports a change (`inkChanged`), a save settles it.
    private(set) var saveState: SaveState
    /// When ink last reached disk; before the first save of this run, when the app opened.
    private(set) var lastSaved: Date
    /// What last went to the trash, or was done to pages. The line that offers the undo clears
    /// it when it goes away.
    var lastTrashed: Trashed?
    /// Asked at each save of a page's text and pictures. While something is recorded or played
    /// in that notebook the answer is who to tell of those the page did not have before: they
    /// are tied to that moment. At any other time it is nil, and costs nothing.
    @ObservationIgnored var tieNewElements: ((_ notebook: UUID) -> ((_ elements: [UUID]) -> Void)?)?
    /// The pages the student last copied or cut.
    private(set) var clipboard: PageClipboard?
    /// Imports under way, and those that ended with something to tell the student, by notebook.
    var imports: [UUID: PDFImportJob] = [:]
    /// Ink, text and pictures that did not reach disk, in the order they were saved, which is the
    /// order they are written in. Kept here and not by the screen that drew them, so that they
    /// outlive that screen.
    /// A file that is saved again while it waits takes the place of its older save, unless
    /// another page of its notebook was saved in between (`take`).
    /// ponytail: so it still grows by one drawing each time the student moves to another page
    /// while saves fail (strokes are shared, not copied). Folding those too needs to know which
    /// strokes moved between the pages; do it if a long outage shows in memory.
    @ObservationIgnored private var unsaved: [Unsaved] = []
    /// Of those, the ones whose bytes are being made off the main actor (`save(later:)`).
    @ObservationIgnored private var encoding: [UUID: Task<Void, Never>] = [:]
    /// Counts what the canvas said of its ink (`inkChanged`).
    @ObservationIgnored private(set) var inkChanges = 0
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// True while the index on disk is older than what is here, because it could not be written.
    /// It is tried again with the ink that waits, and until it is written nothing reads as saved.
    @ObservationIgnored private var indexWaits = false
    /// Changes of the index that may wait a second (`persistIndexSoon`), counted, and how many of
    /// them are on disk.
    @ObservationIgnored private var indexChanges = 0
    @ObservationIgnored private var indexOnDisk = 0
    /// Runs for the second after such a change was written.
    @ObservationIgnored private var indexSoon: Task<Void, Never>?
    /// While `together` saves: whether a page got its first thing.
    @ObservationIgnored private var firstWaits: Bool?
    /// How often ink that waits, and an index that waits, is tried again.
    private let retryEvery: Duration
    /// Page files known to hold what this build can read (or to be absent). Any other file is
    /// checked before it is written over.
    @ObservationIgnored private var readable: Set<PagePart> = []
    /// Those that could not be read and were noted (`Troubles`): a page is asked for many times.
    @ObservationIgnored private var unreadSeen: Set<PagePart> = []
    /// Page files that are there and did not open, with their notebook. They are not touched: the page
    /// shows, and is written to, the file beside each (`Part.late`) until it opens (`openAgain`).
    @ObservationIgnored private var unopened: [PagePart: UUID] = [:]
    /// The lists that did not open either: each asks for its own again, and says whether it opened.
    @ObservationIgnored private var unopenedLists: [() -> Bool] = []
    /// Told to the canvases when such a file opened: the page's ink now, and its things before and now.
    @ObservationIgnored var inkOpened: ((_ notebook: UUID, _ page: UUID, _ now: PKDrawing) -> Void)?
    @ObservationIgnored var elementsOpened: ((_ notebook: UUID, _ page: UUID, _ was: [PageElement], _ now: [PageElement]) -> Void)?

    nonisolated static let noSpace = "אין מספיק מקום פנוי באייפד."
    /// Said of a picture whose file could not be written. It is not tried again.
    nonisolated static let pictureNotAdded = "התמונה לא נוספה."
    /// Said of text and pictures that were handed over in a form no file can hold.
    nonisolated static let notKept = "השינוי האחרון בטקסט או בתמונה לא נשמר."

    let directory: URL
    /// The papers to start a page from: the student's own, and those they use most.
    let templates: TemplateShelf
    let stickers: StickerShelf
    /// The background a paste puts on other pages.
    private(set) var look: PageLook?
    /// Which notebooks and subjects ask for a password, in a file of its own.
    let locks: Locks
    /// The clock, injected so tests can move it.
    let now: () -> Date
    private var indexURL: URL { directory.appending(path: "notebooks.json") }
    private var earlierURL: URL { directory.appending(path: "notebooks.earlier.json") }
    /// How long the earlier index stands before a newer one takes its place.
    private static let earlierLasts: TimeInterval = 3600
    /// When this run last wrote it. Nil: not yet.
    @ObservationIgnored private var earlierWritten: Date?
    /// The index is there and could not be opened, which says nothing of what it holds. It stays where
    /// it is, so that the next launch can read it, and is set aside only when this run has to write one.
    @ObservationIgnored private var indexUnopened = false
    /// False in a run that began with an index it could not open: it knows of no notebook but its own.
    @ObservationIgnored private var knowsAll = true
    private var subjectsURL: URL { directory.appending(path: "subjects.json") }
    /// True while subjects that were read from the index are not in their own file yet. Until
    /// they are, the index is written with them, so that no write of it can lose them.
    @ObservationIgnored private var subjectsInIndex = false

    /// How long the trash keeps a page or a notebook.
    static let trashLifetime: TimeInterval = 30 * 24 * 3600

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Notebooks", directoryHint: .isDirectory)
    }

    init(directory: URL, now: @escaping () -> Date = Date.init, retryEvery: Duration = .seconds(5)) {
        self.directory = directory
        templates = TemplateShelf(directory: directory)
        stickers = StickerShelf(directory: directory)
        self.now = now
        locks = Locks(directory: directory, now: now)
        self.retryEvery = retryEvery
        let opened = now()
        lastSaved = opened
        saveState = .saved(opened)
        for list in [locks.openAgain, stickers.openAgain, templates.openAgain] where !list() { tryAgain(list) }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            lastError = "אין גישה לתיקיית המחברות: \(error.localizedDescription)"
            return
        }
        if fm.fileExists(atPath: indexURL.path(percentEncoded: false)) {
            let data: Data
            do {
                data = try Data(contentsOf: indexURL)
            } catch {
                // Not damaged, as far as anyone knows: nothing is moved, recovered or removed on its account.
                (indexUnopened, knowsAll) = (true, false)
                lastError = "רשימת המחברות לא נפתחה, והמחברות עצמן במקומן. כדאי לסגור את האפליקציה ולפתוח אותה שוב."
                Troubles.shared.note(.indexUnopened, error)
                subjects = readSubjects()?.subjects ?? []
                return
            }
            do {
                if let index = try? Self.decoder.decode(Index.self, from: data), index.schemaVersion == Index.current {
                    notebooks = index.notebooks
                    subjects = index.subjects ?? []
                    subjectsInIndex = !subjects.isEmpty || notebooks.contains { $0.subject != nil }
                } else {
                    // Build 0.1's index. The index is not rewritten here: the first change writes
                    // schema v2 (or `recoverUnlisted`, when it finds a notebook), and what 0.1
                    // wrote stays beside it.
                    notebooks = try Self.decoder.decode([NotebookV1].self, from: data).map(\.migrated)
                    let kept = directory.appending(path: "notebooks.v1.json")
                    if !fm.fileExists(atPath: kept.path(percentEncoded: false)) { try? fm.copyItem(at: indexURL, to: kept) }
                }
            } catch {
                // Keep the unreadable index for recovery; the drawings next to it stay untouched.
                // An index from a newer schema lands here too, so this build never rewrites it.
                try? setIndexAside()
                Troubles.shared.note(.indexUnreadable, error)
                lastError = "רשימת המחברות לא נקראה ונשמרה בצד. הדפים עצמם לא נמחקו."
            }
        }
        let filed = readSubjects()
        if let filed { (subjects, subjectsInIndex) = (filed.subjects, false) }
        recoverUnlisted()
        recoverUnlistedPages()
        openLate()
        // After the notebooks that were found on disk are back, so that they too are under their subjects.
        if let filed {
            for i in notebooks.indices { notebooks[i].subject = filed.of[notebooks[i].id.uuidString] }
        } else if subjectsInIndex {
            persistSubjects()
        }
        if let trouble = locks.trouble { lastError = trouble }
        purge() // a store is made once, at launch
        for notebook in notebooks { dropWaitingPages(in: notebook.id) }
        removeUnusedPictures()
    }

    /// The title of a notebook that was found on disk and not in the index.
    static let recoveredTitle = "מחברת ששוחזרה"

    private func setIndexAside() throws {
        try FileManager.default.moveItem(at: indexURL, to: directory.appending(path: "notebooks.json.corrupt-\(Int(now().timeIntervalSince1970))"))
    }

    /// What earlier indexes say of each notebook: the one kept from up to an hour ago and those that
    /// were set aside, the one written last over the others. Each notebook is read by itself, so one record this
    /// build cannot read takes no other with it.
    private func earlierRecords() -> [UUID: Notebook] {
        struct One: Decodable {
            let notebook: Notebook?
            init(from decoder: any Decoder) { notebook = try? Notebook(from: decoder) }
        }
        struct Earlier: Decodable { let notebooks: [One] }
        func written(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent == earlierURL.lastPathComponent || $0.lastPathComponent.hasPrefix("notebooks.json.corrupt-") }
        var records: [UUID: Notebook] = [:]
        for url in files.sorted(by: { written($0) < written($1) }) {
            guard let data = try? Data(contentsOf: url),
                  let earlier = try? Self.decoder.decode(Earlier.self, from: data) else { continue }
            for case let notebook? in earlier.notebooks.map(\.notebook) { records[notebook.id] = notebook }
        }
        return records
    }

    /// Puts back every notebook whose folder is on disk and that the index does not list, live or
    /// in the trash. One that an earlier index knew comes back as it was there: its name, its slides
    /// and the order of its pages (`earlierRecords`); what it has in the trash gets its 30 days anew.
    /// Of any other only the pages are known, a folder that holds at least one file of a page
    /// (`PageFiles`): it comes back under `recoveredTitle`, with a lined white A4 page for
    /// each page that has a file, in the order the files were made. A file's date of making is
    /// that of its last save (a save replaces the file), so the pages come in the order they
    /// were last written on.
    /// No file is read, moved, renamed or deleted here: a page file that cannot be read is listed
    /// like any other and meets `drawing` and `save` when it is opened. When something was found
    /// the index is written, once. Run at every launch it adds nothing the second time, since
    /// the notebook is then in the index; one deleted for good has no folder to be found.
    private func recoverUnlisted() {
        func contents(_ folder: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        }
        /// The id a file or folder is named by, when its name is that id exactly as this store writes it.
        func id(_ name: String) -> UUID? { UUID(uuidString: name).flatMap { $0.uuidString == name ? $0 : nil } }

        var found: [Notebook] = []
        let unlisted = contents(directory).filter { id($0.lastPathComponent).map { self.notebook($0) == nil } ?? false }
        let earlier = unlisted.isEmpty ? [:] : earlierRecords()
        for folder in unlisted {
            guard let notebook = id(folder.lastPathComponent) else { continue }
            if var record = earlier[notebook] {
                if record.deletedAt != nil { record.deletedAt = now() }
                for i in record.pages.indices where record.pages[i].deletedAt != nil { record.pages[i].deletedAt = now() }
                found.append(record)
                continue
            }
            let pages = pagesOnDisk(in: folder)
            guard let first = pages.first else { continue }
            var records = pages.map { Page(id: $0.id, paper: .lined, paperColor: .white) }
            // A board has one page. Files of another are of one that was in the trash, and go back to it.
            if FileManager.default.fileExists(atPath: folder.appending(path: Board.marker).path(percentEncoded: false)),
               let last = pages.max(by: { $0.changed < $1.changed }) {
                records = pages.map { page in
                    var record = Page(id: page.id, size: Board.size, paper: .dotted, paperColor: .white)
                    if page.id != last.id { record.deletedAt = now() }
                    return record
                }
            }
            found.append(Notebook(id: notebook, title: Self.recoveredTitle, created: first.made,
                                  modified: pages.map(\.changed).max() ?? first.made, pages: records))
        }
        guard !found.isEmpty else { return }
        notebooks += found.sorted { ($0.created, $0.id.uuidString) < ($1.created, $1.id.uuidString) }
        Troubles.shared.note(.notebooksRecovered, count: found.count)
        persistIndex()
    }

    /// The pages that have a file in a notebook's folder, but for those named in `but`, oldest first.
    /// A page is as old as the first of its files and changed when the last of them did. Only the
    /// names are read of the files of the others, so a start with nothing to put back is quick.
    /// `written`: only those with a file that holds something.
    private func pagesOnDisk(in folder: URL, but listed: Set<String> = [], written: Bool = false) -> [(id: UUID, made: Date, changed: Date)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        var dated: [UUID: (made: Date, changed: Date)] = [:]
        for name in names where !listed.contains(String(name.prefix(36))) {
            guard let (page, part) = PageFiles.part(named: name) else { continue }
            let values = try? folder.appending(path: name).resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey])
            if written, values?.fileSize ?? 0 <= part.empty { continue }
            let made = values?.creationDate ?? values?.contentModificationDate ?? now()
            let changed = values?.contentModificationDate ?? made
            dated[page] = dated[page].map { (min($0.made, made), max($0.changed, changed)) } ?? (made, changed)
        }
        return dated.map { (id: $0.key, made: $0.value.made, changed: $0.value.changed) }
            .sorted { ($0.made, $0.id.uuidString) < ($1.made, $1.id.uuidString) }
    }

    /// Puts back the pages of a listed notebook that have something on disk and that its record
    /// does not name, live or in the trash: the list could not be written when they were made, and
    /// then the app was closed. They come at the notebook's end, oldest first, on the paper of its
    /// last page (of a file's page, a plain one like it), and to the trash of a board, which has one
    /// page. As in `recoverUnlisted`, no file is read or touched and the second launch finds nothing.
    private func recoverUnlistedPages() {
        var found = false
        for i in notebooks.indices {
            let notebook = notebooks[i]
            let lost = pagesOnDisk(in: folder(notebook.id), but: Set(notebook.pages.map(\.id.uuidString)), written: true)
            guard !lost.isEmpty else { continue }
            let like = notebook.ownPages.last
            let pages = lost.map { page in
                var record = Page(id: page.id, size: like?.size ?? PageGeometry.size, paper: like?.paper ?? .lined, paperColor: like?.paperColor ?? .white)
                if notebook.isBoard { record.deletedAt = now() }
                return record
            }
            notebooks[i].pages.insert(contentsOf: pages, at: notebook.end)
            found = true
        }
        if found {
            Troubles.shared.note(.pagesRecovered)
            persistIndex()
        }
    }

    // MARK: Boards

    /// A notebook with no pages and no edge (`Board`).
    @discardableResult
    func createBoard(title: String, color: PaperColor = .white) -> Notebook {
        create(title: title, pages: [.board(color: color)])
    }

    /// Makes a board of a notebook that was just made and has nothing in it. One with something
    /// written, in the trash too, stays what it is: a page and a board do not become each other.
    func becomeBoard(_ id: UUID) {
        guard canBecomeBoard(id) else { return }
        mutate(id) { notebook in
            notebook.pages = [.board(color: notebook.pages.first?.paperColor ?? .white)]
            (notebook.lastPage, notebook.onePage) = (nil, nil)
        }
        if let board = notebook(id) { markBoard(board) }
        if lastTrashed != nil { lastTrashed = nil } // of the page that was there, and is no more
    }

    func canBecomeBoard(_ id: UUID) -> Bool {
        guard let notebook = notebook(id), !notebook.isBoard, !notebook.isSample, !importWaits(in: id), imports[id] == nil else { return false }
        let pages = notebook.pages
        return pages.allSatisfy { ($0.background == nil || $0.isOwn) && !$0.isDiary && !isWritten($0.id, in: id) }
            && pages.count(where: { !$0.isCover && $0.waiting != true }) == 1
    }

    /// Takes away a board that nothing was ever put on, as it is left. One that was moved to the
    /// trash stays there: a line on the screen offers it back.
    func dropEmptyBoard(_ id: UUID) {
        guard let notebook = notebook(id), notebook.isBoard, notebook.deletedAt == nil, notebook.pages.allSatisfy({ $0.revision == 0 && !isWritten($0.id, in: id) }),
              (try? FileManager.default.contentsOfDirectory(atPath: audioFolder(id).path(percentEncoded: false)))?.isEmpty ?? true else { return }
        mutate(id, touch: false) { $0.deletedAt = now() }
        deleteForever(notebook: id)
    }

    /// Says in the notebook's own folder that it is a board, for `recoverUnlisted`: the index
    /// alone knows a page's size. A failure costs nothing while the index is there.
    private func markBoard(_ notebook: Notebook) {
        guard notebook.isBoard else { return }
        try? FileManager.default.createDirectory(at: folder(notebook.id), withIntermediateDirectories: true)
        try? Data().write(to: folder(notebook.id).appending(path: Board.marker))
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
        create(title: title, style: PageStyle(paper: paper, color: paperColor))
    }

    @discardableResult
    func create(title: String, style: PageStyle) -> Notebook {
        let id = UUID()
        let notebook = Notebook(id: id, title: title, created: now(), modified: now(), pages: [page(of: style, in: id)])
        notebooks.append(notebook)
        persistIndex()
        return notebook
    }

    /// A notebook of pages that are ready, such as a diary's. `id`: of one whose folder already
    /// holds the file its pages show.
    @discardableResult
    func create(id: UUID = UUID(), title: String, pages: [Page]) -> Notebook {
        let notebook = Notebook(id: id, title: title, created: now(), modified: now(), pages: pages)
        notebooks.append(notebook)
        markBoard(notebook)
        persistIndex()
        return notebook
    }

    /// A notebook that starts without pages, under an id the caller chose: an import copies
    /// its file into the notebook's folder first, and then adds the pages.
    /// The subjects are written first: a list that has the notebook is never without its place.
    func createEmpty(id: UUID, title: String, isSample: Bool, subject: UUID? = nil, originals: [String: String]? = nil) {
        notebooks.append(Notebook(id: id, title: title, created: now(), modified: now(), pages: [], isSample: isSample, subject: subject, originals: originals))
        if subject != nil { persistSubjects() }
        persistIndex()
    }

    /// Replaces the whole record. Pass a copy read from the store just now: an older copy
    /// would put back its older page list.
    func update(_ notebook: Notebook) {
        mutate(notebook.id) { $0 = notebook }
    }

    /// Keeps a notebook at the head of the library, or lets it go back among the others.
    /// Not a change to what is in it, so `modified` stays.
    func setPinned(_ pinned: Bool, notebook id: UUID) {
        guard let notebook = notebook(id), notebook.isPinned != pinned else { return }
        mutate(id, touch: false) { $0.pinned = pinned ? true : nil }
    }

    /// A copy of a live notebook, right after it in the list: its live pages with all their
    /// files, the PDFs its slides show and its pictures, under the same subject. The copy is the
    /// student's own (not a sample), is not pinned, and what the original has in the trash
    /// stays with the original.
    /// Returns the copy's id, or nil when there is no copy: then nothing of one is left behind.
    ///
    /// The files are copied from disk, so a canvas that shows the notebook saves first; while
    /// something of the notebook still waits to be written, it is not copied at all.
    @discardableResult
    func duplicateNotebook(_ id: UUID) -> UUID? {
        guard let original = notebook(id), original.deletedAt == nil else { return nil }
        retryFailedSaves()
        guard !hasUnsaved(in: id) else {
            lastError = "המחברת לא שוכפלה: יש בה כתיבה שעדיין לא נשמרה."
            return nil
        }
        let copy = UUID()
        let fm = FileManager.default
        var pages: [Page] = []
        do {
            try fm.createDirectory(at: folder(copy), withIntermediateDirectories: true)
            for page in original.livePages.prefix(original.pageCount) {
                var copied = page.copy()
                (copied.elementsRevision, copied.bookmarked, copied.bookmarkName) = (page.elementsRevision, page.bookmarked, page.bookmarkName)
                try files(notebook: id, page: page.id).copy(to: files(notebook: copy, page: copied.id))
                pages.append(copied)
            }
            // What the pages show from the notebook's own folders. Both hold files named by
            // their hash, so a copy of a folder is a copy of every file a page may name.
            // The recordings go along: they are tied to ink by its time, which the copy keeps.
            for shared in [folder(id).appending(path: "sources", directoryHint: .isDirectory), mediaFolder(id), audioFolder(id)]
            where fm.fileExists(atPath: shared.path(percentEncoded: false)) {
                try fm.copyItem(at: shared, to: folder(copy).appending(path: shared.lastPathComponent, directoryHint: .isDirectory))
            }
        } catch {
            try? fm.removeItem(at: folder(copy)) // made here a moment ago: nothing of the student's is in it but copies
            lastError = "המחברת לא שוכפלה: \(error.localizedDescription)"
            return nil
        }
        let record = Notebook(id: copy, title: Words.copy(of: original.title), created: now(), modified: now(), pages: pages,
                              subject: original.subject, onePage: original.onePage, night: original.night, scale: original.scale, originals: original.originals)
        markBoard(record)
        notebooks.insert(record, at: (notebooks.firstIndex { $0.id == id } ?? notebooks.endIndex - 1) + 1)
        persistIndex()
        if record.subject != nil { persistSubjects() }
        locks.carry(from: id, to: copy)
        return copy
    }

    // MARK: Subjects

    /// A new subject, at the end of the list. A name of nothing but spaces becomes
    /// `Subject.unnamed`, and a colour that is not in the palette becomes none.
    @discardableResult
    func createSubject(name: String, colour: String? = nil, in parent: UUID? = nil) -> Subject {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var subject = Subject(id: UUID(), name: name.isEmpty ? Subject.unnamed : name,
                              colour: colour.flatMap { Subject.palette.contains($0) ? $0 : nil }, created: now())
        if chain(to: parent).count < Library.levels { subject.parent = parent }
        subjects.append(subject)
        persistSubjects()
        return subject
    }

    /// The subject and before it those it is in, the outermost first.
    func chain(to id: UUID?) -> [Subject] {
        var chain: [Subject] = [], next = id
        while let subject = subjects.first(where: { $0.id == next }), !chain.contains(where: { $0.id == subject.id }) {
            chain.insert(subject, at: 0)
            next = subject.parent
        }
        return chain
    }

    /// Finds the place a notebook that comes from a copy was in: each subject by its id, else by its
    /// name in the same place, and one that is not here is made again. Returns the innermost.
    func adopt(_ chain: [Subject]) -> UUID? {
        var above: UUID?, made = false
        for var wanted in chain {
            if let here = subjects.first(where: { $0.id == wanted.id }) ?? subjects.first(where: { $0.parent == above && $0.name == wanted.name }) {
                above = here.id
                continue
            }
            wanted.parent = above
            subjects.append(wanted)
            (above, made) = (wanted.id, true)
        }
        if made { persistSubjects() }
        return above
    }

    /// A name of nothing but spaces leaves the name as it is.
    func renameSubject(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = subjects.firstIndex(where: { $0.id == id }), subjects[i].name != name else { return }
        subjects[i].name = name
        persistSubjects()
    }

    /// Nil, or a colour that is not in the palette: no colour. `shade` and `emoji` stand in its place.
    func setSubjectColour(_ colour: String?, shade: Int? = nil, emoji: String? = nil, subject id: UUID) {
        let colour = colour.flatMap { Subject.palette.contains($0) ? $0 : nil }
        changeSubjects(subjects.map { one in
            guard one.id == id else { return one }
            var one = one
            (one.colour, one.shade, one.emoji) = (colour, shade, emoji)
            return one
        })
    }

    /// The subjects as they are to be from here on, and notebooks that go to `subject` with the
    /// change. Not a change to what is in them.
    func changeSubjects(_ next: [Subject], moving ids: [UUID] = [], to subject: UUID? = nil) {
        guard next != subjects || !ids.isEmpty else { return }
        subjects = next
        for i in notebooks.indices where ids.contains(notebooks[i].id) { notebooks[i].subject = subject }
        persistSubjects()
    }

    /// Puts notebooks under a subject, or under none (nil). Not a change to what is in them, so
    /// `modified` stays. A subject that is not in the list is not given to any.
    func setSubject(_ subject: UUID?, notebooks ids: [UUID]) {
        guard subject == nil || subjects.contains(where: { $0.id == subject }) else { return }
        var changed = false
        for i in notebooks.indices where ids.contains(notebooks[i].id) && notebooks[i].subject != subject {
            notebooks[i].subject = subject
            changed = true
        }
        if changed { persistSubjects() }
    }

    // MARK: Pages

    /// Adds a blank page after `page` (or at the end) and returns its id. It takes the paper,
    /// colour and size of `page`, or of the last page that is not in the trash; after a slide it
    /// is an A4 page. `size`: the sheet the student asked for, whatever the page before it is.
    /// `style`: all of its paper, from the templates. Its colour is then the student's choice too,
    /// but the family of the notebook's paper, light or dark, stays: its ink is shown in one way.
    @discardableResult
    func addPage(to id: UUID, after page: UUID? = nil, size: (sheet: PaperSize, sideways: Bool)? = nil, style wanted: PageStyle? = nil) -> UUID? {
        guard let notebook = notebook(id), !notebook.isBoard else { return nil }
        let before = notebook.pages.firstIndex { $0.id == page }
        // The empty page that already waits there is the page that was asked for.
        if size == nil, wanted == nil {
            let place = before.map { $0 + 1 } ?? notebook.end
            if let next = notebook.pages.dropFirst(place).first(where: { $0.deletedAt == nil }), next.isWaiting {
                mutate(id) { Self.keep(next.id, in: &$0) }
                return next.id
            }
        }
        let model = before.map { notebook.pages[$0] } ?? notebook.livePages.last
        var style = model.map(PageStyle.init(of:)) ?? PageStyle()
        if let wanted {
            let beside = style
            style = wanted
            if model != nil, wanted.color.isDark != beside.color.isDark { (style.color, style.tint) = (beside.color, beside.tint) }
        }
        if let size { (style.size, style.sideways) = (size.sheet, size.sideways) }
        var newPage = self.page(of: style, in: id, sized: size != nil)
        newPage.ask = model?.ask
        mutate(id) { $0.pages.insert(newPage, at: before.map { min($0 + 1, notebook.end) } ?? $0.end) }
        return newPage.id
    }

    // MARK: The page after the last

    /// Another empty page at the end, for a student who is about to reach it. It is not a
    /// change to the notebook and nothing is written for it: it goes into the index with
    /// whatever is written next, and always before anything that is put on it (`write`).
    /// A diary has all the pages it needs, and pages on their way in come first.
    /// Says whether a page was added.
    @discardableResult func addWaitingPage(to id: UUID) -> Bool {
        guard let i = notebooks.firstIndex(where: { $0.id == id }), let last = notebooks[i].livePages.last,
              !notebooks[i].isBoard, !notebooks[i].pages.contains(where: \.isDiary), !importWaits(in: id) else { return false }
        if case .running = imports[id]?.state { return false }
        // After the pages of an assignment comes squared paper to solve on, not a page shaped like them.
        let style = notebooks[i].handIn != nil && last.background != nil && !last.isOwn ? PageStyle(paper: .grid, color: last.paperColor) : PageStyle(of: last)
        var page = page(of: style, in: id)
        (page.waiting, page.ask) = (true, last.ask)
        notebooks[i].pages.append(page)
        return true
    }

    /// The empty pages at the end that nothing was put on go, when the notebook is closed and
    /// when the app starts. Never one with a file that holds something, with ink that waits to
    /// be written or with a mark, and never a notebook's only page.
    func dropWaitingPages(in id: UUID) {
        guard let notebook = notebook(id) else { return }
        var live = notebook.livePages, gone: Set<UUID> = []
        while live.count > 1, let last = live.last, last.isWaiting, !last.isBookmarked, !isWritten(last.id, in: id) {
            gone.insert(last.id)
            live.removeLast()
        }
        let alone = live.count == 1 && live[0].isWaiting
        guard !gone.isEmpty || alone else { return }
        mutate(id, touch: false) { notebook in
            notebook.pages.removeAll { gone.contains($0.id) }
            if alone { Self.keep(live[0].id, in: &notebook) }
            if let page = notebook.lastPage, gone.contains(page) { notebook.lastPage = live.last?.id }
        }
    }

    /// The page is the student's from here on, and so are the empty ones before it.
    private static func keep(_ page: UUID, in notebook: inout Notebook) {
        guard let at = notebook.pages.firstIndex(where: { $0.id == page }) else { return }
        for i in notebook.pages[...at].indices { notebook.pages[i].waiting = nil }
    }

    /// An empty page that pages of a file are about to follow is the one that waits after them.
    func letWait(_ page: UUID, in id: UUID) {
        guard notebook(id)?.livePages.last?.id == page, !isWritten(page, in: id) else { return }
        mutate(id, touch: false) { notebook in
            if let i = notebook.pages.firstIndex(where: { $0.id == page }) { notebook.pages[i].waiting = true }
        }
    }

    /// A blank page right after each of `pages`; returns the new ids in the same order.
    /// ponytail: one index write per page; one write for all if a caller ever adds dozens.
    @discardableResult
    func addBlankPages(to id: UUID, after pages: [UUID]) -> [UUID] {
        pages.compactMap { addPage(to: id, after: $0) }
    }

    /// A copy of each live page in `ids`, with every file it has, right after its original.
    /// The files are copied from disk: a canvas showing the page flushes first. A page with
    /// something that still waits to be written is not copied, since its files are older than
    /// the page the student sees; `lastError` says so, and the other pages are copied.
    func duplicatePages(_ ids: [UUID], in id: UUID) {
        retryFailedSaves()
        var made: [UUID: Int] = [:]
        mutate(id) { notebook in
            for original in notebook.livePages where ids.contains(original.id) {
                guard !unsaved.contains(where: { $0.page == original.id }) else {
                    lastError = "הדף לא שוכפל: יש בו כתיבה שעדיין לא נשמרה."
                    continue
                }
                let copy = original.copy()
                do {
                    try files(notebook: id, page: original.id).copy(to: files(notebook: id, page: copy.id))
                } catch {
                    lastError = "הדף לא שוכפל: \(error.localizedDescription)"
                    continue
                }
                guard let at = notebook.pages.firstIndex(where: { $0.id == original.id }) else { continue }
                notebook.pages.insert(copy, at: at + 1)
                made[copy.id] = copy.revision
            }
        }
        if !made.isEmpty {
            lastTrashed = .changed(PageChange(notebook: id, message: made.count == 1 ? "הדף שוכפל" : "\(made.count) דפים שוכפלו", made: made))
        }
    }

    /// Moves the live pages in `ids`, in their order, to `toLiveIndex`: a place among the live
    /// pages as they stand before the move (what SwiftUI's `onMove` gives). A page in the trash
    /// keeps its index in `pages`; the live pages are reordered around it.
    func movePages(_ ids: [UUID], in id: UUID, toLiveIndex: Int) {
        let before = notebook(id)?.livePages.map(\.id) ?? []
        defer {
            if notebook(id)?.livePages.map(\.id) != before {
                let count = before.filter(ids.contains).count
                lastTrashed = .changed(PageChange(notebook: id, message: count == 1 ? "הדף הוזז" : "\(count) דפים הוזזו", order: before))
            }
        }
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
    ///
    /// `oneFamily` is for a choice the student makes on screen. The canvas shows all the ink of
    /// a notebook in one way, as on light paper or as on dark, so beside a dark page the writing
    /// on a light one could not be seen. A colour that crosses from light to dark or back is
    /// then given to every page; the pages not chosen keep their own ruling. `spacing` nil
    /// leaves the distance between the lines as it is on each page.
    func setPaper(_ paper: Paper, color: PaperColor, spacing: LineSpacing? = nil, pages: [UUID]?, in id: UUID, oneFamily: Bool = false) {
        restyle(pages, in: id, oneFamily: oneFamily) { style in
            style.choose(paper)
            style.choose(color)
            if let spacing { style.spacing = spacing }
        }
    }

    /// The same for anything of a page's paper: `change` is given the style of each page as it is.
    func restyle(_ pages: [UUID]?, in id: UUID, oneFamily: Bool = false, _ change: (inout PageStyle) -> Void) {
        let chosen = pages.map(Set.init)
        guard var model = notebook(id)?.pages.first(where: { chosen?.contains($0.id) ?? true })?.style else { return }
        change(&model)
        let template = keepTemplate(model.form, in: id)
        // A template that cannot be read changes nothing: the page would stay without paper.
        if template == nil, model.form?.hasPrefix(Page.own) ?? false { return }
        mutate(id) { notebook in
            for i in notebook.pages.indices {
                var page = notebook.pages[i], style = page.style
                if chosen?.contains(page.id) ?? true {
                    change(&style)
                } else if oneFamily, page.paperColor.isDark != model.color.isDark {
                    (style.color, style.tint) = (model.color, model.tint)
                }
                page.wear(style)
                if page.isOwn, page.background == nil, page.form == model.form { page.background = template?.on(page.size) }
                guard page != notebook.pages[i] else { continue }
                page.revision += 1
                notebook.pages[i] = page
            }
        }
    }

    /// Puts a cover at the front of the notebook, or gives the one that is there another look; one
    /// step takes it back. `picture`: a PDF whose first page fills the cover. The cover has the
    /// colour family of the notebook, which says how ink on it is shown, and the paper of the
    /// first page, for the page that is added after it. A notebook opens on its first page of
    /// writing, not on the cover that was just added.
    func setCover(_ design: Cover, tint: String?, picture: URL? = nil, in id: UUID) throws {
        guard let first = notebook(id)?.livePages.first else { return }
        let there = first.isCover
        var cover = there ? first : PageStyle(of: first).page()
        (cover.form, cover.tint, cover.background) = (design.name, tint, nil)
        if let picture {
            guard let size = TemplateShelf.size(of: picture) else { throw ImportError.unreadable }
            // All of the cover is filled, and what is over is cut.
            let scale = max(cover.size.width / size.width, cover.size.height / size.height)
            let drawn = CGSize(width: size.width * scale, height: size.height * scale)
            let place = CGRect(x: (cover.size.width - drawn.width) / 2, y: (cover.size.height - drawn.height) / 2, width: drawn.width, height: drawn.height)
            cover.background = PageBackground(source: try keepSource(picture, in: id), pageIndex: 0, slideRect: place)
        }
        if there { cover.revision += 1 }
        mutate(id) { [cover] notebook in
            guard let at = notebook.pages.firstIndex(where: { $0.id == first.id }) else { return }
            if there { notebook.pages[at] = cover } else { notebook.pages.insert(cover, at: at) }
            if notebook.lastPage == nil, !there { notebook.lastPage = first.id }
        }
        lastTrashed = .changed(there ? PageChange(notebook: id, message: "הכריכה הוחלפה", looks: [first.id: first])
            : PageChange(notebook: id, message: "נוספה כריכה", made: [cover.id: cover.revision]))
    }

    /// The background that was copied last (`copyLook`). For as long as the app runs.
    struct PageLook {
        let notebook: UUID
        /// The page as it was when it was copied.
        let page: Page
    }

    /// An empty page of `style` for this notebook. One with a template of the student's own is of
    /// the template's size, unless the student asked for a sheet (`sized`).
    private func page(of style: PageStyle, in id: UUID, sized: Bool = false) -> Page {
        var page = style.page()
        guard page.isOwn else { return page }
        guard let template = keepTemplate(page.form, in: id) else {
            page.form = nil
            return page
        }
        if !sized { (page.size, page.sheet) = (template.size, nil) }
        page.background = template.on(page.size)
        return page
    }

    /// A template of the student's own as a page of a notebook shows it: a page of a file among
    /// the notebook's sources, whole, in the middle of the page.
    private struct KeptTemplate {
        let source: String
        let size: CGSize

        func on(_ page: CGSize) -> PageBackground {
            let part = min(page.width / size.width, page.height / size.height)
            let shown = CGSize(width: size.width * part, height: size.height * part)
            return PageBackground(source: source, pageIndex: 0, slideRect: CGRect(x: (page.width - shown.width) / 2, y: (page.height - shown.height) / 2,
                                                                                 width: shown.width, height: shown.height))
        }
    }

    /// Copies the template a page names to the notebook, which then shows it also after the
    /// template is deleted. Nil for any other paper, and when it cannot be read.
    private func keepTemplate(_ form: String?, in id: UUID) -> KeptTemplate? {
        guard let form, form.hasPrefix(Page.own) else { return nil }
        let name = String(form.dropFirst(Page.own.count)), source = name + ".pdf"
        let copy = sourceURL(notebook: id, source: source), fm = FileManager.default
        do {
            // Named by its content, so a file of that name is that template.
            if !fm.fileExists(atPath: copy.path(percentEncoded: false)) {
                try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: templates.file(name), to: copy)
            }
            guard let size = TemplateShelf.size(of: copy) else { throw ImportError.unreadable }
            return KeptTemplate(source: source, size: size)
        } catch {
            lastError = "התבנית לא נפתחה, והנייר לא השתנה."
            return nil
        }
    }

    /// Offers one step back from every change to the notebook's paper since its pages were `before`.
    func offerPaperBack(to before: [Page], in id: UUID) {
        let now = Dictionary(uniqueKeysWithValues: (notebook(id)?.pages ?? []).map { ($0.id, $0) })
        let changed = before.filter { old in
            guard var page = now[old.id] else { return false }
            page.putBack(old)
            return page != now[old.id]
        }
        guard !changed.isEmpty else { return }
        lastTrashed = .changed(PageChange(notebook: id, message: "הנייר הוחלף", looks: Dictionary(uniqueKeysWithValues: changed.map { ($0.id, $0) })))
    }

    /// Marks a page to be found again, or takes the mark off. Not a change to what is on the
    /// page: `modified` and the page's revision stay.
    func setBookmark(_ bookmarked: Bool, page: UUID, in id: UUID) {
        guard let record = notebook(id)?.pages.first(where: { $0.id == page }), record.isBookmarked != bookmarked else { return }
        mutate(id, touch: false) { notebook in
            if let i = notebook.pages.firstIndex(where: { $0.id == page }) { notebook.pages[i].bookmarked = bookmarked ? true : nil }
        }
    }

    /// Gives the mark of a page a name of its own; an empty one takes the name away.
    func nameBookmark(_ name: String, page: UUID, in id: UUID) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate(id, touch: false) { notebook in
            if let i = notebook.pages.firstIndex(where: { $0.id == page }) { notebook.pages[i].bookmarkName = name.isEmpty ? nil : name }
        }
    }

    /// Remembers where the student is. Not a change to the notebook, so `modified` stays.
    func setLastPage(_ page: UUID, in id: UUID) {
        guard notebook(id)?.lastPage != page else { return }
        mutate(id, touch: false, soon: true) { $0.lastPage = page }
    }

    /// One page at a time or one scroll, for this notebook alone. Not a change to the notebook.
    func setOnePage(_ on: Bool, in id: UUID) {
        guard notebook(id)?.onePage != on else { return }
        mutate(id, touch: false) { $0.onePage = on }
    }

    /// Its light pages shown dark, or not; nil to do as the settings say. Its paper does not change.
    func setNight(_ on: Bool?, in id: UUID) {
        guard notebook(id)?.night != on else { return }
        mutate(id, touch: false) { $0.night = on }
    }

    /// Only read, or written in again. Nothing on its pages changes.
    func setReadOnly(_ on: Bool, in id: UUID) {
        guard (notebook(id)?.readOnly == true) != on else { return }
        mutate(id, touch: false) { $0.readOnly = on ? true : nil }
    }

    /// Only its typed text on the screen, or its pages again. Nothing on them changes.
    func setTextOnly(_ on: Bool, in id: UUID) {
        guard (notebook(id)?.textOnly == true) != on else { return }
        mutate(id, touch: false) { $0.textOnly = on ? true : nil }
    }

    /// The scale the notebook is measured by. Not a change to the notebook.
    func setScale(_ scale: Measure?, in id: UUID) {
        guard notebook(id)?.scale != scale else { return }
        mutate(id, touch: false) { $0.scale = scale }
    }

    /// The assignment it answers, and what became of it. Not a change to the notebook.
    func setHandIn(_ handIn: HandIn?, in id: UUID) {
        guard notebook(id)?.handIn != handIn else { return }
        mutate(id, touch: false) { $0.handIn = handIn }
    }

    // MARK: Clear, turn, copy and paste

    /// Whether something is written, typed or put on the page. By the size of its files alone.
    func isWritten(_ page: UUID, in id: UUID) -> Bool {
        let page = files(notebook: id, page: page)
        return unsaved.contains { $0.page == page.page } || PageFiles.Part.allCases.contains { part in
            ((try? page.url(part).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) > part.empty
        }
    }

    /// Takes everything the student put on the pages off them; the paper and the slide stay. The
    /// page as it was goes to the trash, and an empty one like it stands in its place, so what
    /// was written is there for 30 days after the undo is gone. An empty page is left alone.
    func clearPages(_ ids: [UUID], in id: UUID) {
        let written = notebook(id)?.livePages.filter { ids.contains($0.id) && isWritten($0.id, in: id) } ?? []
        replace(written.map { page in
            var empty = page.copy()
            (empty.bookmarked, empty.bookmarkName) = (page.bookmarked, page.bookmarkName)
            return (old: page, new: empty)
        }, in: id, saying: written.count == 1 ? "הדף נוקה" : "\(written.count) דפים נוקו")
    }

    /// Turns pages that show a slide a quarter clockwise, with what is written on them. A page
    /// of paper is left as it is. The page as it was goes to the trash, and the turned one
    /// stands in its place. A page with something that cannot be read, or that still waits to
    /// be written, is not turned.
    /// ponytail: typed text and pictures move with the slide and stay upright, since an element
    /// has no angle; turn them too once it has one. Three turns leave two pages in the trash.
    func turnPages(_ ids: [UUID], in id: UUID) {
        retryFailedSaves()
        var turned: [(old: Page, new: Page)] = []
        for page in notebook(id)?.livePages ?? [] where ids.contains(page.id) && page.background != nil {
            let new = remade(page, in: id, orSay: "הדף לא סובב") { ink, elements in
                let (new, transform) = page.turned()
                let moved = elements.map { element in
                    var element = element
                    let centre = CGPoint(x: element.frame.midX, y: element.frame.midY).applying(transform)
                    element.frame.origin = CGPoint(x: centre.x - element.frame.width / 2, y: centre.y - element.frame.height / 2)
                    return element
                }
                return (new, ink.transformed(using: transform), moved)
            }
            if let new { turned.append((old: page, new: new)) }
        }
        replace(turned, in: id, saying: turned.count == 1 ? "הדף סובב" : "\(turned.count) דפים סובבו")
    }

    /// Another page to stand in the place of `page`, with what `change` makes of its ink and the
    /// things on it already in its files. Nil, and the reason in `lastError`, for a page with
    /// something that cannot be read, or that still waits to be written.
    private func remade(_ page: Page, in id: UUID, orSay trouble: String,
                        _ change: (PKDrawing, [PageElement]) -> (page: Page, ink: PKDrawing, elements: [PageElement])) -> Page? {
        let ink = (try? contents(PagePart(page: page.id, part: .ink), in: id)).map { $0.data.map(Self.ink(in:)) ?? (PKDrawing(), true) } ?? nil
        guard !unsaved.contains(where: { $0.page == page.id }), let ink, ink.whole,
              let elements = storedElements(notebook: id, page: page.id),
              !unopened.keys.contains(where: { $0.page == page.id }) else {
            lastError = "\(trouble): יש בו תוכן שלא נקרא או שעדיין לא נשמר."
            return nil
        }
        let new = change(ink.drawing, elements), made = files(notebook: id, page: new.page.id)
        do {
            if !new.ink.strokes.isEmpty {
                try InkSum.write(Unsaved(notebook: id, page: new.page.id, content: .ink(new.ink)).data(), to: made.url(.ink))
            }
            if !new.elements.isEmpty {
                try PageElements.encode(new.elements).write(to: made.url(.elements), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        } catch {
            try? made.remove()
            lastError = "\(trouble): \(error.localizedDescription)"
            return nil
        }
        return new.page
    }

    /// Whether another size may move what is on one of these pages: something is written on it,
    /// and the sheet is not of the same proportions.
    func resizeMoves(_ ids: [UUID], to size: PaperSize, sideways: Bool, in id: UUID) -> Bool {
        notebook(id)?.livePages.contains {
            ids.contains($0.id) && $0.takesSheet && $0.size != size.points(sideways: sideways) && isWritten($0.id, in: id)
        } ?? false
    }

    /// Gives pages of paper another sheet; a page of a file and a page of a diary keep theirs.
    /// What is written stays where it is. When it reaches below the new sheet all of it is made
    /// smaller until it fits, so nothing is cut: then the page as it was goes to the trash, and
    /// the new one stands in its place. One step to take back.
    func resizePages(_ ids: [UUID], to size: PaperSize, sideways: Bool, in id: UUID) {
        retryFailedSaves()
        let before = notebook(id)?.livePages.filter { ids.contains($0.id) && $0.takesSheet } ?? []
        func onSheet(_ page: Page) -> Page {
            var page = page.on(size, sideways: sideways)
            if page.isOwn, let template = keepTemplate(page.form, in: id) { page.background = template.on(page.size) }
            return page
        }
        var remade: [(old: Page, new: Page)] = [], light: [UUID: Page] = [:]
        for page in before {
            let sized = onSheet(page)
            guard sized.size != page.size, isWritten(page.id, in: id) else {
                if sized != page { light[page.id] = sized }
                continue
            }
            let new = self.remade(page, in: id, orSay: "גודל הדף לא השתנה") { ink, elements in
                var new = sized.copy()
                (new.bookmarked, new.bookmarkName) = (page.bookmarked, page.bookmarkName)
                let bottom = max(ink.strokes.isEmpty ? 0 : ink.bounds.maxY, elements.map { ElementGeometry.bounds(of: $0).maxY }.max() ?? 0)
                let part = min(1, sized.size.height / max(1, bottom))
                guard part < 1 else { return (new, ink, elements) }
                // Smaller towards the side the lines begin at.
                let transform = CGAffineTransform(a: part, b: 0, c: 0, d: part, tx: page.size.width * (1 - part), ty: 0)
                return (new, ink.transformed(using: transform), elements.map { $0.smaller(by: part, transform) })
            }
            if let new { remade.append((old: page, new: new)) }
        }
        if !light.isEmpty {
            mutate(id) { notebook in
                for i in notebook.pages.indices {
                    guard let page = light[notebook.pages[i].id] else { continue }
                    notebook.pages[i] = page
                    notebook.pages[i].revision += 1
                }
            }
        }
        replace(remade, looks: before.filter { light[$0.id] != nil }, in: id, saying: "גודל הדף השתנה")
    }

    /// Puts each new page in the place of the old one, which goes to the trash. `looks`: pages
    /// that were changed in their place in the same step, as they were.
    private func replace(_ pages: [(old: Page, new: Page)], looks: [Page] = [], in id: UUID, saying message: String) {
        guard !pages.isEmpty || !looks.isEmpty else { return }
        let date = now()
        mutate(id) { notebook in
            for (old, var new) in pages {
                new.ask = old.ask // it answers what the page it takes the place of did
                guard let at = notebook.pages.firstIndex(where: { $0.id == old.id }) else { continue }
                notebook.pages[at].deletedAt = date
                notebook.pages.insert(new, at: at + 1)
                if notebook.lastPage == old.id { notebook.lastPage = new.id }
            }
        }
        lastTrashed = .changed(PageChange(notebook: id, message: message, gone: pages.map(\.old.id),
                                          made: Dictionary(uniqueKeysWithValues: pages.map { ($0.new.id, $0.new.revision) }),
                                          looks: Dictionary(uniqueKeysWithValues: looks.map { ($0.id, $0) })))
    }

    /// Makes the notebook show these pages in this order. One it shows already stays as it is, one
    /// that is not here goes to the trash beside where it was, and the rest are new, with their
    /// files written before. One step takes it all back.
    func arrange(_ wanted: [Page], in id: UUID, saying message: String) {
        guard let before = notebook(id) else { return }
        let there = before.livePages.map(\.id), kept = Set(there).intersection(wanted.map(\.id))
        let gone = there.filter { !kept.contains($0) }, made = wanted.filter { !kept.contains($0.id) }
        guard !wanted.isEmpty, there != wanted.map(\.id) else { return }
        let date = now()
        mutate(id) { notebook in
            // A page in the trash stays behind the page it was behind.
            var first: [Page] = [], behind: [UUID: [Page]] = [:], last: UUID?
            for var page in notebook.pages {
                if kept.contains(page.id) { last = page.id; continue }
                page.deletedAt = page.deletedAt ?? date
                if let last { behind[last, default: []].append(page) } else { first.append(page) }
            }
            let now = Dictionary(uniqueKeysWithValues: notebook.livePages.map { ($0.id, $0) })
            notebook.pages = first + wanted.flatMap { [now[$0.id] ?? $0] + (behind[$0.id] ?? []) }
            if let page = notebook.lastPage, let at = there.firstIndex(of: page), !kept.contains(page) {
                notebook.lastPage = wanted[min(at, wanted.count - 1)].id
            }
        }
        lastTrashed = .changed(PageChange(notebook: id, message: message, gone: gone,
                                          made: Dictionary(uniqueKeysWithValues: made.map { ($0.id, $0.revision) }), order: there))
    }

    /// Puts a notebook whose folder is already written in the list, behind `other` or at the end.
    func add(_ notebook: Notebook, after other: UUID? = nil) {
        guard self.notebook(notebook.id) == nil else { return }
        notebooks.insert(notebook, at: notebooks.firstIndex { $0.id == other }.map { $0 + 1 } ?? notebooks.endIndex)
        markBoard(notebook)
        persistIndex()
        if notebook.subject != nil { persistSubjects() }
    }

    /// Remembers the pages for a paste, in the order they have in the notebook.
    func copyPages(_ ids: [UUID], in id: UUID) {
        let pages = notebook(id)?.livePages.map(\.id).filter(ids.contains) ?? []
        if !pages.isEmpty { clipboard = PageClipboard(notebook: id, pages: pages) }
    }

    /// Copies the pages and sends them to the trash, from where a paste still takes them.
    func cutPages(_ ids: [UUID], in id: UUID) {
        copyPages(ids, in: id)
        trashPages(ids, in: id)
    }

    /// Puts a copy of the copied pages after `page`, or at the end, with everything on them, and
    /// returns the new ids. As in `duplicatePages`, a page that still waits to be written is not
    /// copied. A page that comes from light paper to a dark notebook, or the other way, takes
    /// the colour of the pages there: the canvas shows the ink of a notebook in one way.
    @discardableResult
    func pastePages(after page: UUID? = nil, in id: UUID) -> [UUID] {
        guard let clipboard, let target = notebook(id), !target.isBoard else { return [] }
        retryFailedSaves()
        let there = notebook(clipboard.notebook)?.pages ?? []
        let beside = target.pages.first { $0.id == page } ?? target.livePages.last
        var copies: [Page] = [], reason: String?
        for wanted in clipboard.pages {
            guard let original = there.first(where: { $0.id == wanted }) else {
                reason = "הדף שהועתק כבר נמחק."
                continue
            }
            guard !unsaved.contains(where: { $0.page == wanted }) else {
                reason = "יש בו כתיבה שעדיין לא נשמרה."
                continue
            }
            var copy = original.copy()
            if let beside, beside.paperColor.isDark != copy.paperColor.isDark {
                copy.paperColor = beside.paperColor
                if !copy.isCover { copy.tint = beside.isCover ? nil : beside.tint }
            }
            do {
                try copyFiles(of: original, in: clipboard.notebook, to: copy.id, in: id)
                copies.append(copy)
            } catch {
                reason = error.localizedDescription
            }
        }
        if let reason { lastError = "דף אחד או יותר לא הודבקו: \(reason)" }
        guard !copies.isEmpty else { return [] }
        mutate(id) { notebook in
            let at = notebook.pages.firstIndex { $0.id == page }.map { $0 + 1 } ?? notebook.end
            notebook.pages.insert(contentsOf: copies, at: at)
        }
        lastTrashed = .changed(PageChange(notebook: id, message: copies.count == 1 ? "הדף הודבק" : "\(copies.count) דפים הודבקו",
                                          made: Dictionary(uniqueKeysWithValues: copies.map { ($0.id, $0.revision) })))
        return copies.map(\.id)
    }

    /// Pages that were dragged here from another place where a notebook is open: this notebook's own
    /// move, and those of another are copied, so that none is ever missing there. What was copied
    /// for a paste stays copied.
    func bringPages(_ pages: [UUID], from other: UUID, after page: UUID, in id: UUID) {
        let live = notebook(id)?.livePages.map(\.id) ?? []
        guard other != id else {
            if let drop = PageLayout.drop(Set(pages), on: page, in: live) { movePages(pages, in: id, toLiveIndex: drop.index) }
            return
        }
        let kept = clipboard
        copyPages(pages, in: other)
        pastePages(after: page, in: id)
        clipboard = kept
    }

    /// The files of a page to a page of another notebook, or of the same one. What the page
    /// shows from elsewhere in its folder (its slide's PDF, its pictures) goes first, so that a
    /// failure leaves a spare file and never a page without them.
    private func copyFiles(of page: Page, in id: UUID, to copy: UUID, in target: UUID) throws {
        let fm = FileManager.default
        func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path(percentEncoded: false)) }
        try fm.createDirectory(at: folder(target), withIntermediateDirectories: true)
        if id != target {
            if let source = page.background?.source { try copySource(source, from: id, to: target) }
            var beside: [(from: URL, to: URL)] = []
            for picture in (storedElements(notebook: id, page: page.id) ?? []).compactMap(\.pictureFile) {
                beside.append((mediaURL(notebook: id, file: picture), mediaURL(notebook: target, file: picture)))
            }
            // Each is named by its content, so a file of that name there is the same file.
            for (from, to) in beside where exists(from) && !exists(to) {
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: from, to: to)
            }
        }
        try files(notebook: id, page: page.id).copy(to: files(notebook: target, page: copy))
    }

    /// The PDF behind a page, for a page of another notebook. Named by its content, so a file of
    /// that name there is the same file.
    private func copySource(_ source: String, from id: UUID, to target: UUID) throws {
        let fm = FileManager.default
        let from = sourceURL(notebook: id, source: source), to = sourceURL(notebook: target, source: source)
        func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path(percentEncoded: false)) }
        guard id != target, exists(from), !exists(to) else { return }
        try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: from, to: to)
    }

    // MARK: A background alone

    /// Remembers what lies behind a page, for `pasteLook`: its paper and the page of a file it
    /// shows, without the ink and the things on it.
    func copyLook(of page: UUID, in id: UUID) {
        guard let page = notebook(id)?.pages.first(where: { $0.id == page }) else { return }
        look = PageLook(notebook: id, page: page)
    }

    /// Puts the copied background behind the live pages in `ids`. What is on them stays, and so
    /// does each page's size: a page of a file is made as small as it has to be. A page of a
    /// dark notebook takes no light background's colour, nor the other way. One step to take back.
    func pasteLook(on ids: [UUID], in id: UUID) {
        guard let look, let before = notebook(id)?.livePages.filter({ ids.contains($0.id) && !$0.isCover && !$0.isDiary }), !before.isEmpty else { return }
        if let source = look.page.background?.source {
            do {
                try copySource(source, from: look.notebook, to: id)
            } catch {
                lastError = "הרקע לא הודבק: \(error.localizedDescription)"
                return
            }
            guard FileManager.default.fileExists(atPath: sourceURL(notebook: id, source: source).path(percentEncoded: false)) else {
                lastError = "הרקע לא הודבק: המחברת שממנה הועתק כבר נמחקה."
                return
            }
        }
        mutate(id) { notebook in
            for i in notebook.pages.indices where before.contains(where: { $0.id == notebook.pages[i].id }) {
                var page = notebook.pages[i], style = PageStyle(of: look.page)
                if style.color.isDark != page.paperColor.isDark { (style.color, style.tint) = (page.paperColor, page.tint) }
                page.background = nil
                page.wear(style)
                page.background = look.page.background.map { $0.fitting(page.size) }
                guard page != notebook.pages[i] else { continue }
                page.revision += 1
                notebook.pages[i] = page
            }
        }
        offerPaperBack(to: before, in: id)
    }

    // MARK: Trash

    /// Marks the pages as deleted. They keep their place in `pages` and their ink. A page
    /// already in the trash keeps its date, so its 30 days do not start again. The empty page
    /// that waits at the end stays where it is.
    func trashPages(_ ids: [UUID], in id: UUID) {
        let date = now()
        var trashed: [UUID] = []
        let waits = notebook(id)?.livePages.filter { $0.waiting == true && !isWritten($0.id, in: id) }.map(\.id) ?? []
        let ids = ids.filter { !waits.contains($0) }
        guard !ids.isEmpty else { return }
        mutate(id) { notebook in
            for i in notebook.pages.indices where ids.contains(notebook.pages[i].id) && notebook.pages[i].deletedAt == nil {
                notebook.pages[i].deletedAt = date
                trashed.append(notebook.pages[i].id)
            }
        }
        if !trashed.isEmpty { lastTrashed = .pages(trashed, in: id) }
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
        lastTrashed = .notebook(id)
    }

    /// Several notebooks in one go, with one way back for all of them.
    func trashNotebooks(_ ids: [UUID]) {
        let live = ids.filter { notebook($0).map { $0.deletedAt == nil } ?? false }
        guard live.count > 1 else {
            if let id = live.first { trashNotebook(id) }
            return
        }
        let date = now()
        for id in live { mutate(id, touch: false) { $0.deletedAt = date } }
        lastTrashed = .notebooks(live)
    }

    /// Takes back what was last done: what went to the trash comes back, each page in its place.
    func undoTrash() {
        if let lastTrashed { takeBack(lastTrashed) }
        lastTrashed = nil
    }

    /// Takes back one thing that was done. Leaves `lastTrashed` as it is.
    func takeBack(_ what: Trashed) {
        switch what {
        case .pages(let ids, let id):
            mutate(id) { notebook in
                for i in notebook.pages.indices where ids.contains(notebook.pages[i].id) { notebook.pages[i].deletedAt = nil }
            }
        case .notebook(let id): restoreNotebook(id)
        case .notebooks(let ids): ids.forEach(restoreNotebook)
        case .changed(let change): takeBack(change)
        case .made(let id, _): mutate(id, touch: false) { $0.deletedAt = now() }
        }
    }

    /// The pages that went come back, and the pages that were made go: for good when nothing
    /// was done on them since, else to the trash with what was written on them.
    private func takeBack(_ change: PageChange) {
        guard let pages = notebook(change.notebook)?.pages else { return }
        // A page that was deleted for good since cannot come back, so what stands for it stays.
        guard change.gone.allSatisfy({ gone in pages.contains { $0.id == gone } }) else { return }
        // Ink the canvas still holds may be on one of them (`inkChanged`).
        let settled = saveState != .saving
        let untouched = pages.filter { page in
            settled && change.made[page.id] == page.revision && !unsaved.contains { $0.page == page.id }
        }.map(\.id)
        let date = now()
        // A page that was written on in its new size keeps it: the old one may be too short.
        let sized = Set(pages.filter { page in
            change.looks[page.id].map { $0.size != page.size } ?? false && isWritten(page.id, in: change.notebook)
        }.map(\.id))
        mutate(change.notebook) { notebook in
            for i in notebook.pages.indices {
                let page = notebook.pages[i]
                if change.gone.contains(page.id) { notebook.pages[i].deletedAt = nil }
                if change.made[page.id] != nil, page.deletedAt == nil { notebook.pages[i].deletedAt = date }
                if let look = change.looks[page.id], !sized.contains(page.id) {
                    notebook.pages[i].putBack(look)
                    notebook.pages[i].revision += 1
                }
            }
            if let last = notebook.lastPage, change.made[last] != nil { notebook.lastPage = change.gone.first }
            if let order = change.order {
                let live = Dictionary(uniqueKeysWithValues: notebook.livePages.map { ($0.id, $0) })
                var next = order.compactMap { live[$0] }.makeIterator()
                // A page that was added since keeps its place.
                notebook.pages = notebook.pages.map { $0.deletedAt == nil && order.contains($0.id) ? next.next() ?? $0 : $0 }
            }
        }
        deleteForever(pages: untouched, in: change.notebook)
    }

    func restoreNotebook(_ id: UUID) {
        mutate(id, touch: false) { $0.deletedAt = nil }
    }

    /// Removes a page that is in the trash: its files, its record, and its slide's PDF if no
    /// other page shows it. Does nothing to a live page.
    func deleteForever(page: UUID, in id: UUID) {
        deleteForever(pages: [page], in: id)
    }

    private func deleteForever(pages ids: [UUID], in id: UUID) {
        var gone: [Page] = []
        for page in notebook(id)?.pages ?? [] where ids.contains(page.id) && page.deletedAt != nil {
            unsaved.removeAll { $0.page == page.id } // deleted for good, with whatever was still to be written
            do {
                try files(notebook: id, page: page.id).remove()
                gone.append(page)
            } catch {
                lastError = "הדף לא נמחק: \(error.localizedDescription)"
            }
        }
        guard !gone.isEmpty else { return }
        let names = Set(gone.map(\.id))
        mutate(id, touch: false) { notebook in
            notebook.pages.removeAll { names.contains($0.id) }
            if let last = notebook.lastPage, names.contains(last) { notebook.lastPage = nil }
        }
        // A picture of the page is the page: it goes too.
        for page in names { Self.removeThumbnails(in: folder(id).appending(path: "thumbs"), page: page, except: nil) }
        // After the record, so a failure here leaves a spare file and never a page without its slide.
        let shown = Set(notebook(id)?.pages.compactMap(\.background?.source) ?? [])
        for source in Set(gone.compactMap(\.background?.source)).subtracting(shown) {
            try? remove(sourceURL(notebook: id, source: source))
        }
        // Its pictures stay: one that was on another page too can come back there with an
        // undo. `removeUnusedPictures` takes them at the next start.
    }

    /// What a notebook's folder holds beside the files of its pages, by name.
    private static let besidePages: Set<String> = ["media", "sources", "thumbs", "import.json", "audio", "history", Board.marker]

    /// Removes the pictures that no page of their notebook names: taken off a page, left by a
    /// page that was deleted for good, or added and never put on a page. Runs when the store
    /// opens and at no other time. While the app runs, a picture that left a page can come
    /// back with an undo or a paste, which the store does not see; at a start there is none.
    ///
    /// A notebook's pictures are touched only when it is known what every page shows. Every
    /// file of elements in its folder is read, of pages in the trash and of pages the index
    /// does not list too. If one cannot be read, or the folder holds a file this build does not
    /// know (one that was set aside, one a later build keeps there: either may name a
    /// picture), every picture of that notebook stays. What is removed is a file directly in
    /// `media`, by the name the folder lists it under: never the folder, never a file elsewhere.
    /// ponytail: reads every elements file of each notebook that has pictures, on the main
    /// actor, at every start; keep the names per notebook in one file if a start gets slow.
    private func removeUnusedPictures() {
        let fm = FileManager.default
        func names(in folder: URL) -> [String] { (try? fm.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? [] }
        each: for notebook in notebooks {
            let pictures = names(in: mediaFolder(notebook.id))
            guard !pictures.isEmpty else { continue }
            var named: Set<String> = []
            for name in names(in: folder(notebook.id)) {
                switch PageFiles.part(named: name)?.part {
                case .elements, .elementsLate:
                    guard let elements = (try? Data(contentsOf: folder(notebook.id).appending(path: name))).flatMap(PageElements.decode)
                    else { continue each }
                    // What a later build put there may name a picture in a way of its own.
                    guard elements.allSatisfy(\.isKnown) else { continue each }
                    named.formUnion(elements.compactMap(\.pictureFile))
                case .ink, .inkLate:
                    break
                case nil:
                    // Ink that was set aside names no picture.
                    guard Self.besidePages.contains(name) || name.contains(".\(PageFiles.Part.ink.rawValue).corrupt-") else { continue each }
                }
            }
            for name in pictures where !named.contains(name) {
                try? fm.removeItem(at: mediaFolder(notebook.id).appending(path: name))
            }
        }
    }

    /// Removes a notebook that is in the trash, with its folder. Does nothing to a live notebook.
    func deleteForever(notebook id: UUID) {
        guard notebook(id)?.deletedAt != nil else { return }
        unsaved.removeAll { $0.notebook == id }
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

    /// The page's ink: what waits to be written if a save failed, else the file. A file that
    /// cannot be read gives an empty page and stays where it is: `save` sets it aside before
    /// anything is written in its place. One that does not open is not touched by `save` either
    /// (`contents`).
    func drawing(notebook: UUID, page: UUID) -> PKDrawing {
        for case .ink(let waiting) in unsaved.reversed().lazy.filter({ $0.page == page }).map(\.content) { return waiting }
        let (part, data) = read(PagePart(page: page, part: .ink), in: notebook)
        if part.part == .inkLate { lastError = "דף אחד לא נפתח כרגע. הוא לא נמחק, והאפליקציה מנסה שוב." }
        guard let data else {
            readable.insert(part) // never written on
            return PKDrawing()
        }
        if let file = Self.ink(in: data) {
            // A file that holds more than it shows is not marked as read: `save` keeps it.
            if file.whole { readable.insert(part) } else { readable.remove(part) }
            return file.drawing
        }
        noteUnread(part)
        if part.part == .ink { lastError = "דף אחד לא נקרא. הקובץ שלו נשאר במקומו." }
        return PKDrawing()
    }

    /// The ink of many pages. Most pages of a long file were never written on: the folder is asked
    /// once which were, and not once for each page.
    func drawings(notebook: UUID, pages: [UUID]) -> [UUID: PKDrawing] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder(notebook).path(percentEncoded: false))).map(Set.init)
        let waiting = Set(unsaved.map(\.page))
        return Dictionary(pages.map { page in
            guard let files, !waiting.contains(page), ![PageFiles.Part.ink, .inkLate].contains(where: { files.contains("\(page.uuidString).\($0.rawValue)") }) else {
                return (page, drawing(notebook: notebook, page: page))
            }
            readable.insert(PagePart(page: page, part: .ink)) // never written on
            return (page, PKDrawing())
        }) { first, _ in first }
    }

    /// What every drawing PencilKit writes begins with.
    private static let drawingHead = Data([0x77, 0x72, 0x64])

    /// The ink in a page file's bytes, or nil when they are not ink this build can read. PencilKit does not
    /// always say so: bytes that are no drawing can come back as an empty drawing, with no error.
    /// An empty drawing is 42 bytes and a single dot 286, and a page whose ink was all removed
    /// is written as 42 bytes again. So a larger file that gives no stroke holds something that
    /// is not shown. `whole` is false for it, and it is never written over. When it begins as a
    /// drawing does it is still read as the empty page it claims to be (an emptied page, or one
    /// read in part); when it does not, it is no drawing at all.
    private static func ink(in data: Data) -> (drawing: PKDrawing, whole: Bool)? {
        guard let drawing = PKDrawing.read(data) else { return nil }
        guard drawing.strokes.isEmpty, data.count > 128 else { return (drawing, true) }
        return data.starts(with: drawingHead) ? (drawing, false) : nil
    }

    /// Takes the page's ink and writes it atomically. False when it is not on disk yet: the
    /// store then keeps it, shows it to whoever asks for the page, and tries again every few
    /// seconds and in `retryFailedSaves`. A notebook's pages are written in the order they were
    /// saved, and a page waits behind one that failed: the canvas saves the page a stroke moved
    /// to before the page it left, so a failure leaves the stroke on disk twice and never nowhere.
    ///
    /// `later`: a save in the middle of writing, where nobody reads the file next. Ink of very
    /// many strokes, as a whole board has on its one page, is then put into bytes off the main
    /// actor, so that the pen does not wait for it. Until it is written it is in the line like
    /// ink that could not be written: shown to whoever asks for the page, and written at once by
    /// the next save that is not `later` and by `retryFailedSaves`.
    @discardableResult
    func save(_ drawing: PKDrawing, notebook: UUID, page: UUID, later: Bool = false) -> Bool {
        let item = Unsaved(notebook: notebook, page: page, content: .ink(drawing))
        guard later, drawing.strokes.count > Self.many else { return take(item, later: later) }
        let changes = inkChanges
        encoding[item.id] = Task { [weak self] in
            let data = await Self.bytes(of: drawing)
            guard let self, !Task.isCancelled, encoding.removeValue(forKey: item.id) != nil,
                  let i = unsaved.firstIndex(where: { $0.id == item.id }) else { return }
            unsaved[i].made = data
            writeUnsaved()
            // What was written since is on the canvas and not in what was saved now.
            if inkChanges != changes { inkChanged() }
        }
        return take(item, later: true)
    }

    /// The most strokes that are put into bytes between two frames.
    private static let many = 600

    @concurrent private nonisolated static func bytes(of drawing: PKDrawing) async -> Data { drawing.dataRepresentation() }

    /// Puts something at the end of the line and writes what can be written. False when it
    /// still waits. Where the save is not `later`, the index is written with it.
    private func take(_ item: Unsaved, later: Bool) -> Bool {
        // A file saved again takes the place of its older save: nothing of it was to be written
        // in between. Only while no other page of the notebook was saved after it, in the same
        // kind of file. The order of those is what keeps a stroke on disk as it moves from page
        // to page (see `save`), and the older save may be what a later one counts on. The other
        // kind of file (ink for text, text for ink) and other notebooks share nothing with it.
        if let last = unsaved.lastIndex(where: { $0.notebook == item.notebook && $0.part == item.part }),
           unsaved[last].page == item.page {
            encoding.removeValue(forKey: unsaved[last].id)?.cancel()
            unsaved.remove(at: last)
        }
        unsaved.append(item)
        writeUnsaved()
        if !later { persistOldIndex() }
        return !unsaved.contains { $0.page == item.page && $0.part == item.part }
    }

    /// Writes what waits, oldest first. After a failure the rest of that notebook's ink stays
    /// waiting behind it; other notebooks go on.
    private func writeUnsaved() {
        if indexWaits { persistIndex() }
        var stuck: Set<UUID> = [], waiting: [Unsaved] = [], wrote = false
        for item in unsaved {
            // One whose bytes are being made holds back what was saved after it, as a failure does.
            if !stuck.contains(item.notebook), encoding[item.id] == nil, write(item) {
                wrote = true
            } else {
                stuck.insert(item.notebook)
                waiting.append(item)
            }
        }
        unsaved = waiting
        if unsaved.isEmpty, !indexWaits, wrote { saveState = .saved(lastSaved) }
        if unsaved.isEmpty, !indexWaits, unopened.isEmpty, unopenedLists.isEmpty {
            retry?.cancel()
            retry = nil
        } else {
            keepTrying()
        }
    }

    private func keepTrying() {
        guard retry == nil else { return }
        retry = Task { [weak self, retryEvery] in
            while (try? await Task.sleep(for: retryEvery)) != nil, let self {
                self.openAgain()
                self.writeUnsaved()
            }
        }
    }

    // MARK: A page file that does not open

    /// The file that holds that part of a page now, and what is in it: nil when there is none. It is the
    /// page's own file, or the one beside it while its own is there and does not open. Throws when the
    /// one beside it does not open either.
    private func contents(_ part: PagePart, in notebook: UUID) throws -> (file: PagePart, data: Data?) {
        let files = files(notebook: notebook, page: part.page)
        if unopened[part] == nil, FileManager.default.fileExists(atPath: files.url(part.part.late).path(percentEncoded: false)) { join(part, in: notebook) }
        if unopened[part] == nil {
            do { return (part, try Data.opened(at: files.url(part.part))) } catch { didNotOpen(part, in: notebook) }
        }
        return (part.late, try Data.opened(at: files.url(part.part.late)))
    }

    /// `contents` for a reader: bytes that no part of a page is, for a file that does not open.
    private func read(_ part: PagePart, in notebook: UUID) -> (file: PagePart, data: Data?) {
        let read = (try? contents(part, in: notebook)) ?? (part.late, Data())
        if read.file != part { noteUnread(part) }
        return read
    }

    private func noteUnread(_ part: PagePart) {
        if readable.remove(part) != nil || unreadSeen.insert(part).inserted { Troubles.shared.note(.pageUnreadable) }
    }

    private func didNotOpen(_ part: PagePart, in notebook: UUID) {
        unopened[part] = notebook
        keepTrying()
    }

    /// Asks for a list that did not open every few seconds, until it says that it did.
    func tryAgain(_ open: @escaping () -> Bool) {
        unopenedLists.append(open)
        keepTrying()
    }

    /// Asks again for the files that did not open. Not for one that something waits to be written beside.
    private func openAgain() {
        let lists = unopenedLists
        unopenedLists = []
        unopenedLists += lists.filter { !$0() }
        for (part, notebook) in unopened where !unsaved.contains(where: { $0.page == part.page && $0.part == part.part }) {
            join(part, in: notebook)
        }
    }

    /// What was written while a file did not open, and the app was closed before it did.
    private func openLate() {
        for notebook in notebooks {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder(notebook.id).path(percentEncoded: false))) ?? []
            for case let (page, late)? in names.map(PageFiles.part(named:)) {
                for part in [PageFiles.Part.ink, .elements] where part.late == late { join(PagePart(page: page, part: part), in: notebook.id) }
            }
        }
    }

    /// Brings a page's file and the one beside it together, when both open: what was written meanwhile
    /// is put over what was there. Else nothing is touched, and it is tried again. Cut off in the
    /// middle it is done over, and puts nothing on the page twice.
    private func join(_ part: PagePart, in notebook: UUID) {
        let fm = FileManager.default, files = files(notebook: notebook, page: part.page)
        let url = files.url(part.part), late = files.url(part.part.late)
        let was = unopened[part] != nil, new: Data?
        do {
            let old = try Data.opened(at: url)
            new = try Data.opened(at: late)
            if let new {
                if !Self.reads(new, as: part.part) {
                    try setAside(late)
                } else if let old, Self.reads(old, as: part.part) {
                    try InkSum.write(Self.both(old, new, as: part.part), to: url)
                    try? fm.removeItem(at: late)
                } else {
                    if old != nil { try setAside(url) }
                    try fm.moveItem(at: late, to: url)
                }
            }
        } catch {
            return didNotOpen(part, in: notebook)
        }
        unopened[part] = nil
        unreadSeen.remove(part)
        readable.remove(part.late)
        guard was || new != nil else { return }
        mutate(notebook, touch: false, soon: true) { notebook in
            guard let i = notebook.pages.firstIndex(where: { $0.id == part.page }) else { return }
            notebook.pages[i].revision += 1
            if part.part == .elements { notebook.pages[i].elementsRevision = (notebook.pages[i].elementsRevision ?? 0) + 1 }
        }
        guard was, let now = try? Data.opened(at: url) else { return }
        switch part.part {
        case .ink, .inkLate:
            if let ink = Self.ink(in: now) { inkOpened?(notebook, part.page, ink.drawing) }
        case .elements, .elementsLate:
            if let now = PageElements.decode(now) { elementsOpened?(notebook, part.page, new.flatMap(PageElements.decode) ?? [], now) }
        }
    }

    /// `new` put over `old`, as the bytes of one file. Both are known to read.
    private static func both(_ old: Data, _ new: Data, as part: PageFiles.Part) throws -> Data {
        switch part {
        case .ink, .inkLate: InkLedger.both(ink(in: old)?.drawing ?? PKDrawing(), ink(in: new)?.drawing ?? PKDrawing()).dataRepresentation()
        case .elements, .elementsLate: try PageElements.encode(TextStream.over(PageElements.decode(old) ?? [], PageElements.decode(new) ?? []))
        }
    }

    private func setAside(_ url: URL) throws {
        try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("corrupt-\(Int(now().timeIntervalSince1970))"))
    }

    /// One file of a page to disk. A file there that this build cannot read, or that holds more
    /// than it shows, is first moved aside; if it cannot be moved, nothing is written. One that does
    /// not open is left as it is, and the file beside it is written.
    private func write(_ item: Unsaved) -> Bool {
        // A page the app put at the end is in the index before anything of it is on disk. A long index
        // comes a moment after: until then the page is found by its file (`recoverUnlistedPages`).
        if notebook(item.notebook)?.pages.first(where: { $0.id == item.page })?.isWaiting == true {
            mutate(item.notebook, soon: isLong) { Self.keep(item.page, in: &$0) }
        }
        let files = files(notebook: item.notebook, page: item.page), part = PagePart(page: item.page, part: item.part)
        var file = unopened[part] == nil ? part : part.late
        do {
            try FileManager.default.createDirectory(at: files.folder, withIntermediateDirectories: true)
            var data = try item.data()
            if !readable.contains(file) {
                let there: Data?
                (file, there) = try contents(part, in: item.notebook)
                if let there {
                    if !Self.reads(there, as: item.part) {
                        try setAside(files.url(file.part))
                    } else if file != part {
                        data = try Self.both(there, data, as: item.part) // nobody was shown what is there
                    }
                }
            }
            try InkSum.write(data, to: files.url(file.part))
        } catch {
            // Said once, with the system's reason, when it starts; after that the top bar keeps saying it.
            if case .failed = saveState {} else {
                lastError = "הדף לא נשמר: \(error.localizedDescription)"
                Troubles.shared.note(.saveFailed, error)
            }
            saveState = .failed(Self.isOutOfSpace(error) ? Self.noSpace : "השמירה לא הצליחה.")
            return false
        }
        readable.insert(file)
        lastSaved = now()
        // The first ink on a page, and its first text, are what says that there is any: at once, or off
        // the main actor where the index is long and the pencil would wait for it.
        let before = notebook(item.notebook)?.pages.first { $0.id == item.page }
        let again = item.part == .ink ? before?.revision != 0 : before?.elementsRevision != nil
        if !again, firstWaits != nil { firstWaits = true }
        mutate(item.notebook, soon: again || firstWaits != nil || isLong) { notebook in
            guard let i = notebook.pages.firstIndex(where: { $0.id == item.page }) else { return }
            notebook.pages[i].revision += 1
            notebook.pages[i].waiting = nil // something is on it: a page like any other
            if item.part == .elements { notebook.pages[i].elementsRevision = (notebook.pages[i].elementsRevision ?? 0) + 1 }
        }
        return true
    }

    /// Whether the bytes are, whole, what this build reads as that part of a page.
    private static func reads(_ data: Data, as part: PageFiles.Part) -> Bool {
        switch part {
        case .ink, .inkLate: ink(in: data)?.whole == true
        case .elements, .elementsLate: PageElements.decode(data) != nil
        }
    }

    // MARK: Text and pictures

    /// The page's text and pictures: what waits to be written if a save failed, else the file.
    /// No file is no elements. A file that cannot be read gives none and stays where it is:
    /// `save` sets it aside before anything is written in its place.
    func elements(notebook: UUID, page: UUID) -> [PageElement] {
        let stored = storedElements(notebook: notebook, page: page)
        if unopened[PagePart(page: page, part: .elements)] != nil {
            lastError = "הטקסט והתמונות של דף אחד לא נפתחו כרגע. הם לא נמחקו, והאפליקציה מנסה שוב."
        } else if stored == nil {
            lastError = "הטקסט והתמונות של דף אחד לא נקראו. הקובץ שלהם נשאר במקומו."
        }
        return stored ?? []
    }

    /// Nil when the page's elements file is there and cannot be read. While it does not open, what was
    /// put on the page since.
    private func storedElements(notebook: UUID, page: UUID) -> [PageElement]? {
        for case .elements(let waiting) in unsaved.reversed().lazy.filter({ $0.page == page }).map(\.content) { return waiting }
        let (part, data) = read(PagePart(page: page, part: .elements), in: notebook)
        guard let data else {
            readable.insert(part) // never had any
            return []
        }
        if let elements = PageElements.decode(data) {
            readable.insert(part)
            return elements
        }
        noteUnread(part)
        return nil
    }

    /// Takes the page's text and pictures, all of them, and writes them atomically. False
    /// when they are not on disk yet: they then wait in the same line as ink, are shown to
    /// whoever asks for the page, and are tried again with it. A save that is written gives
    /// the page a new `revision` and a new `elementsRevision`.
    ///
    /// A list that can never be written (`PageElements.canBeStored`) is refused: it is not
    /// kept, the page stays as it was, and the save state says so. Waiting, it would never
    /// leave the line, and all that the notebook saves after it would wait behind it.
    ///
    /// `later`: a save in the middle of the work, as of ink. Here only the index may wait.
    @discardableResult
    func save(_ elements: [PageElement], notebook: UUID, page: UUID, later: Bool = false) -> Bool {
        guard PageElements.canBeStored(elements) else {
            lastError = Self.notKept
            saveState = .failed(Self.notKept)
            return false
        }
        // Ink that the canvas still holds is not on disk because this was written.
        let inkOnItsWay = saveState == .saving
        if let tie = tieNewElements?(notebook) {
            let was = Set(self.elements(notebook: notebook, page: page).map(\.id))
            tie(elements.map(\.id).filter { !was.contains($0) })
        }
        let written = take(Unsaved(notebook: notebook, page: page, content: .elements(elements)), later: later)
        if inkOnItsWay, case .saved = saveState { saveState = .saving }
        if !written, let n = notebooks.firstIndex(where: { $0.id == notebook }),
           let i = notebooks[n].pages.firstIndex(where: { $0.id == page }) {
            // What the page shows changed though the file did not: a picture of its background
            // is old. In memory only; the index gets the number with the write.
            notebooks[n].pages[i].elementsRevision = (notebooks[n].pages[i].elementsRevision ?? 0) + 1
        }
        return written
    }

    /// Keeps a picture among the notebook's `media` and returns its name there, for a
    /// `PictureBody`. The same picture added twice is kept once. Reads and, when it is large,
    /// shrinks the picture here; for a large one make the `PictureFile` off the main actor
    /// and hand it to `addPicture(_:notebook:)` below.
    func addPicture(_ data: Data, notebook: UUID) throws -> String {
        try addPicture(PictureFile(data), notebook: notebook)
    }

    /// Throws when the file cannot be written: the picture is then not added, and the save
    /// state says so, in words of its own (nothing is tried again), until the next save that
    /// goes through.
    func addPicture(_ picture: PictureFile, notebook: UUID) throws -> String {
        guard self.notebook(notebook) != nil else { throw CocoaError(.fileNoSuchFile) }
        let url = mediaURL(notebook: notebook, file: picture.name)
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path(percentEncoded: false)) { return picture.name }
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try picture.data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            lastError = "התמונה לא נוספה: \(error.localizedDescription)"
            saveState = .failed(Self.pictureNotAdded(error))
            throw error
        }
        return picture.name
    }

    /// The canvas holds ink that is not on disk yet. A failure stays shown until a save goes through.
    func inkChanged() {
        inkChanges += 1
        if case .saved = saveState { saveState = .saving }
    }

    /// The canvas has nothing left to hand over. When nothing was written (a stroke drawn and
    /// undone), the time shown is still that of the last write. While something waits to be
    /// written, in this notebook or another, the failure stays shown.
    func inkSettled() {
        if unsaved.isEmpty, !indexWaits, saveState != .saved(lastSaved) { saveState = .saved(lastSaved) }
    }

    /// Tries now, instead of in a few seconds, to write the ink that did not reach disk.
    /// Ink whose bytes are being made elsewhere is written here and now, too, and so is an index
    /// that waits for its second to pass.
    func retryFailedSaves() {
        for task in encoding.values { task.cancel() }
        encoding = [:]
        writeUnsaved()
        openAgain()
        persistOldIndex()
    }

    /// True while ink of this notebook waits to be written.
    func hasUnsaved(in notebook: UUID) -> Bool {
        unsaved.contains { $0.notebook == notebook }
    }

    /// The reason shown when a picture's file could not be written: that it was not added,
    /// and after it, when room is what was missing, the words a screen knows that by.
    static func pictureNotAdded(_ error: Error) -> String {
        isOutOfSpace(error) ? "\(pictureNotAdded) \(noSpace)" : pictureNotAdded
    }

    static func isOutOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        return error.code == NSFileWriteOutOfSpaceError && error.domain == NSCocoaErrorDomain
            || [error, underlying].contains { $0?.domain == NSPOSIXErrorDomain && $0?.code == Int(ENOSPC) }
    }

    /// Every change to a notebook's record goes through here: the record in memory, then the
    /// index on disk. `touch` marks it as changed now, which is what the library sorts by.
    /// `soon`: the index may follow within a second (`persistIndexSoon`).
    private func mutate(_ id: UUID, touch: Bool = true, soon: Bool = false, _ change: (inout Notebook) -> Void) {
        guard let i = notebooks.firstIndex(where: { $0.id == id }) else { return }
        var notebook = notebooks[i]
        change(&notebook)
        if touch { notebook.modified = now() }
        let moved = notebook.subject != notebooks[i].subject
        notebooks[i] = notebook
        if soon { persistIndexSoon() } else { persistIndex() }
        if moved { persistSubjects() }
    }

    func folder(_ notebook: UUID) -> URL {
        directory.appending(path: notebook.uuidString, directoryHint: .isDirectory)
    }

    /// The files of a page. Read and write them through the store (`drawing`, `save`); the
    /// paths themselves are for a reader off the main actor (thumbnails).
    func files(notebook: UUID, page: UUID) -> PageFiles {
        PageFiles(folder: folder(notebook), page: page)
    }

    /// The file of a page's ink.
    func pageURL(notebook: UUID, page: UUID) -> URL {
        files(notebook: notebook, page: page).url(.ink)
    }

    /// Where the notebook's recordings are (`RecordingShelf`).
    func audioFolder(_ notebook: UUID) -> URL {
        folder(notebook).appending(path: "audio", directoryHint: .isDirectory)
    }

    /// Where the notebook's pictures are kept.
    func mediaFolder(_ notebook: UUID) -> URL {
        folder(notebook).appending(path: "media", directoryHint: .isDirectory)
    }

    /// A picture's file by its name in a `PictureBody`. Only ever a file in `media`: a name
    /// that points elsewhere is taken by its last part.
    func mediaURL(notebook: UUID, file: String) -> URL {
        mediaFolder(notebook).appending(path: URL(fileURLWithPath: file).lastPathComponent)
    }

    /// The PDF a slide page shows: `<sha256>.pdf` in the notebook's `sources`.
    func sourceURL(notebook: UUID, source: String) -> URL {
        folder(notebook).appending(path: "sources").appending(path: URL(fileURLWithPath: source).lastPathComponent)
    }

    /// Where the small picture of a page as it is now is kept: `<page>-<revision>e<elementsRevision>.png`.
    /// Build 0.2 kept its own under `<page>-<revision>.png`, drawn without the page's text and
    /// pictures, which it does not know. This name is never that one, so after a return from
    /// that build its picture is not taken for the page's.
    func thumbnailURL(notebook: UUID, page: Page) -> URL {
        folder(notebook).appending(path: "thumbs")
            .appending(path: "\(page.id.uuidString)-\(page.revision)e\(page.elementsRevision ?? 0).png")
    }

    /// Deletes the small pictures of a page, all but the file named `except`.
    nonisolated static func removeThumbnails(in folder: URL, page: UUID, except: String?) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        where name.hasPrefix("\(page.uuidString)-") && name != except {
            try? fm.removeItem(at: folder.appending(path: name))
        }
    }

    private func remove(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { try FileManager.default.removeItem(at: url) }
    }

    /// Writes the index, whole and atomically. When it cannot be written that is said once, the
    /// save state goes on saying it, and it is tried again until it is (`writeUnsaved`). What is
    /// on the pages is written meanwhile: a page the index does not name yet is found by its file.
    /// `made`: its bytes, when they were made before.
    private func persistIndex(_ made: Data? = nil) {
        indexOnDisk = indexChanges // or `indexWaits` says that it is not, and sees to it
        do {
            if indexUnopened {
                try setIndexAside()
                indexUnopened = false
            }
            let data = try made ?? Self.encoder.encode(index)
            try data.write(to: indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            keepEarlier(data)
            guard indexWaits else { return }
            indexWaits = false
            if unsaved.isEmpty { saveState = .saved(lastSaved) }
        } catch {
            if !indexWaits {
                lastError = "רשימת המחברות לא נשמרה: \(error.localizedDescription)"
                Troubles.shared.note(.indexNotSaved, error)
            }
            indexWaits = true
            saveState = .failed(Self.isOutOfSpace(error) ? Self.noSpace : "השמירה לא הצליחה.")
            keepTrying()
        }
    }

    /// Keeps what was just written as the earlier index too, once an hour. Not in a run that does not
    /// know of all the notebooks: the earlier one still does.
    private func keepEarlier(_ data: Data) {
        guard knowsAll, earlierWritten.map({ abs(now().timeIntervalSince($0)) >= Self.earlierLasts }) ?? true else { return }
        guard (try? data.write(to: earlierURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return }
        earlierWritten = now()
    }

    /// Without the subjects, which have their own file; with them, as they were read from the
    /// index, for as long as that file does not hold them.
    private var index: Index {
        subjectsInIndex
            ? Index(notebooks: notebooks, subjects: subjects.isEmpty ? nil : subjects)
            : Index(notebooks: notebooks.map { var notebook = $0; notebook.subject = nil; return notebook })
    }

    @concurrent private nonisolated static func bytes(of index: Index) async -> Data? { try? encoder.encode(index) }

    /// For what the pen, the keys and the scroll change all the time: that a page was written on
    /// again, and where the student is. The index holds every page of every notebook, so it is
    /// written now and then once a second at the most, and a long one is put into bytes off the
    /// main actor. Whatever else writes the index, and `retryFailedSaves`, takes this with it.
    /// The app stopped within that second: the files of the pages are all there, and the index
    /// has the numbers that these had before.
    private func persistIndexSoon() {
        indexChanges += 1
        guard indexSoon == nil else { return }
        let isLong = isLong
        if !isLong { persistIndex() }
        indexSoon = Task { [weak self] in
            if isLong { await self?.persistIndexAside() }
            try? await Task.sleep(for: .seconds(1))
            guard let self else { return }
            indexSoon = nil
            if indexOnDisk != indexChanges { persistIndexSoon() }
        }
    }

    /// The most pages, of all the notebooks, whose index is put into bytes between two frames.
    private static let manyPages = 300
    private var isLong: Bool { notebooks.reduce(0) { $0 + $1.pages.count } > Self.manyPages }

    private func persistIndexAside() async {
        let changes = indexChanges
        // Bytes that cannot be made are tried again where that is said.
        let made = await Self.bytes(of: index)
        guard indexOnDisk < changes else { return } // a newer one was written meanwhile
        persistIndex(made)
        if made != nil { indexOnDisk = changes }
    }

    /// `saves` may put the first thing on many pages, as a long text does: the index is written
    /// for all of them once, at the end.
    func together(_ saves: () -> Void) {
        firstWaits = false
        saves()
        if firstWaits == true { persistOldIndex() }
        firstWaits = nil
    }

    private func persistOldIndex() {
        if indexOnDisk != indexChanges { persistIndex() }
    }

    /// What `subjects.json` holds, or nil when there is none or it cannot be read: damaged, or
    /// written by a later build in another version. One that cannot be read stays where it is,
    /// and `persistSubjects` sets it aside before anything is written in its place.
    private func readSubjects() -> SubjectsFile? {
        guard FileManager.default.fileExists(atPath: subjectsURL.path(percentEncoded: false)) else { return nil }
        if let file = (try? Data(contentsOf: subjectsURL)).flatMap(Self.subjectsFile) { return file }
        lastError = "הנושאים לא נקראו. הקובץ שלהם נשאר במקומו, והמחברות לא נפגעו."
        Troubles.shared.note(.subjectsUnreadable)
        return nil
    }

    private static func subjectsFile(_ data: Data) -> SubjectsFile? {
        (try? decoder.decode(SubjectsFile.self, from: data)).flatMap { $0.version == SubjectsFile.current ? $0 : nil }
    }

    /// Writes the subjects and each notebook's subject to their file, whole and atomically.
    /// A file there that this build cannot read is first moved aside; if it cannot be moved,
    /// nothing is written. Where this run does not know of all the notebooks, what the file says
    /// of the others stays in it.
    private func persistSubjects() {
        let fm = FileManager.default
        var written = true
        do {
            let there = (try? Data(contentsOf: subjectsURL)).flatMap(Self.subjectsFile)
            if fm.fileExists(atPath: subjectsURL.path(percentEncoded: false)), there == nil {
                try fm.moveItem(at: subjectsURL, to: subjectsURL.appendingPathExtension("corrupt-\(Int(now().timeIntervalSince1970))"))
            }
            let of = Dictionary(notebooks.compactMap { notebook in notebook.subject.map { (notebook.id.uuidString, $0) } }) { first, _ in first }
                .merging(knowsAll ? [:] : there?.of ?? [:]) { here, _ in here }
            try Self.encoder.encode(SubjectsFile(subjects: subjects, of: of))
                .write(to: subjectsURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            lastError = "הנושאים לא נשמרו: \(error.localizedDescription)"
            Troubles.shared.note(.saveFailed, error)
            written = false
        }
        // Subjects that came from the index: once in the file they leave the index, and until
        // then the index goes on holding them as they are now.
        if subjectsInIndex {
            subjectsInIndex = !written
            persistIndex()
        }
    }

    private nonisolated static let encoder: JSONEncoder = {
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

/// A file of a page on its way to disk.
private struct Unsaved {
    enum Content {
        case ink(PKDrawing), elements([PageElement])
    }

    let id = UUID()
    let notebook: UUID
    let page: UUID
    let content: Content
    /// Its bytes, when they were made before the write.
    var made: Data?

    var part: PageFiles.Part {
        switch content {
        case .ink: .ink
        case .elements: .elements
        }
    }

    func data() throws -> Data {
        if let made { return made }
        return switch content {
        case .ink(let drawing): drawing.dataRepresentation()
        case .elements(let elements): try PageElements.encode(elements)
        }
    }
}

/// One file of one page.
private struct PagePart: Hashable {
    let page: UUID
    let part: PageFiles.Part

    var late: PagePart { PagePart(page: page, part: part.late) }
}

/// The index file. A bare array instead of this wrapper is build 0.1's index.
private nonisolated struct Index: Codable {
    static let current = 2
    var schemaVersion = Index.current
    var notebooks: [Notebook]
    /// Only in an index of a build that kept the subjects here, and until they are moved to
    /// their file (`NotebookStore.persistSubjects`).
    var subjects: [Subject]?
}

/// The file of the subjects: `{"version": 1, "subjects": [...], "of": {...}}`.
private struct SubjectsFile: Codable {
    static let current = 1
    var version = SubjectsFile.current
    /// In the order the student set.
    var subjects: [Subject]
    /// The subject of each notebook that has one, by the notebook's id.
    var of: [String: UUID]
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
