import CoreGraphics
import CryptoKit
import Foundation
@testable import SederNotebook

/// An answer of the platform as a real one gave it, with made-up names and links.
nonisolated func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Files/platform/\(name).json"))
}

/// A platform that is not there: it answers what a test tells it to, and remembers what it was
/// asked. Each has an address of its own, so tests that run side by side do not meet.
nonisolated final class StubPlatform: @unchecked Sendable {
    struct Asked: Sendable {
        let method: String
        let url: URL
        let headers: [String: String]
        let body: Data
        /// "PUT pages/…": what was asked, without the address every call begins with.
        var call: String { "\(method) \(url.path().replacingOccurrences(of: "/api/pen/v1/", with: ""))" }
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
    }
    enum Answer: Sendable {
        case status(Int, Data = Data(), [String: String] = [:])
        case redirect(URL)
        case noNetwork
        /// The test changes something, or waits, before the answer is there.
        case after(@Sendable () async -> Void, status: Int, Data = Data())
    }

    let origin: URL
    private let lock = NSLock()
    private var _asked: [Asked] = []
    private var _answer: @Sendable (Asked) -> Answer

    /// Every call that came, in order.
    var asked: [Asked] { lock.withLock { _asked } }
    var calls: [String] { asked.map(\.call) }

    init(_ answer: @escaping @Sendable (Asked) -> Answer = { _ in .status(204) }) {
        origin = URL(string: "https://\(UUID().uuidString.lowercased()).example")!
        _answer = answer
        StubProtocol.platforms.withLock { $0[origin.host()!] = self }
    }

    func answers(_ answer: @escaping @Sendable (Asked) -> Answer) { lock.withLock { _answer = answer } }
    func forget() { lock.withLock { _asked = [] } }

    var api: PenAPI { api(token: "spn_test") }
    func api(token: String?) -> PenAPI { PenAPI(origin: origin, token: token.map(Secret.init), session: Self.session) }

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }()

    fileprivate func ask(_ request: Asked) -> Answer {
        let answer = lock.withLock { _asked.append(request); return _answer }
        return answer(request)
    }

    /// The platform's own refusal, as it writes one.
    static func refusal(_ status: Int, _ code: String, _ more: [String: any Sendable] = [:], headers: [String: String] = [:]) -> Answer {
        let error = more.merging(["code": code, "message": "x", "requestId": "r"]) { mine, _ in mine }
        return .status(status, (try? JSONSerialization.data(withJSONObject: ["error": error])) ?? Data(), headers)
    }
}

nonisolated final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func withLock<T>(_ body: (inout Value) -> T) -> T { lock.withLock { body(&value) } }
}

private nonisolated final class StubProtocol: URLProtocol, @unchecked Sendable {
    static let platforms = Locked<[String: StubPlatform]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let platform = Self.platforms.withLock({ $0[url.host() ?? ""] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { body.append(contentsOf: buffer[..<count]) }
            stream.close()
        }
        let asked = StubPlatform.Asked(method: request.httpMethod ?? "", url: url, headers: request.allHTTPHeaderFields ?? [:], body: body)
        switch platform.ask(asked) {
        case .status(let status, let data, let headers): finish(url, status, data, headers)
        case .noNetwork: client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        case .redirect(let to):
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": to.absoluteString])!
            var next = request
            next.url = to
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            finish(url, 302, Data(), ["Location": to.absoluteString])
        case .after(let wait, let status, let data):
            // The class under it is not Sendable; nothing else here touches it while the answer waits.
            nonisolated(unsafe) let me = self
            Task { await wait(); me.finish(url, status, data, [:]) }
        }
    }

    private func finish(_ url: URL, _ status: Int, _ data: Data, _ headers: [String: String]) {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Everything there is under a folder, by its path in it.
nonisolated func files(under folder: URL) -> [String] {
    (FileManager.default.enumerator(atPath: folder.path(percentEncoded: false))?.allObjects as? [String] ?? []).sorted()
}

/// The student signs in on the platform's page as `account`.
nonisolated func signs(in account: String) -> SederConnection.Browser {
    { page in
        let state = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
        return URL(string: "seder-notebook://connected?code=\(account)&state=\(state)")!
    }
}

/// A platform with one student's courses, as the saved answers have them. A test changes what it
/// says between one asking and the next.
nonisolated final class Campus: Sendable {
    static let statistics = UUID(uuidString: "79c43a77-eac1-4f08-9eb2-7d36c1d53759")!
    static let economics = UUID(uuidString: "8518973a-e9d1-40d7-b7ce-1bc02c49534f")!

    struct Says: Sendable {
        var me: PenMe
        var today: PenToday
        /// Of each course, the newest first.
        var files: [UUID: [PenFile]] = [:]
        /// A file that is not here has no PDF.
        var pdfs: [UUID: Data] = [:]
        /// The questions that wait. One that was opened waits no longer.
        var asks: [PenAsk] = []
        /// What the platform gives of a file that has no PDF.
        var originals: [UUID: (mime: String, data: Data)] = [:]
        /// Said to every download of an original.
        var insteadOfOriginal: StubPlatform.Answer?
        /// Said to every call but signing in and out.
        var instead: StubPlatform.Answer?
        /// Said to the calls that have these words in them.
        var refuses: (step: String, answer: StubPlatform.Answer)?
        /// Calls with these words in them are done, and their answer is lost on the way.
        var loses: String?
        /// The pages that were handed back: the sending each came in, and its revision.
        var pages: [String: (upload: String, revision: Int)] = [:]
        /// How many bytes each sending said it has, and the pictures that came.
        var places: [String: Int] = [:]
        var uploads: [String: Data] = [:]
        /// The pages of each question's answer.
        var answers: [UUID: [String]] = [:]

        // The accounts of the notebook alone. Who signs in with a code that begins with "snc_" gets one.
        /// Off, as the site is until they are opened.
        var hasNotebookAccounts = true
        var notebook = NotebookMe(name: "שם לדוגמה", address: "student@example.com", seder: NotebookMe.Seder.none)
        /// The keys that work.
        var keys: Set<String> = []
        /// Said to every call of these accounts.
        var insteadOfNotebook: StubPlatform.Answer?
    }
    let says: Locked<Says>
    let platform = StubPlatform()

    init() throws {
        let says = Locked(Says(me: try PenAPI.decoder.decode(PenMe.self, from: fixture("me")),
                               today: try PenAPI.decoder.decode(PenToday.self, from: fixture("today"))))
        self.says = says
        restore()
    }

    /// It answers again, after a test had something else answer.
    func restore() {
        platform.answers { [says, origin = platform.origin] asked in
            says.withLock {
                let answer = Self.answer(asked, &$0, origin)
                return $0.loses.map(asked.call.contains) == true ? .noNetwork : answer
            }
        }
    }

    /// The courses, by name and colour. Those of the saved answers have their ids first.
    func has(courses: [(id: UUID, name: String, colour: Int)]) {
        says.withLock { $0.me = PenMe(account: $0.me.account, institution: $0.me.institution, courses: courses.map { .init(id: $0.id, name: $0.name, colour: $0.colour) }, can: $0.me.can) }
    }

    func has(lessons: [PenToday.Lesson]? = nil, due: [PenToday.Due]? = nil, exams: [PenToday.Exam]? = nil) {
        says.withLock { $0.today = PenToday(now: $0.today.now, lessons: lessons ?? $0.today.lessons, due: due ?? $0.today.due, exams: exams ?? $0.today.exams) }
    }

    /// The saved questions, in a course this student has: one that takes pages back, and one that does not.
    static func asks() throws -> [PenAsk] {
        let saved = String(decoding: try fixture("asks"), as: UTF8.self)
            .replacingOccurrences(of: "6f0f6c1e-3b0c-4c59-9d2a-0f1f3a5b7c01", with: statistics.uuidString)
        return try PenAPI.decoder.decode(PenList<PenAsk>.self, from: Data(saved.utf8)).items
    }

    private static func answer(_ asked: StubPlatform.Asked, _ says: inout Says, _ origin: URL) -> StubPlatform.Answer {
        let parts = (asked.call.split(separator: " ").last ?? "").split(separator: "/").map(String.init)
        let id = parts.count > 1 ? UUID(uuidString: parts[1]) : nil
        if let call = asked.url.path().split(separator: "/api/notebook/v1/").first, asked.url.path().hasPrefix("/api/notebook/v1/") {
            return notebook("\(asked.method) \(call)", key: String((asked.headers["Authorization"] ?? "").dropFirst(7)), &says)
        }
        switch (asked.method, parts.first) {
        case ("POST", "token"):
            let account = asked.json["code"] as? String ?? ""
            if account.hasPrefix("snc_") {
                says.keys.insert("snb_\(account.dropFirst(4))")
                return .status(200, Data(#"{"token":"snb_\#(account.dropFirst(4))","kind":"notebook"}"#.utf8))
            }
            return .status(200, Data(#"{"token":"spn_\#(account)","account":"\#(account)"}"#.utf8))
        case ("DELETE", "token"): return .status(204)
        case _ where says.instead != nil: return says.instead ?? .noNetwork
        case _ where says.refuses.map { asked.call.contains($0.step) } == true: return says.refuses?.answer ?? .noNetwork
        case ("GET", "me"): return json(says.me)
        case ("GET", "today"): return json(says.today)
        case ("GET", "asks"):
            struct Part: Encodable { let items: [PenAsk] }
            return json(Part(items: says.asks))
        case ("POST", "asks") where parts.last == "opened":
            guard says.asks.contains(where: { $0.id == id }) else { break }
            says.asks.removeAll { $0.id == id }
            return .status(204)
        case ("GET", "courses"):
            guard let id, let files = says.files[id] else { break }
            struct Part: Encodable { let items: [PenFile], next: String? }
            let from = Int(URLComponents(url: asked.url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "after" }?.value ?? "") ?? 0
            return json(Part(items: Array(files.dropFirst(from).prefix(50)), next: from + 50 < files.count ? "\(from + 50)" : nil))
        case ("GET", "material"):
            guard let id, let file = (says.today.lessons.flatMap(\.material) + says.files.values.joined()).first(where: { $0.id == id }) else { break }
            var answer = (try? JSONSerialization.jsonObject(with: PenAPI.encoder.encode(file))) as? [String: Any] ?? [:]
            if let pdf = says.pdfs[id] {
                answer.merge(["url": "\(origin)/pdf/\(id)", "sha256": hash(of: pdf),
                              "bytes": pdf.count, "mime": "application/pdf", "expiresAt": "2099-01-01T00:00:00Z"]) { $1 }
            }
            if let original = says.originals[id] {
                answer["original"] = ["mime": original.mime, "bytes": original.data.count, "sha256": hash(of: original.data),
                                      "url": "\(origin)/original/\(id)", "expiresAt": "2099-01-01T00:00:00Z"] as [String: any Sendable]
            }
            return .status(200, (try? JSONSerialization.data(withJSONObject: answer)) ?? Data())
        case ("PUT", "pages"):
            guard let upload = asked.json["upload"] as? String, let bytes = asked.json["bytes"] as? Int, let revision = asked.json["revision"] as? Int,
                  asked.json["ask"] is String, asked.json["base"] != nil else { return StubPlatform.refusal(400, "SDR-PEN-007") }
            if says.pages[parts[1]]?.upload == upload { return .status(200, Data(#"{"have":true}"#.utf8)) }
            guard bytes <= 12_000_000 else { return StubPlatform.refusal(413, "SDR-PEN-006") }
            if let had = says.pages[parts[1]], had.revision != asked.json["base"] as? Int { return StubPlatform.refusal(409, "SDR-PEN-005", ["revision": had.revision]) }
            says.places[upload] = bytes
            return .status(200, Data(#"{"url":"\#(origin)/put/picture/\#(upload)","headers":{"Content-Type":"image/png"},"revision":\#(revision)}"#.utf8))
        case ("PUT", "put"):
            guard says.places[parts[2]] == asked.body.count, asked.headers["Content-Type"] == "image/png" else { return .status(400) }
            says.uploads[parts[2]] = asked.body
            return .status(200)
        case ("POST", "pages"):
            guard let upload = asked.json["upload"] as? String, let revision = asked.json["revision"] as? Int, asked.json["size"] is [String: Any],
                  asked.json["ask"] is String, asked.json["changedAt"] is String, asked.json["base"] != nil else { return StubPlatform.refusal(400, "SDR-PEN-007") }
            if says.pages[parts[1]]?.upload == upload { return .status(200, Data("{}".utf8)) }
            guard says.uploads[upload] != nil else { return StubPlatform.refusal(409, "SDR-PEN-008") }
            if let had = says.pages[parts[1]], had.revision != asked.json["base"] as? Int { return StubPlatform.refusal(409, "SDR-PEN-005", ["revision": had.revision]) }
            says.pages[parts[1]] = (upload, revision)
            return .status(200, Data("{}".utf8))
        case ("POST", "asks") where parts.last == "answer":
            let pages = asked.json["pages"] as? [String] ?? []
            guard let id, (1...30).contains(pages.count) else { return StubPlatform.refusal(400, "SDR-PEN-007") }
            let missing = pages.filter { says.pages[$0] == nil }
            if missing.isEmpty { says.answers[id] = pages }
            return .status(200, (try? JSONSerialization.data(withJSONObject: ["missing": missing])) ?? Data())
        case ("GET", "original"): if let id, let original = says.originals[id] { return says.insteadOfOriginal ?? .status(200, original.data) }
        case ("GET", "pdf"): if let id, let pdf = says.pdfs[id] { return .status(200, pdf) }
        default: break
        }
        return StubPlatform.refusal(404, "SDR-PEN-004")
    }

    private static func notebook(_ call: String, key: String, _ says: inout Says) -> StubPlatform.Answer {
        if let instead = says.insteadOfNotebook { return instead }
        // Closed is said before anyone is looked at. Going away is never closed.
        if call == "GET me", !says.hasNotebookAccounts { return StubPlatform.refusal(403, "SDR-PEN-002") }
        guard says.keys.contains(key) else { return StubPlatform.refusal(401, "SDR-PEN-001") }
        switch call {
        case "GET me": return json(says.notebook)
        case "DELETE token": says.keys.remove(key)
        case "DELETE account": says.keys = []
        default: return StubPlatform.refusal(404, "SDR-PEN-004")
        }
        return .status(204)
    }

    /// The calls that a key of the other kind of account went with.
    var mixed: [String] {
        platform.asked.filter { asked in
            guard let key = asked.headers["Authorization"] else { return false }
            return key.contains("snb_") != asked.url.path().hasPrefix("/api/notebook/v1/")
        }.map(\.call)
    }

    static func hash(of data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    private static func json(_ value: some Encodable) -> StubPlatform.Answer { .status(200, (try? PenAPI.encoder.encode(value)) ?? Data()) }
}

/// A PDF of so many slides, one at least: CoreGraphics gives a blank page to a PDF nothing was drawn in.
/// No two are the same file.
nonisolated func testPDF(_ slides: Int) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 1280, height: 720)
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
    for _ in 0..<slides {
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: .random(in: 0...1), alpha: 1))
        context.fill(box)
        context.endPDFPage()
    }
    context.closePDF()
    return data as Data
}

/// Makes the pages of an original as a test tells it to, and remembers of what.
@MainActor final class PageMaker {
    private(set) var asked: [String] = []
    private(set) var made: [URL] = []
    /// In place of a PDF of two slides.
    var bytes: Data?
    var fails: (any Error)?
    /// What happens while the pages are being made.
    var meanwhile: () async -> Void = {}

    func pages(of original: URL) async throws -> URL {
        asked.append(original.lastPathComponent)
        await meanwhile()
        if let fails { throw fails }
        let url = FileManager.default.temporaryDirectory.appending(path: "made-\(UUID()).pdf")
        try (bytes ?? testPDF(2)).write(to: url)
        made.append(url)
        return url
    }
}

/// A student's iPad over a made-up platform, an hour before the first of the day's lessons.
@MainActor final class StudentIPad {
    let campus: Campus
    let library = tempDirectory()
    let settings = UserDefaults(suiteName: "platform \(UUID())")!
    let held: Locked<PenToken?>
    let maker = PageMaker()
    /// How often the system was asked to let the app run on, and how often that was ended.
    let seconds = Locked((begun: 0, ended: 0))
    /// The keys of an account of the notebook alone.
    let keys: Locked<NotebookAccount.Keys?>
    private let vault: (TokenVault, Vault<NotebookAccount.Keys>)
    private let calendar: [Lesson]
    private let clock = Locked(Date(timeIntervalSince1970: 1_798_096_500)) // 2026-12-24, 07:15 in Greenwich
    private(set) var store: NotebookStore
    private(set) var lessons: LessonDesk
    private(set) var desk: SederDesk

    /// `calendar`: the lessons the iPad's own calendar has.
    init(calendar: [Lesson] = []) throws {
        campus = try Campus()
        self.calendar = calendar
        let (platform, notebook) = (TokenVault.memory(), Vault<NotebookAccount.Keys>.memory())
        (held, keys, vault) = (platform.held, notebook.held, (platform.vault, notebook.vault))
        settings.set(!calendar.isEmpty, forKey: "lessons.on")
        (store, lessons, desk) = Self.launch(library, campus, vault, calendar, settings, clock, maker, seconds)
    }

    /// The app is closed, and opened again.
    func relaunch() { (store, lessons, desk) = Self.launch(library, campus, vault, calendar, settings, clock, maker, seconds) }

    private static func launch(_ library: URL, _ campus: Campus, _ vault: (TokenVault, Vault<NotebookAccount.Keys>), _ calendar: [Lesson], _ settings: UserDefaults,
                               _ clock: Locked<Date>, _ maker: PageMaker, _ seconds: Locked<(begun: Int, ended: Int)>) -> (NotebookStore, LessonDesk, SederDesk) {
        let now = { clock.withLock { $0 } }
        let store = NotebookStore(directory: library)
        let source = LessonSource(isAllowed: { true }, ask: { true }, calendars: { [LessonCalendar(id: "c", title: "לימודים", account: "")] },
                                  lessons: { _, _ in calendar })
        let lessons = LessonDesk(store: store, source: source, settings: settings, now: now)
        let connection = SederConnection(address: campus.platform.origin, library: library, vault: vault.0, notebookVault: vault.1, session: StubPlatform.session, now: now)
        return (store, lessons, SederDesk(connection: connection, store: store, lessons: lessons, settings: settings, now: now, pages: { try await maker.pages(of: $0) }, seconds: {
            seconds.withLock { $0.begun += 1 }
            return { seconds.withLock { $0.ended += 1 } }
        }))
    }

    func wait(minutes: Double) { clock.withLock { $0 += minutes * 60 } }

    /// The student signs in, and everything that comes by itself has come.
    func connect(as account: String = "one") async throws {
        try await desk.connect(device: "iPad", browser: signs(in: account))
        await desk.bringing?.value
    }

    /// The app comes to the front.
    func front(anyway: Bool = false) async {
        await desk.refresh(anyway: anyway)
        await desk.bringing?.value
    }

    /// The pages of a notebook, once all of them are in it.
    func pages(_ notebook: UUID?) async -> [Page] {
        guard let notebook else { return [] }
        await store.imports[notebook]?.task?.value
        return (store.notebook(notebook)?.pages ?? []).filter { $0.deletedAt == nil }
    }

    func subject(_ course: UUID) -> Subject? { desk.subject(of: course) }

    /// The lesson behind each card of the day that the platform gave.
    var today: [PenToday.Lesson] { lessons.today.compactMap(desk.lesson) }
}
