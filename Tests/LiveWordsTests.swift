#if canImport(UIKit)
import AVFAudio
import Foundation
import Testing
@testable import SederNotebook

@MainActor
struct LiveWordsTests {
    /// A recogniser that says what the test tells it to.
    final class Ears {
        var knows = true
        var opened: [@MainActor (_ words: [Dictation.Word], _ isLast: Bool) -> Void] = []

        var dictation: Dictation {
            Dictation(knows: { _ in self.knows }, allowed: { true },
                      words: { _, _ in [.init(from: 1, to: 2, text: "אחרי ההקלטה")] },
                      listen: { _, heard in
                          self.opened.append(heard)
                          return Dictation.Ear(take: { _ in }, close: {})
                      })
        }
    }

    let store = NotebookStore(directory: tempDirectory())
    let ears = Ears()
    let microphone = FakeMicrophone()
    let settings = UserDefaults(suiteName: "live-\(UUID().uuidString)")!
    let notebook: UUID
    let sound = UUID()

    init() { notebook = store.create(title: "מחברת").id }

    private func newDesk() -> SoundDesk {
        SoundDesk(store: store, microphone: microphone.microphone, speaker: .silent(), dictation: ears.dictation, settings: settings)
    }

    private func word(_ text: String, _ from: Double = 0, _ to: Double = 0) -> Dictation.Word { .init(from: from, to: to, text: text) }

    private func look(_ live: LiveWords, at second: Double, level: Float = 1) {
        live.look(at: .init(sound: sound, second: second), level: level, in: notebook, language: "he-IL")
    }

    private func recording(running: Bool? = nil) -> RecordingBook.Recording {
        var made = RecordingBook.Recording(title: "הרצאה", made: .now, clips: [.init(sound: sound, from: 0, to: running == true ? 0 : 100)])
        made.running = running
        return made
    }

    @Test func theMicrophoneKeyHoldsWhatPlaysBeforeItRecords() async {
        let desk = newDesk(), made = recording()
        desk.shelf.change(notebook) { $0.recordings = [made] }
        await desk.play(made.id, in: notebook)
        #expect(desk.isHeard(in: notebook))
        #expect(!desk.isHeard(in: UUID()))
        await desk.tapMicrophone(in: notebook)
        #expect(!desk.player.isPlaying)
        #expect(!desk.recorder.isOn)
        #expect(desk.player.recording == made.id)
        await desk.tapMicrophone(in: notebook)
        #expect(desk.recorder.isOn)
        desk.recorder.stop()
    }

    @Test func theWordsStandOnTheScreenAsTheyAreSaidAndArePutRight() {
        let live = newDesk().live
        look(live, at: 0)
        ears.opened[0]([word("ממוצע"), word("המדגש")], false)
        #expect(live.now == ["ממוצע המדגש"])
        ears.opened[0]([word("ממוצע"), word("המדגם"), word("הוא")], false)
        #expect(live.now == ["ממוצע המדגם הוא"])
    }

    @Test func aStretchEndsWhereItIsQuietAndNeverLaterThanTheSystemListens() {
        let live = newDesk().live
        look(live, at: 0)
        look(live, at: 8, level: 0)
        #expect(ears.opened.count == 1)
        look(live, at: 20, level: 1)
        #expect(ears.opened.count == 1)
        look(live, at: 21, level: 0)
        #expect(ears.opened.count == 2)
        look(live, at: 21 + LiveWords.longest, level: 1)
        #expect(ears.opened.count == 3)
    }

    @Test func aStretchThatIsOverIsKeptAtTheSecondItWasSaid() {
        let desk = newDesk()
        desk.shelf.change(notebook) { $0.recordings = [recording(running: true)] }
        look(desk.live, at: 0)
        look(desk.live, at: 30, level: 0)
        // The next one has begun before the last answer of the first came.
        ears.opened[1]([word("סוף")], false)
        ears.opened[0]([word("בהתחלה", 1, 2)], true)
        #expect(desk.live.now == ["סוף"])
        ears.opened[1]([word("סוף", 4, 5)], true)
        #expect(desk.live.now.isEmpty)
        // The app was closed since.
        let again = Transcriber(shelf: desk.shelf, dictation: ears.dictation)
        again.open(desk.shelf.book(notebook).recordings[0].id, in: notebook)
        let lines = again.lines(of: desk.shelf.book(notebook).recordings[0])
        #expect(lines.map(\.text) == ["בהתחלה", "סוף"])
        #expect(lines.map(\.second) == [1, 34])
    }

    @Test func wordsShownAreNotLostWhenTheLastAnswerIsEmpty() {
        let desk = newDesk()
        look(desk.live, at: 5)
        ears.opened[0]([word("נאמר")], false)
        ears.opened[0]([], true)
        #expect(desk.transcriber.lines(of: recording(running: true)).map(\.text) == ["נאמר"])
    }

    @Test func theWordsMadeOfTheSoundTakeThePlaceOfTheCaughtOnes() {
        var words = SoundWords(language: "he-IL")
        words.add([word("נתפס", 3, 4), word("אחר כך", 60, 61)])
        words.put([word("מההקלטה", 2, 4)], from: 0, to: 50)
        #expect(words.lines.map(\.text) == ["מההקלטה", "אחר כך"])
    }

    @Test func aRecordingBringsItsWordsAndIsGoneOverWhenItEnds() async throws {
        let desk = newDesk()
        await desk.record(in: notebook)
        microphone.hear(seconds: 2)
        for _ in 0..<200 where ears.opened.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let ear = try #require(ears.opened.first)
        ear([word("בזמן ההקלטה")], true)
        let id = try #require(desk.recorder.recording)
        #expect(desk.live.isOn)
        #expect(desk.transcriber.lines(of: try #require(desk.shelf.book(notebook).recording(id))).map(\.text) == ["בזמן ההקלטה"])
        await desk.record(in: notebook)
        for _ in 0..<300 {
            if let made = desk.shelf.book(notebook).recording(id), made.running == nil, desk.transcriber.isDone(made) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!desk.live.isOn)
        #expect(desk.transcriber.lines(of: try #require(desk.shelf.book(notebook).recording(id))).map(\.text) == ["אחרי ההקלטה"])
    }

    @Test func anIPadThatDoesNotKnowTheLanguageSaysSoOnceAndRecords() async {
        ears.knows = false
        let desk = newDesk()
        await desk.record(in: notebook)
        #expect(desk.recorder.state == .running)
        #expect(desk.wordless?.contains("עברית") == true)
        microphone.hear(seconds: 2)
        await desk.record(in: notebook)
        #expect(desk.wordless == nil)
        await desk.record(in: notebook)
        #expect(desk.recorder.state == .running)
        #expect(desk.wordless == nil)
        #expect(ears.opened.isEmpty)
    }

    @Test func aRecogniserThatKeepsClosingIsLeftAlone() async throws {
        let desk = newDesk()
        await desk.record(in: notebook)
        microphone.hear(seconds: 1)
        for turn in 0..<LiveWords.tries {
            for _ in 0..<200 where ears.opened.count <= turn { try await Task.sleep(for: .milliseconds(10)) }
            try #require(ears.opened.count > turn)
            ears.opened[turn]([], true)
        }
        for _ in 0..<200 where desk.live.isOn { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!desk.live.isOn)
        #expect(ears.opened.count == LiveWords.tries)
        #expect(desk.recorder.state == .running)
    }

    @Test func onceClosedByHandTheWordsStayClosed() {
        let key = "transcript.closed"
        let before = Launch.toolDefaults.object(forKey: key)
        defer { Launch.toolDefaults.set(before, forKey: key) }
        Launch.toolDefaults.removeObject(forKey: key)
        var open = RecordingOpen()
        open.offerWords()
        #expect(open.words)
        open.turnWords(false)
        open.offerWords()
        #expect(!open.words)
        open.turnWords(true)
        open.words = false
        open.offerWords()
        #expect(open.words)
    }
}
#endif
