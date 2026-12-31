import Foundation
import Testing
@testable import SederNotebook

/// The calls to the platform and the answers they read, against the sample answers both sides hold.
struct ConnectPenAPITests {
    let course = UUID(uuidString: "79c43a77-eac1-4f08-9eb2-7d36c1d53759")!
    let slides = UUID(uuidString: "7d81b680-e433-477c-ae74-f0b68e5333fe")!

    private func time(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    // MARK: Answers

    @Test func whoAndWhatIsOpen() async throws {
        let me = try fixture("me")
        let platform = StubPlatform { _ in .status(200, me) }
        let answer = try await platform.api.me()
        #expect(answer.account == "9f2c4b7a1d3e5f60" && answer.institution.name == "המכללה לדוגמה")
        #expect(answer.courses.map(\.name) == ["סטטיסטיקה", "מיקרו כלכלה"] && answer.courses.map(\.colour) == [1, 2])
        #expect(answer.can.material && platform.calls == ["GET me"])
        #expect(platform.asked.first?.headers["Authorization"] == "Bearer spn_test")
    }

    @Test func thisWeek() async throws {
        let data = try fixture("today")
        let today = try await StubPlatform { _ in .status(200, data) }.api.today()
        #expect(today.now == time("2026-12-24T18:32:49Z") && today.lessons.count == 3)
        let lesson = try #require(today.lessons.first)
        #expect(lesson.kind == .lecture && lesson.room == "אולם 3" && lesson.topic == "רווחי סמך לתוחלת" && lesson.material.first?.kind == .slides)
        #expect(today.lessons[1].id == nil && today.lessons[1].topic == nil && today.lessons[2].kind == .tutorial && today.lessons[2].room == nil)
        #expect(today.due.map(\.title) == ["תרגיל 5"] && today.due.first?.day == "2026-12-26")
        #expect(today.exams?.map(\.day) == ["2027-01-23", "2027-01-29", "2027-02-20"] && today.exams?.map(\.time) == ["09:00", nil, nil])
    }

    @Test func whatMayBeMissingIsMissingAndWhatIsNewIsOther() async throws {
        let data = Data("""
        {"now":"2026-12-24T09:30:00.250Z","weather":"rain","lessons":[{"id":null,"course":"\(course)","kind":"field_trip",
         "title":"סיור","starts":"2026-12-24T10:15:00+02:00","ends":"2026-12-24T11:45:00+02:00","room":null,"material":[
          {"id":"\(slides)","course":"\(course)","title":"x","kind":"hologram","lesson":null,"pages":null,"addedAt":"2026-12-22T08:10:00+02:00"}]}],
         "due":[{"key":"a:1","course":null,"title":"x","due":null,"day":"2026-12-28","material":null}]}
        """.utf8)
        let today = try await StubPlatform { _ in .status(200, data) }.api.today()
        #expect(today.lessons.first?.id == nil && today.lessons.first?.kind == .other && today.lessons.first?.room == nil)
        #expect(today.lessons.first?.material.first?.kind == .other)
        #expect(today.lessons.first?.material.first?.pages == nil)
        #expect(today.due.first?.due == nil && today.due.first?.day == "2026-12-28")
    }

    @Test func aCoursesFilesAPartAtATime() async throws {
        let data = try fixture("material-list")
        let platform = StubPlatform { _ in .status(200, data) }
        let list = try await platform.api.material(course: course, after: "a+b/c=&d")
        #expect(list.items.map(\.kind) == [.slides, .slides, .assignment, .slides] && list.next == nil)
        // Ids are sent in small letters, and the place in the list goes back as it came.
        #expect(platform.asked.first?.url.path() == "/api/pen/v1/courses/79c43a77-eac1-4f08-9eb2-7d36c1d53759/material")
        #expect(platform.asked.first?.url.query(percentEncoded: true) == "after=a%2Bb%2Fc%3D%26d")
    }

    @Test func aFileWithAPDFAndOneWithout() async throws {
        let (whole, bare) = (try fixture("material"), try fixture("material-no-pdf"))
        let file = try await StubPlatform { _ in .status(200, whole) }.api.material(slides)
        #expect(file.url?.host() == "example.com" && file.bytes == 227 && file.sha256?.count == 64)
        let none = try await StubPlatform { _ in .status(200, bare) }.api.material(slides)
        #expect(none.url == nil && none.sha256 == nil && none.title == "מצגת 4")
    }

    /// The PDF comes first, an original only where there is none, and one of a kind that is not known here is none.
    @Test func aFileWithoutAPDFComesWithItsOriginal() async throws {
        let (whole, older, text) = (try fixture("material"), try fixture("material-no-pdf"), try fixture("material-original"))
        func file(_ data: Data) async throws -> PenMaterial { try await StubPlatform { _ in .status(200, data) }.api.material(slides) }
        let original = try await file(text)
        #expect(original.url == nil && original.sha256 == nil && original.original?.mime == "text/markdown" && original.original?.bytes == 20480)
        #expect(original.source?.hash == String(repeating: "1", count: 64) && original.source?.ending == "md" && original.source?.link.host() == "files.example")
        let known = try await file(whole)
        #expect(known.source?.ending == "pdf" && known.source?.hash == known.sha256 && known.source?.link == known.url)
        // As it is said by a platform that knows of no originals.
        let none = try await file(older)
        #expect(none.original == nil && none.source == nil)
        let sheet = Data(String(decoding: text, as: UTF8.self).replacingOccurrences(of: "text/markdown", with: "application/vnd.ms-excel").utf8)
        let unknown = try await file(sheet)
        #expect(unknown.original != nil && unknown.source == nil)
    }

    @Test func theTradeForATokenSendsNoToken() async throws {
        let data = try fixture("token")
        let platform = StubPlatform { _ in .status(200, data) }
        let token = try await platform.api(token: nil).trade(code: "spc_x", verifier: "v", device: "iPad")
        #expect(token.account == "9f2c4b7a1d3e5f60" && token.token.value.hasPrefix("spn_"))
        #expect(platform.asked.first?.headers["Authorization"] == nil)
        #expect(platform.asked.first?.json as? [String: String] == ["code": "spc_x", "verifier": "v", "device": "iPad"])
        // Whatever is printed, the token is not in it.
        var dumped = ""
        dump(PenAPI(origin: platform.origin, token: token.token, session: .shared), to: &dumped)
        #expect(!"\(token) \(String(reflecting: token)) \(dumped)".contains("spn_"))
    }

    // MARK: Refusals

    @Test(arguments: [
        (401, "SDR-PEN-001", PenError.signedOut), (403, "SDR-PEN-002", .closedByInstitution),
        (404, "SDR-PEN-004", .notFound), (400, "SDR-PEN-007", .badRequest),
        (500, "SDR-SYS-001", .other(status: 500, code: "SDR-SYS-001")),
    ])
    func everyRefusalHasAName(status: Int, code: String, error: PenError) async {
        let platform = StubPlatform { _ in StubPlatform.refusal(status, code) }
        await #expect(throws: error) { try await platform.api.me() }
        #expect(platform.asked.count == 1) // asked once: when to ask again is the caller's to decide
    }

    @Test func theRefusalsOfARealAnswerAreRead() async throws {
        for (name, status, error) in [("error-401", 401, PenError.signedOut), ("error-403", 403, .closedByInstitution),
                                      ("error-403-consent", 403, .consentMissing(scope: "llm_processing")), ("error-404", 404, .notFound)] {
            let data = try fixture(name)
            await #expect(throws: error) { try await StubPlatform { _ in .status(status, data) }.api.me() }
        }
    }

    @Test func tooOftenSaysForHowLong() async {
        let platform = StubPlatform { _ in StubPlatform.refusal(429, "SDR-RATE-003", headers: ["Retry-After": "42"]) }
        await #expect(throws: PenError.tooOften(retryAfter: 42)) { try await platform.api.today() }
        let now = time("2026-12-24T09:00:00Z")
        #expect(PenError.wait("Thu, 24 Dec 2026 09:01:30 GMT", now: now) == 90)
        #expect(PenError.wait(nil) == 60 && PenError.wait("soon") == 60 && PenError.wait("-5") == 1 && PenError.wait("99999999") == 3600)
    }

    /// A network's own sign-in page answers in the platform's place: it signs nobody out, drops
    /// nothing, and the token does not follow it to another address.
    @Test func anAnswerThatIsNotThePlatformsIsNeverTakenForIts() async {
        let page = Data("<html>please sign in to the network</html>".utf8)
        await #expect(throws: PenError.other(status: 401, code: nil)) { try await StubPlatform { _ in .status(401, page) }.api.me() }
        await #expect(throws: PenError.other(status: 404, code: nil)) { try await StubPlatform { _ in .status(404, page) }.api.me() }
        await #expect(throws: PenError.unreadable) { try await StubPlatform { _ in .status(200, page) }.api.me() }
        let elsewhere = StubPlatform { _ in .status(200) }
        let to = elsewhere.origin
        await #expect(throws: PenError.other(status: 302, code: nil)) { try await StubPlatform { _ in .redirect(to) }.api.me() }
        #expect(elsewhere.asked.isEmpty)
    }

    @Test func noNetworkIsOfflineAndACancelledCallIsNoFailure() async {
        await #expect(throws: PenError.offline) { try await StubPlatform { _ in .noNetwork }.api.me() }
        let slow = StubPlatform { _ in .after({ try? await Task.sleep(for: .seconds(5)) }, status: 200) }
        let task = Task { try await slow.api.me() }
        while slow.asked.isEmpty { await Task.yield() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func aSignedLinkIsReadToAFile() async throws {
        let storage = StubPlatform { _ in .status(200, Data("%PDF".utf8)) }
        let file = try await storage.api.download(storage.origin.appending(path: "signed"))
        #expect(try Data(contentsOf: file) == Data("%PDF".utf8) && storage.asked.first?.headers["Authorization"] == nil)
        try FileManager.default.removeItem(at: file)
        let ended = StubPlatform { _ in .status(403) }
        await #expect(throws: PenError.other(status: 403, code: nil)) { try await ended.api.download(ended.origin) }
    }
}
