import AVFAudio
import Foundation

/// Records into one notebook, whatever screen is open. There is one recorder in the app.
///
/// A recording is a line of files: a new one begins each time the sound comes back after it
/// was taken away (a call, another app, a microphone pulled out). The list on disk names a
/// file before its first sound, so an app that is closed in the middle loses nothing but the
/// last moment.
@Observable
final class Recorder {
    enum State: Equatable {
        case idle, running
        /// A call or another app has the microphone. It goes on when that ends.
        case held
    }

    /// What the student has to be told: why a recording did not start, or ended.
    enum Notice: Equatable {
        case notAllowed, noMicrophone, noSpace, stoppedByOther, failed

        var words: String {
            switch self {
            case .notAllowed: "אין גישה למיקרופון. אפשר לאשר אותה בהגדרות האייפד."
            case .noMicrophone: "המיקרופון לא זמין כרגע. ההקלטה לא התחילה."
            case .noSpace: "ההקלטה נעצרה: אין מספיק מקום פנוי באייפד. מה שהוקלט נשמר."
            case .stoppedByOther: "ההקלטה נעצרה: שיחה או אפליקציה אחרת תפסה את המיקרופון. מה שהוקלט נשמר."
            case .failed: "ההקלטה נעצרה בגלל תקלה. מה שהוקלט נשמר."
            }
        }
    }

    private(set) var state = State.idle
    /// Where it records.
    private(set) var notebook: UUID?
    private(set) var recording: UUID?
    /// How long the recording is, in whole seconds: a clock that changes once a second.
    private(set) var clock = 0
    private(set) var level: Float = 0
    var notice: Notice?

    @ObservationIgnored private let shelf: RecordingShelf
    @ObservationIgnored let microphone: Microphone
    @ObservationIgnored private(set) var writer: SoundWriter?
    @ObservationIgnored private var sound: UUID?
    /// The length of the files before the one being written.
    @ObservationIgnored private var before = 0.0
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// What else takes the sound as it comes: words are made of it while it is recorded.
    @ObservationIgnored var listener: (@Sendable (AVAudioPCMBuffer) -> Void)?

    init(shelf: RecordingShelf, microphone: Microphone) {
        (self.shelf, self.microphone) = (shelf, microphone)
    }

    var isOn: Bool { state != .idle }

    /// The second that is being recorded now, of the file it goes into.
    var moment: RecordingBook.Moment? {
        guard state == .running, let sound, let writer else { return nil }
        return .init(sound: sound, second: writer.progress.seconds)
    }

    /// Starts a new recording in the notebook. One that runs, there or elsewhere, ends first.
    func start(in notebook: UUID) async {
        stop()
        notice = nil
        guard await microphone.allowed() else {
            notice = .notAllowed
            return
        }
        guard state == .idle else { return } // another tap was quicker
        shelf.open(notebook)
        let made = RecordingBook.Recording(title: shelf.book(notebook).nextTitle, made: Date(), running: true)
        (self.notebook, recording, before, clock) = (notebook, made.id, 0, 0)
        shelf.change(notebook) { $0.recordings.append(made) }
        shelf.forgetSteps(notebook)
        do {
            try listen()
        } catch {
            finish(NotebookStore.isOutOfSpace(error) ? .noSpace : .noMicrophone)
        }
    }

    func stop() {
        if isOn { finish(nil) }
    }

    /// Opens a file, names it in the list, and lets the sound into it.
    private func listen() throws {
        guard let notebook, let recording else { return }
        let id = UUID()
        let file = "\(id.uuidString).aac"
        let listener = listener
        try microphone.start { [shelf] rate in
            try FileManager.default.createDirectory(at: shelf.folder(notebook), withIntermediateDirectories: true)
            let writer = try SoundWriter(url: shelf.folder(notebook).appending(path: file), rate: rate)
            self.writer = writer
            shelf.change(notebook) { book in
                book.sounds.append(.init(id: id, file: file))
                book.spans.append(.init(sound: id, at: Date(), seconds: 0))
                guard let i = book.recordings.firstIndex(where: { $0.id == recording }) else { return }
                book.recordings[i].clips.append(.init(sound: id, from: 0, to: 0))
            }
            return { buffer in
                writer.write(buffer)
                listener?(buffer)
            }
        }
        sound = id
        state = .running
        watch?.cancel()
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, self.state == .running else { return }
                self.look()
            }
        }
    }

    /// The clock and the level, and whether the sound still reaches the disk.
    func look() {
        guard let writer, let notebook else { return }
        let progress = writer.progress
        if let failure = progress.failure {
            finish(NotebookStore.isOutOfSpace(failure) ? .noSpace : .failed)
        } else if !shelf.store.liveNotebooks.contains(where: { $0.id == notebook }) {
            finish(nil) // the notebook went to the trash, and the recording with it
        } else if !microphone.listens() {
            // Another microphone was connected, or the one in use was pulled out: the sound
            // goes on from the new one. One that gives nothing twice in a row is not tried again.
            interrupted()
            if progress.seconds > 0 { resume(last: false) }
        } else {
            if level != progress.level { level = progress.level }
            let seconds = Int(before + progress.seconds)
            if clock != seconds { clock = seconds }
        }
    }

    /// The file being written ends here, and the list says how long it is.
    private func closeFile() {
        watch?.cancel()
        level = 0
        guard let notebook, let recording, let writer, let sound else { return }
        let progress = writer.progress
        writer.close()
        (self.writer, self.sound) = (nil, nil)
        before += progress.seconds
        shelf.change(notebook) { book in
            if let i = book.sounds.firstIndex(where: { $0.id == sound }) { book.sounds[i].seconds = progress.seconds }
            if let i = book.spans.firstIndex(where: { $0.sound == sound }) {
                book.spans[i].seconds = progress.seconds
                if let began = progress.began { book.spans[i].at = began }
            }
            guard let i = book.recordings.firstIndex(where: { $0.id == recording }),
                  let c = book.recordings[i].clips.firstIndex(where: { $0.sound == sound }) else { return }
            book.recordings[i].clips[c].to = progress.seconds
        }
    }

    private func finish(_ notice: Notice?) {
        microphone.stop()
        closeFile()
        if let notebook, let recording {
            shelf.change(notebook) { book in
                guard let i = book.recordings.firstIndex(where: { $0.id == recording }) else { return }
                book.recordings[i].running = nil
                book.recordings[i].clips.removeAll { $0.seconds == 0 }
                // Not one sound came: there is nothing to show.
                if book.recordings[i].clips.isEmpty { book.recordings.remove(at: i) }
            }
        }
        (state, notebook, recording, writer, sound) = (.idle, nil, nil, nil, nil)
        self.notice = notice
    }

    // MARK: What the system does to it

    /// A call came in, or another app took the microphone. What was heard is on disk already.
    func interrupted() {
        guard state == .running else { return }
        microphone.stop()
        closeFile()
        state = .held
    }

    /// The call ended, or the student came back to the app: the same recording goes on, in a
    /// file of its own. When the microphone does not come back and this was the `last` try,
    /// the recording ends and the student is told; before that it stays held.
    func resume(last: Bool = true) {
        guard state == .held else { return }
        do {
            try listen()
        } catch where last {
            finish(.stoppedByOther)
        } catch {
            microphone.stop()
        }
    }
}
