import CryptoKit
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
    struct Sheet: Codable, Equatable {
        /// The page's id, as it is sent.
        let id: String
        let page: PenPage
    }
    struct Question: Codable, Equatable {
        let course: UUID
        /// The page made for it. The question's own words were its first save: with that one alone, nobody wrote on it.
        var printed: UUID?
        /// When its pages last got there.
        var sent: Date?
        /// The pages the answer was of, and the revision of each.
        var answered: [String: Int] = [:]
        /// The revision of each page that the platform has, also of an answer that did not get through.
        var copied: [String: Int] = [:]
        /// Handed back, and not there yet.
        var waiting: [Sheet]?
    }
    var version = 1
    /// The student was told what is sent, and agreed.
    var told: Bool?
    var questions: [UUID: Question] = [:]
}

/// Why pages that were handed back are not there.
nonisolated enum HandTrouble: Error, Equatable {
    /// These wait, and go out by themselves: with a network, once the platform answers, after
    /// signing in again, after agreeing on the platform's page.
    case offline, later, signIn, consent
    /// These wait for the student.
    case closed, gone, refused, newerThere, tooLarge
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

    /// Nil where there is no key: the platform does not take pages, this account did not open the
    /// question here, or nothing is on its pages yet.
    func handState(_ ask: UUID?) -> HandState? {
        guard canHandBack, let ask, let one = handed.questions[ask] else { return nil }
        if pressed.contains(ask) || leaving == ask { return .sending }
        if one.waiting != nil { return .waits(connection.state == .needsSignIn ? .signIn : handTrouble[ask]) }
        if let trouble = handTrouble[ask] { return .failed(trouble) }
        let pages = pages(for: ask)
        guard !pages.isEmpty else { return nil }
        guard let sent = one.sent else { return .ready }
        return one.answered == Dictionary(pages.map { (Self.wire($0.page.id), $0.page.revision) }) { $1 } ? .sent(sent) : .changed(sent)
    }

    private var canHandBack: Bool { isShown && kept.me?.can.pages == true }

    /// The pages that answer the question. Not the empty ones: nobody wrote on them.
    private func pages(for ask: UUID) -> [(notebook: Notebook, at: Int, page: Page)] {
        let printed = handed.questions[ask]?.printed
        return store.liveNotebooks.flatMap { notebook in
            notebook.livePages.enumerated().filter { $1.ask == ask && $1.revision > ($1.id == printed ? 1 : 0) }.map { (notebook, $0, $1) }
        }
    }

    // MARK: Handing back

    /// The question has its page here, and may be handed back from it. `printed`: the page, when it was made now.
    func solves(_ ask: PenAsk, printed: UUID?) {
        guard handed.questions[ask.id] == nil || printed != nil else { return }
        hand { $0.questions[ask.id, default: .init(course: ask.course)].printed = printed }
    }

    /// The student pressed the key. What the canvas holds was given to the store before.
    func handBack(_ ask: UUID) {
        guard canHandBack, handed.questions[ask] != nil, !pressed.contains(ask), leaving != ask else { return }
        if handed.told != true { hand { $0.told = true } }
        handTrouble[ask] = nil
        pressed.append(ask)
        (asksStirred, handNext) = (now(), .distantPast)
        work()
    }

    /// Tries again what waits, once it is time to.
    func sendWaiting() {
        guard canHandBack, handed.questions.values.contains(where: { $0.waiting != nil }) else { return }
        // A clock that was set back is not to hold it for days.
        guard now() >= handNext || handNext != .distantFuture && handNext.timeIntervalSince(now()) > 60 else { return }
        work()
    }

    /// One thing at a time: first what was pressed is put aside, then what waits is sent.
    private func work() {
        guard handing == nil, let folder = connection.accountFolder else { return }
        handing = Task {
            var tried: Set<UUID> = [], isOpen = true
            while connection.accountFolder == folder {
                if let ask = pressed.first {
                    await putAside(ask, in: folder)
                    pressed.removeAll { $0 == ask }
                    tried.remove(ask)
                } else if isOpen, let ask = handed.questions.first(where: { $0.value.waiting != nil && !tried.contains($0.key) })?.key {
                    tried.insert(ask)
                    leaving = ask
                    isOpen = await send(ask, in: folder)
                    leaving = nil
                } else { break }
            }
            handing = nil
            if !pressed.isEmpty { work() } // by whoever signed in meanwhile
        }
    }

    /// Reads the question's pages from their files and draws their pictures, off the main actor.
    private func putAside(_ ask: UUID, in folder: URL) async {
        do {
            let sheets = try await read(ask, in: folder)
            guard connection.accountFolder == folder else { return }
            guard !sheets.isEmpty else { throw HandTrouble.gone }
            hand { $0.questions[ask]?.waiting = sheets }
        } catch is CancellationError {
        } catch { handTrouble[ask] = HandTrouble(error) }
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
            var sheets: [HandBacks.Sheet] = []
            for (notebook, at, page) in pages {
                let id = Self.wire(page.id), course = handed.questions[ask]?.course
                let from = Drawn(page: page, files: store.files(notebook: notebook.id, page: page.id), media: store.mediaFolder(notebook.id),
                                 source: page.background.map { store.sourceURL(notebook: notebook.id, source: $0.source) })
                let files = try await Self.make(from, Self.sending(in: folder), "\(id)-\(page.revision)")
                let source = page.background.flatMap { shown in
                    ties.hashes.first { "\($0.value).pdf" == shown.source }.map { PenPage.Source(id: Self.wire($0.key), page: shown.pageIndex + 1) }
                }
                sheets.append(.init(id: id, page: PenPage(
                    notebook: .init(id: Self.wire(notebook.id), title: notebook.title), position: at,
                    size: .init(width: page.size.width, height: page.size.height), revision: page.revision, changedAt: notebook.modified,
                    trashed: false, course: course.map(Self.wire), lesson: nil, material: source, ask: Self.wire(ask), files: files)))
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
            for sheet in handed.questions[ask]?.waiting ?? [] where isHere(sheet, of: ask) && handed.questions[ask]?.copied[sheet.id] != sheet.page.revision {
                try await stillWaits(ask, in: folder)
                let places = try await connection.ask { try await $0.put(sheet.page, as: sheet.id) }.uploads
                for (kind, place) in [("ink", places.ink), ("png", places.picture)] {
                    guard let place else { continue }
                    guard let data = await Self.bytes(Self.sending(in: folder).appending(path: "\(sheet.id)-\(sheet.page.revision).\(kind)")) else { throw HandTrouble.unreadable }
                    try await stillWaits(ask, in: folder)
                    try await connection.ask { try await $0.upload(data, to: place) }
                }
                try await stillWaits(ask, in: folder)
                try await connection.ask { try await $0.done(sheet.id, revision: sheet.page.revision) }
                hand { $0.questions[ask]?.copied[sheet.id] = sheet.page.revision }
            }
            try await stillWaits(ask, in: folder)
            // A page that went to the trash meanwhile is no part of the answer.
            let sheets = (handed.questions[ask]?.waiting ?? []).filter { isHere($0, of: ask) }
            if !sheets.isEmpty {
                try await connection.ask { try await $0.answer(ask, pages: sheets.map(\.id)) }
            }
            hand {
                $0.questions[ask]?.waiting = nil
                guard !sheets.isEmpty else { return }
                $0.questions[ask]?.sent = now()
                $0.questions[ask]?.answered = Dictionary(sheets.map { ($0.id, $0.page.revision) }) { $1 }
            }
            handTrouble[ask] = nil
            for sheet in sheets { Self.clear(sheet.id, in: folder) }
            return true
        } catch is CancellationError {
            return false // another account is here, or none
        } catch {
            let trouble = HandTrouble(error)
            handTrouble[ask] = trouble
            guard trouble.waits else {
                hand {
                    $0.questions[ask]?.waiting = nil
                    // It may no longer have what it once took: next time every page is sent.
                    if trouble == .gone || trouble == .refused { $0.questions[ask]?.copied = [:] }
                }
                return true
            }
            // What only the student can put right is tried again when they come back from doing it.
            handNext = trouble == .signIn || trouble == .consent ? .distantFuture : now() + askEvery
            return trouble == .later
        }
    }

    private func isHere(_ sheet: HandBacks.Sheet, of ask: UUID) -> Bool { pages(for: ask).contains { Self.wire($0.page.id) == sheet.id } }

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
    private static func wire(_ id: UUID) -> String { id.uuidString.lowercased() }

    /// What was changed stays so also when it could not be written: until the app is closed.
    private func hand(_ change: (inout HandBacks) -> Void) {
        change(&handed)
        if let folder = connection.accountFolder { try? ConnectFile.write(handed, to: Self.handed(in: folder)) }
    }

    /// Whoever disconnects sends nothing any more, also not when they connect again. What was handed back stays known.
    func leaveAnswers(_ folder: URL?) {
        for ask in handed.questions.keys { handed.questions[ask]?.waiting = nil }
        if let folder {
            if handed != HandBacks() { try? ConnectFile.write(handed, to: Self.handed(in: folder)) }
            try? FileManager.default.removeItem(at: Self.sending(in: folder))
        }
        (handed, handTrouble, pressed, handNext) = (HandBacks(), [:], [], .distantPast)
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

    /// Puts the page's ink and its picture aside as `name`. Those of the same revision that are there
    /// already stay: the platform takes a revision once, and a picture drawn again may differ from the first.
    @concurrent private nonisolated static func make(_ from: Drawn, _ folder: URL, _ name: String) async throws -> PenPage.Files {
        let files = (ink: folder.appending(path: "\(name).ink"), picture: folder.appending(path: "\(name).png"))
        if let ink = try? Data(contentsOf: files.ink), let picture = try? Data(contentsOf: files.picture) { return told(ink, picture) }
        let from = (page: from.page, ink: from.files.url(.ink), elements: from.files.url(.elements), media: from.media, source: from.source)
        // A page that is nothing but typed text has no file of ink. One whose file does not read is not handed back without it.
        let hasInk = FileManager.default.fileExists(atPath: from.ink.path(percentEncoded: false))
        guard let ink = hasInk ? try? Data(contentsOf: from.ink) : PKDrawing().dataRepresentation(), let drawing = try? PKDrawing(data: ink),
              !drawing.strokes.isEmpty || ink.count <= PageFiles.Part.ink.empty else { throw HandTrouble.unreadable }
        var elements: [PageElement] = []
        if FileManager.default.fileExists(atPath: from.elements.path(percentEncoded: false)) {
            guard let read = (try? Data(contentsOf: from.elements)).flatMap(PageElements.decode) else { throw HandTrouble.unreadable }
            elements = read
        }
        #if canImport(UIKit)
        let source = from.source.flatMap { try? PDFImportJob.open($0) }
        guard from.source == nil || source != nil else { throw HandTrouble.unreadable }
        let picture = autoreleasepool {
            PageImage.image(from.page, ink: drawing, source: source, elements: elements, media: from.media, width: 1536, scale: 1).pngData()
        }
        #else
        let picture: Data? = Data("a picture of \(name), with \(elements.count)".utf8) // the tests that run with no screen
        #endif
        guard let picture else { throw HandTrouble.noRoom }
        guard ink.count <= 10 << 20, picture.count <= 4 << 20 else { throw HandTrouble.tooLarge }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (data, file) in [(ink, files.ink), (picture, files.picture)] {
                try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        } catch { throw HandTrouble.noRoom }
        return told(ink, picture)
    }

    private nonisolated static func told(_ ink: Data, _ picture: Data) -> PenPage.Files {
        func file(_ data: Data) -> PenPage.File {
            .init(bytes: data.count, sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
        }
        return .init(ink: file(ink), picture: file(picture))
    }
}
