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
        let ask = try #require(PenAPI.decoder.decode(PenList<PenAsk>.self, from: fixture("asks")).items.first)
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
    private func allow() { iPad.campus.says.withLock { ($0.refuses, $0.instead) = (nil, nil) } }
    private func settled() async { while let handing = desk.handing { await handing.value } }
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

    @Test func aPageIsWrittenAsThePlatformReadsIt() throws {
        let saved = try fixture("page-put"), page = try PenAPI.decoder.decode(PenPage.self, from: saved)
        let ours = try #require(JSONSerialization.jsonObject(with: PenAPI.encoder.encode(page)) as? [String: Any])
        var theirs = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        #expect(ours["ask"] is NSNull)
        theirs["changedAt"] = ours["changedAt"] // the same moment, in another zone
        #expect(NSDictionary(dictionary: ours).isEqual(to: theirs))
        let answer = try PenAPI.decoder.decode(PenPut.self, from: fixture("page-put-answer"))
        #expect(answer.revision == 7 && answer.uploads.ink?.url.lastPathComponent == "put-ink" && answer.uploads.picture?.headers?["content-type"] == "image/png")
    }

    @Test func thePageGoesThenItsFilesThenTheAnswer() async throws {
        #expect(state == .ready)
        let other = store.create(title: "יומן")
        store.save(Self.ink(2), notebook: other.id, page: try #require(other.pages.first).id)
        await press()
        #expect(steps == ["PUT pages", "PUT ink", "PUT picture", "POST pages done", "POST asks answer"], "\(iPad.campus.platform.calls)")
        let said = try #require(iPad.campus.platform.asked.first).json, page = wire(first)
        #expect(iPad.campus.platform.calls.first == "PUT pages/\(page)" && says.answers == [ask: [page]] && Array(says.pages.keys) == [page])
        #expect(said["ask"] as? String == wire(ask) && said["course"] as? String == wire(Campus.statistics) && said["position"] as? Int == 0)
        #expect((said["material"] as? [String: Any])?["page"] as? Int == 1 && said["trashed"] as? Bool == false && said["lesson"] is NSNull)
        #expect((said["notebook"] as? [String: Any])?["title"] as? String == "תרגיל 5, שאלה 2")
        // The ink as it is on the disk, and the token only to the platform itself.
        let ink = try Data(contentsOf: store.files(notebook: place.notebook, page: first).url(.ink))
        #expect(says.uploads.values.contains(ink))
        for asked in iPad.campus.platform.asked { #expect((asked.headers["Authorization"] == nil) == asked.call.contains("/put/")) }
        guard case .sent = state else { Issue.record("\(String(describing: state))"); return }
        #expect(!files(under: iPad.library).contains { $0.contains("/sending/") })
    }

    /// The question's own words are no answer to it.
    @Test func aPageNobodyWroteOnHasNoKeyAndDoesNotLeave() async throws {
        store.trashNotebook(place.notebook)
        desk.wakeAsks()
        let asks = try PenAPI.decoder.decode(PenList<PenAsk>.self, from: fixture("asks")).items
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
        guard case .changed = state else { Issue.record("\(String(describing: state))"); return }
        await press()
        #expect(iPad.campus.platform.calls.filter { $0.hasPrefix("PUT pages/") } == ["PUT pages/\(wire(next))"])
        #expect(says.answers[ask] == [wire(first), wire(next)])
        store.trashPages([next], in: place.notebook)
        guard case .changed = state else { Issue.record("\(String(describing: state))"); return }
        await press()
        #expect(says.answers[ask] == [wire(first)])
        guard case .sent = state else { Issue.record("\(String(describing: state))"); return }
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

    // MARK: Whatever fails

    /// Every step, and every way it may not go through.
    @Test(arguments: ["PUT pages", "/put/ink", "/put/picture", "/done", "/answer"], ["offline", "401", "403-002", "403-003", "404", "409", "413", "429", "500"])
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
        let pressed = store.files(notebook: place.notebook, page: first).url(.ink)
        let ink = try Data(contentsOf: pressed)
        write(4)
        iPad.relaunch()
        allow()
        #expect(strokes() == 4)
        if expected == .signIn { try await iPad.connect() }
        iPad.wait(minutes: 2)
        _ = await desk.lookForAsks()
        await settled()
        if expected.waits {
            #expect(says.answers == [ask: [wire(first)]] && says.uploads.values.contains(ink))
            guard case .changed = state else { Issue.record("\(String(describing: state))"); return }
        } else {
            #expect(says.answers.isEmpty)
        }
        await press()
        #expect(says.answers == [ask: [wire(first)]])
        guard case .sent = state else { Issue.record("\(String(describing: state))"); return }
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
        #expect(says.answers.count == 1 && steps.filter { $0 == "PUT ink" }.count == 1)
    }

    @Test func theRevisionThePlatformHasIsNotWrittenOver() async throws {
        iPad.campus.says.withLock { $0.pages[wire(first)] = (99, ["a", "b"], true) }
        await press()
        #expect(state == .failed(.newerThere) && says.pages[wire(first)]?.revision == 99 && strokes() == 1)
        iPad.wait(minutes: 60)
        _ = await desk.lookForAsks()
        await settled()
        #expect(steps.filter { $0 == "PUT pages" }.count == 1)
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
