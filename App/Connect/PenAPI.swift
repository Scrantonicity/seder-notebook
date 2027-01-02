import Foundation

/// The calls between the notebook and the learning platform, one function each. What is in a
/// notebook goes out only through `put` and `upload`, and only from `SederAnswers.swift`: the pages of a
/// question, when the student hands it back.
/// A call asks once and answers, or throws a `PenError`; when to ask again is its caller's to decide.
///
/// What comes back is read as builds of any age must read it: a field this build does not know
/// is ignored, and a value it does not know in a closed list is `.other`.
///
/// A plain value with no actor of its own: whoever calls it waits where they are.
nonisolated struct PenAPI: Sendable {
    /// The platform's address: scheme, host and, on a developer's machine, a port.
    let origin: URL
    /// Nil only while signing in.
    let token: Secret?
    let session: URLSession
    /// For what nobody waits for: only on a network that is not paid by use, and not with Low Data Mode on.
    var isQuiet = false
    fileprivate var base = "api/pen/v1"

    init(origin: URL, token: Secret? = nil, session: URLSession = PenAPI.ownSession) {
        (self.origin, self.token, self.session) = (origin, token, session)
    }

    /// Nothing of an answer is left on disk: no cache (an answer holds signed links) and no cookies.
    static let ownSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration)
    }()

    // MARK: Signing in

    /// Trades the code the sign-in page gave for this iPad's own key, of either kind of account.
    func trade(code: String, verifier: String, device: String) async throws -> PenTrade {
        try await answer("POST", "token", body: ["code": code, "verifier": verifier, "device": device])
    }

    /// Ends this iPad's token on the platform.
    func endToken() async throws { try await delete("token") }

    fileprivate func delete(_ path: String) async throws { _ = try await ask("DELETE", path, after: nil, body: NoBody?.none) }

    // MARK: Reading

    func me() async throws -> PenMe { try await answer("GET", "me") }

    func today() async throws -> PenToday { try await answer("GET", "today") }

    /// A course's files, newest first, a part at a time. `after` is the `next` of the part before.
    func material(course: UUID, after: String? = nil) async throws -> PenList<PenFile> {
        try await answer("GET", "courses/\(wire(course))/material", after: after)
    }

    func material(_ id: UUID) async throws -> PenMaterial { try await answer("GET", "material/\(wire(id))") }

    /// The questions that wait to be solved by hand, the newest first.
    func asks() async throws -> PenList<PenAsk> { try await answer("GET", "asks") }

    /// The question has its page: it waits no longer. Saying so again changes nothing.
    func opened(_ ask: UUID) async throws { _ = try await self.ask("POST", "asks/\(wire(ask))/opened", after: nil, body: NoBody?.none) }

    // MARK: Handing back

    /// Asks where to put a page's picture. Nil when this very sending is already the page on the
    /// site. Nothing changes there before `done`.
    func put(_ page: PenPut, as id: String) async throws -> PenPlace? {
        struct Said: Decodable { let have: Bool?, url: URL?, headers: [String: String]? }
        let said: Said = try await answer("PUT", "pages/\(id)", body: page)
        if said.have == true { return nil }
        guard let url = said.url else { throw PenError.unreadable }
        return PenPlace(url: url, headers: said.headers)
    }

    /// The picture, straight to where `put` said. The token does not go there.
    func upload(_ data: Data, to place: PenPlace) async throws {
        try checkLink(place.url)
        var request = URLRequest(url: place.url)
        hush(&request)
        request.httpMethod = "PUT"
        for (name, value) in place.headers ?? [:] { request.setValue(value, forHTTPHeaderField: name) }
        let (_, response) = try await reached { try await session.upload(for: request, from: data, delegate: NoRedirect.one) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw status == 413 ? PenError.tooLarge : .other(status: status, code: nil) }
    }

    /// The picture is there: it takes the place of the page the site had.
    func done(_ page: PenDone, as id: String) async throws { _ = try await ask("POST", "pages/\(id)/done", after: nil, body: page) }

    /// These pages are the answer to the question, in place of an earlier one. Gives the pages the
    /// site does not have: with one of them, nothing was taken.
    func answer(_ ask: UUID, pages: [String]) async throws -> [String] {
        let taken: PenTaken = try await answer("POST", "asks/\(wire(ask))/answer", body: ["pages": pages])
        return taken.missing
    }

    /// The bytes behind a signed link, in a temporary file that is the caller's to move or remove.
    func download(_ link: URL) async throws -> URL {
        try checkLink(link)
        var request = URLRequest(url: link)
        hush(&request)
        let (file, response) = try await reached { try await session.download(for: request) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            try? FileManager.default.removeItem(at: file)
            throw PenError.other(status: status, code: nil)
        }
        return file
    }

    // MARK: One request

    private struct NoBody: Encodable {}

    fileprivate func answer<Answer: Decodable>(_ method: String, _ path: String, after: String? = nil) async throws -> Answer {
        try await answer(method, path, after: after, body: NoBody?.none)
    }

    private func answer<Answer: Decodable>(_ method: String, _ path: String, after: String? = nil, body: (some Encodable)?) async throws -> Answer {
        let data = try await ask(method, path, after: after, body: body)
        do { return try Self.decoder.decode(Answer.self, from: data) } catch { throw PenError.unreadable }
    }

    private func ask(_ method: String, _ path: String, after: String?, body: (some Encodable)?) async throws -> Data {
        // The two kinds of account never mix: a key does not leave for the calls of the other kind.
        if let token, token.isOfNotebook != (base == NotebookAPI.base) { throw PenError.badRequest }
        var url = origin.appending(path: "\(base)/\(path)")
        if let after {
            url = URL(string: "\(url.absoluteString)?after=\(Self.escaped(after))") ?? url
        }
        var request = URLRequest(url: url)
        hush(&request)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token.value)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try Self.encoder.encode(body)
        }
        let (data, response) = try await reached { try await session.data(for: request, delegate: NoRedirect.one) }
        guard let response = response as? HTTPURLResponse else { throw PenError.unreadable }
        guard (200..<300).contains(response.statusCode) else { throw PenError(response, body: data) }
        return data
    }

    private func hush(_ request: inout URLRequest) {
        request.allowsExpensiveNetworkAccess = !isQuiet
        request.allowsConstrainedNetworkAccess = !isQuiet
    }

    /// No answer at all is `.offline`; a call that was cancelled says so and is no failure. A
    /// download that found no room on the iPad is not a matter of the network.
    private func reached<T>(_ call: () async throws -> T) async throws -> T {
        do { return try await call() } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if let code = (error as? URLError)?.code, [.cannotWriteToFile, .cannotCreateFile, .cannotMoveFile].contains(code) { throw ImportError.noSpace }
            throw PenError.offline
        }
    }

    /// A signed link is followed only over the same kind of connection as the platform itself.
    private func checkLink(_ link: URL) throws {
        guard link.scheme == "https" || link.scheme == origin.scheme, link.host() != nil else { throw PenError.unreadable }
    }

    private func wire(_ id: UUID) -> String { id.uuidString.lowercased() }

    /// For a value in an address. Everything but letters, digits and -._~ is escaped: a "+" left
    /// as it is reads as a space there.
    static func escaped(_ value: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let format = ISO8601DateFormatter() // any zone; with or without parts of a second
            if let date = format.date(from: text) { return date }
            format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = format.date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a time"))
        }
        return decoder
    }()

    /// The platform answers where it is asked. An answer that sends the call on to another
    /// address (a network's sign-in page does) is not followed, and the token does not go along.
    /// Written with its completion handler: the compiler crashes on the `async` form of this method.
    nonisolated final class NoRedirect: NSObject, URLSessionTaskDelegate {
        static let one = NoRedirect()

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}

/// The calls of an account of the notebook alone. They are not the platform's: this account has no
/// courses, and its key opens nothing there.
nonisolated struct NotebookAPI: Sendable {
    fileprivate static let base = "api/notebook/v1"
    private var api: PenAPI

    init(origin: URL, token: Secret? = nil, session: URLSession = PenAPI.ownSession) {
        api = PenAPI(origin: origin, token: token, session: session)
        api.base = Self.base
    }

    func me() async throws -> NotebookMe { try await api.answer("GET", "me") }

    /// Ends this iPad's key there. The account stays.
    func endKey() async throws { try await api.delete("token") }

    /// Deletes the account there, at once.
    func deleteAccount() async throws { try await api.delete("account") }

    /// Whether the platform has these accounts open. While it is closed it says so to everyone;
    /// once open, it asks whoever brings no key to sign in.
    func isOpen() async -> Bool {
        do { _ = try await me() } catch PenError.signedOut { return true } catch {}
        return false
    }
}

/// Why a call did not do what was asked. Down to `tooOften` they are the platform's own answers, known
/// by the code in the body and not by the status alone: a campus network's sign-in page can
/// answer 401 or 404 too, and that must not sign anyone out or drop anything.
nonisolated enum PenError: Error, Equatable {
    /// No token, or one that ended. Nothing is asked again until the student signs in.
    case signedOut
    /// The institution does not have this open.
    case closedByInstitution
    /// The student has not agreed to this yet. `scope` names what.
    case consentMissing(scope: String?)
    /// Not there, or not theirs; never said which.
    case notFound
    /// The request itself is wrong: a fault of this app, not to be repeated.
    case badRequest
    /// The site has another revision of the page than the one this iPad knew of, and which. The one here stays as it is.
    case newerThere(revision: Int?)
    /// The page's picture did not get to the site, or not whole: it is sent again.
    case noFile
    /// A file of the page is over the platform's limit.
    case tooLarge
    /// Too often. Nothing is asked again for that many seconds.
    case tooOften(retryAfter: TimeInterval)
    /// No answer came.
    case offline
    /// An answer came that is not the platform's, or that this build cannot read.
    case unreadable
    /// Any other refusal.
    case other(status: Int, code: String?)

    /// The scope of the consent to hand pages back.
    static let handingBack = "pen_pages"

    init(_ response: HTTPURLResponse, body: Data) {
        struct Body: Decodable {
            struct Refusal: Decodable {
                let code: String
                let scope: String?
                let revision: Int?
            }
            let error: Refusal
        }
        let refusal = (try? JSONDecoder().decode(Body.self, from: body))?.error
        switch refusal?.code {
        case "SDR-PEN-001": self = .signedOut
        case "SDR-PEN-002": self = .closedByInstitution
        case "SDR-PEN-003": self = .consentMissing(scope: refusal?.scope)
        case "SDR-PEN-004": self = .notFound
        case "SDR-PEN-005": self = .newerThere(revision: refusal?.revision)
        case "SDR-PEN-006": self = .tooLarge
        case "SDR-PEN-007": self = .badRequest
        case "SDR-PEN-008": self = .noFile
        case _ where response.statusCode == 429:
            self = .tooOften(retryAfter: Self.wait(response.value(forHTTPHeaderField: "Retry-After")))
        case let code: self = .other(status: response.statusCode, code: code)
        }
    }

    /// `Retry-After` is a number of seconds or a date. A minute when it is neither; never less
    /// than a second nor more than an hour, whatever it says.
    static func wait(_ header: String?, now: Date = .now) -> TimeInterval {
        let text = header?.trimmingCharacters(in: .whitespaces) ?? ""
        var seconds = TimeInterval(text)
        if seconds == nil {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = TimeZone(identifier: "GMT")
            format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            seconds = format.date(from: text)?.timeIntervalSince(now)
        }
        guard let seconds, seconds.isFinite else { return 60 }
        return min(max(1, seconds), 3600)
    }
}

/// A text that must not be seen: printing it, or anything that holds it, shows no part of it.
nonisolated struct Secret: Codable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let value: String

    /// Whether it is the key of an account of the notebook alone.
    var isOfNotebook: Bool { value.hasPrefix("snb_") }

    init(_ value: String) { self.value = value }
    init(from decoder: Decoder) throws { value = try decoder.singleValueContainer().decode(String.self) }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }

    var description: String { "(hidden)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
