import Foundation
import Testing
@testable import SederNotebook

/// Who is connected, and what becomes of it: signing in, a token that ended, an institution that
/// closed, another account.
struct ConnectConnectionTests {
    let library = tempDirectory()

    /// A platform with accounts: the code says who signs in.
    private func platform(me: Locked<StubPlatform.Answer>? = nil) throws -> StubPlatform {
        let data = try fixture("me")
        return StubPlatform { asked in
            switch asked.call {
            case "POST token":
                let account = asked.json["code"] as? String ?? ""
                return .status(200, Data(#"{"token":"spn_\#(account)","account":"\#(account)"}"#.utf8))
            case "GET me": return me?.withLock { $0 } ?? .status(200, data)
            default: return .status(204)
            }
        }
    }

    private func connection(_ platform: StubPlatform, _ vault: TokenVault) -> SederConnection {
        SederConnection(address: platform.origin, library: library, vault: vault, session: StubPlatform.session)
    }

    @Test func onlyAnEncryptedAddressIsOne() {
        #expect(SederConnection.address("https://seder.example")?.host() == "seder.example")
        #expect(SederConnection.address("http://127.0.0.1:3000") != nil) // a build for development, as tests are
        for text in [nil, "", " ", "seder.example", "http://seder.example", "http://localhost:3000", "http://127.0.0.1.example", "https://", "https://a.example/path", "https://u@a.example",
                     "https://a.example?x=1", "ftp://a.example"] {
            #expect(SederConnection.address(text) == nil, "\(text ?? "nil")")
        }
    }

    @Test func signingInGivesATokenAndTheNextLaunchHasIt() async throws {
        let platform = try platform()
        let (vault, held) = TokenVault.memory()
        let first = connection(platform, vault)
        #expect(first.state == .signedOut)
        var page: URL?
        try await first.signIn(device: "iPad + עט") { url in page = url; return try await signs(in: "one")(url) }
        #expect(first.state == .connected && platform.calls == ["POST token"])
        #expect(try await first.whoAmI().courses.count == 2)
        #expect(held.withLock { $0 }?.account == "one")

        // The page was asked with the digest of the verifier, and the trade with the verifier itself.
        let asked = try #require(page.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        #expect(asked.path == "/pen/start" && asked.queryItems?.contains(URLQueryItem(name: "v", value: "2")) == true && asked.queryItems?.last?.value == "iPad + עט" && asked.percentEncodedQuery?.contains("%2B") == true)
        let verifier = try #require(platform.asked.first?.json["verifier"] as? String)
        #expect(verifier.count == 43 && page?.absoluteString.contains(verifier) == false)
        #expect(page == SederConnection.page(at: platform.origin, verifier: verifier,
                                             state: asked.queryItems?.first { $0.name == "state" }?.value ?? "", device: "iPad + עט"))

        let second = connection(platform, vault)
        #expect(second.state == .connected && second.accountFolder == first.accountFolder)
        // The token is in no file.
        for name in files(under: library) {
            let text = (try? String(contentsOf: library.appending(path: name), encoding: .utf8)) ?? ""
            #expect(!text.contains("spn_"), "\(name)")
        }
    }

    /// The sample of the standard this follows (RFC 7636, appendix B).
    @Test func theChallengeIsTheStandards() {
        let page = SederConnection.page(at: URL(string: "https://a.example")!, verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk", state: "s", device: "d")
        #expect(page.query()?.hasPrefix("challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&") == true)
        #expect(SederConnection.random() != SederConnection.random())
    }

    @Test func onlyTheAnswerToTheQuestionAskedIsTaken() async throws {
        #expect(try SederConnection.code(in: URL(string: "seder-notebook://connected?code=c&state=s")!, state: "s") == "c")
        for text in ["seder-notebook://connected?code=c&state=t", "seder-notebook://connected?code=c", "seder-notebook://connected?state=s",
                     "seder-notebook://ask?code=c&state=s", "https://connected?code=c&state=s", "seder-notebook://connected?code=&state=s",
                     "seder-notebook://connected?code=c&state=t&state=s", "seder-notebook://connected?code=c&code=d&state=s",
                     "seder-notebook://connected?error=access_denied&state=t", "seder-notebook://connected?error=no_account&state=t",
                     "seder-notebook://connected?error=not_open", "seder-notebook://connected?error=new_one&state=s"] {
            #expect(try SederConnection.code(in: URL(string: text)!, state: "s") == nil, "\(text)")
        }
        let platform = try platform()
        let connection = connection(platform, TokenVault.memory().vault)
        await #expect(throws: PenError.unreadable) {
            try await connection.signIn(device: "iPad") { _ in URL(string: "seder-notebook://connected?code=c&state=another")! }
        }
        await #expect(throws: CancellationError.self) { try await connection.signIn(device: "iPad") { _ in throw CancellationError() } }
        // "Not now", on the platform's page.
        await #expect(throws: CancellationError.self) {
            try await connection.signIn(device: "iPad") { page in
                URL(string: try await signs(in: "x")(page).absoluteString.replacingOccurrences(of: "code=x", with: "error=access_denied"))!
            }
        }
        // Signed in there, with nothing to connect: not a failure, and nothing changed here.
        for nothing in [SederConnection.NothingToConnect.noAccount, .notOpen] {
            await #expect(throws: nothing) {
                try await connection.signIn(device: "iPad") { page in
                    URL(string: try await signs(in: "x")(page).absoluteString.replacingOccurrences(of: "code=x", with: "error=\(nothing.rawValue)"))!
                }
            }
        }
        #expect(connection.state == .signedOut && platform.asked.isEmpty && files(under: library).isEmpty)
    }

    @Test func aTokenThatEndedStopsTheAskingAndKeepsEverything() async throws {
        let me = Locked(StubPlatform.Answer.status(200, try fixture("me")))
        let platform = try platform(me: me)
        let (vault, held) = TokenVault.memory()
        let connection = connection(platform, vault)
        try await connection.signIn(device: "iPad", browser: signs(in: "one"))
        let folder = try #require(connection.accountFolder)

        me.withLock { $0 = StubPlatform.refusal(401, "SDR-PEN-001") }
        await #expect(throws: PenError.signedOut) { try await connection.whoAmI() }
        #expect(connection.state == .needsSignIn && held.withLock { $0 } == nil && connection.accountFolder == folder)
        platform.forget()
        await #expect(throws: PenError.signedOut) { try await connection.whoAmI() }
        await #expect(throws: PenError.signedOut) { try await connection.ask { try await $0.today() } }
        #expect(platform.asked.isEmpty)
        // The next launch knows it too, and the same account signing in finds what was its.
        let next = self.connection(platform, vault)
        #expect(next.state == .needsSignIn)
        me.withLock { $0 = .status(200, (try? fixture("me")) ?? Data()) }
        try await next.signIn(device: "iPad", browser: signs(in: "one"))
        #expect(next.state == .connected && next.accountFolder == folder)
    }

    /// A network's own page, or no network, says nothing about the student.
    @Test func whatIsNotThePlatformsAnswerSignsNobodyOut() async throws {
        let me = Locked(StubPlatform.Answer.status(200, try fixture("me")))
        let connection = connection(try platform(me: me), TokenVault.memory().vault)
        try await connection.signIn(device: "iPad", browser: signs(in: "one"))
        for answer in [StubPlatform.Answer.status(401, Data("<html>".utf8)), .noNetwork, .status(500)] {
            me.withLock { $0 = answer }
            await #expect(throws: PenError.self) { try await connection.whoAmI() }
            #expect(connection.state == .connected)
        }
    }

    @Test func aClosedInstitutionIsAskedAgainAndOpensAgain() async throws {
        let me = Locked(StubPlatform.Answer.status(200, try fixture("me")))
        let platform = try platform(me: me)
        let (vault, _) = TokenVault.memory()
        let connection = connection(platform, vault)
        try await connection.signIn(device: "iPad", browser: signs(in: "one"))
        me.withLock { $0 = StubPlatform.refusal(403, "SDR-PEN-002") }
        await #expect(throws: PenError.closedByInstitution) { try await connection.whoAmI() }
        #expect(connection.state == .closedByInstitution)
        let next = self.connection(platform, vault)
        #expect(next.state == .closedByInstitution)
        me.withLock { $0 = .status(200, (try? fixture("me")) ?? Data()) }
        _ = try await next.whoAmI()
        #expect(next.state == .connected)
        #expect(self.connection(platform, vault).state == .connected)
    }

    @Test func aMissingConsentIsNamedUntilTheAppComesBack() async throws {
        let connection = connection(try platform(), TokenVault.memory().vault)
        try await connection.signIn(device: "iPad", browser: signs(in: "one"))
        await #expect(throws: PenError.self) { try await connection.ask { _ in throw PenError.consentMissing(scope: "course_material") } }
        #expect(connection.missingConsent == "course_material" && connection.state == .connected)
        _ = try await connection.whoAmI()
        #expect(connection.missingConsent == nil)
    }

    @Test func anotherAccountNeverMeetsTheFirstOnes() async throws {
        let platform = try platform()
        let (vault, held) = TokenVault.memory()
        let connection = connection(platform, vault)
        try await connection.signIn(device: "iPad", browser: signs(in: "one"))
        let first = try #require(connection.accountFolder)

        // A question the first one asked is answered after the second signed in: it is dropped.
        await #expect(throws: CancellationError.self) {
            try await connection.ask { api in
                try await connection.signIn(device: "iPad", browser: signs(in: "two"))
                return try await api.me()
            }
        }
        let second = try #require(connection.accountFolder)
        #expect(second != first && connection.state == .connected && held.withLock { $0 }?.account == "two")
        // The first one's token was ended with the first one's token.
        let ended = platform.asked.filter { $0.call == "DELETE token" }
        #expect(ended.map { $0.headers["Authorization"] } == ["Bearer spn_one"])
        // Its folder is under the name of nobody in particular.
        #expect(!first.path().contains("one"))
        try await connection.signIn(device: "iPad", browser: signs(in: "one"))
        #expect(connection.accountFolder == first)
    }

    @Test func signingOutEndsTheTokenHereAndThere() async throws {
        let platform = try platform()
        let (vault, held) = TokenVault.memory()
        let connection = connection(platform, vault)
        try await connection.signIn(device: "iPad", browser: signs(in: "one"))
        let folder = try #require(connection.accountFolder)
        try ConnectFile.write(["kept"], to: folder.appending(path: "x.json"))
        platform.forget()
        await connection.signOut()
        #expect(connection.state == .signedOut && connection.accountFolder == nil && held.withLock { $0 } == nil)
        #expect(platform.calls == ["DELETE token"] && platform.asked.first?.headers["Authorization"] == "Bearer spn_one")
        #expect(ConnectFile.read([String].self, at: folder.appending(path: "x.json")) == ["kept"])
        #expect(self.connection(platform, vault).state == .signedOut)
    }

    @Test func aTokenOfAnEarlierInstallIsNotUsed() throws {
        let (vault, held) = TokenVault.memory(PenToken(token: Secret("spn_old"), account: "old"))
        #expect(connection(try platform(), vault).state == .signedOut && held.withLock { $0 } == nil)
    }

    /// A Keychain that does not answer is asked again, and nobody is signed out for it.
    @Test func aKeychainThatDoesNotAnswerIsAskedAgain() async throws {
        let platform = try platform()
        try await connection(platform, TokenVault.memory().vault).signIn(device: "iPad", browser: signs(in: "one"))
        let fails = Locked(true)
        let (_, held) = TokenVault.memory(PenToken(token: Secret("spn_one"), account: "one"))
        let vault = TokenVault(read: { if fails.withLock({ $0 }) { throw TokenVault.Failure(status: -25308) }; return held.withLock { $0 } },
                               save: { _ in }, clear: { held.withLock { $0 = nil } })
        let connection = connection(platform, vault)
        #expect(connection.state == .needsSignIn && held.withLock { $0 } != nil)
        fails.withLock { $0 = false }
        _ = try await connection.whoAmI()
        #expect(connection.state == .connected)
    }

    @Test func aFileThatCannotBeReadIsSetAside() throws {
        let file = library.appending(path: "connection/x.json")
        try ConnectFile.write(["a"], to: file)
        try Data("not json".utf8).write(to: file)
        #expect(ConnectFile.read([String].self, at: file) == nil)
        #expect(files(under: library).contains { $0.hasPrefix("connection/x.json.corrupt-") })
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    /// "Not before", in the platform's words, holds for every call and over a launch, for an hour at most.
    @Test func whatIsAskedTooOftenIsNotAskedUntilThen() async throws {
        let me = Locked(StubPlatform.Answer.status(200, try fixture("me")))
        let (platform, time) = (try platform(me: me), Locked(Date.now))
        let (vault, _) = TokenVault.memory()
        func connection() -> SederConnection {
            SederConnection(address: platform.origin, library: library, vault: vault, session: StubPlatform.session, now: { time.withLock { $0 } })
        }
        let first = connection()
        try await first.signIn(device: "iPad", browser: signs(in: "one"))
        me.withLock { $0 = StubPlatform.refusal(429, "SDR-RATE-003", headers: ["Retry-After": "90"]) }
        await #expect(throws: PenError.tooOften(retryAfter: 90)) { try await first.whoAmI() }
        me.withLock { $0 = .status(200, (try? fixture("me")) ?? Data()) }
        platform.forget()
        time.withLock { $0 += 60 }
        for one in [first, connection()] {
            await #expect(throws: PenError.self) { try await one.whoAmI() }
            #expect(one.state == .connected && platform.asked.isEmpty)
        }
        time.withLock { $0 += 31 }
        _ = try await first.whoAmI()
        time.withLock { $0 -= 86_400 } // a clock that was set back does not silence it
        _ = try await connection().whoAmI()
        #expect(platform.calls == ["GET me", "GET me"])
    }
}
