import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// A question that was solved here goes back: only its pages, only at a press, in the order the
/// platform asks for; and whatever fails on the way, no stroke and no page is lost, and what waits
/// goes out later as it was pressed.
@MainActor struct SederAnswersTests {
    private let iPad: StudentIPad
    private let ask: UUID
    private let place: NotebookLink

    init() async throws {
        iPad = try StudentIPad()
        let ask = try #require(Campus.asks().first)
        self.ask = ask.id
        let source = PenFile(id: try #require(ask.material).id, course: ask.course, title: "תרגיל 5", kind: .assignment, lesson: nil, pages: 3, addedAt: ask.at)
        let pdf = try testPDF(3)
        iPad.campus.says.withLock {
            $0.me = PenMe(account: $0.me.account, institution: $0.me.institution, courses: $0.me.courses, can: .init(material: true, asks: true, pages: true))
            $0.asks = [ask]
            $0.files[ask.course] = [source]
            $0.pdfs[source.id] = pdf
        }
        try await iPad.connect()
        _ = await iPad.desk.lookForAsks()
        let waits = try #require(iPad.desk.waiting.first)
        place = try #require(await iPad.desk.open(waits))
        while let telling = iPad.desk.telling { await telling.value }
        write(1)
        iPad.campus.platform.forget()
    }

    private var desk: SederDesk { iPad.desk }
    private var store: NotebookStore { iPad.store }
    private var first: UUID { place.page ?? ask }
    private var state: HandState? { desk.handState(ask) }
    private var says: Campus.Says { iPad.campus.says.withLock { $0 } }
    private func wire(_ id: UUID) -> String { id.uuidString.lowercased() }
    private func refuse(_ step: String, _ answer: StubPlatform.Answer) { iPad.campus.says.withLock { $0.refuses = (step, answer) } }
    private func lose(_ step: String) { iPad.campus.says.withLock { $0.loses = step } }
    private func allow() { iPad.campus.says.withLock { ($0.refuses, $0.instead, $0.loses) = (nil, nil, nil) } }
    /// Later, by itself: nobody presses.
    private func later(minutes: Double = 2) async {
        iPad.wait(minutes: minutes)
        _ = await desk.lookForAsks()
        await settled()
    }
    private var isSent: Bool { if case .sent = state { true } else { false } }
    private var isChanged: Bool { if case .changed = state { true } else { false } }
    /// What was said in the calls of one step, in their order.
    private func said(_ step: String) -> [[String: Any]] { zip(steps, iPad.campus.platform.asked).filter { $0.0 == step }.map(\.1.json) }
    /// Nothing is on its way, and so nothing keeps the app running.
    private func settled() async {
        while let handing = desk.handing { await handing.value }
        let seconds = iPad.seconds.withLock { $0 }
        #expect(seconds.begun == seconds.ended)
    }
    private func press() async { desk.handBack(ask); await settled() }

    /// So many strokes on a page of the question's notebook.
    private func write(_ strokes: Int, on page: UUID? = nil) {
        store.save(Self.ink(strokes), notebook: place.notebook, page: page ?? first)
    }
    private static func ink(_ strokes: Int) -> PKDrawing {
        PKDrawing(strokes: (0..<strokes).map { at in
            let points = (0..<4).map { PKStrokePoint(location: CGPoint(x: 100 + 10 * $0, y: 900 + 20 * at), timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1) }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 0)))
        })
    }
    private func strokes(on page: UUID? = nil) -> Int { store.drawing(notebook: place.notebook, page: page ?? first).strokes.count }
    /// What each call was, without ids and what is in the files.
    private var steps: [String] {
        iPad.campus.platform.calls.map { call in
            let parts = call.split(separator: "/").map(String.init)
            return parts[0] == "PUT " ? "PUT \(parts[2])" : ([parts[0]] + parts.dropFirst(2)).joined(separator: " ")
        }
    }

    // MARK: What is said

    /// Our words for each call, beside the saved ones: every field, and none of ours that is not there.
    @Test func eachCallIsWrittenAndReadAsItIsSaved() async throws {
        func same(_ ours: some Encodable, _ name: String) throws {
            let ours = try #require(JSONSerialization.jsonObject(with: PenAPI.encoder.encode(ours)) as? NSDictionary)
            #expect(try ours == #require(JSONSerialization.jsonObject(with: fixture(name)) as? NSDictionary))
        }
        try same(PenAPI.decoder.decode(PenPut.self, from: fixture("page-put")), "page-put")
        try same(PenAPI.decoder.decode(PenDone.self, from: fixture("page-done")), "page-done")
        let none = PenPut(ask: "a", upload: "b", bytes: 1, revision: 1, base: nil)
        #expect(String(decoding: try PenAPI.encoder.encode(none), as: UTF8.self).contains(#""base":null"#))

        let stub = StubPlatform()
        func says(_ name: String, _ status: Int = 200) throws { let body = try fixture(name); stub.answers { _ in .status(status, body) } }
        try says("page-put-answer")
        #expect(try await stub.api.put(none, as: "p") == PenPlace(url: URL(string: "https://files.example/put-picture")!, headers: ["Content-Type": "image/png"]))
        try says("page-put-have")
        #expect(try await stub.api.put(none, as: "p") == nil)
        try says("error-conflict", 409)
        await #expect(throws: PenError.newerThere(revision: 9)) { _ = try await stub.api.put(none, as: "p") }
        stub.forget()
        try says("answer-missing")
        #expect(try await stub.api.answer(ask, pages: ["d4e5f6a7-0004-4000-8000-000000000001", "d4e5f6a7-0004-4000-8000-000000000002"]) == ["d4e5f6a7-0004-4000-8000-000000000002"])
        #expect(try NSDictionary(dictionary: #require(stub.asked.first).json) == #require(JSONSerialization.jsonObject(with: fixture("answer")) as? NSDictionary))
        try says("answer-taken")
        #expect(try await stub.api.answer(ask, pages: ["x"]).isEmpty)
    }

    /// The platform refuses a page whose size is not in whole points, and a slide's page seldom is.
    @Test func thePagesSizeIsSentInWholePoints() throws {
        let done = PenDone(ask: "a", upload: "u", revision: 1, base: nil, size: .init(width: 768, height: 1093.4), changedAt: .now)
        let sent = String(decoding: try PenAPI.encoder.encode(done), as: UTF8.self)
        #expect(sent.contains(#""height":1093"#) && !sent.contains("1093."))
    }

    @Test func thePictureGoesAndThenTheAnswerAndNothingElse() async throws {
        #expect(state == .ready)
        let other = store.create(title: "יומן")
        store.save(Self.ink(2), notebook: other.id, page: try #require(other.pages.first).id)
        await press()
        #expect(steps == ["PUT pages", "PUT picture", "POST pages done", "POST asks answer"], "\(iPad.campus.platform.calls)")
        let page = wire(first), put = try #require(said("PUT pages").first), done = try #require(said("POST pages done").first)
        #expect(iPad.campus.platform.calls.first == "PUT pages/\(page)" && says.answers == [ask: [page]] && Array(says.pages.keys) == [page])
        #expect(Set(put.keys) == ["ask", "upload", "bytes", "revision", "base"] && Set(done.keys) == ["ask", "upload", "revision", "base", "size", "changedAt"])
        #expect(put["ask"] as? String == wire(ask) && put["base"] is NSNull && put["upload"] as? String == done["upload"] as? String)
        #expect(says.uploads.count == 1)
        // The token only to the platform itself.
        for asked in iPad.campus.platform.asked { #expect((asked.headers["Authorization"] == nil) == asked.call.contains("/put/")) }
        #expect(isSent)
        #expect(!files(under: iPad.library).contains { $0.contains("/sending/") })
    }

    /// On the page the strip stays where the student put it; in the picture it covers nothing.
    @Test func theTapeIsLiftedInThePictureAndNotOnThePage() async throws {
        func picture(open: Bool) async throws -> Data {
            let strip = PageElement(frame: CGRect(x: 100, y: 880, width: 300, height: 60), kind: .tape(TapeBody(points: [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)], width: 60, colour: [1, 0.8, 0.2, 1], open: open)))
            store.save(store.elements(notebook: place.notebook, page: first).filter { $0.tape == nil } + [strip], notebook: place.notebook, page: first)
            await press()
            #expect(isSent && store.elements(notebook: place.notebook, page: first).last?.tape?.open == open)
            let upload = try #require(says.pages[wire(first)]?.upload), said = try #require(says.uploads[upload])
            #if canImport(UIKit)
            return said
            #else
            return Data(String(decoding: said, as: UTF8.self).drop { $0 != ":" }.utf8) // without the revision in the file's name
            #endif
        }
        #expect(try await picture(open: false) == picture(open: true))
    }

    @Test func aBoardIsNoPageOfTheAnswer() async throws {
        var board = Page.board()
        board.ask = ask
        let other = store.create(title: "לוח", pages: [board])
        store.save(Self.ink(1), notebook: other.id, page: board.id)
        await press()
        #expect(says.answers[ask] == [wire(first)])
    }

    /// The question's own words are no answer to it.
    @Test func aPageNobodyWroteOnHasNoKeyAndDoesNotLeave() async throws {
        store.trashNotebook(place.notebook)
        desk.wakeAsks()
        let asks = [try #require(Campus.asks().first)]
        iPad.campus.says.withLock { $0.asks = asks }
        _ = await desk.lookForAsks()
        let waits = try #require(desk.waiting.first)
        let new = try #require(await desk.open(waits)), page = try #require(new.page)
        #expect(new.notebook != place.notebook && !store.elements(notebook: new.notebook, page: page).isEmpty && state == nil)
        await press()
        #expect(!steps.contains { $0.hasPrefix("PUT") })
        store.save(Self.ink(1), notebook: new.notebook, page: page)
        #expect(state == .ready)
    }

    @Test func nothingLeavesByItself() async throws {
        write(3)
        iPad.wait(minutes: 5)
        _ = await desk.lookForAsks()
        await iPad.front(anyway: true)
        iPad.relaunch()
        _ = await desk.lookForAsks()
        await settled()
        #expect(!steps.contains { $0.hasPrefix("PUT") || $0.hasSuffix("answer") } && state == .ready)
    }

    @Test func aChangeIsHandedBackAgainAndAPageThatDidNotChangeIsNotSentTwice() async throws {
        let next = try #require(store.addPage(to: place.notebook, after: first))
        write(1, on: next)
        _ = store.addPage(to: place.notebook, after: next) // nobody writes on it
        await press()
        #expect(says.answers[ask] == [wire(first), wire(next)])
        iPad.campus.platform.forget()
        write(2, on: next)
        #expect(isChanged)
        await press()
        #expect(iPad.campus.platform.calls.filter { $0.hasPrefix("PUT pages/") } == ["PUT pages/\(wire(next))"])
        #expect(says.answers[ask] == [wire(first), wire(next)])
        store.trashPages([next], in: place.notebook)
        #expect(isChanged)
        await press()
        #expect(says.answers[ask] == [wire(first)])
        #expect(isSent)
    }

    // MARK: Who may

    @Test func thereIsNoKeyWhereThePlatformTakesNoPagesOrTheQuestionIsNotOfThisAccount() async throws {
        #expect(desk.handState(nil) == nil && desk.handState(UUID()) == nil)
        await desk.disconnect()
        try await iPad.connect(as: "two")
        iPad.campus.platform.forget()
        #expect(state == nil)
        await press()
        await desk.disconnect()
        try await iPad.connect()
        #expect(state == .ready)
        iPad.campus.says.withLock { $0.me = PenMe(account: $0.me.account, institution: $0.me.institution, courses: $0.me.courses, can: .init(material: true, asks: true)) }
        await iPad.front(anyway: true)
        #expect(state == nil)
        await press()
        #expect(!steps.contains { $0.hasPrefix("PUT") })
    }

    /// "No" and an older platform that does not say are the same: no key, and also what was pressed before stays here.
    @Test(arguments: [false, nil] as [Bool?]) func whileThePlatformTakesNoPagesThereIsNoKeyAndNothingLeaves(pages: Bool?) async throws {
        func takes(_ pages: Bool?) async {
            iPad.campus.says.withLock { $0.me = PenMe(account: $0.me.account, institution: $0.me.institution, courses: $0.me.courses, can: .init(material: true, asks: true, pages: pages)) }
            await iPad.front(anyway: true)
        }
        await takes(pages)
        #expect(desk.kept.me?.can.pages == pages && state == nil)
        await press()
        await takes(true)
        refuse("PUT pages", .noNetwork)
        await press()
        #expect(state == .waits(.offline))
        allow()
        await takes(pages)
        iPad.campus.platform.forget()
        iPad.wait(minutes: 5)
        desk.wakeAsks()
        _ = await desk.lookForAsks()
        await settled()
        #expect(state == nil && says.pages.isEmpty && says.uploads.isEmpty && says.answers.isEmpty)
        #expect(!steps.contains { $0.hasPrefix("PUT") || $0.hasSuffix("answer") } && strokes() == 1)
    }

    @Test func whoDisconnectedSendsNothingAfterConnectingAgain() async throws {
        refuse("pages", .noNetwork)
        await press()
        #expect(state == .waits(.offline))
        await desk.disconnect()
        allow()
        try await iPad.connect()
        _ = await desk.lookForAsks()
        await settled()
        #expect(says.answers.isEmpty && state == .ready)
        #expect(!files(under: iPad.library).contains { $0.contains("/sending/") })
    }

    @Test func aQuestionThatTakesNoPagesHasNoKey() async throws {
        let asks = try Campus.asks(), other = try #require(asks.last)
        #expect(other.back == false)
        iPad.campus.says.withLock { $0.asks = [other] }
        desk.wakeAsks()
        _ = await desk.lookForAsks()
        let new = try #require(await desk.open(other)), page = try #require(new.page)
        store.save(Self.ink(1), notebook: new.notebook, page: page)
        #expect(desk.handState(other.id) == nil)
        desk.handBack(other.id)
        await settled()
        #expect(says.pages.isEmpty && !steps.contains { $0.hasPrefix("PUT") })
        // What a page here already is stays: the platform says now that it takes pages.
        let now = PenAsk(id: other.id, at: other.at, course: other.course, title: other.title, question: nil, material: nil, state: .open, back: true)
        #expect(await desk.open(now) == new && desk.handState(other.id) == .ready)
        iPad.relaunch()
        #expect(desk.handState(other.id) == .ready)
    }

    /// The notebook of another page of the question has a password of its own.
    @Test func aPageInALockedNotebookIsNotLeftOutInSilence() async throws {
        var page = Page(id: UUID(), paper: .lined, paperColor: .white)
        page.ask = ask
        let other = store.create(title: "עוד", pages: [page])
        store.save(Self.ink(1), notebook: other.id, page: page.id)
        try store.locks.setPassword("א", hint: "", face: false)
        try store.locks.lock(notebooks: [other.id])
        await press()
        #expect(state == .failed(.locked) && iPad.campus.platform.calls.isEmpty)
        store.locks.open([other.id])
        await press()
        #expect(isSent && says.answers[ask]?.count == 2)
    }

    @Test func moreThanThirtyPagesAreSaidBeforeAnythingIsSent() async throws {
        var last = first
        for _ in 0..<30 {
            last = try #require(store.addPage(to: place.notebook, after: last))
            write(1, on: last)
        }
        #expect(state == .failed(.tooMany))
        await press()
        #expect(iPad.campus.platform.calls.isEmpty)
        store.trashPages([last], in: place.notebook)
        #expect(state == .ready)
        await press()
        #expect(says.answers[ask]?.count == 30)
    }

    // MARK: Whatever fails

    /// The press is on the disk before the app does anything else, and the pages go out at the next opening.
    @Test func whoeverClosesTheAppRightAfterThePressLosesNothing() async throws {
        let closed = desk, folder = try #require(desk.connection.accountFolder)
        closed.pens[ObjectIdentifier(closed)] = { true } // it gets no further than the press
        desk.handBack(ask)
        #expect(ConnectFile.read(HandBacks.self, at: SederDesk.handed(in: folder))?.questions[ask]?.pressed != nil)
        #expect(iPad.seconds.withLock { $0.begun == 1 && $0.ended == 0 })
        closed.handing?.cancel()
        while let handing = closed.handing { await handing.value }
        iPad.relaunch()
        #expect(state == .sending && iPad.campus.platform.calls.isEmpty)
        await later(minutes: 0)
        #expect(isSent && says.answers == [ask: [wire(first)]])
    }

    /// The choice to replace is not asked for again because there was no network meanwhile.
    @Test func anotherPressOnWhatWaitsIsTheSameSending() async throws {
        iPad.campus.says.withLock { $0.pages[wire(first)] = ("another", 40) }
        await press()
        refuse("/put/picture", .noNetwork)
        await press()
        await press()
        let said = said("PUT pages").suffix(2)
        #expect(said.count == 2 && said.first?["upload"] as? String == said.last?["upload"] as? String)
        write(3)
        allow()
        await press()
        #expect(isSent && says.pages[wire(first)]?.upload != "another")
    }

    /// The picture is there and the word of it did not come, or its answer was lost: the same sending again finds it.
    @Test(arguments: ["PUT pages", "/put/picture", "/done", "/answer"]) func anAnswerThatIsLostOnTheWayIsNotAConflict(step: String) async throws {
        lose(step)
        await press()
        #expect(state == .waits(.offline))
        allow()
        iPad.relaunch()
        await later()
        #expect(isSent && says.answers == [ask: [wire(first)]] && says.pages.count == 1)
        #expect(Set(said("PUT pages").compactMap { $0["upload"] as? String }).count == 1)
    }

    /// The student went on writing after an answer was lost, or so long passed that the sending has a new name: what
    /// the site has is what was sent from here, and not another's.
    @Test(arguments: [false, true]) func aLostAnswerAndANewSendingIsNotAConflict(writes: Bool) async throws {
        lose("/done")
        await press()
        allow()
        if writes {
            refuse("PUT pages", StubPlatform.refusal(404, "SDR-PEN-004")) // what waited is given up
            await later()
            #expect(state == .failed(.gone))
            allow()
            write(5)
            await press()
        } else {
            await later(minutes: 90)
        }
        #expect(isSent && says.pages[wire(first)]?.revision == store.notebook(place.notebook)?.livePages.first { $0.id == first }?.revision)
    }

    @Test func aSendingHasANewNameAfterAnHourAndNotBefore() async throws {
        refuse("/put/picture", .noNetwork)
        await press()
        await later(minutes: 50)
        await later(minutes: 20)
        let names = said("PUT pages").compactMap { $0["upload"] as? String }
        #expect(names.count == 3 && names[0] == names[1] && names[1] != names[2])
    }

    @Test func aPictureThatDidNotArriveIsSentAgainThreeTimesAtMost() async throws {
        refuse("/done", StubPlatform.refusal(409, "SDR-PEN-008"))
        await press()
        #expect(state == .failed(.notArrived) && says.answers.isEmpty && strokes() == 1)
        #expect(steps == Array(repeating: ["PUT pages", "PUT picture", "POST pages done"], count: 3).flatMap { $0 })
        #expect(Set(said("PUT pages").compactMap { $0["upload"] as? String }).count == 3)
        allow()
        await press()
        #expect(isSent)
    }

    @Test func aPageThatIsNotOnTheSiteAnyMoreIsSentAgainAndThenTheAnswer() async throws {
        let next = try #require(store.addPage(to: place.notebook, after: first))
        write(1, on: next)
        await press()
        // It was taken off the site, and the other page changed here.
        iPad.campus.says.withLock { $0.pages[wire(first)] = nil }
        write(2, on: next)
        iPad.campus.platform.forget()
        await press()
        #expect(steps == ["PUT pages", "PUT picture", "POST pages done", "POST asks answer", "PUT pages", "PUT picture", "POST pages done", "POST asks answer"])
        #expect(isSent && Set(says.pages.keys) == [wire(first), wire(next)])
    }

    @Test func pagesThatGoOnMissingAreNotSentForEver() async throws {
        let body = try JSONSerialization.data(withJSONObject: ["missing": [wire(first)]])
        refuse("/answer", .status(200, body))
        await press()
        #expect(state == .failed(.notArrived) && steps.filter { $0 == "POST asks answer" }.count == 3 && strokes() == 1)
        let calls = steps.count
        await later(minutes: 60)
        #expect(Array(steps.dropFirst(calls)) == ["GET asks"]) // only whether there are new questions
    }

    /// Every step, and every way it may not go through.
    @Test(arguments: ["PUT pages", "/put/picture", "/done", "/answer"], ["offline", "401", "403-002", "403-003", "404", "409", "413", "429", "500"])
    func aFailureAtAnyStepLosesNothing(step: String, kind: String) async throws {
        let trouble: HandTrouble
        switch kind {
        case "offline": trouble = .offline; refuse(step, .noNetwork)
        case "401": trouble = .signIn; refuse(step, StubPlatform.refusal(401, "SDR-PEN-001"))
        case "403-002": trouble = .closed; refuse(step, StubPlatform.refusal(403, "SDR-PEN-002"))
        case "403-003": trouble = .consent; refuse(step, StubPlatform.refusal(403, "SDR-PEN-003", ["scope": "pen_pages"]))
        case "404": trouble = .gone; refuse(step, StubPlatform.refusal(404, "SDR-PEN-004"))
        case "409": trouble = .newerThere; refuse(step, StubPlatform.refusal(409, "SDR-PEN-005"))
        case "413": trouble = .tooLarge; refuse(step, StubPlatform.refusal(413, "SDR-PEN-006"))
        case "429": trouble = .later; refuse(step, .status(429, Data(), ["Retry-After": "30"]))
        default: trouble = .later; refuse(step, .status(500))
        }
        // The storage has no word of the platform's: only the size it does not take is final.
        let atStorage = step.hasPrefix("/put/") && !["offline", "413"].contains(kind), expected = atStorage ? HandTrouble.later : trouble
        let before = store.notebook(place.notebook)
        await press()
        #expect(state == (expected.waits ? .waits(expected) : .failed(expected)))
        #expect(says.answers.isEmpty && strokes() == 1 && store.notebook(place.notebook) == before)
        #expect(desk.connection.missingConsent == nil)

        // The student goes on writing, and closes the app. What waited goes out as it was pressed.
        let pressed = before?.livePages.first { $0.id == first }?.revision
        write(4)
        iPad.relaunch()
        allow()
        #expect(strokes() == 4)
        if expected == .signIn { try await iPad.connect() }
        iPad.wait(minutes: 2)
        _ = await desk.lookForAsks()
        await settled()
        if expected.waits {
            #expect(says.answers == [ask: [wire(first)]] && says.pages[wire(first)]?.revision == pressed)
            #expect(isChanged)
        } else {
            #expect(says.answers.isEmpty)
        }
        await press()
        #expect(says.answers == [ask: [wire(first)]])
        #expect(isSent)
        #expect(strokes() == 4)
    }

    /// The storage's own refusal is not a word of the platform's: its body here has none of its codes.
    @Test func aPlaceToPutThatEndedIsAskedForAgain() async throws {
        refuse("/put/picture", .status(403, Data("<Error/>".utf8)))
        await press()
        #expect(state == .waits(.later))
        allow()
        iPad.wait(minutes: 0.25)
        _ = await desk.lookForAsks()
        await settled()
        #expect(says.answers.count == 1 && steps.filter { $0 == "PUT picture" }.count == 2)
    }

    /// Also where the other revision has the very number that the page has here.
    @Test(arguments: [0, 97]) func anotherRevisionOnTheSiteIsReplacedOnlyWhenTheStudentSaysSo(more: Int) async throws {
        await press()
        write(2)
        let mine = try #require(store.notebook(place.notebook)?.livePages.first { $0.id == first }?.revision), theirs = mine + more
        iPad.campus.says.withLock { $0.pages[wire(first)] = ("another", theirs) }
        iPad.campus.platform.forget()
        await press()
        #expect(state == .failed(.newerThere) && says.pages[wire(first)]?.upload == "another" && strokes() == 2)
        #expect(steps == ["PUT pages"])
        await later(minutes: 60)
        #expect(steps.filter { $0 == "PUT pages" }.count == 1)
        // The choice is there also after the app was closed, and it is sent over that revision and no other.
        iPad.relaunch()
        #expect(state == .failed(.newerThere))
        iPad.campus.platform.forget()
        await press()
        #expect(said("PUT pages").first?["base"] as? Int == theirs)
        #expect(isSent && says.pages[wire(first)]?.revision == mine && says.pages[wire(first)]?.upload != "another")
    }

    @Test func aPageThatIsNotReplacedDoesNotHoldUpTheOthersAndThereIsNoAnswerYet() async throws {
        let next = try #require(store.addPage(to: place.notebook, after: first))
        write(1, on: next)
        iPad.campus.says.withLock { $0.pages[wire(first)] = ("another", 40) }
        await press()
        #expect(state == .failed(.newerThere) && says.answers.isEmpty && Set(says.pages.keys) == [wire(first), wire(next)])
        iPad.campus.platform.forget()
        await press()
        #expect(says.answers[ask] == [wire(first), wire(next)] && steps.filter { $0 == "PUT pages" }.count == 1)
    }

    /// The form of an earlier build, with the whole description of the page.
    @Test func whatAnEarlierBuildKeptIsReadAndGoesOut() async throws {
        refuse("PUT pages", .noNetwork)
        await press()
        let file = SederDesk.handed(in: try #require(desk.connection.accountFolder))
        var kept = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        let revision = try #require(store.notebook(place.notebook)?.livePages.first { $0.id == first }?.revision)
        let page = #"{"id":"\#(wire(first))","page":{"ask":"\#(wire(ask))","course":"c","revision":\#(revision),"size":{"width":768,"height":1086},"changedAt":788000000,"trashed":false,"position":0}}"#
        let from = try #require(kept.range(of: #""waiting":["#)), to = try #require(kept[from.upperBound...].range(of: "]"))
        kept.replaceSubrange(from.upperBound..<to.lowerBound, with: page)
        kept = kept.replacing("{\"version\":1", with: "{\"told\":true,\"version\":1")
        try Data(kept.utf8).write(to: file)
        iPad.relaunch()
        #expect(state == .waits(nil) && desk.handed.questions[ask]?.waiting?.first?.revision == revision)
        allow()
        await later()
        #expect(isSent && !files(under: iPad.library).contains { $0.contains("corrupt") })
    }

    @Test func anAgreementIsWaitedForUntilTheAppComesBack() async throws {
        refuse("PUT pages", StubPlatform.refusal(403, "SDR-PEN-003", ["scope": "pen_pages"]))
        await press()
        iPad.wait(minutes: 3)
        _ = await desk.lookForAsks()
        await settled()
        #expect(steps.filter { $0 == "PUT pages" }.count == 1)
        allow()
        desk.wakeAsks()
        _ = await desk.lookForAsks()
        await settled()
        #expect(says.answers.count == 1)
    }

    @Test func nothingIsSentWhileThePencilIsDown() async throws {
        let isDown = Locked(true)
        desk.pens[ObjectIdentifier(desk)] = { isDown.withLock { $0 } }
        desk.handBack(ask)
        try await Task.sleep(for: .milliseconds(400))
        #expect(state == .sending && iPad.campus.platform.calls.isEmpty)
        isDown.withLock { $0 = false }
        await settled()
        #expect(says.answers.count == 1)
    }

    @Test func aPageWhoseFileDoesNotReadIsNotHandedBackWithoutIt() async throws {
        let ink = store.files(notebook: place.notebook, page: first).url(.ink), broken = Data(repeating: 7, count: 900)
        try broken.write(to: ink)
        await press()
        #expect(state == .failed(.unreadable) && iPad.campus.platform.calls.isEmpty)
        #expect(try Data(contentsOf: ink) == broken)
    }

    @Test func aPageThatWentToTheTrashMeanwhileDoesNotLeave() async throws {
        refuse("PUT pages", .noNetwork)
        await press()
        store.trashNotebook(place.notebook)
        allow()
        iPad.campus.platform.forget()
        iPad.wait(minutes: 1)
        _ = await desk.lookForAsks()
        await settled()
        #expect(!steps.contains { $0.hasPrefix("PUT") } && says.answers.isEmpty && state == nil)
    }
}
