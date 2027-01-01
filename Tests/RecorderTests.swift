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

    /// The list is there and does not open: it stays as it is, nothing is taken for a recording that was
    /// lost, and what is recorded meanwhile joins what it holds.
    @Test func aListThatDoesNotOpenKeepsItsNamesAndWhatIsRecordedMeanwhile() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 2)
        recorder.stop()
        let first = try #require(shelf.book(notebook).live.first?.id)
        shelf.change(notebook) { $0.recordings[0].title = "מבוא" }
        let list = shelf.folder(notebook).appending(path: "recordings.json"), held = try Data(contentsOf: list)
        try doesNotOpen(list)

        let store = NotebookStore(directory: store.directory, retryEvery: .milliseconds(20)), next = RecordingShelf(store: store)
        let ear = FakeMicrophone(), recorder = Recorder(shelf: next, microphone: ear.microphone)
        await recorder.start(in: notebook)
        #expect(store.lastError != nil && next.found[notebook] == nil)
        ear.hear(seconds: 3)
        let during = try #require(next.book(notebook).recordings.map(\.id).first)
        #expect(during != first && next.book(notebook).recordings.count == 1)
        try opensAgain(list)
        #expect(try Data(contentsOf: list) == held)
        try await until { next.book(notebook).recordings.count == 2 }
        #expect(next.book(notebook).recordings.last?.running == true) // it goes on
        ear.hear(seconds: 1)
        recorder.stop()
        #expect(next.found[notebook] == nil)

        let after = RecordingShelf(store: store)
        after.open(notebook)
        #expect(after.book(notebook).live.map(\.id) == [first, during])
        #expect(after.book(notebook).live.first?.title == "מבוא")
        #expect(abs(try #require(after.book(notebook).live.last).seconds - 4) < 0.2)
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

    /// The student names and deletes one recording while another runs, and takes that back after it ended.
    @Test func aStepBackLeavesARecordingThatEndedSinceAsItIs() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 2)
        recorder.stop()
        let first = try #require(shelf.book(notebook).live.first)
        await recorder.start(in: notebook)
        ear.hear(seconds: 3)
        shelf.arrange(notebook) { $0.rename(first.id, to: "שיעור") }
        shelf.trash([first.id], in: notebook)
        recorder.stop()
        let ended = try #require(shelf.book(notebook).live.last)
        #expect(ended.running == nil && abs(ended.seconds - 3) < 0.05)
        shelf.undo(notebook)
        #expect(shelf.book(notebook).live.map(\.title) == ["שיעור", ended.title])
        shelf.undo(notebook)
        #expect(shelf.book(notebook).live == [first, ended])
        // One in which nothing was heard is gone when it ends, and does not come back with the step.
        await recorder.start(in: notebook)
        shelf.trash([first.id], in: notebook)
        recorder.stop()
        shelf.undo(notebook)
        #expect(shelf.book(notebook).recordings == [first, ended])
    }

    /// Headphones are pulled out between a step and its taking back: what runs is in two files by then.
    @Test func aStepBackWhileItRecordsKeepsBothOfItsFiles() async throws {
        await recorder.start(in: notebook)
        ear.hear(seconds: 2)
        recorder.stop()
        let first = try #require(shelf.book(notebook).live.first)
        await recorder.start(in: notebook)
        ear.hear(seconds: 3)
        shelf.trash([first.id], in: notebook)
        ear.deaf = true
        recorder.look()
        shelf.undo(notebook)
        ear.hear(seconds: 1)
        recorder.stop()
        // The next launch clears away sound that no recording needs.
        let next = RecordingShelf(store: NotebookStore(directory: store.directory))
        next.open(notebook)
        let kept = next.book(notebook).live
        #expect(kept.count == 2 && kept.first == first)
        let ended = try #require(kept.last)
        #expect(ended.clips.count == 2 && abs(ended.seconds - 4) < 0.1)
        let files = try ended.clips.map { try #require(next.url(of: $0.sound, in: notebook)) }
        #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) })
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
