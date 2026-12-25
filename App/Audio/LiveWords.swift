import AVFAudio
import Foundation

/// The words of a recording while it is made. The sound goes on to the iPad's own recogniser as it
/// comes, a stretch at a time, and what is on screen is put right as more of it is heard. A stretch
/// that is over is kept with the words of the recording, so that closing the app loses none.
///
/// It listens on the microphone's thread and in the recogniser's own process: all that is done on
/// the main one is a look five times a second, and the words.
@Observable
final class LiveWords {
    /// What is being understood now.
    struct Stretch: Equatable {
        let sound: UUID
        /// The second of the file it began at.
        let from: Double
        let began: Date
        var text = ""
    }

    /// By their number. Two at once only for the moment in which the end of one is understood
    /// and the next has begun.
    private(set) var open: [Int: Stretch] = [:]
    /// Since when it listens. Nil when it does not.
    private(set) var since: Date?

    @ObservationIgnored let door = Door()
    @ObservationIgnored private let transcriber: Transcriber
    @ObservationIgnored private var count = 0
    /// The stretch the sound goes into.
    @ObservationIgnored private var current: Int?
    /// How many in a row closed as soon as they were opened.
    @ObservationIgnored private var refused = 0

    /// A stretch ends where it is quiet once it is this long, and at the latest at `longest`: the
    /// system listens for a minute at most.
    static let least = 12.0, longest = 50.0
    /// As loud as a room in which nobody speaks (`SoundWriter.Progress.level`).
    static let quiet: Float = 0.2
    static let tries = 5

    init(transcriber: Transcriber) { self.transcriber = transcriber }

    var isOn: Bool { since != nil }

    /// The words that are not a line yet, in the order they were said.
    var now: [String] { open.sorted { $0.key < $1.key }.map(\.value.text).filter { !$0.isEmpty } }

    /// Listens for as long as this recording runs.
    func follow(_ recorder: Recorder, _ recording: UUID, language: String) async {
        guard recorder.recording == recording, let notebook = recorder.notebook else { return }
        (since, refused, open) = (.now, 0, [:])
        while recorder.recording == recording {
            if refused < Self.tries { look(at: recorder.moment, level: recorder.level, in: notebook, language: language) } else { since = nil }
            try? await Task.sleep(for: .milliseconds(200))
        }
        shut()
        since = nil
    }

    /// Begins a stretch when there is none, when the one before is long enough, and when the sound
    /// goes into another file. A recording that a call holds back has no moment, and none is open.
    func look(at moment: RecordingBook.Moment?, level: Float, in notebook: UUID, language: String) {
        guard let moment else { return shut() }
        if let current, let stretch = open[current], stretch.sound == moment.sound {
            let length = moment.second - stretch.from
            guard length >= Self.longest || (length >= Self.least && level < Self.quiet) else { return }
        }
        count += 1
        let number = count
        open[number] = Stretch(sound: moment.sound, from: moment.second, began: .now)
        current = number
        let ear = transcriber.dictation.listen(language) { [weak self] words, isLast in
            self?.heard(words, isLast, in: number, of: notebook, language: language)
        }
        door.pass(to: ear)
        if ear == nil { heard([], true, in: number, of: notebook, language: language) }
    }

    private func shut() {
        current = nil
        door.pass(to: nil)
    }

    /// Each time all the words of the stretch, understood better than the time before.
    private func heard(_ words: [Dictation.Word], _ isLast: Bool, in number: Int, of notebook: UUID, language: String) {
        guard var stretch = open[number] else { return }
        if !words.isEmpty { stretch.text = words.map(\.text).joined(separator: " ") }
        guard isLast else {
            open[number] = stretch
            return
        }
        open[number] = nil
        if number == current {
            // It closed by itself. The next look opens another.
            refused = stretch.text.isEmpty && Date.now.timeIntervalSince(stretch.began) < 2 ? refused + 1 : 0
            shut()
        }
        guard !stretch.text.isEmpty else { return }
        // Until the last answer, and sometimes in it, no word says when it was heard.
        let timed = (words.last?.to ?? 0) > 0
        let lines = timed ? words.map { Dictation.Word(from: stretch.from + $0.from, to: stretch.from + $0.to, text: $0.text) }
            : [Dictation.Word(from: stretch.from, to: stretch.from + 1, text: stretch.text)]
        transcriber.add(lines, of: stretch.sound, in: notebook, language: language)
    }

    /// What stands in the panel until the first word comes.
    static func waiting(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<3: "מתחילים להקשיב"
        case ..<10: "מזהים את המילים"
        case ..<40: "עוד רגע המילים יופיעו כאן"
        default: "עוד לא נשמע דיבור"
        }
    }

    /// From the microphone's thread to whoever listens now.
    nonisolated final class Door: @unchecked Sendable {
        private let lock = NSLock()
        private var ear: Dictation.Ear?

        func take(_ sound: AVAudioPCMBuffer) { lock.withLock { ear }?.take(sound) }

        /// The next one hears from here on, and the one before is told that no more will come.
        func pass(to next: Dictation.Ear?) {
            let before = lock.withLock { () -> Dictation.Ear? in
                defer { ear = next }
                return ear
            }
            before?.close()
        }
    }
}
