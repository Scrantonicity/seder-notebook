import CryptoKit
import Foundation
import Network
import Testing
import WebKit
@testable import SederNotebook

struct CourseSiteTests {
    @Test(arguments: [
        ("https://courses.example.ac/2027/my/", "https://courses.example.ac/2027"),
        ("courses.example.ac", "https://courses.example.ac"),
        (" https://Courses.Example.ac/course/view.php?id=7#top ", "https://courses.example.ac"),
        ("https://courses.example.ac/site/login/index.php", "https://courses.example.ac/site"),
        // What only a pasted link has, and what may open a file or the site to whoever holds it.
        ("https://courses.example.ac/2027/tokenpluginfile.php/0a1b2c/7/a.pdf", "https://courses.example.ac/2027"),
        ("https://courses.example.ac/rss/file.php/7/0a1b2c/mod_forum/1/rss.xml", "https://courses.example.ac"),
        ("https://courses.example.ac/2027/webservice/pluginfile.php/7/a.pdf?token=0a1b2c", "https://courses.example.ac/2027"),
    ])
    func anyAddressOnASiteIsTheSite(typed: String, base: String) { #expect(CourseSite(typed: typed)?.base == base) }

    @Test(arguments: ["", "http://courses.example.ac", "https://me:word@courses.example.ac", "https://127.0.0.1", "https://localhost", "https://[::1]/", "file:///etc", "https://a.localhost"])
    func whatIsNoSafeSiteIsNotTaken(typed: String) { #expect(CourseSite(typed: typed) == nil) }

    private let site = CourseSite(base: "https://courses.example.ac/2027")
    private func at(_ rest: String) throws -> URL { try #require(URL(string: rest)) }

    @Test func aSignInEndsOnTheSitesOwnFirstPagesOnly() throws {
        for path in ["", "/", "/my/", "/my/index.php", "/index.php", "/my/?lang=he"] { #expect(try site.isLanding(at(site.base + path)), "\(path)") }
        for path in ["/login/index.php", "/course/view.php?id=1", "/mybook/"] { #expect(try !site.isLanding(at(site.base + path)), "\(path)") }
        #expect(try !site.isLanding(at("https://courses.example.ac/my/")))
        #expect(try !site.isLanding(at("https://courses.example.ac.evil.example/2027/my/")))
    }

    @Test func aFileIsAskedForOnlyAtTheSite() throws {
        #expect(try site.holds(file: at("https://courses.example.ac/2027/webservice/pluginfile.php/9/a.pdf")))
        #expect(try !site.holds(file: at("https://elsewhere.example/2027/webservice/pluginfile.php/9/a.pdf")))
        #expect(try !site.holds(file: at("https://courses.example.ac/2027/my/")))
    }

    @Test func theKeyIsReadAndTheThirdPartIsNot() throws {
        let answer = try at(FakeSite.answer(base: site.base, pass: "12"))
        let key = try #require(site.key(in: answer, pass: "12"))
        #expect(key.secret.value == FakeSite.key)
        #expect(key.isSigned)
        #expect(!"\(key)".contains(FakeSite.key))
        #expect(site.key(in: answer, pass: "13")?.isSigned == false)
        for broken in ["moodlemobile://token=", "moodlemobile://token=AAAA", "other://token=AAAA", "https://courses.example.ac/"] {
            #expect(try site.key(in: at(broken), pass: "12") == nil)
        }
    }

    @Test func whatIsToldNamesNoOne() throws {
        #expect(try site.told(at("https://courses.example.ac/2027/login/index.php?user=someone")) == "courses.example.ac/login/index.php")
        #expect(try site.told(at("https://courses.example.ac/2027/pluginfile.php/7/someone.pdf")) == "courses.example.ac/pluginfile.php")
        #expect(try site.told(at("https://sign.example/0a1b/someone?x=1")) == "sign.example")
    }

    /// The system's words for a file that does not open hold its name. The list of what happened does not.
    @Test func whatWentWrongIsToldWithoutTheFilesName() {
        let gone = CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: "/tmp/someone.pdf", NSLocalizedDescriptionKey: "someone.pdf"])
        #expect(gone.localizedDescription.contains("someone"))
        #expect(CourseSiteVisit.told(gone) == "NSCocoaErrorDomain 260")
        #expect(CourseSiteVisit.told(CourseSiteReader.Trouble.busy) == CourseSiteReader.Trouble.busy.told)
    }

    @Test func aNameAsksForNoFolder() throws {
        for name in ["../../a.pdf", "a.pdf"] { #expect(try CourseSiteReader.place(for: name).lastPathComponent == "a.pdf") }
        #expect(try CourseSiteReader.place(for: "..").lastPathComponent == "file")
    }

    /// What is typed on an institution's page stays there: the window has no way to read a page.
    @Test func noScriptIsPutIntoAPage() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "App")
        for file in ["Connect/CourseSite.swift", "Connect/CourseSiteReader.swift", "Connect/CourseSiteVisit.swift", "Views/CourseSiteScreen.swift"] {
            let code = try String(contentsOf: app.appending(path: file), encoding: .utf8)
            for way in ["evaluateJavaScript", "callAsyncJavaScript", "WKUserScript", "addScriptMessageHandler", "httpCookieStore", "takeSnapshot", "print("] {
                #expect(!code.contains(way), "\(file): \(way)")
            }
        }
    }
}

/// The whole way against a site on this machine that gives a key only as the first page after a
/// sign-in, as the strictest sites do.
@Suite(.serialized) struct CourseSiteVisitTests {
    /// A visit that went as far as `done`. On a machine whose simulator only just started, with
    /// hundreds of processes waiting for their turn, the page of a first visit stood still for
    /// minutes. So what the screen offers then is done here too: the site is opened again.
    private func visit(_ way: FakeSite.Way, until done: (CourseSiteVisit) -> Bool) async throws -> (CourseSiteVisit, FakeSite) {
        for time in 1... {
            let fake = try await FakeSite(way)
            let visit = CourseSiteVisit(CourseSite(base: fake.base))
            visit.start()
            let began = Date.now
            while !done(visit), Date.now.timeIntervalSince(began) < (visit.hasOpened || time == 4 ? 240 : 60) {
                try await Task.sleep(for: .milliseconds(50))
            }
            if done(visit) || visit.hasOpened || time == 4 { return (visit, fake) }
            visit.end()
            fake.stop()
        }
        fatalError("the fourth visit is returned")
    }

    /// Several times over: a page that is shown too early now and then is a student without a key.
    @Test(arguments: 1...5) func theKeyIsAskedForBeforeTheFirstPageIsShown(time: Int) async throws {
        let (visit, fake) = try await visit(.landing) { $0.key == .here || $0.key == .none }
        defer { fake.stop() }
        #expect(visit.key == .here, "\(visit.moments.map(\.what)) \(fake.asked)")
        #expect(visit.moments.contains { $0.what.contains("החתימה מתאימה") })
        let keyPage = try #require(fake.asked.firstIndex { $0.contains("launch.php") })
        #expect(!fake.asked[..<keyPage].contains { $0.contains("/my/") })

        let reader = try #require(visit.reader)
        let courses = try await reader.courses(of: try await reader.me())
        #expect(courses.map(\.fullname) == ["מבוא"])
        let files = try await reader.files(of: try #require(courses.first))
        #expect(files.map(\.filename) == ["שיעור 1.pdf"]) // not the one that lies elsewhere
        let file = try await reader.download(try #require(files.first))
        #expect(try Data(contentsOf: file).starts(with: Data("%PDF".utf8)))
        #expect(!fake.asked.contains { $0.contains(FakeSite.key) }) // in no address
        visit.end()
        #expect(visit.reader == nil)
    }

    @Test func withoutAKeyTheWindowGoesOnAndAFileStillArrives() async throws {
        // This site shows a page of its own first, and then gives no key.
        let (visit, fake) = try await visit(.ownPage) { $0.key == .none }
        defer { fake.stop() }
        #expect(visit.key == .none, "\(visit.moments.map(\.what)) \(fake.asked)")
        #expect(visit.isSignedIn)
        #expect(visit.hasOpened)
        let file = await withCheckedContinuation { (done: CheckedContinuation<URL, Never>) in
            var waiting: CheckedContinuation<URL, Never>? = done
            visit.arrived = { waiting?.resume(returning: $0); waiting = nil }
            visit.web.load(URLRequest(url: URL(string: "\(fake.base)/pluginfile.php/1/lesson.pdf")!))
        }
        #expect(try Data(contentsOf: file).starts(with: Data("%PDF".utf8)))
        #expect(file.lastPathComponent == "lesson.pdf")
    }

    @Test func aRefusalSaysWhy() async throws {
        let fake = try await FakeSite(.landing)
        defer { fake.stop() }
        let reader = CourseSiteReader(site: CourseSite(base: fake.base), key: Secret("wrong"))
        await #expect(throws: CourseSiteReader.Trouble.refused("invalidtoken")) { try await reader.me() }
    }
}

/// A small course site on this machine.
final class FakeSite {
    enum Way { case landing, ownPage }

    nonisolated static let key = "0123456789abcdef0123456789abcdef"

    nonisolated static func answer(base: String, pass: String) -> String {
        let signature = Insecure.MD5.hash(data: Data((base + pass).utf8)).map { String(format: "%02x", $0) }.joined()
        return "moodlemobile://token=" + Data("\(signature):::\(key):::never-read".utf8).base64EncodedString()
    }

    private let listener: NWListener
    private let way: Way
    private(set) var base = ""
    private(set) var asked: [String] = []
    /// A page was shown since the sign-in: from here on there is no key.
    private var shown = false

    init(_ way: Way) async throws {
        self.way = way
        let settings = NWParameters.tcp
        settings.requiredInterfaceType = .loopback
        listener = try NWListener(using: settings)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .main)
            MainActor.assumeIsolated { self?.read(connection, so: Data()) }
        }
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { [listener] state in
                if case .ready = state { listener.stateUpdateHandler = nil; ready.resume() }
            }
            listener.start(queue: .main)
        }
        base = "http://127.0.0.1:\(listener.port!.rawValue)/site"
    }

    func stop() { listener.cancel() }

    private func read(_ connection: NWConnection, so far: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isOver, _ in
            MainActor.assumeIsolated {
                guard let self, let data else { return connection.cancel() }
                let all = far + data
                guard let head = all.range(of: Data("\r\n\r\n".utf8)) else { return isOver ? connection.cancel() : self.read(connection, so: all) }
                let lines = String(decoding: all[..<head.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                let length = lines.first { $0.lowercased().hasPrefix("content-length:") }.flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
                guard all.count - head.upperBound >= length else { return self.read(connection, so: all) }
                let signedIn = lines.contains { $0.lowercased().hasPrefix("cookie:") && $0.contains("in=1") }
                let answer = self.answer(lines[0], String(decoding: all[head.upperBound...], as: UTF8.self), signedIn: signedIn)
                connection.send(content: answer, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    private func answer(_ line: String, _ body: String, signedIn: Bool) -> Data {
        let what = String(line.split(separator: " ")[1])
        asked.append(line)
        func page(_ content: Data, _ kind: String = "text/html; charset=utf-8", _ status: String = "200 OK", more: String = "") -> Data {
            Data("HTTP/1.1 \(status)\r\nContent-Type: \(kind)\r\nContent-Length: \(content.count)\r\nConnection: close\r\n\(more)\r\n".utf8) + content
        }
        func on(to path: String, _ more: String = "") -> Data { page(Data(), "text/html", "303 See Other", more: "Location: \(path)\r\n\(more)") }
        func json(_ text: String) -> Data { page(Data(text.utf8), "application/json") }
        let pdf = Data("%PDF-1.4 small".utf8)

        if what.hasPrefix("/site/login/index.php") {
            if line.hasPrefix("POST") { return on(to: "/site/login/index.php?testsession=1", "Set-Cookie: in=1; Path=/site\r\n") }
            if signedIn { return on(to: way == .landing ? "/site/my/" : "/site/course/view.php?id=1") }
            // Sends itself, as a hand would.
            return page(Data("<form id=f method=post action='/site/login/index.php'><input name=u value=x></form><script>f.submit()</script>".utf8))
        }
        if what.hasPrefix("/site/admin/tool/mobile/launch.php") {
            guard signedIn, !shown, let pass = URLComponents(string: what)?.queryItems?.first(where: { $0.name == "passport" })?.value else {
                return page(Data("<p>not enabled</p>".utf8), "text/html", "404 Not Found")
            }
            return on(to: Self.answer(base: base, pass: pass))
        }
        if what.hasPrefix("/site/webservice/rest/server.php") {
            guard body.contains("wstoken=\(Self.key)") else { return json(#"{"exception":"x","errorcode":"invalidtoken","message":"m"}"#) }
            if body.contains("get_site_info") { return json(#"{"userid":5,"fullname":"x"}"#) }
            if body.contains("get_users_courses") { return json(#"[{"id":3,"fullname":"מבוא"}]"#) }
            return json("""
                [{"modules":[{"contents":[{"type":"file","filename":"שיעור 1.pdf","fileurl":"\(base)/webservice/pluginfile.php/1/a.pdf?forcedownload=1"},
                {"type":"file","filename":"b.pdf","fileurl":"https://elsewhere.example/b.pdf"}]},{"name":"a label"}]}]
                """)
        }
        if what.hasPrefix("/site/webservice/pluginfile.php/") { return body.contains("token=\(Self.key)") ? page(pdf, "application/pdf") : page(Data(), "text/html", "403 Forbidden") }
        if what.hasPrefix("/site/pluginfile.php/") { return signedIn ? page(pdf, "application/pdf") : page(Data(), "text/html", "403 Forbidden") }
        shown = true
        return page(Data("<p>first page</p>".utf8))
    }
}
