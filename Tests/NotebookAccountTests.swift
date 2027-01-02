import Foundation
import Testing
@testable import SederNotebook

/// An account of the notebook alone, for someone who has none of the platform: who is signed in,
/// what ends it, and that neither a notebook nor the platform's own connection is touched by it.
struct NotebookAccountTests {
    let library = tempDirectory()
    let campus: Campus
    let token = TokenVault.memory()
    let keys = Vault<NotebookAccount.Keys>.memory()
    let clock = Locked(Date(timeIntervalSince1970: 1_798_096_500))
    init() throws { campus = try Campus() }

    /// The app is opened.
    private func launch() -> SederConnection {
        SederConnection(address: campus.platform.origin, library: library, vault: token.vault, notebookVault: keys.vault,
                        session: StubPlatform.session, now: { [clock] in clock.withLock { $0 } })
    }

    private func signedIn(_ code: String = "snc_one") async throws -> SederConnection {
        let connection = launch()
        try await connection.signIn(device: "iPad", browser: signs(in: code))
        return connection
    }

    private var file: URL { library.appending(path: "connection/notebook.json") }
    private var kept: NotebookAccount.Keys? { keys.held.withLock { $0 } }
    private var calls: [String] { campus.platform.calls }

    /// Everything that is kept: a try that came to nothing leaves it as it was.
    private func everything() -> [String] {
        files(under: library).map { "\($0) \((try? Data(contentsOf: library.appending(path: $0)).hashValue) ?? 0)" }
            + ["\(token.held.withLock { $0?.token.value } ?? "none")", "\(kept?.current?.token.value ?? "none")", "\(kept?.ending.map(\.value) ?? [])"]
    }

    // MARK: What the trade gives

    @Test func theTradeSaysWhichKindAndAnEarlierPlatformIsItsOwn() throws {
        func read(_ text: String) -> PenTrade? { try? PenAPI.decoder.decode(PenTrade.self, from: Data(text.utf8)) }
        for kind in [#","kind":"seder""#, #","kind":null"#, ""] {
            let trade = try #require(read(#"{"token":"spn_a","account":"a"\#(kind)}"#))
            #expect(trade.kind == .seder && trade.account == "a")
        }
        #expect(read(#"{"token":"snb_a","kind":"notebook"}"#)?.kind == .notebook)
        for text in [#"{"token":"xyz_a","kind":"school","account":"a"}"#, #"{"token":"spn_a","kind":"notebook"}"#, #"{"token":"snb_a","kind":"seder","account":"a"}"#,
                     #"{"token":"snb_a","account":"a"}"#, #"{"token":"spn_a"}"#, #"{"kind":"notebook"}"#] {
            #expect(read(text) == nil, "\(text)")
        }
    }

    /// Whatever a caller does, a key goes out only to the calls of its own kind.
    @Test func aKeyOfOneKindIsNeverSentToTheOther() async {
        let (origin, session) = (campus.platform.origin, StubPlatform.session)
        await #expect(throws: PenError.badRequest) { try await PenAPI(origin: origin, token: Secret("snb_a"), session: session).me() }
        await #expect(throws: PenError.badRequest) { try await PenAPI(origin: origin, token: Secret("snb_a"), session: session).endToken() }
        let wrong = NotebookAPI(origin: origin, token: Secret("spn_a"), session: session)
        await #expect(throws: PenError.badRequest) { try await wrong.me() }
        await #expect(throws: PenError.badRequest) { try await wrong.endKey() }
        await #expect(throws: PenError.badRequest) { try await wrong.deleteAccount() }
        #expect(campus.platform.asked.isEmpty)
    }

    // MARK: Signing in

    @Test func signingInIsKeptApartFromThePlatforms() async throws {
        let connection = launch()
        #expect(try await connection.signIn(device: "iPad", browser: signs(in: "snc_one")) == .notebook)
        #expect(connection.notebook.state == .signedIn && connection.state == .signedOut && connection.accountFolder == nil)
        #expect(kept?.current?.token == Secret("snb_one") && token.held.withLock { $0 } == nil)
        await connection.notebook.refresh()
        #expect(connection.notebook.me == NotebookMe(name: "שם לדוגמה", address: "student@example.com", seder: NotebookMe.Seder.none))
        // To everything that asks the platform, nobody is connected.
        await #expect(throws: PenError.signedOut) { try await connection.whoAmI() }
        #expect(calls == ["POST token", "GET /api/notebook/v1/me"] && campus.mixed.isEmpty)
        #expect(files(under: library) == ["connection", "connection/notebook.json"])
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("snb_"))

        // The next launch knows who it is, also with no network.
        campus.says.withLock { $0.insteadOfNotebook = .noNetwork }
        let next = launch()
        await next.notebook.refresh(anyway: true)
        #expect(next.notebook.state == .signedIn && next.notebook.me?.address == "student@example.com" && next.state == .signedOut)
    }

    /// Asked at the front of the app, and not again within ten minutes.
    @Test func whoItIsIsAskedNowAndThen() async throws {
        let connection = try await signedIn()
        campus.platform.forget()
        for _ in 0..<3 { await connection.notebook.refresh() }
        #expect(calls.count == 1)
        clock.withLock { $0 += 601 }
        campus.says.withLock { $0.notebook.seder = .ready }
        await connection.notebook.refresh()
        #expect(calls.count == 2 && connection.notebook.isSederReady)
        campus.says.withLock { $0.insteadOfNotebook = StubPlatform.refusal(429, "SDR-RATE-003", headers: ["Retry-After": "900"]) }
        await connection.notebook.refresh(anyway: true)
        clock.withLock { $0 += 700 }
        await connection.notebook.refresh(anyway: true)
        #expect(calls.count == 3 && connection.notebook.state == .signedIn)
        clock.withLock { $0 += 201 }
        await connection.notebook.refresh()
        #expect(calls.count == 4)
    }

    @Test func aTryThatComesToNothingChangesNothing() async throws {
        func tries(_ connection: SederConnection) async {
            func answers(_ text: String, _ state: String? = nil) -> SederConnection.Browser {
                { page in
                    let asked = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
                    return URL(string: "seder-notebook://connected?\(text)&state=\(state ?? asked)")!
                }
            }
            await #expect(throws: PenError.unreadable) { try await connection.signIn(device: "iPad", browser: answers("code=snc_two", "another")) }
            await #expect(throws: CancellationError.self) { try await connection.signIn(device: "iPad") { _ in throw CancellationError() } }
            await #expect(throws: CancellationError.self) { try await connection.signIn(device: "iPad", browser: answers("error=access_denied")) }
            await #expect(throws: SederConnection.NothingToConnect.noAccount) { try await connection.signIn(device: "iPad", browser: answers("error=no_account")) }
            await #expect(throws: SederConnection.NothingToConnect.notOpen) { try await connection.signIn(device: "iPad", browser: answers("error=not_open")) }
        }
        for (code, state, notebook) in [("one", SederConnection.State.connected, NotebookAccount.State.none), ("snc_one", .signedOut, .signedIn)] {
            let connection = try await signedIn(code), before = everything()
            await tries(connection)
            // The trade itself: no network, a kind this build does not know, and a code that was used.
            for answer in [StubPlatform.Answer.noNetwork, .status(200, Data(#"{"token":"new_1","kind":"school"}"#.utf8)), StubPlatform.refusal(401, "SDR-PEN-001")] {
                campus.platform.answers { _ in answer }
                await #expect(throws: PenError.self) { try await connection.signIn(device: "iPad", browser: signs(in: "snc_two")) }
            }
            #expect(connection.state == state && connection.notebook.state == notebook && everything() == before)
            campus.restore()
        }
    }

    /// The Keychain does not take the new key: whoever was here stays, and the new key is ended.
    @Test func aKeyThatCannotBeKeptIsEnded() async throws {
        for code in ["one", "snc_one"] {
            _ = try await signedIn(code)
            let before = everything(), fails = Locked(true)
            let full = Vault<NotebookAccount.Keys>(read: keys.vault.read, save: { [save = keys.vault.save] new in
                if fails.withLock({ let was = $0; $0 = false; return was }) { throw TokenVault.Failure(status: -25308) }
                try save(new)
            }, clear: keys.vault.clear)
            let connection = SederConnection(address: campus.platform.origin, library: library, vault: token.vault, notebookVault: full, session: StubPlatform.session)
            let (state, notebook) = (connection.state, connection.notebook.state)
            await #expect(throws: (any Error).self) { try await connection.signIn(device: "iPad", browser: signs(in: "snc_two")) }
            #expect(connection.state == state && connection.notebook.state == notebook && everything() == before)
            #expect(campus.says.withLock { !$0.keys.contains("snb_two") })
        }
    }

    // MARK: One at a time

    @Test func someoneElseSignsInOnTheSameIPad() async throws {
        let connection = try await signedIn("one")
        let folder = try #require(connection.accountFolder)
        try ConnectFile.write(["kept"], to: folder.appending(path: "x.json"))

        // Of the platform, then of the notebook: the platform's key is ended, and what was that account's stays under its name.
        try await connection.signIn(device: "iPad", browser: signs(in: "snc_one"))
        #expect(connection.state == .signedOut && connection.notebook.state == .signedIn && token.held.withLock { $0 } == nil)
        #expect(campus.platform.asked.last?.headers["Authorization"] == "Bearer spn_one" && calls.last == "DELETE token")
        #expect(ConnectFile.read([String].self, at: folder.appending(path: "x.json")) == ["kept"])
        await connection.notebook.refresh()

        // Another one of the notebook: nothing of the first is shown for the second, and its key is ended.
        try await connection.signIn(device: "iPad", browser: signs(in: "snc_two"))
        #expect(connection.notebook.me == nil && kept == .init(current: kept?.current) && kept?.current?.token == Secret("snb_two"))
        #expect(campus.says.withLock { $0.keys } == ["snb_two"])

        // And of the platform again.
        #expect(try await connection.signIn(device: "iPad", browser: signs(in: "one")) == .seder)
        #expect(connection.state == .connected && connection.accountFolder == folder && connection.notebook.state == .none && kept == nil)
        #expect(campus.says.withLock { $0.keys }.isEmpty && !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        #expect(launch().state == .connected && launch().notebook.state == .none && campus.mixed.isEmpty)
    }

    /// The app was closed after the one was kept and before the other was let go.
    @Test func ofTwoThatAreBothThereThePlatformsStays() async throws {
        _ = try await signedIn("snc_one")
        let saved = try Data(contentsOf: file), had = kept
        _ = try await signedIn("one")
        try saved.write(to: file)
        keys.held.withLock { $0 = had }
        let connection = launch()
        #expect(connection.state == .connected && connection.notebook.state == .none)
        #expect(launch().notebook.state == .none && kept?.ending == [Secret("snb_one")])
    }

    /// The account moved into the platform's: its key stopped there.
    @Test func anAccountThatMovedAsksToSignInAgain() async throws {
        let connection = try await signedIn()
        await connection.notebook.refresh()
        campus.says.withLock { $0.keys = [] }
        await connection.notebook.refresh(anyway: true)
        #expect(connection.notebook.state == .needsSignIn && kept == nil && connection.notebook.me?.address == "student@example.com")
        campus.platform.forget()
        let next = launch()
        await next.notebook.refresh(anyway: true)
        #expect(next.notebook.state == .needsSignIn && calls.isEmpty)
        try await next.signIn(device: "iPad", browser: signs(in: "one"))
        #expect(next.state == .connected && next.notebook.state == .none && campus.mixed.isEmpty)
    }

    // MARK: Builds that are out

    /// What a build from before there were two kinds of account left on the disk and in the
    /// Keychain, letter for letter.
    @Test func whoeverWasConnectedStaysSoAfterTheUpdate() async throws {
        let folder = library.appending(path: "connection", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let record = Data(#"{"version":1,"account":"9f2c4b7a1d3e5f60"}"#.utf8)
        try record.write(to: folder.appending(path: "connection.json"))
        let item = try JSONDecoder().decode(PenToken.self, from: Data(#"{"token":"spn_old","account":"9f2c4b7a1d3e5f60"}"#.utf8))
        token.held.withLock { $0 = item }
        let connection = launch()
        #expect(connection.state == .connected && connection.notebook.state == .none && calls.isEmpty)
        #expect(try await connection.whoAmI().courses.count == 2)
        #expect(campus.platform.asked.last?.headers["Authorization"] == "Bearer spn_old")
        // And an older build that comes back finds what it knows.
        #expect(try Data(contentsOf: folder.appending(path: "connection.json")) == record)
        #expect(try JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: String] == ["token": "spn_old", "account": "9f2c4b7a1d3e5f60"])
    }

    /// The Keychain outlives a deleted app.
    @Test func aKeyOfAnEarlierInstallIsNotUsed() async throws {
        campus.says.withLock { $0.keys = ["snb_old"] }
        keys.held.withLock { $0 = .init(current: PenToken(token: Secret("snb_old"), account: "old")) }
        let connection = launch()
        #expect(connection.notebook.state == .none && connection.state == .signedOut && kept?.current == nil)
        await connection.notebook.refresh()
        #expect(calls == ["DELETE /api/notebook/v1/token"] && kept == nil && campus.says.withLock { $0.keys }.isEmpty)

        // The platform's, left beside an account of the notebook, and the other way round.
        _ = try await signedIn("snc_one")
        token.held.withLock { $0 = PenToken(token: Secret("spn_old"), account: "old") }
        let notebook = launch()
        #expect(notebook.state == .signedOut && notebook.notebook.state == .signedIn && token.held.withLock { $0 } == nil)
        _ = try await signedIn("one")
        keys.held.withLock { $0 = .init(current: PenToken(token: Secret("snb_old"), account: "old")) }
        let platform = launch()
        #expect(platform.state == .connected && platform.notebook.state == .none && kept?.current == nil && campus.mixed.isEmpty)
    }

    /// A Keychain that does not answer says nothing of the key.
    @Test func aKeychainThatDoesNotAnswerIsAskedAgain() async throws {
        _ = try await signedIn()
        let fails = Locked(true)
        let locked = Vault<NotebookAccount.Keys>(read: { [read = keys.vault.read] in
            if fails.withLock({ $0 }) { throw TokenVault.Failure(status: -25308) }
            return try read()
        }, save: keys.vault.save, clear: keys.vault.clear)
        let connection = SederConnection(address: campus.platform.origin, library: library, vault: token.vault, notebookVault: locked, session: StubPlatform.session)
        #expect(connection.notebook.state == .needsSignIn && kept?.current != nil)
        fails.withLock { $0 = false }
        await connection.notebook.refresh()
        #expect(connection.notebook.state == .signedIn && connection.notebook.me != nil)
    }

    // MARK: Signing out, and deleting

    @Test func signingOutIsHereAtOnceAndThereWhenThereIsANetwork() async throws {
        let connection = try await signedIn()
        campus.says.withLock { $0.insteadOfNotebook = .noNetwork }
        await connection.notebook.signOut()
        #expect(connection.notebook.state == .none && connection.notebook.me == nil && kept == .init(ending: [Secret("snb_one")]))
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        // Also once the app was closed and opened, and while someone else is signed in.
        let next = launch()
        await next.notebook.refresh()
        #expect(next.notebook.state == .none && kept?.ending.count == 1)
        campus.says.withLock { $0.insteadOfNotebook = nil }
        try await next.signIn(device: "iPad", browser: signs(in: "snc_two"))
        #expect(kept?.ending == [] && campus.says.withLock { $0.keys } == ["snb_two"])
        // A key that ended by itself is not asked about twice.
        campus.says.withLock { $0.keys = [] }
        await next.notebook.signOut()
        #expect(kept == nil && next.notebook.state == .none)
        campus.platform.forget()
        await next.notebook.refresh(anyway: true)
        #expect(calls.isEmpty && campus.mixed.isEmpty)
    }

    @Test func deletingTheAccountNeedsAnAnswer() async throws {
        let connection = try await signedIn()
        await connection.notebook.refresh()
        let before = everything()
        for answer in [StubPlatform.Answer.noNetwork, .status(500), .status(401, Data("<html>".utf8)), StubPlatform.refusal(429, "SDR-RATE-003")] {
            campus.says.withLock { $0.insteadOfNotebook = answer }
            await #expect(throws: PenError.self) { try await connection.notebook.delete() }
            #expect(connection.notebook.state == .signedIn && everything() == before)
        }
        campus.says.withLock { $0.insteadOfNotebook = nil }
        try await connection.notebook.delete()
        #expect(calls.last == "DELETE /api/notebook/v1/account" && campus.says.withLock { $0.keys }.isEmpty)
        #expect(connection.notebook.state == .none && kept == nil && files(under: library) == ["connection"] && launch().notebook.state == .none)

        // With a key that had ended nothing was deleted, and that is what it says.
        let again = try await signedIn()
        campus.says.withLock { $0.keys = [] }
        await #expect(throws: PenError.signedOut) { try await again.notebook.delete() }
        #expect(again.notebook.state == .needsSignIn && kept == nil)
        await #expect(throws: PenError.signedOut) { try await again.notebook.delete() }
    }

    /// Someone signs out while the answer is on its way: it is nobody's.
    @Test func anAnswerThatComesLateIsDropped() async throws {
        let connection = try await signedIn()
        let data = try PenAPI.encoder.encode(NotebookMe(name: "שם לדוגמה"))
        campus.says.withLock { $0.insteadOfNotebook = .after({ await connection.notebook.drop() }, status: 200, data) }
        await connection.notebook.refresh()
        #expect(connection.notebook.state == .none && connection.notebook.me == nil && !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    /// The platform closes these accounts again: nobody is signed out for it, and going away stays open.
    @Test func closingItAgainKeepsWhoIsHere() async throws {
        let connection = try await signedIn()
        campus.says.withLock { $0.hasNotebookAccounts = false }
        await connection.notebook.refresh(anyway: true)
        #expect(connection.notebook.state == .signedIn && kept?.current != nil)
        #expect(await connection.canDelete() == false)
        try await connection.notebook.delete()
        #expect(connection.notebook.state == .none)
        campus.says.withLock { $0.hasNotebookAccounts = true }
        #expect(await connection.canDelete())
        for answer in [StubPlatform.Answer.noNetwork, .status(401), .status(200, Data("<html>".utf8))] {
            campus.says.withLock { $0.insteadOfNotebook = answer }
            #expect(await connection.canDelete() == false)
        }
    }

    // MARK: The platform's account, deleted from here

    @Test func onlyTheAnswerToThisDeletionIsTaken() async throws {
        let good = "seder-notebook://deleted?due=2027-01-09&state=s"
        #expect(try SederConnection.deleted(in: URL(string: good)!, state: "s") == Day(2027, 1, 9))
        for text in ["seder-notebook://deleted?due=2027-01-09&state=t", "seder-notebook://deleted?due=2027-01-09", "seder-notebook://deleted?state=s", "seder-notebook://deleted?due=soon&state=s",
                     "seder-notebook://deleted?due=2027-02-30&state=s", "seder-notebook://connected?due=2027-01-09&state=s", "https://deleted?due=2027-01-09&state=s",
                     "seder-notebook://deleted?error=x&due=2027-01-09&state=s", "seder-notebook://deleted?due=2027-01-09&due=2027-01-10&state=s",
                     "seder-notebook://deleted?error=access_denied&state=t"] {
            #expect(try SederConnection.deleted(in: URL(string: text)!, state: "s") == nil, "\(text)")
        }
        #expect(throws: CancellationError.self) { try SederConnection.deleted(in: URL(string: "seder-notebook://deleted?error=access_denied&state=s")!, state: "s") }
        // One answer is not the other's.
        #expect(try SederConnection.code(in: URL(string: good + "&code=c")!, state: "s") == nil)
    }
}

/// The student's library beside all of it.
@MainActor struct NotebookAccountDeskTests {
    private let iPad: StudentIPad
    init() throws { iPad = try StudentIPad() }

    private var desk: SederDesk { iPad.desk }
    private var subjects: [String] { iPad.store.subjects.map(\.name).sorted() }

    /// Every file of the library but the connection's own, with what is in it.
    private func notebooks() -> [String: Data] {
        var all: [String: Data] = [:]
        for name in files(under: iPad.library) where !name.hasPrefix("connection") {
            all[name] = (try? Data(contentsOf: iPad.library.appending(path: name))) ?? Data()
        }
        return all
    }

    private func deletes(_ answer: String = "due=2027-01-09", meanwhile: @escaping @Sendable () -> Void = {}) -> SederConnection.Browser {
        { page in
            meanwhile()
            let state = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
            return URL(string: page.path() == "/pen/delete" ? "seder-notebook://deleted?\(answer)&state=\(state)" : "seder-notebook://nothing")!
        }
    }

    @Test func thePlatformIsAskedNothingForAnAccountOfTheNotebook() async throws {
        #expect(try await desk.connect(device: "iPad", browser: signs(in: "snc_one")) == .notebook)
        await iPad.front(anyway: true)
        iPad.wait(minutes: 20)
        await iPad.front()
        #expect(await desk.lookForAsks() > 0)
        #expect(Set(iPad.campus.platform.calls) == ["POST token", "GET /api/notebook/v1/me"])
        #expect(subjects.isEmpty && !desk.isShown && iPad.lessons.platform == nil && desk.bringing == nil && iPad.campus.mixed.isEmpty)
    }

    /// The courses' subjects that were never used go, as with any other account, and nothing else does.
    @Test func neitherSigningOutNorDeletingTouchesANotebook() async throws {
        try await iPad.connect()
        let subject = try #require(iPad.subject(Campus.statistics))
        let book = iPad.store.create(title: "הרצאה 1")
        iPad.store.setSubject(subject.id, notebooks: [book.id])
        try await desk.connect(device: "iPad", browser: signs(in: "snc_one"))
        #expect(subjects == [subject.name])
        let before = notebooks()
        #expect(before.count > 1)

        await desk.connection.notebook.signOut()
        #expect(notebooks() == before)
        try await desk.connect(device: "iPad", browser: signs(in: "snc_one"))
        try await desk.connection.notebook.delete()
        #expect(notebooks() == before && desk.connection.notebook.state == .none)
        iPad.relaunch()
        #expect(notebooks() == before && iPad.store.liveNotebooks.contains { $0.id == book.id })

        // The same student signs in to the platform: the course finds its subject.
        try await iPad.connect()
        #expect(iPad.subject(Campus.statistics)?.id == subject.id)
        try await desk.deleteAccount(browser: deletes { [says = iPad.campus.says] in says.withLock { $0.instead = StubPlatform.refusal(401, "SDR-PEN-001") } })
        #expect(desk.connection.state == .signedOut && iPad.store.liveNotebooks.contains { $0.id == book.id } && subjects == [subject.name])
        #expect(notebooks().filter { $0.key.contains(book.id.uuidString) } == before.filter { $0.key.contains(book.id.uuidString) })
    }

    @Test func theDayOfErasingStaysUntilItPasses() async throws {
        try await iPad.connect()
        try await desk.deleteAccount(browser: deletes { [says = iPad.campus.says] in says.withLock { $0.instead = StubPlatform.refusal(401, "SDR-PEN-001") } })
        #expect(desk.erasedOn == Day(2027, 1, 9) && desk.connection.state == .signedOut && iPad.held.withLock { $0 } == nil && subjects.isEmpty)
        iPad.relaunch()
        #expect(desk.erasedOn == Day(2027, 1, 9))
        // Kept after all: who signs in again is connected, and the day is gone.
        iPad.campus.says.withLock { $0.instead = nil }
        try await iPad.connect()
        #expect(desk.erasedOn == nil && desk.connection.state == .connected)
        try await desk.deleteAccount(browser: deletes { [says = iPad.campus.says] in says.withLock { $0.instead = StubPlatform.refusal(401, "SDR-PEN-001") } })
        iPad.wait(minutes: 17 * 24 * 60)
        iPad.relaunch()
        #expect(desk.erasedOn == nil)
    }

    /// The page deletes the account it finds in the browser. When that is another one, this one stays.
    @Test func deletingAnotherAccountLeavesTheOneHere() async throws {
        try await iPad.connect()
        let folder = desk.connection.accountFolder
        try await desk.deleteAccount(browser: deletes())
        #expect(desk.connection.state == .connected && desk.connection.accountFolder == folder && desk.erasedOn == nil && subjects.count == 2)
    }

    @Test func aDeletionThatWasLeftInTheMiddleChangesNothing() async throws {
        try await iPad.connect()
        await #expect(throws: CancellationError.self) { try await desk.deleteAccount { _ in throw CancellationError() } }
        await #expect(throws: CancellationError.self) { try await desk.deleteAccount(browser: deletes("error=access_denied")) }
        await #expect(throws: PenError.unreadable) { try await desk.deleteAccount { _ in URL(string: "seder-notebook://deleted?due=2027-01-09&state=another")! } }
        #expect(desk.connection.state == .connected && desk.erasedOn == nil && subjects.count == 2)
        // Deleted, and then no network: known once there is one.
        iPad.campus.says.withLock { $0.instead = .noNetwork }
        try await desk.deleteAccount(browser: deletes())
        #expect(desk.connection.state == .connected && desk.erasedOn == Day(2027, 1, 9))
        iPad.campus.says.withLock { $0.instead = StubPlatform.refusal(401, "SDR-PEN-001") }
        iPad.relaunch()
        await iPad.front(anyway: true)
        #expect(desk.connection.state == .signedOut && desk.erasedOn == Day(2027, 1, 9))
    }

    /// A site that did not open any of this: everything is as it was before there were two kinds of account.
    @Test func withTheSiteClosedNothingIsDifferent() async throws {
        iPad.campus.says.withLock { $0.hasNotebookAccounts = false }
        for nothing in [SederConnection.NothingToConnect.noAccount, .notOpen] {
            await #expect(throws: nothing) {
                try await desk.connect(device: "iPad") { page in
                    URL(string: try await signs(in: "x")(page).absoluteString.replacingOccurrences(of: "code=x", with: "error=\(nothing.rawValue)"))!
                }
            }
        }
        await iPad.front(anyway: true)
        #expect(iPad.campus.platform.calls.isEmpty && !FileManager.default.fileExists(atPath: iPad.library.appending(path: "connection").path))
        #expect(desk.connection.state == .signedOut && desk.connection.notebook.state == .none && desk.erasedOn == nil)

        try await iPad.connect()
        iPad.wait(minutes: 20)
        await iPad.front()
        #expect(iPad.campus.platform.calls.allSatisfy { !$0.contains("notebook/v1") } && iPad.keys.withLock { $0 } == nil)
        #expect(!files(under: iPad.library).contains { $0.hasSuffix("notebook.json") } && subjects.count == 2)
        #expect(await desk.connection.canDelete() == false)
        await desk.disconnect()
        #expect(desk.connection.state == .signedOut && iPad.campus.platform.calls.last == "DELETE token")
    }
}
