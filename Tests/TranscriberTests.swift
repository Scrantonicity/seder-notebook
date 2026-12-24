#if canImport(UIKit)
import AVFAudio
import Foundation
import Testing
@testable import SederNotebook

@MainActor
struct TranscriberTests {
    let store: NotebookStore
    let shelf: RecordingShelf
    let notebook: UUID
    let sound = UUID()
    let recording: UUID

    /// Two minutes of tone, quiet for a second at 0:45 and 1:30.
    init() throws {
        store = NotebookStore(directory: tempDirectory())
        shelf = RecordingShelf(store: store)
        notebook = store.create(title: "מחברת").id
        let made = RecordingBook.Recording(title: "ההרצאה", made: Date(timeIntervalSince1970: 1000), clips: [.init(sound: sound, from: 0, to: 120)])
        recording = made.id
        shelf.change(notebook) { [sound] book in
            book.sounds = [.init(id: sound, file: "\(sound.uuidString).caf", seconds: 120)]
            book.recordings = [made]
        }
        let rate = 8000.0
        let whole = tone(frames: Int(120 * rate), rate: rate)
        for quiet in [45.0, 90] { for i in Int(quiet * rate)..<Int((quiet + 1) * rate) { whole.floatChannelData![0][i] = 0 } }
        let file = try AVAudioFile(forWriting: shelf.folder(notebook).appending(path: "\(sound.uuidString).caf"), settings: whole.format.settings)
        try file.write(from: whole)
    }

    final class Listener {
        var knows = true
        var lengths: [Double] = []
        /// After this many stretches something goes wrong.
        var fails = Int.max
        var dictation: Dictation {
            Dictation(knows: { _ in self.knows }, allowed: { true }, words: { sound, _ in
                if self.lengths.count == self.fails { throw CocoaError(.featureUnsupported) }
                self.lengths.append(Double(sound.frameLength) / sound.format.sampleRate)
                return [.init(from: 1, to: 2, text: "שורה"), .init(from: 2.1, to: 3, text: "\(self.lengths.count)")]
            })
        }
    }

    private func finish(_ words: Transcriber) async {
        while words.recording != nil { await Task.yield() }
    }

    @Test func aLongRecordingIsHeardInStretchesThatEndWhereItIsQuiet() async {
        let listener = Listener()
        let words = Transcriber(shelf: shelf, dictation: listener.dictation)
        words.start(recording, in: notebook, language: "he-IL")
        await finish(words)
        let book = shelf.book(notebook).recordings[0]
        #expect(words.isDone(book))
        #expect(listener.lengths.count == 3)
        #expect((45.0...46).contains(listener.lengths[0]))
        #expect((90.0...91).contains(listener.lengths[0] + listener.lengths[1]))
        let lines = words.lines(of: book)
        #expect(lines.map(\.text) == ["שורה 1", "שורה 2", "שורה 3"])
        #expect(abs(lines[1].second - listener.lengths[0] - 1) < 0.01)
    }

    @Test func nothingIsHeardWhenTheIPadDoesNotKnowTheLanguageItself() async {
        let listener = Listener()
        listener.knows = false
        let words = Transcriber(shelf: shelf, dictation: listener.dictation)
        words.start(recording, in: notebook, language: "he-IL")
        await finish(words)
        #expect(listener.lengths.isEmpty)
        #expect(words.problem == Transcriber.cannot("he-IL"))
    }

    @Test func nothingIsHeardWhileTheMicrophoneListens() async {
        let listener = Listener()
        let words = Transcriber(shelf: shelf, dictation: listener.dictation)
        words.mayWork = { false }
        words.start(recording, in: notebook, language: "he-IL")
        await finish(words)
        #expect(listener.lengths.isEmpty)
        #expect(words.problem != nil)
    }

    @Test func whatWasHeardIsKeptAndTheRestGoesOnFromThere() async {
        let listener = Listener()
        listener.fails = 1
        let first = Transcriber(shelf: shelf, dictation: listener.dictation)
        first.start(recording, in: notebook, language: "he-IL")
        await finish(first)
        #expect(first.problem != nil)

        // The app was closed since.
        listener.fails = .max
        let second = Transcriber(shelf: shelf, dictation: listener.dictation)
        second.open(recording, in: notebook)
        let book = shelf.book(notebook).recordings[0]
        #expect(second.lines(of: book).count == 1)
        #expect(!second.isDone(book))
        second.start(recording, in: notebook, language: "he-IL")
        await finish(second)
        #expect(second.lines(of: book).map(\.text) == ["שורה 1", "שורה 2", "שורה 3"])
        #expect(second.isDone(book))
    }

    @Test func aTrimAndASplitShowTheWordsOfWhatIsLeft() async throws {
        let words = Transcriber(shelf: shelf, dictation: Listener().dictation)
        words.start(recording, in: notebook, language: "he-IL")
        await finish(words)
        let whole = words.lines(of: shelf.book(notebook).recordings[0])
        shelf.arrange(notebook) { $0.trim(recording, from: 40, to: 120) }
        let trimmed = words.lines(of: try #require(shelf.book(notebook).recording(recording)))
        #expect(trimmed.map(\.text) == ["שורה 2", "שורה 3"])
        #expect(abs(trimmed[0].second - (whole[1].second - 40)) < 0.01)
    }

    @Test func aLineIsPutRightAndAnEmptyOneIsTakenOut() async {
        let words = Transcriber(shelf: shelf, dictation: Listener().dictation)
        words.start(recording, in: notebook, language: "he-IL")
        await finish(words)
        let book = shelf.book(notebook).recordings[0]
        words.fix(words.lines(of: book)[0], in: notebook, to: " תוחלת ")
        words.fix(words.lines(of: book)[1], in: notebook, to: "")
        let again = Transcriber(shelf: shelf, dictation: Listener().dictation)
        again.open(recording, in: notebook)
        #expect(again.lines(of: book).map(\.text) == ["תוחלת", "שורה 3"])
    }

    @Test func aPauseOrALongLineBeginsANewOne() {
        var words = SoundWords(language: "en-US")
        words.add([.init(from: 0, to: 1, text: "one"), .init(from: 1.2, to: 2, text: "two"), .init(from: 4, to: 5, text: "three")])
        #expect(words.lines.map(\.text) == ["one two", "three"])
        #expect(words.lines[0].to == 2)
    }

    @Test func theWordsArePutOnAsManyPagesAsTheyNeed() throws {
        let lines = (1...120).map { "שורה \($0)" }
        let texts = SpokenPages.fill(lines)
        #expect(texts.count > 1)
        #expect(texts.map(\.string).joined(separator: "\n") == lines.joined(separator: "\n"))
        #expect(texts.allSatisfy { TextLayout($0, width: SpokenPages.box.width).height <= SpokenPages.box.height + 1 })

        let start = try #require(store.notebook(notebook)?.livePages.first?.id)
        let last = try #require(store.addPage(to: notebook, after: start))
        let first = try #require(store.addText(texts, to: notebook, after: start))
        let pages = try #require(store.notebook(notebook)).livePages.map(\.id)
        #expect(pages.count == texts.count + 2)
        #expect(pages[1] == first && pages.last == last)
        #expect(store.elements(notebook: notebook, page: first).map(\.kind) == [.text(texts[0])])
    }

    @Test func theWordsGoWithTheirSoundWhenItIsDeletedForGood() async {
        let words = Transcriber(shelf: shelf, dictation: Listener().dictation)
        words.start(recording, in: notebook, language: "he-IL")
        await finish(words)
        let file = words.file(sound, in: notebook).path(percentEncoded: false)
        #expect(FileManager.default.fileExists(atPath: file))
        shelf.trash([recording], in: notebook)
        #expect(FileManager.default.fileExists(atPath: file))
        shelf.deleteForever(recording, in: notebook)
        #expect(!FileManager.default.fileExists(atPath: file))
    }
}
#endif
