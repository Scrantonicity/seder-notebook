import Foundation
import PencilKit
#if canImport(UIKit)
import UIKit
#endif

// A question that was solved here goes back to the platform. Only its own pages leave, and only
// when the student presses the key. What leaves is what the page's files held then: it is put
// aside first, so that with no network, or once the app was closed, the same pages go out later.
// Nothing here changes a page, whatever the platform answers.

/// The questions an account solved on this iPad, and what was handed back of each. Beside the
/// account's ties: another account that signs in here, or a notebook that came from somebody
/// else, has none of it, and hands nothing back.
nonisolated struct HandBacks: Codable, Equatable {
    /// A page as it was when the key was pressed.
    struct Sheet: Equatable {
        /// The page's id, as it is sent.
        let id: String
        let revision: Int
        let size: PenDone.Size
        let changedAt: Date
        /// The name of this sending of it, and when it was first tried: after an hour it gets a new one.
        var upload = UUID()
        var tried: Date?
        /// The site's revision the student chose to replace.
        var replaces: Int?
    }
    struct Question: Codable, Equatable {
        let course: UUID
        /// The page made for it. The question's own words were its first save: with that one alone, nobody wrote on it.
        var printed: UUID?
        /// When its pages last got there.
        var sent: Date?
        /// The pages the answer was of, and the revision of each.
        var answered: [String: Int] = [:]
        /// The revision of each page that the site was last known to have, also of an answer that did not get through.
        var copied: [String: Int] = [:]
        /// When the key was pressed, until its pages are put aside. On the disk before anything else is done.
        var pressed: Date?
        /// Handed back, and not there yet.
        var waiting: [Sheet]?
        /// Whether the question takes pages back, as the platform last said.
        var back: Bool?
        /// Another revision of these pages is on the site: theirs, until the student chooses to replace it.
        var theirs: [String: Int]?
        /// The pages the site was told are there, while its answer did not come: they may be there or not.
        var unheard: [String: Unheard]?
    }
    struct Unheard: Codable, Equatable {
        let upload: UUID
        let revision: Int
    }
    var version = 1
    var questions: [UUID: Question] = [:]
}

extension HandBacks.Sheet: Codable {
    /// An earlier build kept the page's whole description, under `page`.
    private enum Old: String, CodingKey { case page }

    nonisolated init(from decoder: Decoder) throws {
        let all = try decoder.container(keyedBy: CodingKeys.self), old = try decoder.container(keyedBy: Old.self)
        let page = old.contains(.page) ? try old.nestedContainer(keyedBy: CodingKeys.self, forKey: .page) : all
        self.init(id: try all.decode(String.self, forKey: .id), revision: try page.decode(Int.self, forKey: .revision),
                  size: try page.decode(PenDone.Size.self, forKey: .size), changedAt: try page.decode(Date.self, forKey: .changedAt),
                  upload: try all.decodeIfPresent(UUID.self, forKey: .upload) ?? UUID(), tried: try all.decodeIfPresent(Date.self, forKey: .tried),
                  replaces: try all.decodeIfPresent(Int.self, forKey: .replaces))
    }
}

/// Why pages that were handed back are not there.
nonisolated enum HandTrouble: Error, Equatable {
    /// These wait, and go out by themselves: with a network, once the platform answers, after
    /// signing in again, after agreeing on the platform's page.
    case offline, later, signIn, consent
    /// These wait for the student.
    case closed, gone, refused, newerThere, tooLarge, notArrived
    /// More pages than an answer holds; a page of it is in a notebook that is locked.
    case tooMany, locked
    /// The page's file is there and does not read; the last strokes are not on the disk; no room to put the pages aside.
    case unreadable, unsaved, noRoom

    var waits: Bool { [.offline, .later, .signIn, .consent].contains(self) }

    init(_ error: any Error) {
        self = switch error {
        case let own as HandTrouble: own
        case PenError.offline: .offline
        case PenError.signedOut: .signIn
        case PenError.consentMissing: .consent
        case PenError.closedByInstitution: .closed
        case PenError.notFound: .gone
        case PenError.newerThere: .newerThere
        case PenError.tooLarge: .tooLarge
        case PenError.noFile: .notArrived
        case PenError.badRequest: .refused
        // A refusal with a code of the platform is its word. One without is of whatever stands on the way, and a link that ended.
        case PenError.other(let status, let code?) where status < 500 && !code.isEmpty: .refused
        default: .later
        }
    }
}

/// What the key of a question says.
nonisolated enum HandState: Equatable {
    case ready, sending
    /// Nil: it was closed before it was tried.
    case waits(HandTrouble?)
    case sent(Date)
    /// Something changed in its pages since.
    case changed(Date)
    case failed(HandTrouble)
}

extension SederDesk {
    // MARK: What the key says

    /// As many pages as one answer holds.
    static let pagesAtMost = 30

    /// Nil where there is no key: neither the platform nor the question takes pages, this account
    /// did not open the question here, or nothing is on its pages yet.
    func handState(_ ask: UUID?) -> HandState? {
        guard canHandBack, let ask, let one = handed.questions[ask], one.back == true else { return nil }
        if connection.state == .needsSignIn, one.pressed != nil || one.waiting != nil { return .waits(.signIn) }
        if one.pressed != nil || leaving == ask { return .sending }
        if one.waiting != nil { return .waits(handTrouble[ask]) }
        let pages = pages(for: ask)
        guard !pages.isEmpty else { return nil }
        guard pages.count <= Self.pagesAtMost else { return .failed(.tooMany) }
        if let trouble = handTrouble[ask] { return .failed(trouble) }
        if one.theirs != nil { return .failed(.newerThere) }
        guard let sent = one.sent else { return .ready }
        return one.answered == Dictionary(pages.map { (Self.wire($0.page.id), $0.page.revision) }) { $1 } ? .sent(sent) : .changed(sent)
    }

    /// The questions whose key was pressed, in that order, until their pages are put aside.
    private var pressed: [UUID] {
        handed.questions.compactMap { id, one in one.pressed.map { (id, $0) } }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    private var canHandBack: Bool { isShown && kept.me?.can.pages == true }

    /// The pages that answer the question. Not the empty ones, which nobody wrote on, and no board.
    private func pages(for ask: UUID) -> [(notebook: Notebook, page: Page)] {
        let printed = handed.questions[ask]?.printed
        return store.liveNotebooks.flatMap { notebook in
            notebook.livePages.filter { $0.ask == ask && !$0.isBoard && $0.revision > ($0.id == printed ? 1 : 0) }.map { (notebook, $0) }
        }
    }

    // MARK: Handing back

    /// The question has its page here, and may be handed back from it. `printed`: the page, when it was made now.
    func solves(_ ask: PenAsk, printed: UUID?) {
        hand {
            if let printed { $0.questions[ask.id, default: .init(course: ask.course)].printed = printed }
            $0.questions[ask.id, default: .init(course: ask.course)].back = ask.back
        }
    }

    /// The student pressed the key. That is written down first: whoever closes the app right after
    /// it finds the pages on their way at the next opening. They are read after this turn of the main
    /// actor, so what the canvas holds may still be given to the store in it.
    func handBack(_ ask: UUID) {
        guard let state = handState(ask), state != .sending, state != .failed(.tooMany) else { return } // no key, no press
        // The one on the screen was opened with its password. Another that holds a page of the answer asks for its own.
        guard !pages(for: ask).contains(where: { store.isLocked($0.notebook.id) }) else { return handTrouble[ask] = .locked }
        hand { $0.questions[ask]?.pressed = now() }
        endSeconds = endSeconds ?? seconds()
        handTrouble[ask] = nil
        (asksStirred, handNext) = (now(), .distantPast)
        work()
    }

    /// Tries again what waits, once it is time to.
    func sendWaiting() {
        guard canHandBack, handed.questions.values.contains(where: { ($0.waiting != nil || $0.pressed != nil) && $0.back == true }) else { return }
        // A clock that was set back is not to hold it for days.
        guard now() >= handNext || handNext != .distantFuture && handNext.timeIntervalSince(now()) > 60 else { return }
        work()
    }

    /// One thing at a time: first what was pressed is put aside, then what waits is sent.
    private func work() {
        guard handing == nil else { return }
        guard let folder = connection.accountFolder else { return rest() }
        handing = Task {
            var tried: Set<UUID> = [], isOpen = true
            while connection.accountFolder == folder, canHandBack, !Task.isCancelled {
                if let ask = pressed.first {
                    await putAside(ask, in: folder)
                    tried.remove(ask)
                } else if isOpen, let ask = handed.questions.first(where: { $0.value.waiting != nil && $0.value.back == true && !tried.contains($0.key) })?.key {
                    tried.insert(ask)
                    leaving = ask
                    isOpen = await send(ask, in: folder)
                    leaving = nil
                } else { break }
            }
            handing = nil
            if canHandBack, !pressed.isEmpty, !Task.isCancelled { work() } else { rest() } // by whoever signed in meanwhile
        }
    }

    private func rest() {
        endSeconds?()
        endSeconds = nil
    }

    /// Reads the question's pages from their files and draws their pictures, off the main actor.
    private func putAside(_ ask: UUID, in folder: URL) async {
        do {
            let sheets = try await read(ask, in: folder)
            guard connection.accountFolder == folder else { return }
            hand {
                $0.questions[ask]?.pressed = nil
                guard !sheets.isEmpty else { return } // they went to the trash meanwhile
                $0.questions[ask]?.waiting = sheets
                $0.questions[ask]?.theirs = nil // what was pressed then is to replace it
            }
        } catch is CancellationError {
        } catch {
            guard connection.accountFolder == folder else { return }
            hand { $0.questions[ask]?.pressed = nil }
            handTrouble[ask] = HandTrouble(error)
        }
    }

    private func read(_ ask: UUID, in folder: URL) async throws -> [HandBacks.Sheet] {
        // The store writes a great deal of ink in its own time: five seconds, and then it is not going to.
        for _ in 0..<50 {
            try await penUp()
            let pages = pages(for: ask)
            guard !pages.contains(where: { store.hasUnsaved(in: $0.notebook.id) }) else {
                try await Task.sleep(for: .milliseconds(100))
                continue
            }
            guard pages.count <= Self.pagesAtMost else { throw HandTrouble.tooMany }
            var sheets: [HandBacks.Sheet] = []
            for (notebook, page) in pages {
                let id = Self.wire(page.id)
                let from = Drawn(page: page, files: store.files(notebook: notebook.id, page: page.id), media: store.mediaFolder(notebook.id),
                                 source: page.background.map { store.sourceURL(notebook: notebook.id, source: $0.source) })
                try await Self.make(from, Self.picture(id, page.revision, in: folder))
                // What is on its way already goes on as it is, and what it was to replace it still is.
                let one = handed.questions[ask], before = one?.waiting?.first { $0.id == id }
                if let before, before.revision == page.revision {
                    sheets.append(before)
                } else {
                    sheets.append(.init(id: id, revision: page.revision, size: .init(width: page.size.width, height: page.size.height),
                                        changedAt: notebook.modified, replaces: one?.theirs?[id] ?? before?.replaces))
                }
            }
            // A save writes the file and counts it in one turn of the main actor: where the count is
            // what it was, what was read is that revision.
            let now = self.pages(for: ask)
            if now.map(\.page.id) == pages.map(\.page.id), now.map(\.page.revision) == pages.map(\.page.revision),
               !pages.contains(where: { store.hasUnsaved(in: $0.notebook.id) }) { return sheets }
        }
        throw HandTrouble.unsaved
    }

    /// Every step may be done again: a page that is there is not sent twice, and the answer takes
    /// the place of the one before. False when nothing else would get through now either.
    private func send(_ ask: UUID, in folder: URL) async -> Bool {
        do {
            let copied = handed.questions[ask]?.copied ?? [:]
            try await carry(sheets(of: ask).filter { copied[$0.id] != $0.revision || $0.replaces != nil }.map(\.id), of: ask, in: folder)
            var rounds = 0
            while true {
                try await stillWaits(ask, in: folder)
                let sheets = sheets(of: ask)
                let missing = sheets.isEmpty ? [] : try await connection.ask { try await $0.answer(ask, pages: sheets.map(\.id)) }
                if missing.isEmpty {
                    hand {
                        $0.questions[ask]?.waiting = nil
                        guard !sheets.isEmpty else { return }
                        $0.questions[ask]?.sent = now()
                        $0.questions[ask]?.answered = Dictionary(sheets.map { ($0.id, $0.revision) }) { $1 }
                    }
                    handTrouble[ask] = nil
                    for sheet in sheets { Self.clear(sheet.id, in: folder) }
                    return true
                }
                // They were taken off the site since they were sent.
                rounds += 1
                guard rounds < 3 else { throw HandTrouble.notArrived }
                for id in missing { change(id, of: ask) { ($0.upload, $0.tried) = (UUID(), nil) } }
                try await carry(missing, of: ask, in: folder)
            }
        } catch is CancellationError {
            return false // another account is here, or none
        } catch {
            let trouble = HandTrouble(error)
            handTrouble[ask] = trouble
            guard trouble.waits else {
                hand { $0.questions[ask]?.waiting = nil }
                return true
            }
            // What only the student can put right is tried again when they come back from doing it.
            handNext = trouble == .signIn || trouble == .consent ? .distantFuture : now() + askEvery
            return trouble == .later
        }
    }

    /// The pages one after the other. One that the site has in another revision does not hold up the
    /// rest, and then there is no answer before the student chose.
    private func carry(_ ids: [String], of ask: UUID, in folder: URL) async throws {
        var theirs: [String: Int] = [:]
        for id in ids {
            do { try await carry(id, of: ask, in: folder) } catch PenError.newerThere(let revision?) { theirs[id] = revision }
        }
        guard theirs.isEmpty else {
            hand { $0.questions[ask]?.theirs = theirs }
            throw HandTrouble.newerThere
        }
    }

    /// Asks where to, puts the picture there, and says that it is. Three times at most.
    private func carry(_ id: String, of ask: UUID, in folder: URL) async throws {
        for _ in 0..<3 {
            change(id, of: ask) { sheet in
                // A name that was tried long ago may be swept away on the site while its picture is written.
                if let tried = sheet.tried, !(0..<3600).contains(now().timeIntervalSince(tried)) { (sheet.upload, sheet.tried) = (UUID(), nil) }
                sheet.tried = sheet.tried ?? now()
            }
            guard let sheet = sheets(of: ask).first(where: { $0.id == id }) else { return } // in the trash
            guard let picture = await Self.bytes(Self.picture(id, sheet.revision, in: folder)) else { throw HandTrouble.unreadable }
            let base = sheet.replaces ?? handed.questions[ask]?.copied[id]
            func put(_ upload: UUID, _ revision: Int) -> PenPut {
                .init(ask: Self.wire(ask), upload: Self.wire(upload), bytes: picture.count, revision: revision, base: base)
            }
            func isThere(_ revision: Int) {
                hand {
                    $0.questions[ask]?.copied[id] = revision
                    $0.questions[ask]?.unheard?[id] = nil
                }
            }
            do {
                try await stillWaits(ask, in: folder)
                if let place = try await connection.ask({ try await $0.put(put(sheet.upload, sheet.revision), as: id) }) {
                    try await stillWaits(ask, in: folder)
                    try await connection.ask { try await $0.upload(picture, to: place) }
                    try await stillWaits(ask, in: folder)
                    var unheard = handed.questions[ask]?.unheard ?? [:]
                    unheard[id] = .init(upload: sheet.upload, revision: sheet.revision)
                    hand { $0.questions[ask]?.unheard = unheard }
                    let done = PenDone(ask: Self.wire(ask), upload: Self.wire(sheet.upload), revision: sheet.revision, base: base, size: sheet.size, changedAt: sheet.changedAt)
                    try await connection.ask { try await $0.done(done, as: id) }
                }
                isThere(sheet.revision)
                change(id, of: ask) { $0.replaces = nil }
                return
            } catch PenError.noFile {
                change(id, of: ask) { ($0.upload, $0.tried) = (UUID(), nil) }
            } catch PenError.newerThere(let revision?) {
                // It may be the very one that was sent from here, and whose answer did not come.
                guard let own = handed.questions[ask]?.unheard?[id], own.revision == revision else { throw PenError.newerThere(revision: revision) }
                try await stillWaits(ask, in: folder)
                guard try await connection.ask({ try await $0.put(put(own.upload, own.revision), as: id) }) == nil else { throw PenError.newerThere(revision: revision) }
                isThere(revision)
                change(id, of: ask) { $0.replaces = nil }
                if sheet.revision == revision { return }
            }
        }
        throw HandTrouble.notArrived
    }

    /// What waits of the question. A page that went to the trash meanwhile is no part of it.
    private func sheets(of ask: UUID) -> [HandBacks.Sheet] {
        let here = Set(pages(for: ask).map { Self.wire($0.page.id) })
        return (handed.questions[ask]?.waiting ?? []).filter { here.contains($0.id) }
    }

    private func change(_ id: String, of ask: UUID, _ change: (inout HandBacks.Sheet) -> Void) {
        guard let at = handed.questions[ask]?.waiting?.firstIndex(where: { $0.id == id }), var sheet = handed.questions[ask]?.waiting?[at] else { return }
        change(&sheet)
        if sheet != handed.questions[ask]?.waiting?[at] { hand { $0.questions[ask]?.waiting?[at] = sheet } }
    }

    /// Some seconds more for an app that is left right after the press, as many as the system gives.
    static func moreSeconds() -> () -> Void {
        #if canImport(UIKit)
        let more = MoreSeconds()
        return { more.end() }
        #else
        return {}
        #endif
    }

    private func penUp() async throws {
        while isPenDown { try await Task.sleep(for: .milliseconds(300)) }
    }

    /// Before each call: the pencil is up, the account is the one that handed it back, and it did not go meanwhile.
    private func stillWaits(_ ask: UUID, in folder: URL) async throws {
        try await penUp()
        guard connection.accountFolder == folder, handed.questions[ask]?.waiting != nil else { throw CancellationError() }
    }

    // MARK: What is kept

    static func handed(in folder: URL) -> URL { folder.appending(path: "handed.json") }
    static func sending(in folder: URL) -> URL { folder.appending(path: "sending", directoryHint: .isDirectory) }
    private static func picture(_ page: String, _ revision: Int, in folder: URL) -> URL { sending(in: folder).appending(path: "\(page)-\(revision).png") }
    private static func wire(_ id: UUID) -> String { id.uuidString.lowercased() }

    /// What was changed stays so also when it could not be written: until the app is closed.
    private func hand(_ change: (inout HandBacks) -> Void) {
        change(&handed)
        if let folder = connection.accountFolder { try? ConnectFile.write(handed, to: Self.handed(in: folder)) }
    }

    /// Whoever disconnects sends nothing any more, also not when they connect again. What was handed back stays known.
    func leaveAnswers(_ folder: URL?) {
        for ask in handed.questions.keys {
            handed.questions[ask]?.waiting = nil
            handed.questions[ask]?.pressed = nil
        }
        if let folder {
            if handed != HandBacks() { try? ConnectFile.write(handed, to: Self.handed(in: folder)) }
            try? FileManager.default.removeItem(at: Self.sending(in: folder))
        }
        (handed, handTrouble, handNext) = (HandBacks(), [:], .distantPast)
    }

    private static func clear(_ page: String, in folder: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: sending(in: folder).path(percentEncoded: false))) ?? []
        for name in names where name.hasPrefix(page) { try? FileManager.default.removeItem(at: sending(in: folder).appending(path: name)) }
    }

    // MARK: The files of a page

    /// What a page is drawn from.
    private nonisolated struct Drawn: Sendable {
        let page: Page
        let files: PageFiles
        let media: URL
        let source: URL?
    }

    @concurrent private nonisolated static func bytes(_ file: URL) async -> Data? { try? Data(contentsOf: file) }

    /// The system's renderer of ink holds the thread it is called on until other threads have done their
    /// part. On the shared threads a few pages at once leave none for it, and all of them stand still:
    /// so a thread of its own, and one page at a time.
    private nonisolated static let drawing = DispatchQueue(label: "hand.drawing", qos: .userInitiated)

    private nonisolated static func make(_ from: Drawn, _ file: URL) async throws {
        try await withCheckedThrowingContinuation { done in
            drawing.async { done.resume(with: Result { try makeNow(from, file) }) }
        }
    }

    /// Puts the page's picture aside as `file`, with every strip of tape lifted. One of the same
    /// revision that is there already stays: a picture drawn again may differ from the first.
    private nonisolated static func makeNow(_ from: Drawn, _ file: URL) throws {
        if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) { return }
        // A page that is nothing but typed text has no file of ink. One whose file does not read, or
        // that has more beside it, written while it did not open, is not handed back without it.
        func isThere(_ part: PageFiles.Part) -> Bool { FileManager.default.fileExists(atPath: from.files.url(part).path(percentEncoded: false)) }
        guard !isThere(.inkLate), !isThere(.elementsLate), case .success(let ink) = Result(catching: { try Data.opened(at: from.files.url(.ink)) }),
              let drawing = ink.map({ PKDrawing.read($0) }) ?? PKDrawing(),
              !drawing.strokes.isEmpty || (ink?.count ?? 0) <= PageFiles.Part.ink.empty else { throw HandTrouble.unreadable }
        var elements: [PageElement] = []
        if isThere(.elements) {
            guard let read = (try? Data(contentsOf: from.files.url(.elements))).flatMap(PageElements.decode) else { throw HandTrouble.unreadable }
            elements = PageElements.opened(read, true)
        }
        #if canImport(UIKit)
        let source = from.source.flatMap { try? PDFImportJob.open($0) }
        guard from.source == nil || source != nil else { throw HandTrouble.unreadable }
        let picture = autoreleasepool {
            PageImage.image(from.page, ink: drawing, source: source, elements: elements, media: from.media, width: 1536, scale: 1).pngData()
        }
        #else
        // For the tests that run with no screen.
        let picture: Data? = Data("a picture of \(file.lastPathComponent): \(drawing.strokes.count) strokes, \(elements.count) things, \(elements.count { $0.tape?.open == false }) covered".utf8)
        #endif
        guard let picture else { throw HandTrouble.noRoom }
        guard picture.count <= 12_000_000 else { throw HandTrouble.tooLarge }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try picture.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { throw HandTrouble.noRoom }
    }
}

#if canImport(UIKit)
/// Ended once, by whoever is first: the work that is done, or the system whose time is over. One
/// that is not ended has the system close the app.
private final class MoreSeconds {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() { id = UIApplication.shared.beginBackgroundTask(withName: "pages") { self.end() } }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
#endif
