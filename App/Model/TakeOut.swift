import Foundation

/// Where each notebook goes when everything is taken out of the app as files:
///
///     <subject>/<subject inside it>/<notebook>.pdf
///                                   <notebook>.sedernotebook   the notebook itself, to go on writing in
///                                   <notebook>.m4a             its recording
///                                   <notebook> - <title>.m4a   each of them, when there are several
///
/// A notebook that is in no subject lies in the folder itself. Two of one name in one place are told
/// apart by a number, also when only the case of a letter is different: many disks take those for one.
nonisolated struct TakeOutPlan: Sendable {
    struct Item: Equatable, Sendable {
        let notebook: UUID
        /// The folders it is in, the outermost first.
        let folders: [String]
        /// The name of its file, without the ending.
        let name: String
    }

    private(set) var items: [Item] = []
    /// How many subjects get a folder: those with a notebook in them, at any depth.
    private(set) var subjects = 0
    /// The names that are given in each folder, in small letters.
    private var taken: [[String]: Set<String>] = [:]

    /// `chain`: the subject and before it those it is inside of, the outermost first.
    init(_ notebooks: [Notebook], chain: (UUID?) -> [Subject]) {
        var places: [UUID: [String]] = [:]
        // The one that was here first keeps the plain name.
        for notebook in notebooks.sorted(by: { $0.created < $1.created }) {
            var place: [String] = []
            for subject in chain(notebook.subject) {
                if places[subject.id] == nil { places[subject.id] = place + [free(Self.name(subject.name, else: "נושא"), in: place)] }
                place = places[subject.id] ?? place
            }
            items.append(Item(notebook: notebook.id, folders: place,
                              name: free(Self.name(notebook.title, else: "מחברת"), endings: [".pdf", ".\(NotebookFile.ending)", ".m4a"], in: place)))
        }
        subjects = places.count
    }

    /// The names of the files of a notebook's recordings, without the ending, so that they lie beside its PDF.
    mutating func names(of recordings: [String], of item: Item) -> [String] {
        recordings.count == 1 ? [item.name] : recordings.map {
            free("\(item.name) - \(Self.name($0, else: "הקלטה", upTo: 70))", endings: [".m4a"], in: item.folders)
        }
    }

    private mutating func free(_ name: String, endings: [String] = [""], in place: [String]) -> String {
        var next = name, number = 2
        while endings.contains(where: { taken[place, default: []].contains((next + $0).lowercased()) }) {
            next = "\(name) \(number)"
            number += 1
        }
        for ending in endings { taken[place, default: []].insert((next + ending).lowercased()) }
        return next
    }

    /// A title as the name of a file on an iPad, a Mac and a PC. A file's name has 255 bytes and a letter
    /// in Hebrew takes two: `most` leaves room for a number, a recording's title and the ending.
    static func name(_ title: String, else spare: String, upTo most: Int = 160) -> String {
        func parts(_ text: String, _ marks: CharacterSet) -> [String] { text.components(separatedBy: marks) }
        let edges = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "."))
        var name = parts(parts(String(title.prefix(most)), .newlines).joined(separator: " "), CharacterSet(charactersIn: "/\\|")).joined(separator: "-")
        name = parts(name, CharacterSet(charactersIn: ":?*\"<>").union(.controlCharacters)).joined().trimmingCharacters(in: edges)
        while name.utf8.count > most { name.removeLast() }
        name = name.trimmingCharacters(in: edges)
        return name.isEmpty ? spare : name
    }
}

/// Everything the student has, as files for any other app, in a new folder inside one they picked. One
/// notebook at a time is made, put in its place whole and cleared from the iPad, so a full disk, a folder
/// that went or a stop in the middle leave only whole files there. A notebook comes back from its own file,
/// one at a time and in no subject: all of them as they were is what the copies are for (`CopyDesk`).
@Observable
final class TakeOut {
    nonisolated struct Progress: Equatable, Sendable {
        /// Notebooks that are there, and all that are to be.
        var saved = 0
        var of: Int
        /// The same in pages, the one that is being made included.
        var pages = 0
        var ofPages: Int
        var stopping = false

        var share: Double { min(1, Double(pages) / Double(max(ofPages, 1))) }
    }

    nonisolated enum End: String, Codable, Sendable {
        case whole, stopped, noRoomHere, noRoomThere, noFolder, refused
        /// The app was closed in the middle.
        case cut
    }

    /// What came of it.
    nonisolated struct Outcome: Codable, Equatable, Sendable {
        var end: End
        /// The name of the folder that was made. Nil when nothing is in it, and it is gone.
        var folder: String?
        /// Notebooks that are there, of those that were to be.
        var saved = 0
        var of: Int
        /// How many stayed because they are locked.
        var locked = 0
        /// What did not go out, or not whole, a line for each.
        var notes: [String] = []
    }

    /// A PDF that was made in a folder of its own, and the pages that something is missing on.
    nonisolated struct Made: Sendable {
        let file: URL
        var unread: [Int] = []
    }

    /// Why nothing more can be put there.
    private nonisolated struct Halt: Error { let end: End }

    private(set) var progress: Progress?
    private(set) var outcome: Outcome?

    /// A notebook's PDF, and nil when no page of it has anything; it tells how many pages are drawn.
    @ObservationIgnored var pdf: (Notebook, @escaping @Sendable (Int) -> Void) async throws -> Made? = { _, _ in nil }
    /// A notebook as a file this app opens to write in, with its recordings, in a folder of its own.
    @ObservationIgnored var notebookFile: (Notebook) async throws -> URL? = { _ in nil }
    /// Writes a recording to a file, from the files of its sounds. False when a part of it did not read
    /// and is silent there; it throws when none of it reads.
    @ObservationIgnored var sound: ([RecordingBook.Clip], [UUID: URL], URL) async throws -> Bool = { _, _, _ in throw CocoaError(.fileReadCorruptFile) }

    /// Puts a file that was made at its path in the folder.
    @ObservationIgnored var add: (URL, [String], URL) async throws -> Void
    /// Gives the store what an open notebook has not saved yet. Called before each notebook is made.
    @ObservationIgnored var settle: () -> Void = {}

    @ObservationIgnored private let store: NotebookStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let copier = Copier.shared
    @ObservationIgnored private var run: Task<Void, Never>?
    private static let key = "take.out"

    init(store: NotebookStore, defaults: UserDefaults) {
        (self.store, self.defaults) = (store, defaults)
        add = { try await Copier.shared.add($0, at: $1, in: $2) }
        // Written down after each notebook, and taken away at the end: there is one only when the app was closed on it.
        outcome = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Outcome.self, from: $0) }
    }

    /// "המחברות שלי 30.12.2026"
    static func folderName(_ date: Date = .now) -> String {
        let day = Calendar(identifier: .gregorian).dateComponents([.day, .month, .year], from: date)
        return "המחברות שלי \(day.day ?? 1).\(day.month ?? 1).\(day.year ?? 2000)"
    }

    /// Begins, and goes on also when the screen it was asked for on is closed. `locked`: how many stay here.
    /// `editable`: each goes also as a file to write in.
    func start(_ notebooks: [Notebook], locked: Int = 0, editable: Bool = true, to picked: URL) {
        guard progress == nil else { return }
        outcome = nil
        progress = Progress(of: notebooks.count, ofPages: notebooks.reduce(0) { $0 + $1.pageCount })
        run = Task { await take(notebooks, locked: locked, editable: editable, to: picked) }
    }

    func stop() {
        progress?.stopping = true
        run?.cancel()
    }

    /// Returns when nothing runs any more.
    func finish() async { await run?.value }

    /// What came of the last time was read.
    func forget() {
        guard progress == nil else { return }
        outcome = nil
        defaults.removeObject(forKey: Self.key)
    }

    private func take(_ notebooks: [Notebook], locked: Int, editable: Bool, to picked: URL) async {
        let inside = picked.startAccessingSecurityScopedResource()
        defer { if inside { picked.stopAccessingSecurityScopedResource() } }
        store.retryFailedSaves()
        var plan = TakeOutPlan(notebooks, chain: store.chain(to:))
        var result = Outcome(end: .whole, of: notebooks.count, locked: locked), folder: URL?, empty: [String] = []
        do {
            let root = try await put { try await self.copier.newFolder(Self.folderName(), in: picked) }
            (folder, result.folder) = (root, root.lastPathComponent)
            for item in plan.items {
                try Task.checkCancellation()
                write(down: result)
                // Pages that still come into it are waited for. A stop ends the wait too.
                while case .running = store.imports[item.notebook]?.state { try await Task.sleep(for: .milliseconds(200)) }
                settle()
                // One that was thrown away since it began is not wanted there.
                guard let notebook = store.notebook(item.notebook), notebook.deletedAt == nil else {
                    result.of -= 1
                    progress?.of -= 1
                    continue
                }
                // Its import was cut or failed in the middle: what it needs to go on is still there.
                let isPartial = PDFImportJob.Marker(at: store.importMarker(notebook.id)) != nil
                let before = progress?.pages ?? 0
                var isDrawn = false, isEmpty = false
                do {
                    if let made = try await pdf(notebook, { page in Task { @MainActor in self.drew(before + page) } }) {
                        defer { try? FileManager.default.removeItem(at: made.file.deletingLastPathComponent()) }
                        try await put { try await self.add(made.file, item.folders + ["\(item.name).pdf"], root) }
                        isDrawn = true
                        if !made.unread.isEmpty { result.notes.append(Self.unread(made.unread, in: notebook.title)) }
                    } else {
                        isEmpty = true
                        empty.append(notebook.title)
                    }
                } catch where isOfOneFile(error) {
                    // One that cannot be made does not keep the others here.
                    Troubles.shared.note(.backupFailed, error)
                }
                // Also when no PDF of it can be made: then this is all that goes out of it.
                let isWhole = editable && !isEmpty ? try await takeWhole(notebook, item, to: root, &result) : nil
                if isPartial, isDrawn || isWhole == true {
                    result.notes.append("חלק מהעמודים של „\(notebook.title)” עוד לא נכנסו לאפליקציה, והם חסרים בקובץ.")
                }
                if isDrawn || isEmpty {
                    if isWhole == false { result.notes.append(Self.notEditable(notebook.title)) }
                    do {
                        try await takeSound(of: notebook, item, &plan, to: root, &result)
                        if isDrawn { result.saved += 1 }
                    } catch where isOfOneFile(error) {
                        result.notes.append("ההקלטות של „\(notebook.title)” לא נשמרו.")
                        Troubles.shared.note(.backupFailed, error)
                    }
                } else {
                    result.notes.append(isWhole == true ? "ה־PDF של „\(notebook.title)” לא נשמר. הקובץ לעריכה שלה נשמר." : "המחברת „\(notebook.title)” לא נשמרה.")
                }
                progress?.saved = result.saved
                progress?.pages = before + notebook.pageCount
            }
        } catch {
            result.end = Task.isCancelled ? .stopped : (error as? Halt)?.end ?? (NotebookStore.isOutOfSpace(error) ? .noRoomHere : .refused)
            if !Task.isCancelled { Troubles.shared.note(.backupFailed, error) }
        }
        if !empty.isEmpty { result.notes.append(Self.empty(empty)) }
        if result.saved == 0, let made = folder {
            await copier.clearIfEmpty(made)
            if !FileManager.default.fileExists(atPath: made.path(percentEncoded: false)) { result.folder = nil }
        }
        defaults.removeObject(forKey: Self.key)
        (progress, outcome) = (nil, result)
    }

    /// The notebook as a file to write in. False when it could not be made or put there.
    private func takeWhole(_ notebook: Notebook, _ item: TakeOutPlan.Item, to root: URL, _ result: inout Outcome) async throws -> Bool? {
        do {
            try Task.checkCancellation()
            guard let made = try await notebookFile(notebook) else { return nil }
            defer { try? FileManager.default.removeItem(at: made.deletingLastPathComponent()) }
            try await put { try await self.add(made, item.folders + ["\(item.name).\(NotebookFile.ending)"], root) }
            return true
        } catch where isOfOneFile(error) {
            Troubles.shared.note(.backupFailed, error)
            return false
        } catch {
            // The PDF may be there by now, and without this it would look like all of the notebook.
            result.notes.append(Self.notEditable(notebook.title))
            throw error
        }
    }

    /// Whether what went wrong is of one file, and the rest can still go out.
    private func isOfOneFile(_ error: any Error) -> Bool {
        !Task.isCancelled && !(error is Halt) && !NotebookStore.isOutOfSpace(error)
    }

    /// The recordings go one by one: one that does not read keeps neither the others here nor the PDF.
    private func takeSound(of notebook: Notebook, _ item: TakeOutPlan.Item, _ plan: inout TakeOutPlan, to root: URL, _ result: inout Outcome) async throws {
        let audio = store.audioFolder(notebook.id), list = audio.appending(path: "recordings.json")
        guard FileManager.default.fileExists(atPath: list.path(percentEncoded: false)) else { return }
        guard let all = try? JSONDecoder().decode(RecordingBook.self, from: Data(contentsOf: list)) else {
            return result.notes.append("ההקלטות של „\(notebook.title)” לא נקראו ולא נשמרו.")
        }
        for one in all.recordings where one.deleted == nil && one.running != nil {
            result.notes.append("„\(one.title)” של „\(notebook.title)” עוד מקליטה, ולכן לא נשמרה.")
        }
        guard let book = RecordingBook.sent(from: audio) else { return }
        let sounds = Dictionary(book.sounds.map { ($0.id, audio.appending(path: $0.file)) }) { first, _ in first }
        let own = FileManager.default.temporaryDirectory.appending(path: "recordings-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: own) }
        for (recording, name) in zip(book.recordings, plan.names(of: book.recordings.map(\.title), of: item)) {
            let made = own.appending(path: "\(recording.id.uuidString).m4a")
            var isMade = false
            do {
                try Task.checkCancellation()
                let isWhole = try await sound(recording.clips, sounds, made)
                isMade = true
                try Task.checkCancellation()
                try await put { try await self.add(made, item.folders + ["\(name).m4a"], root) }
                if !isWhole { result.notes.append("„\(recording.title)” של „\(notebook.title)” נשמרה עם שקט במקום חלק שלא נקרא.") }
            } catch where isOfOneFile(error) {
                result.notes.append("„\(recording.title)” של „\(notebook.title)” \(isMade ? "לא נשמרה" : "לא נקראה ולא נשמרה").")
            } catch {
                // The PDF may be there by now, and without this it would look like all of the notebook.
                result.notes.append("לא כל ההקלטות של „\(notebook.title)” נשמרו.")
                throw error
            }
            try? FileManager.default.removeItem(at: made)
        }
    }

    /// What goes wrong at the folder and will go wrong for every notebook after ends it: it is gone, it
    /// is full, or nothing may be written there. Any other failure is of the one file.
    private func put<T: Sendable>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch {
            if case CopyError.noFolder = error { throw Halt(end: .noFolder) }
            if NotebookStore.isOutOfSpace(error) { throw Halt(end: .noRoomThere) }
            if Self.isClosed(error) { throw Halt(end: .refused) }
            throw error
        }
    }

    /// Whether the error says that nothing may be written in that place.
    private static func isClosed(_ error: any Error) -> Bool {
        let error = error as NSError, under = error.userInfo[NSUnderlyingErrorKey] as? NSError
        return error.domain == NSCocoaErrorDomain && [NSFileWriteNoPermissionError, NSFileWriteVolumeReadOnlyError].contains(error.code)
            || [error, under].contains { $0?.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM), Int(EROFS)].contains($0?.code ?? 0) }
    }

    private func drew(_ pages: Int) {
        guard let progress, pages > progress.pages else { return }
        self.progress?.pages = pages
    }

    private func write(down result: Outcome) {
        var cut = result
        cut.end = .cut
        defaults.set(try? JSONEncoder().encode(cut), forKey: Self.key)
    }
}

// MARK: What is said

extension TakeOut {
    /// How it stands, beside its row in the settings.
    var brief: String? {
        if let progress { return "\(progress.saved) מתוך \(progress.of)" }
        return outcome.map { $0.end != .whole ? "לא הושלם" : $0.left.isEmpty ? "נשמר" : "לא הכול נשמר" }
    }

    fileprivate static func unread(_ pages: [Int], in title: String) -> String {
        pages.count == 1 ? "עמוד \(pages[0]) של „\(title)” לא נקרא במלואו, ובקובץ חסר מה שלא נקרא."
            : "עמודים \(pages.map(String.init).joined(separator: ", ")) של „\(title)” לא נקראו במלואם, ובקובץ חסר מה שלא נקרא."
    }

    fileprivate static func notEditable(_ title: String) -> String { "הקובץ לעריכה של „\(title)” לא נשמר." }

    fileprivate static func empty(_ titles: [String]) -> String {
        titles.count == 1 ? "אין עמודים במחברת „\(titles[0])”, ולכן אין לה קובץ."
            : "אין עמודים במחברות \(titles.map { "„\($0)”" }.joined(separator: ", ")), ולכן אין להן קבצים."
    }
}

nonisolated extension Words {
    /// "נושא אחד", "5 נושאים"
    static func subjects(_ count: Int) -> String { count == 0 ? "אין נושאים" : count == 1 ? "נושא אחד" : "\(count) נושאים" }
    /// "הקלטה אחת", "6 הקלטות"
    static func recordings(_ count: Int) -> String { count == 0 ? "אין הקלטות" : count == 1 ? "הקלטה אחת" : "\(count) הקלטות" }
}

nonisolated extension TakeOut.Outcome {
    var title: String {
        switch end {
        case .whole: saved == of && notes.isEmpty ? "המחברות נשמרו" : "נשמרו \(saved) מתוך \(of) מחברות"
        case .stopped: "השמירה נעצרה"
        case .cut: "השמירה נקטעה כשהאפליקציה נסגרה"
        case .noRoomHere: "אין מספיק מקום באייפד להכנת הקבצים"
        case .noRoomThere: "אין מספיק מקום בתיקייה שנבחרה"
        case .noFolder: "התיקייה לא נמצאת"
        case .refused: "אי אפשר לשמור בתיקייה הזאת"
        }
    }

    /// Where it is and how much of it, under the title.
    var text: String {
        guard let folder else { return "לא נשמר כלום. אפשר לבחור מקום ולנסות שוב." }
        if end == .noFolder { return "נשמרו \(saved) מתוך \(of) מחברות, ואז היא נעלמה. אפשר לבחור מקום ולשמור שוב." }
        let place = "התיקייה „\(folder)” נמצאת במקום שנבחר."
        guard end != .whole else { return place }
        return "נשמרו \(saved) מתוך \(of) מחברות, וכל קובץ שנשמר שלם. \(place)"
    }

    /// Everything that did not go out, and why.
    var left: [String] {
        (locked == 0 ? [] : [locked == 1 ? "מחברת אחת נעולה, ולכן נשארה בחוץ." : "\(locked) מחברות נעולות, ולכן נשארו בחוץ."]) + notes
    }
}
