import CryptoKit
import Foundation
import Testing
@testable import SederNotebook

private nonisolated let live = ProcessInfo.processInfo.environment

/// Reads from a platform that is really up, when the environment names one and a token for it:
/// `SEDER_LIVE=http://127.0.0.1:3000 SEDER_LIVE_TOKEN=… swift test --filter SederLiveTests`.
/// What it reads is somebody's, so a failure says what was wrong and never what came.
@Suite(.enabled(if: live["SEDER_LIVE"] != nil && live["SEDER_LIVE_TOKEN"] != nil))
struct SederLiveTests {
    @Test func aStudentsDayAndOneFileComeWhole() async throws {
        let origin = try #require(SederConnection.address(live["SEDER_LIVE"]), "the address is not one the app takes")
        let api = PenAPI(origin: origin, token: Secret(live["SEDER_LIVE_TOKEN"] ?? ""))

        let me = try await api.me(), hasCourses = !me.courses.isEmpty
        try #require(hasCourses, "no courses came")
        let today = try await api.today(), isOnTime = abs(today.now.timeIntervalSinceNow) < 120
        #expect(isOnTime, "the clocks are apart")

        var pdf: PenMaterial?, tries = 0
        for course in me.courses where pdf == nil {
            for file in try await api.material(course: course.id).items where pdf == nil && tries < 20 {
                tries += 1
                let found = try await api.material(file.id)
                if found.url != nil { pdf = found }
            }
        }
        let count = pdf?.bytes, hash = pdf?.sha256
        let link = try #require(pdf?.url, "no file with a PDF among the first twenty")
        let file = try await api.download(link)
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = try Data(contentsOf: file)
        #expect(bytes.count == count)
        #expect(SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() == hash)
        let isPDF = bytes.starts(with: Data("%PDF".utf8))
        #expect(isPDF, "the bytes are not a PDF")
    }
}

/// This one writes, so it runs only against a platform on this very machine, and puts a picture nowhere else.
/// The student of the token has a question that waits and takes pages back, and agreed to hand them.
@Suite(.enabled(if: live["SEDER_LIVE_TOKEN"] != nil && live["SEDER_LIVE"]?.hasPrefix("http://127.0.0.1:") == true))
struct SederLivePagesTests {
    /// One white point: the smallest whole picture.
    private static let picture = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==")!

    @Test func aPageGoesAndIsTheAnswer() async throws {
        let api = PenAPI(origin: try #require(SederConnection.address(live["SEDER_LIVE"])), token: Secret(live["SEDER_LIVE_TOKEN"] ?? ""))
        let can = try await api.me().can
        try #require(can.asks == true && can.pages == true, "handing back is not open to this student")
        let ask = try #require(try await api.asks().items.first { $0.back == true }, "no question waits that takes pages").id
        func id(_ one: UUID = UUID()) -> String { one.uuidString.lowercased() }
        let page = id(), first = id(), second = id()

        func put(_ upload: String, _ revision: Int, over base: Int?) async throws -> PenPlace? {
            try await api.put(PenPut(ask: id(ask), upload: upload, bytes: Self.picture.count, revision: revision, base: base), as: page)
        }
        func done(_ upload: String, _ revision: Int, over base: Int?) async throws {
            try await api.done(PenDone(ask: id(ask), upload: upload, revision: revision, base: base, size: .init(width: 768, height: 1093.4), changedAt: .now), as: page)
        }
        func send(_ place: PenPlace?) async throws {
            let place = try #require(place, "the page is there already")
            try #require(place.url.host() == "127.0.0.1", "the storage is not on this machine: nothing was sent")
            try await api.upload(Self.picture, to: place)
        }

        // No picture there yet: no page, and no answer of it.
        _ = try await put(first, 3, over: nil)
        await #expect(throws: PenError.noFile) { try await done(first, 3, over: nil) }
        #expect(try await api.answer(ask, pages: [page]) == [page])

        // There, also when the same picture is put twice and everything is said twice.
        for _ in 0..<2 { try await send(try await put(first, 3, over: nil)) }
        for _ in 0..<2 { try await done(first, 3, over: nil) }
        #expect(try await put(first, 3, over: nil) == nil)

        // Another revision takes its place only from whoever knows what is there.
        await #expect(throws: PenError.newerThere(revision: 3)) { _ = try await put(second, 4, over: nil) }
        try await send(try await put(second, 4, over: 3))
        try await done(second, 4, over: 3)

        #expect(try await api.answer(ask, pages: [page, id()]).count == 1)
        for _ in 0..<2 { #expect(try await api.answer(ask, pages: [page]).isEmpty) }
        try await api.opened(ask)
        let waits = try await api.asks().items.contains { $0.id == ask }
        #expect(!waits, "a question that was answered still waits")
    }
}

private nonisolated let stand = live["SEDER_LIVE_STUDENT"].flatMap(URL.init(string:))

/// The app's own calls against a platform that is really up, by a student who was made up for it.
/// `SEDER_LIVE_STUDENT` is the address of a helper that stands for that student:
///
///     GET /has                         what was put on the platform (`Has`)
///     GET /page?at=…[&answer=no]       opens the sign-in page, answers it, and says where it led
///     GET /end?device=…                ends an iPad of that name from the platform's side
@MainActor @Suite(.enabled(if: live["SEDER_LIVE"] != nil && stand != nil))
struct SederLiveStudentTests {
    nonisolated struct Has: Decodable, Sendable {
        struct Course: Decodable, Sendable { let id: UUID, name: String, files: [UUID] }
        struct Lesson: Decodable, Sendable { let id: UUID, title: String, topic: String, room: String, starts: Date, ends: Date, material: [UUID] }
        struct File: Decodable, Sendable { let id: UUID, title: String, bytes: Int, sha256: String, pages: Int }
        struct Due: Decodable, Sendable { let title: String, due: Date, material: UUID }
        struct Exam: Decodable, Sendable { let label: String, day: String, time: String }
        /// The first has everything but one file. The second has nothing but that file.
        let courses: [Course]
        /// The one lesson of the week that is held. Another was cancelled, and one moved to next week.
        let lesson: Lesson
        /// `bare` is in the lists and has no PDF.
        let pdf: File, deck: File, bare: UUID
        let due: Due, exam: Exam
    }

    private let origin: URL
    private let has: Has
    init() async throws {
        origin = try #require(SederConnection.address(live["SEDER_LIVE"]), "the address is not one the app takes")
        has = try PenAPI.decoder.decode(Has.self, from: await Self.ask("has"))
    }

    @discardableResult private nonisolated static func ask(_ what: String, _ with: [String: String] = [:]) async throws -> Data {
        let query = with.map { "\($0)=\(PenAPI.escaped($1))" }.joined(separator: "&")
        let url = try #require(URL(string: "\(stand!)/\(what)?\(query)"))
        let (data, response) = try await URLSession.shared.data(from: url)
        try #require((response as? HTTPURLResponse)?.statusCode == 200, "the student's helper did not do it: \(what)")
        return data
    }

    /// The student in the platform's own page.
    private nonisolated static func student(_ answer: String = "yes") -> SederConnection.Browser {
        { page in
            let led = String(decoding: try await ask("page", ["at": page.absoluteString, "answer": answer]), as: UTF8.self)
            return try #require(URL(string: led), "the page led nowhere")
        }
    }

    /// Signed in by the app's own code, as an iPad of this name.
    private func signedIn(_ device: String) async throws -> (connection: SederConnection, api: PenAPI, library: URL, vault: TokenVault) {
        let library = tempDirectory(), (vault, held) = TokenVault.memory()
        let connection = SederConnection(address: origin, library: library, vault: vault)
        try await connection.signIn(device: device, browser: Self.student())
        let token = try #require(held.withLock { $0 })
        return (connection, PenAPI(origin: origin, token: token.token), library, vault)
    }

    // MARK: Signing in and out

    @Test func aCodeIsTradedOnceAndOnlyByWhoAskedForIt() async throws {
        let (verifier, state) = (SederConnection.random(), SederConnection.random()), nobody = PenAPI(origin: origin)
        let page = SederConnection.page(at: origin, verifier: verifier, state: state, device: "iPad של ש׳ + 1")
        let code = try #require(try SederConnection.code(in: await Self.student()(page), state: state), "no code came back")
        let token = try await nobody.trade(code: code, verifier: verifier, device: "iPad של ש׳ + 1")
        let me = try await PenAPI(origin: origin, token: token.token).me()
        #expect(me.account == token.account)
        await #expect(throws: PenError.signedOut) { try await nobody.trade(code: code, verifier: verifier, device: "iPad") }

        let other = try #require(try SederConnection.code(in: await Self.student()(page), state: state))
        await #expect(throws: PenError.signedOut) { try await nobody.trade(code: other, verifier: SederConnection.random(), device: "iPad") }
        #expect(try await PenAPI(origin: origin, token: token.token).me() == me, "a refused trade ended the iPad that is connected")
    }

    @Test func notNowChangesNothing() async throws {
        let connection = SederConnection(address: origin, library: tempDirectory(), vault: TokenVault.memory().vault)
        await #expect(throws: CancellationError.self) { try await connection.signIn(device: "iPad", browser: Self.student("no")) }
        #expect(connection.state == .signedOut)
    }

    @Test func signingOutEndsTheTokenOnThePlatform() async throws {
        let (connection, api, library, vault) = try await signedIn("יוצא")
        _ = try await connection.whoAmI()
        // The same iPad's token, held by a second connection that does not hear of the signing out.
        let token = try #require(try vault.read())
        let stale = SederConnection(address: origin, library: library, vault: TokenVault.memory(token).vault)
        #expect(connection.state == .connected && stale.state == .connected)
        await connection.signOut()
        #expect(connection.state == .signedOut)
        await #expect(throws: PenError.signedOut) { try await api.me() }
        await #expect(throws: PenError.signedOut) { try await api.today() }
        await #expect(throws: PenError.signedOut) { try await stale.whoAmI() }
        #expect(stale.state == .needsSignIn)
    }

    @Test func anIPadEndedOnThePlatformAsksToSignInAgain() async throws {
        let (connection, _, _, vault) = try await signedIn("אבד"), (other, _, _, _) = try await signedIn("נשאר")
        _ = try await connection.whoAmI()
        try await Self.ask("end", ["device": "אבד"])
        await #expect(throws: PenError.signedOut) { try await connection.ask { try await $0.today() } }
        #expect(connection.state == .needsSignIn)
        #expect(try vault.read() == nil)
        _ = try await other.whoAmI()
        #expect(other.state == .connected)
        // The same student, the same iPad: connected again.
        try await connection.signIn(device: "אבד", browser: Self.student())
        _ = try await connection.whoAmI()
        #expect(connection.state == .connected)
    }

    // MARK: Reading

    @Test func theDayAndEveryFileAreRead() async throws {
        let api = try await signedIn("קורא").api
        let me = try await api.me(), today = try await api.today()
        #expect(Set(me.courses.map(\.id)) == Set(has.courses.map(\.id)) && Set(me.courses.map(\.name)) == Set(has.courses.map(\.name)))
        #expect(me.can.material && !me.institution.name.isEmpty && me.courses.allSatisfy { 1...6 ~= $0.colour })

        #expect(abs(today.now.timeIntervalSinceNow) < 120)
        #expect(today.lessons.count == 1, "the cancelled lesson and the one that was moved are not of this week")
        let lesson = try #require(today.lessons.first)
        #expect(lesson.id == has.lesson.id && lesson.course == has.courses[0].id && lesson.kind == .lecture)
        #expect(lesson.title == has.lesson.title && lesson.topic == has.lesson.topic && lesson.room == has.lesson.room)
        #expect(lesson.starts == has.lesson.starts && lesson.ends == has.lesson.ends)
        #expect(Set(lesson.material.map(\.id)) == Set(has.lesson.material) && lesson.material.allSatisfy { $0.lesson == lesson.id })

        let due = try #require(today.due.first)
        #expect(today.due.count == 1 && due.title == has.due.title && due.course == has.courses[0].id && due.material == has.due.material)
        #expect(abs((due.due ?? .distantPast).timeIntervalSince(has.due.due)) < 60)
        #expect(today.exams == [.init(course: has.courses[0].id, label: has.exam.label, day: has.exam.day, time: has.exam.time)])

        for course in has.courses {
            var (found, parts, next) = ([PenFile](), 0, String?.none)
            repeat {
                let part = try await api.material(course: course.id, after: next)
                (found, parts, next) = (found + part.items, parts + 1, part.next)
            } while next != nil && parts < 10
            #expect(found.map(\.id) == course.files, "every file, once, the newest first")
            #expect(parts == (course.files.count > 50 ? 2 : 1))
            #expect(found.allSatisfy { $0.course == course.id && $0.kind != .other && $0.title != "" })
        }
        await #expect(throws: PenError.notFound) { try await api.material(UUID()) }
        await #expect(throws: PenError.notFound) { try await api.material(course: UUID()) }
    }

    @Test func aPDFAndADeckComeByteForByte() async throws {
        let api = try await signedIn("מוריד").api
        for file in [has.pdf, has.deck] {
            let material = try await api.material(file.id)
            #expect(material.title == file.title && material.mime == "application/pdf" && material.pages == file.pages)
            #expect(material.bytes == file.bytes && material.sha256 == file.sha256)
            #expect(try #require(material.expiresAt) > .now)
            let new = try await api.download(try #require(material.url))
            defer { try? FileManager.default.removeItem(at: new) }
            let bytes = try Data(contentsOf: new)
            #expect(bytes.count == file.bytes && SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() == file.sha256)
        }
        let bare = try await api.material(has.bare)
        #expect(bare.url == nil && bare.expiresAt == nil && bare.sha256 == nil && bare.bytes == nil && bare.mime == nil)
    }

    // MARK: The desk

    @Test func theLibraryFillsFromThePlatform() async throws {
        let library = tempDirectory(), settings = UserDefaults(suiteName: "live \(UUID())")!, (vault, held) = TokenVault.memory()
        let store = NotebookStore(directory: library)
        let source = LessonSource(isAllowed: { false }, ask: { false }, calendars: { [] }, lessons: { _, _ in [] })
        let lessons = LessonDesk(store: store, source: source, settings: settings)
        let desk = SederDesk(connection: SederConnection(address: origin, library: library, vault: vault), store: store, lessons: lessons, settings: settings)
        try await desk.connect(device: "שולחן", browser: Self.student())
        await desk.bringing?.value
        #expect(desk.isShown && desk.hasFiles)
        #expect(Set(store.subjects.map(\.name)) == Set(has.courses.map(\.name)))

        // A tap on the day's one lesson: its deck, in its course's subject.
        let card = try #require(lessons.today.first), lesson = try #require(desk.lesson(card))
        #expect(lessons.today.count == 1 && card.title == has.courses[0].name && card.start == has.lesson.starts)
        let opened = try #require(await desk.open(lesson, blank: PageStyle(paper: .grid)), "the lesson did not open")
        await store.imports[opened]?.task?.value
        let notebook = try #require(store.notebook(opened))
        #expect(notebook.pages.count == has.deck.pages && notebook.pages.allSatisfy { $0.background != nil })
        #expect(notebook.subject == desk.subject(of: has.courses[0].id)?.id)

        // The page of each course, one of its files, and the one that has no PDF.
        for course in has.courses {
            await desk.askFiles(of: course.id)
            #expect(desk.files(of: course.id)?.map(\.id) == course.files)
        }
        let written = try #require(await desk.open(has.pdf.id, title: has.pdf.title, of: has.courses[0].id))
        await store.imports[written]?.task?.value
        #expect(store.notebook(written)?.pages.count == has.pdf.pages)
        #expect(await desk.open(has.bare, title: "x", of: has.courses[1].id) == nil)
        #expect(desk.bare[has.bare] != nil && desk.failed.isEmpty && store.notebooks.count == 2)

        let dates = desk.dates()
        #expect(dates.count == 2 && dates.filter(\.isExam).map(\.date.day) == [has.exam.day])
        #expect(dates.first { !$0.isExam }.map { $0.date.title == has.due.title && $0.file == has.due.material } == true)

        let token = try #require(held.withLock { $0 })
        await desk.disconnect()
        await #expect(throws: PenError.signedOut) { try await PenAPI(origin: origin, token: token.token).me() }
        #expect(store.liveNotebooks.count == 2 && lessons.today.isEmpty)
        #expect(store.subjects.map(\.name) == [has.courses[0].name], "a subject that has nothing in it goes with the connection")
    }
}
