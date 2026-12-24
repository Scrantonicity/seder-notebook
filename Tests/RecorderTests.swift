#if canImport(UIKit)
import AVFAudio
import Foundation
import Testing
@testable import SederNotebook

/// A microphone that hears what the test gives it.
@MainActor
final class FakeMicrophone {
    var allows = true
    var broken = false
    /// The system stopped it: it hears nothing until it is started again.
    var deaf = false
    private(set) var taker: (@Sendable (AVAudioPCMBuffer) -> Void)?
    private(set) var starts = 0

    var microphone: Microphone {
        Microphone(allowed: { self.allows }, start: { taker in
            if self.broken { throw MicrophoneError.none }
            self.starts += 1
            self.deaf = false
            self.taker = try taker(48_000)
        }, stop: { self.taker = nil }, listens: { self.taker != nil && !self.deaf })
    }

    /// A tone, a tenth of a second at a time, as the system gives it.
    func hear(seconds: Double, loud: Float = 0.5) {
        for part in 0..<Int((seconds * 10).rounded()) { taker?(tone(from: part * 4800, frames: 4800, loud: loud)) }
    }
}

nonisolated func tone(from start: Int = 0, frames: Int, rate: Double = 48_000, loud: Float = 0.5) -> AVAudioPCMBuffer {
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
    sound.frameLength = AVAudioFrameCount(frames)
    for i in 0..<frames { sound.floatChannelData![0][i] = loud * sin(Float(start + i) * 2 * .pi * 440 / Float(rate)) }
    return sound
}

@MainActor
struct RecorderTests {
    let store: NotebookStore
    let shelf: RecordingShelf
    let ear = FakeMicrophone()
    let recorder: Recorder
    let notebook: UUID

    init() {
        store = NotebookStore(directory: tempDirectory())
        shelf = RecordingShelf(store: store)
        recorder = Recorder(shelf: shelf, microphone: ear.microphone)
        notebook = store.create(title: "מחברת").id
    }

    @Test func aRecordingIsWrittenAndItsLengthKept() async throws {
        await recorder.start(in: notebook)
        #expect(recorder.state == .running)
        #expect(shelf.book(notebook).recordings.first?.running == true)
        ear.hear(seconds: 3)
        recorder.look()
        #expect(recorder.clock == 3)
        #expect(recorder.level > 0.5)
        recorder.stop()

        let recording = try #require(shelf.book(notebook).live.first)
        #expect(recording.title == "הקלטה 1")
        #expect(recording.running == nil)
        #expect(abs(recording.seconds - 3) < 0.05)
        let file = try #require(shelf.url(of: recording.clips[0].sound, in: notebook))
        #expect(abs(try #require(SoundWriter.seconds(of: file)) - 3) < 0.2)
        // Another run of the app reads the same.
        let again = RecordingShelf(store: store)
        again.open(notebook)
        #expect(again.book(notebook) == shelf.book(notebook))
    }

    /// The app is killed: nothing is closed and nothing is said. What is on disk at that moment
    /// is copied, and the copy is opened as the next run would.
    @Test func aKillInTheMiddleLosesNothingButTheLastMoment() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 20)
        let after = store.directory.deletingLastPathComponent().appending(path: UUID().uuidString)
        try FileManager.default.copyItem(at: store.directory, to: after)

        let next = RecordingShelf(store: NotebookStore(directory: after))
        next.open(notebook)
        let recording = try #require(next.book(notebook).live.first)
        #expect(recording.running == nil)
        #expect(recording.seconds > 18, "found \(recording.seconds) of 20 seconds")
        #expect(next.found[notebook] == recording.id)
        // The ink written while it ran still finds its second.
        let made = try #require(next.book(notebook).spans.first).at
        #expect(next.book(notebook).map.moment(at: made.addingTimeInterval(7))?.second.rounded() == 7)
        recorder.stop()
    }

    @Test func aSoundWithoutAListComesBack() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 5)
        recorder.stop()
        try Data("{".utf8).write(to: shelf.folder(notebook).appending(path: "recordings.json"))

        let next = RecordingShelf(store: store)
        next.open(notebook)
        let recording = try #require(next.book(notebook).live.first)
        #expect(abs(recording.seconds - 5) < 0.2)
        #expect(next.found[notebook] == recording.id)
        let names = try FileManager.default.contentsOfDirectory(atPath: shelf.folder(notebook).path(percentEncoded: false))
        #expect(names.contains { $0.contains("corrupt") }, "the damaged list is set aside, not lost")
    }

    /// A list that is there and does not open says nothing of what is in it: opening the notebook writes
    /// nothing and lets no sound go, and a change is made in what the list holds once it opens.
    @Test func aListThatDoesNotOpenOnceLosesNothing() async throws {
        let folder = shelf.folder(notebook), list = folder.appending(path: "recordings.json")
        for _ in 1...2 {
            await recorder.start(in: notebook)
            ear.hear(seconds: 1)
            recorder.stop()
        }
        let sounds = shelf.book(notebook).sounds
        let written = Data("""
            {"version":1,"added":{},"spans":[],
            "sounds":[{"id":"\(sounds[0].id)","file":"\(sounds[0].file)","seconds":1,"imported":false},
            {"id":"\(sounds[1].id)","file":"\(sounds[1].file)","seconds":1,"imported":false}],
            "recordings":[{"id":"\(UUID())","title":"פתיחה","made":700000000,"clips":[{"sound":"\(sounds[0].id)","from":0,"to":1}]},
            {"id":"\(UUID())","title":"נמחקה מזמן","made":700000000,"deleted":700000000,"clips":[{"sound":"\(sounds[1].id)","from":0,"to":1}]}]}
            """.utf8)
        try written.write(to: list)
        try doesNotOpen(list)
        let next = RecordingShelf(store: store)
        next.open(notebook)
        try opensAgain(list)
        #expect(try Data(contentsOf: list) == written)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        #expect(sounds.allSatisfy { names.contains($0.file) })

        next.change(notebook) { $0.added["תמונה"] = Date() }
        let last = RecordingShelf(store: store)
        last.open(notebook)
        #expect(last.book(notebook).recordings.map(\.title) == ["פתיחה"]) // the other was long in the trash
        #expect(last.book(notebook).added.count == 1)
    }

    @Test func aCallHoldsTheRecordingAndItGoesOn() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 2)
        recorder.interrupted()
        #expect(recorder.state == .held)
        #expect(abs(try #require(shelf.book(notebook).live.first).seconds - 2) < 0.05, "what was heard is kept at once")
        recorder.resume()
        #expect(recorder.state == .running)
        ear.hear(seconds: 3)
        recorder.look()
        #expect(recorder.clock == 5)
        recorder.stop()
        let recording = try #require(shelf.book(notebook).live.first)
        #expect(shelf.book(notebook).live.count == 1)
        #expect(recording.clips.count == 2)
        #expect(abs(recording.seconds - 5) < 0.1)
        #expect(recorder.notice == nil)
    }

    @Test func aMicrophoneThatDoesNotComeBackIsSaid() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 2)
        recorder.interrupted()
        ear.broken = true
        recorder.resume()
        #expect(recorder.state == .idle)
        #expect(recorder.notice == .stoppedByOther)
        #expect(abs(try #require(shelf.book(notebook).live.first).seconds - 2) < 0.05)
    }

    /// Headphones are pulled out: the sound goes on from the iPad's own microphone, in the same recording.
    @Test func anotherMicrophoneTakesOver() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 2)
        ear.deaf = true
        recorder.look()
        #expect(recorder.state == .running)
        #expect(ear.starts == 2)
        ear.hear(seconds: 1)
        // None is left: held, and said when the student comes back.
        (ear.deaf, ear.broken) = (true, true)
        recorder.look()
        #expect(recorder.state == .held)
        recorder.resume()
        #expect(recorder.notice == .stoppedByOther)
        #expect(abs(try #require(shelf.book(notebook).live.first).seconds - 3) < 0.1)
    }

    @Test func withoutLeaveOrMicrophoneNothingIsLeftBehind() async {
        ear.allows = false
        await recorder.start(in: notebook)
        #expect(recorder.notice == .notAllowed)
        #expect(shelf.book(notebook).recordings.isEmpty)
        ear.allows = true
        ear.broken = true
        await recorder.start(in: notebook)
        #expect(recorder.notice == .noMicrophone)
        #expect(shelf.book(notebook).recordings.isEmpty)
        #expect(!recorder.isOn)
    }

    /// A disk that is full: writing fails, and what came before stays.
    @Test func aFullDiskStopsItCleanly() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 2)
        recorder.writer?.close(CocoaError(.fileWriteOutOfSpace))
        ear.hear(seconds: 2)
        recorder.look()
        #expect(recorder.state == .idle)
        #expect(recorder.notice == .noSpace)
        #expect(abs(try #require(shelf.book(notebook).live.first).seconds - 2) < 0.05)
    }

    @Test func aNotebookInTheTrashIsNoLongerRecorded() async {
        await recorder.start(in: notebook)
        ear.hear(seconds: 1)
        store.trashNotebook(notebook)
        recorder.look()
        #expect(!recorder.isOn)
    }

    @Test func recordingsGoWithACopyOfTheNotebook() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 2)
        recorder.stop()
        let words = UUID()
        shelf.change(notebook) { $0.added[words.uuidString] = Date() }
        let copy = try #require(store.duplicateNotebook(notebook))
        shelf.open(copy)
        let recording = try #require(shelf.book(copy).live.first)
        let file = try #require(shelf.url(of: recording.clips[0].sound, in: copy))
        #expect(SoundWriter.seconds(of: file) != nil)
        #expect(file != shelf.url(of: recording.clips[0].sound, in: notebook))
    }

    /// Tidying a notebook's folder up must know the recordings are no page's leftovers.
    @Test func tidyingKeepsTheRecordings() async throws {
        let page = try #require(store.addPage(to: notebook))
        await recorder.start(in: notebook)
        ear.hear(seconds: 1)
        recorder.stop()
        store.trashPages([page], in: notebook)
        store.deleteForever(page: page, in: notebook)
        store.purge()
        let next = NotebookStore(directory: store.directory)
        let kept = RecordingShelf(store: next)
        kept.open(notebook)
        #expect(kept.book(notebook).live.count == 1)
        #expect(kept.found.isEmpty)
    }
}
#endif
