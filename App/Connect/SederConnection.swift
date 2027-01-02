import CryptoKit
import Foundation
import Observation

/// Whether this iPad is connected to the learning platform, and as whom.
///
/// The notebook does not need it: every page is here with or without a connection, and nothing
/// that happens to the connection hides, changes or removes one. What the student wrote goes out
/// through it only when they hand a question back (`SederAnswers.swift`). A build that was given no address has none (`SederDesk`).
///
///     <library>/connection/connection.json       who is connected
///     <library>/connection/<account>/            what belongs to that account and to no other
///
/// The token is in the Keychain (`TokenVault`) and in neither.
@Observable
final class SederConnection {
    enum State: Equatable {
        case signedOut
        case connected
        /// The token ended. Everything is kept, and nothing is asked until the student signs in.
        case needsSignIn
        /// The institution does not have this open. Asked again when the app comes to the front.
        case closedByInstitution
    }

    private(set) var state: State
    /// A consent the platform asks for and the student has not given: its name. Not that of handing
    /// back, which is asked for where a page is handed back. Cleared when the
    /// app comes to the front, as they may have given it since.
    private(set) var missingConsent: String?

    @ObservationIgnored let address: URL
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let vault: TokenVault
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var token: PenToken?
    @ObservationIgnored private var record: Record?
    @ObservationIgnored private var isSigningIn = false

    private struct Record: Codable, Equatable {
        var version = 1
        var account: String
        /// Set while the institution has it closed, so that the next launch starts from there.
        var closed: Bool?
        /// The platform asked not to be asked before this.
        var quietUntil: Date?
    }

    /// `library` is the folder the notebooks are in.
    init(address: URL, library: URL, vault: TokenVault? = nil, session: URLSession = PenAPI.ownSession, now: @escaping () -> Date = { .now }) {
        (self.address, self.session, self.now) = (address, session, now)
        folder = library.appending(path: "connection", directoryHint: .isDirectory)
        self.vault = vault ?? .keychain(origin: address)
        state = .signedOut
        record = ConnectFile.read(Record.self, at: file)
        if record != nil {
            readToken()
        } else {
            // The Keychain outlives a deleted app. A token left by an earlier install is not used.
            try? self.vault.clear()
        }
    }

    /// The address this build was given (`SederAddress` in its Info.plist); it ships with none.
    static var builtInAddress: URL? { address(Bundle.main.object(forInfoDictionaryKey: "SederAddress") as? String) }

    /// Only an encrypted address, or this very machine in a build for development. Anything else is no address.
    static func address(_ text: String?) -> URL? {
        guard let text, let url = URL(string: text), let host = url.host(), !host.isEmpty, ["", "/"].contains(url.path()),
              url.query() == nil, url.fragment() == nil, url.user() == nil else { return nil }
        #if DEBUG
        if url.scheme == "http", host == "127.0.0.1" { return url }
        #endif
        return url.scheme == "https" ? url : nil
    }

    // MARK: Asking

    /// Every call to the platform goes through here: with the token of whoever is connected, and
    /// with what a refusal means for the whole connection learned from it. An answer that comes
    /// after someone else signed in, or after signing out, is dropped as a cancelled call.
    /// `quietly`: for what nobody waits for, and only on a network that costs nothing.
    func ask<Answer>(quietly: Bool = false, _ call: (PenAPI) async throws -> Answer) async throws -> Answer {
        guard let token, state == .connected || state == .closedByInstitution else { throw PenError.signedOut }
        // An hour at most: a clock that was set back is not to silence the app for days.
        if let wait = record?.quietUntil?.timeIntervalSince(now()), wait > 0, wait <= 3600 { throw PenError.tooOften(retryAfter: wait) }
        do {
            var api = PenAPI(origin: address, token: token.token, session: session)
            api.isQuiet = quietly
            let answer = try await call(api)
            guard self.token == token else { throw CancellationError() }
            return answer
        } catch {
            guard self.token == token else { throw CancellationError() }
            switch error as? PenError {
            case .signedOut:
                self.token = nil
                try? vault.clear()
                state = .needsSignIn
            case .consentMissing(let scope) where scope != PenError.handingBack:
                missingConsent = scope ?? ""
            case .tooOften(let wait):
                keep { $0.quietUntil = now().addingTimeInterval(min(wait, 3600)) }
            default: break
            }
            throw error
        }
    }

    /// What the platform says of the student, and with it whether the institution has this open.
    func whoAmI() async throws -> PenMe {
        if token == nil, state == .needsSignIn { readToken() } // a Keychain that did not answer at launch
        missingConsent = nil
        do {
            let me = try await ask { try await $0.me() }
            state = .connected
            keep { $0.closed = nil }
            return me
        } catch PenError.closedByInstitution {
            state = .closedByInstitution
            keep { $0.closed = true }
            throw PenError.closedByInstitution
        }
    }

    // MARK: Signing in and out

    /// Shows the platform's own page and comes back with its answer, `seder-notebook://connected?…`.
    typealias Browser = (URL) async throws -> URL

    /// Throws `CancellationError` when the student closed the page, and `NothingToConnect` when they
    /// signed in and nothing of theirs is there: nothing changed then.
    func signIn(device: String, browser: Browser) async throws {
        guard !isSigningIn else { throw CancellationError() }
        isSigningIn = true
        defer { isSigningIn = false }
        let (verifier, state) = (Self.random(), Self.random())
        let back = try await browser(Self.page(at: address, verifier: verifier, state: state, device: device))
        // Another app can claim the scheme and open it with a code of its own: only the answer to
        // the question just asked is taken.
        guard let code = try Self.code(in: back, state: state) else { throw PenError.unreadable }
        let new = try await PenAPI(origin: address, session: session).trade(code: code, verifier: verifier, device: device)
        let old = token
        (token, missingConsent) = (nil, nil)
        do {
            try vault.save(new)
            try write(Record(account: new.account))
        } catch {
            try? vault.clear()
            self.state = record == nil ? .signedOut : .needsSignIn
            await end(new)
            throw error
        }
        token = new
        self.state = .connected
        if let old { await end(old) }
    }

    /// Ends the token here at once, and on the platform when it can be reached. What belongs to the
    /// account stays on disk under its name, for when it signs in again.
    func signOut() async {
        guard state != .signedOut else { return }
        let old = token
        (token, record, missingConsent) = (nil, nil, nil)
        state = .signedOut
        // The file goes too, also when the Keychain does not answer: the next launch then clears it.
        try? vault.clear()
        try? FileManager.default.removeItem(at: file)
        if let old { await end(old) }
    }

    private func end(_ token: PenToken) async {
        try? await PenAPI(origin: address, token: token.token, session: session).endToken()
    }

    /// The sign-in page. The verifier itself is not in it, only its digest: whoever sees the code
    /// that comes back can do nothing with it. `v=2`: this build knows the answers of `NothingToConnect`.
    static func page(at address: URL, verifier: String, state: String, device: String) -> URL {
        var page = URLComponents(url: address.appending(path: "pen/start"), resolvingAgainstBaseURL: false)!
        page.percentEncodedQuery = "challenge=\(base64url(SHA256.hash(data: Data(verifier.utf8))))&state=\(state)&v=2&device=\(PenAPI.escaped(device))"
        return page.url!
    }

    /// The student signed in, and has nothing to connect: no account there, or an institution that did
    /// not open this. The page said so to them. It is no failure, and the app goes on without an account.
    enum NothingToConnect: String, Error { case noAccount = "no_account", notOpen = "not_open" }

    /// Throws `CancellationError` when the student chose not to connect now, or `NothingToConnect`.
    static func code(in url: URL, state: String) throws -> String? {
        guard url.scheme?.lowercased() == "seder-notebook", url.host() == "connected",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.filter({ $0.name == "state" }).map(\.value) == [state] else { return nil }
        let errors = items.filter { $0.name == "error" }.compactMap(\.value)
        if errors.contains("access_denied") { throw CancellationError() }
        if let nothing = errors.compactMap(NothingToConnect.init).first { throw nothing }
        let codes = items.filter { $0.name == "code" }.compactMap(\.value)
        return codes.count == 1 && !codes[0].isEmpty ? codes[0] : nil
    }

    /// 256 bits, as 43 letters that need no escaping.
    static func random() -> String { SymmetricKey(size: .bits256).withUnsafeBytes(base64url) }

    private static func base64url(_ bytes: some Sequence<UInt8>) -> String {
        Data(bytes).base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }

    // MARK: What is kept

    /// The folder of what belongs to whoever is connected, or was until their token ended. Nil
    /// when nobody is. Its name is made of the address and the account, so another account never
    /// finds the first one's, and the first finds its own when it comes back.
    var accountFolder: URL? {
        guard let record else { return nil }
        let name = SHA256.hash(data: Data("\(address.absoluteString)\n\(record.account)".utf8)).prefix(16)
        return folder.appending(path: name.map { String(format: "%02x", $0) }.joined(), directoryHint: .isDirectory)
    }

    private var file: URL { folder.appending(path: "connection.json") }

    private func readToken() {
        guard let record else { return }
        // A Keychain that does not answer says nothing of the token: it is asked again at the front.
        guard let found = try? vault.read(), found.account == record.account else { state = .needsSignIn; return }
        token = found
        state = record.closed == true ? .closedByInstitution : .connected
    }

    private func keep(_ change: (inout Record) -> Void) {
        guard var record else { return }
        let before = record
        change(&record)
        if record != before { try? write(record) }
    }

    private func write(_ record: Record) throws {
        self.record = record
        try ConnectFile.write(record, to: file)
    }
}

/// A file of the connection: JSON, written whole or not at all. One that cannot be read is set
/// aside and never written over.
nonisolated enum ConnectFile {
    /// Nil when there is none, or none that can be read.
    static func read<Value: Decodable>(_ type: Value.Type, at url: URL) -> Value? {
        guard let data = Data.kept(at: url) else { return nil }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        let aside = url.deletingLastPathComponent().appending(path: "\(url.lastPathComponent).corrupt-\(Int(Date.now.timeIntervalSince1970))")
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }

    static func write(_ value: some Encodable, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
