import Foundation
import Testing
@testable import SederNotebook

/// A question chosen on the platform: when it is asked for, that it becomes one page and never a
/// second, and that no step of the way costs the student a page or a stroke.
@MainActor struct SederAsksTests {
    private let iPad: StudentIPad
    private let file: UUID
    init() async throws {
        iPad = try StudentIPad()
        let ask = try #require(Campus.asks().first)
        let source = PenFile(id: try #require(ask.material).id, course: ask.course, title: "תרגיל 5", kind: .assignment, lesson: nil, pages: 3, addedAt: ask.at)
        file = source.id
        let pdf = try testPDF(3)
        iPad.campus.says.withLock {
            $0.asks = [ask]
            $0.files[ask.course] = [source]
            $0.pdfs[source.id] = pdf
        }
        try await iPad.connect()
        iPad.campus.platform.forget()
    }

    private var desk: SederDesk { iPad.desk }
    private var calls: [String] { iPad.campus.platform.calls }
    private var ask: PenAsk { get throws { try #require(iPad.campus.says.withLock { $0.asks.first }) } }
    private func say(_ answer: StubPlatform.Answer?) { iPad.campus.says.withLock { $0.instead = answer } }
    private func told() async { while let telling = desk.telling { await telling.value } }
    private func opened() async throws -> NotebookLink {
        _ = await desk.lookForAsks()
        let waits = try #require(desk.waiting.first)
        let place = try #require(await desk.open(waits))
        await told()
        return place
    }
    private func page(_ place: NotebookLink) throws -> Page {
        try #require(iPad.store.notebook(place.notebook)?.livePages.first { $0.id == place.page })
    }

    // MARK: When it asks

    @Test func itAsksEveryQuarterOfAMinuteAndEveryMinuteOnceItIsQuiet() async throws {
        #expect(await desk.lookForAsks() == 15)
        #expect(calls == ["GET asks", "GET me"] && desk.waiting.map(\.title) == ["תרגיל 5, שאלה 2"])
        #expect(await desk.lookForAsks() == 15, "a second window")
        #expect(calls.count == 2)
        iPad.wait(minutes: 0.25)
        _ = await desk.lookForAsks()
        #expect(calls.count == 3)
        iPad.wait(minutes: 10)
        #expect(await desk.lookForAsks() == 60)
        iPad.wait(minutes: 0.5)
        #expect(await desk.lookForAsks() == 30)
        #expect(calls.count == 4)
        desk.wakeAsks()
        #expect(await desk.lookForAsks() == 15)
        #expect(calls.count == 5)
    }

    @Test func nothingIsAskedWhileThePencilIsDown() async {
        var isDown = true
        desk.pens[ObjectIdentifier(desk)] = { isDown }
        #expect(await desk.lookForAsks() == 1)
        #expect(calls.isEmpty)
        isDown = false
        _ = await desk.lookForAsks()
        #expect(calls.first == "GET asks")
    }

    @Test func nothingIsAskedWithNoConnectionOrWhenItIsNotOpen() async throws {
        await desk.disconnect()
        iPad.campus.platform.forget()
        _ = await desk.lookForAsks()
        #expect(calls.isEmpty)
        iPad.campus.says.withLock { says in
            says.me = PenMe(account: says.me.account, institution: says.me.institution, courses: says.me.courses, can: .init(material: true))
        }
        try await iPad.connect()
        iPad.campus.platform.forget()
        _ = await desk.lookForAsks()
        #expect(calls.isEmpty && desk.waiting.isEmpty)
    }

    @Test func aRefusalIsNotRepeatedBeforeTheAppComesToTheFront() async {
        say(StubPlatform.refusal(403, "SDR-PEN-002"))
        _ = await desk.lookForAsks()
        iPad.wait(minutes: 5)
        _ = await desk.lookForAsks()
        #expect(calls == ["GET asks"] && desk.connection.state == .connected)
        say(nil)
        desk.wakeAsks()
        _ = await desk.lookForAsks()
        #expect(desk.waiting.count == 1)
    }

    /// Its course may have been added since, and handing back opened: both are known with it.
    @Test func aQuestionThatWasNotKnownHasWhoTheStudentIsAskedAgain() async throws {
        let one = try ask, course = PenMe.Course(id: UUID(), name: "קורס חדש", colour: 1)
        iPad.campus.says.withLock { says in
            says.me = PenMe(account: says.me.account, institution: says.me.institution, courses: says.me.courses + [course], can: .init(material: true, asks: true, pages: true))
            says.asks = [PenAsk(id: one.id, at: one.at, course: course.id, title: one.title, question: nil, material: nil, state: .open, back: true)]
        }
        let place = try await opened()
        let subject = try #require(iPad.subject(course.id))
        #expect(iPad.store.notebook(place.notebook)?.subject == subject.id)
        iPad.store.save([PageElement(frame: CGRect(x: 0, y: 500, width: 100, height: 40), kind: .text(TextBody(string: "שלי")))], notebook: place.notebook, page: try page(place).id)
        #expect(desk.handState(one.id) == .ready)
        #expect(calls.count { $0 == "GET me" } == 1)
    }

    /// What is asked beside it does not hold the question up.
    @Test func aQuestionComesAlsoWhenWhoTheStudentIsGetsNoAnswer() async {
        iPad.campus.says.withLock { $0.refuses = ("GET me", .noNetwork) }
        _ = await desk.lookForAsks()
        #expect(desk.waiting.count == 1 && desk.isShown)
    }

    // MARK: Its page

    @Test func itBecomesAPageWithItsWordsAndItsSourceInTheCourse() async throws {
        let place = try await opened()
        let page = try page(place), notebook = try #require(iPad.store.notebook(place.notebook))
        #expect(notebook.title == "תרגיל 5, שאלה 2" && notebook.subject == iPad.subject(Campus.statistics)?.id)
        let asked = try Campus.asks()[0].id
        #expect(notebook.pages.count == 1 && page.ask == asked)
        let words = try #require(iPad.store.elements(notebook: notebook.id, page: page.id).first)
        guard case .text(let body) = words.kind else { Issue.record("no words"); return }
        #expect(body.string == "חשבו רווח סמך ברמה של 95% לתוחלת." && words.locked)
        let shown = try #require(page.background)
        #expect(shown.pageIndex == 1 && shown.slideRect.minY > words.frame.maxY && shown.slideRect.maxY <= page.size.height)
        #expect(FileManager.default.fileExists(atPath: iPad.store.sourceURL(notebook: notebook.id, source: shown.source).path(percentEncoded: false)))
        #expect(calls.last == "POST asks/c3d4e5f6-0003-4000-8000-000000000001/opened" && desk.waiting.isEmpty)
    }

    @Test func aQuestionWithNoPageIsItsWordsAlone() async throws {
        let one = try ask
        iPad.campus.says.withLock { $0.asks = [PenAsk(id: one.id, at: one.at, course: one.course, title: one.title, question: nil, material: nil, state: .open)] }
        let place = try await opened()
        let made = try page(place)
        #expect(made.background == nil && !calls.contains { $0.hasPrefix("GET material") })
        guard case .text(let body)? = iPad.store.elements(notebook: place.notebook, page: made.id).first?.kind else { Issue.record("no words"); return }
        #expect(body.string == one.title)
    }

    @Test func aPageTheFileDoesNotHaveLeavesTheWords() async throws {
        let one = try ask
        iPad.campus.says.withLock { $0.asks = [PenAsk(id: one.id, at: one.at, course: one.course, title: one.title, question: "ש", material: .init(id: file, page: 9), state: .open)] }
        let place = try await opened()
        #expect(try page(place).background == nil && iPad.store.lastError != nil)
    }

    @Test func theSameQuestionAgainLeadsToThePageItHas() async throws {
        let one = try ask, place = try await opened()
        iPad.relaunch()
        iPad.campus.says.withLock { $0.asks = [one] }
        #expect(try await opened() == place)
        #expect(iPad.store.liveNotebooks.count == 1 && desk.waiting.isEmpty)
    }

    @Test func twoTapsMakeOnePage() async throws {
        _ = await desk.lookForAsks()
        let one = try ask
        async let first = desk.open(one)
        async let second = desk.open(one)
        _ = await (first, second)
        #expect(iPad.store.liveNotebooks.count == 1)
    }

    @Test func thePagesThatTakeItsPlaceOrFollowItAnswerItToo() async throws {
        let place = try await opened(), id = try page(place).ask, store = iPad.store, notebook = place.notebook
        let next = try #require(store.addPage(to: notebook, after: place.page))
        #expect(store.addWaitingPage(to: notebook))
        store.clearPages([try #require(place.page)], in: notebook)
        #expect(store.notebook(notebook)?.livePages.map(\.ask) == [id, id, id])
        #expect(store.notebook(notebook)?.livePages.contains { $0.id == next } == true)
        #expect(try page(NotebookLink(notebook: notebook, page: next)).copy().ask == nil)
    }

    @Test func anIndexOfAnEarlierBuildReadsAsItWas() throws {
        let page = Page(id: UUID(), paper: .grid, paperColor: .white)
        let written = try JSONEncoder().encode(page)
        #expect(!String(decoding: written, as: UTF8.self).contains("ask"))
        #expect(try JSONDecoder().decode(Page.self, from: written) == page)
    }

    // MARK: The address

    @Test func anAddressOpensOnlyAQuestionThatWaits() async throws {
        #expect(await desk.ask(at: URL(string: "seder-notebook://ask/\(try ask.id.uuidString.lowercased())")!) == (try ask))
        for other in ["seder-notebook://ask/\(UUID())", "seder-notebook://ask/x", "seder-notebook://\(UUID())/\(UUID())", "https://ask/\(try ask.id)"] {
            #expect(await desk.ask(at: URL(string: other)!) == nil)
        }
        #expect(iPad.store.liveNotebooks.isEmpty)
    }

    // MARK: Nothing is lost on the way

    @Test func withNoNetworkTheRowSaysSoAndTheNextTapOpensTheWords() async throws {
        _ = await desk.lookForAsks()
        say(.noNetwork)
        #expect(await desk.open(try ask) == nil)
        #expect(desk.failed[file] == .offline && desk.waiting.count == 1 && iPad.store.liveNotebooks.isEmpty)
        let place = try #require(await desk.open(try ask))
        await told()
        #expect(try page(place).background == nil && desk.waiting.isEmpty)
        // The platform is told once there is a network, and the question does not come back meanwhile.
        say(nil)
        iPad.campus.platform.forget()
        iPad.wait(minutes: 1)
        _ = await desk.lookForAsks()
        #expect(calls.first?.hasSuffix("/opened") == true && desk.waiting.isEmpty && desk.opened.isEmpty)
    }

    @Test(arguments: [(401, "SDR-PEN-001"), (403, "SDR-PEN-002"), (403, "SDR-PEN-003"), (404, "SDR-PEN-004"), (500, "SDR-SYS-001")])
    func aRefusalAtAnyStepLeavesEveryPageAndStroke(status: Int, code: String) async throws {
        let place = try await opened(), before = try page(place)
        let note = [PageElement(frame: CGRect(x: 0, y: 500, width: 100, height: 40), kind: .text(TextBody(string: "שלי")))]
        iPad.store.save(note, notebook: place.notebook, page: before.id)
        say(StubPlatform.refusal(status, code))
        desk.wakeAsks()
        _ = await desk.lookForAsks()
        await iPad.front(anyway: true)
        await desk.disconnect()
        iPad.relaunch()
        #expect(iPad.store.elements(notebook: place.notebook, page: before.id) == note)
        #expect(iPad.store.notebook(place.notebook)?.livePages.first?.ask == before.ask)
    }
}
