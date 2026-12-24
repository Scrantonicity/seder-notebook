import AVFAudio
import Foundation

/// Goes over recordings and keeps their words. One recording at a time, a stretch at a time,
/// each written as it is done: stopped or closed in the middle, it goes on from there.
@Observable
final class Transcriber {
    /// What it works on now.
    private(set) var recording: UUID?
    /// How much of it is done, 0 to 1.
    private(set) var done = 0.0
    /// What to tell the student. Nil when there is nothing.
    var problem: String?
    /// By sound file. Read from disk once.
    private var words: [UUID: SoundWords] = [:]
    @ObservationIgnored private var read: Set<UUID> = []
    @ObservationIgnored private var work: Task<Void, Never>?

    @ObservationIgnored private let shelf: RecordingShelf
    @ObservationIgnored let dictation: Dictation
    /// Nothing is gone over while the microphone listens: the iPad's strength is for the pen.
    @ObservationIgnored var mayWork: () -> Bool = { true }

    init(shelf: RecordingShelf, dictation: Dictation) {
        (self.shelf, self.dictation) = (shelf, dictation)
    }

    func file(_ sound: UUID, in notebook: UUID) -> URL { shelf.folder(notebook).appending(path: "\(sound.uuidString).words.json") }

    /// Reads the words of a recording from disk, for `lines`.
    func open(_ id: UUID, in notebook: UUID) {
        for sound in Set(shelf.book(notebook).recording(id)?.clips.map(\.sound) ?? []) where read.insert(sound).inserted {
            guard let data = try? Data(contentsOf: file(sound, in: notebook)), let kept = try? JSONDecoder().decode(SoundWords.self, from: data) else { continue }
            words[sound] = kept
        }
    }

    func lines(of recording: RecordingBook.Recording) -> [SpokenLine] {
        var recording = recording
        // The file that is being written has no end yet.
        if recording.running == true, let last = recording.clips.indices.last { recording.clips[last].to = .greatestFiniteMagnitude }
        return recording.lines { words[$0] }
    }

    /// Words caught while the sound was recorded. They stand until the sound itself is gone over,
    /// which understands more of it; the part that was gone over already takes none.
    func add(_ caught: [Dictation.Word], of sound: UUID, in notebook: UUID, language: String) {
        var kept = words[sound] ?? SoundWords(language: language)
        kept.add(caught.filter { $0.from >= kept.upTo })
        keep(kept, of: sound, in: notebook)
    }

    /// Every second of the recording was gone over, whether or not somebody spoke in it.
    func isDone(_ recording: RecordingBook.Recording) -> Bool {
        !recording.clips.isEmpty && recording.clips.allSatisfy { clip in (words[clip.sound]?.upTo ?? 0) >= clip.to - 0.1 }
    }

    /// `again` goes over what was already done, from the beginning.
    func start(_ id: UUID, in notebook: UUID, language: String, again: Bool = false) {
        guard work == nil else { return }
        problem = nil
        guard dictation.knows(language) else {
            problem = Self.cannot(language)
            return
        }
        guard mayWork() else {
            problem = "אפשר לתמלל אחרי שההקלטה נגמרת."
            return
        }
        open(id, in: notebook)
        (recording, done) = (id, 0)
        work = Task {
            defer { (recording, work) = (nil, nil) }
            guard await dictation.allowed() else {
                problem = "אין אישור לתמלול. אפשר לאשר אותו בהגדרות האייפד."
                return
            }
            do {
                try await goOver(id, in: notebook, language: language, again: again)
            } catch is CancellationError {
            } catch {
                problem = "התמלול נעצר. מה שכבר תומלל נשמר, ואפשר להמשיך ממנו."
            }
        }
    }

    func stop() { work?.cancel() }

    /// The settings key of the language recordings are in.
    static let languageKey = "transcript.language"

    static func cannot(_ language: String) -> String {
        "האייפד הזה לא יודע לתמלל \(name(language)) בעצמו. ההקלטות לא נשלחות לשום מקום, ולכן אין להן תמלול כאן."
    }

    static func name(_ language: String) -> String { language.hasPrefix("he") ? "עברית" : "אנגלית" }

    private func goOver(_ id: UUID, in notebook: UUID, language: String, again: Bool) async throws {
        guard let recording = shelf.book(notebook).recording(id) else { return }
        // Of each file, only up to the last second that is heard of it.
        var ends: [(sound: UUID, to: Double)] = []
        for clip in recording.clips {
            if let i = ends.firstIndex(where: { $0.sound == clip.sound }) { ends[i].to = max(ends[i].to, clip.to) } else { ends.append((clip.sound, clip.to)) }
        }
        let whole = max(1, ends.reduce(0) { $0 + $1.to })
        var before = 0.0
        for (sound, end) in ends {
            guard let url = shelf.url(of: sound, in: notebook) else { continue }
            var kept = words[sound] ?? SoundWords(language: language)
            if again { kept = SoundWords(language: language) }
            kept.language = language
            var isFresh = again
            while kept.upTo < end - 0.1 {
                try Task.checkCancellation()
                guard mayWork() else { throw CancellationError() }
                guard let (part, next) = try await Self.stretch(url, from: kept.upTo) else { break }
                let start = kept.upTo
                let heard = try await dictation.words(part, language)
                try Task.checkCancellation()
                // A line may have been put right since, or the last of the caught words come.
                if !isFresh, let since = words[sound] { kept.lines = since.lines }
                isFresh = false
                kept.put(heard.map { .init(from: start + $0.from, to: start + $0.to, text: $0.text) }, from: start, to: next)
                kept.upTo = next
                keep(kept, of: sound, in: notebook)
                done = min(1, (before + min(next, end)) / whole)
            }
            // A file a little shorter than its list says is done all the same.
            if kept.upTo < end {
                kept.upTo = end
                keep(kept, of: sound, in: notebook)
            }
            before += end
        }
    }

    /// Read away from the main actor, in the time nobody else needs.
    private static func stretch(_ url: URL, from start: Double) async throws -> (AVAudioPCMBuffer, Double)? {
        try await Task.detached(priority: .utility) { () -> Stretch? in
            try SoundStretch.read(url, from: start).map { Stretch(sound: $0.sound, next: $0.next) }
        }.value.map { ($0.sound, $0.next) }
    }

    /// Made in one place and handed over whole: nobody else holds the sound.
    nonisolated private struct Stretch: @unchecked Sendable {
        let sound: AVAudioPCMBuffer
        let next: Double
    }

    private func keep(_ kept: SoundWords, of sound: UUID, in notebook: UUID) {
        words[sound] = kept
        read.insert(sound)
        do {
            try JSONEncoder().encode(kept).write(to: file(sound, in: notebook), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            shelf.store.lastError = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : "התמלול לא נשמר: \(error.localizedDescription)"
        }
    }

    /// The student puts right what was heard wrong. An empty line is taken out.
    func fix(_ line: SpokenLine, in notebook: UUID, to text: String) {
        guard var kept = words[line.sound] else { return }
        // While it was put right, more of the sound may have been gone over and the lines moved.
        let isThere = kept.lines.indices.contains(line.index) && kept.lines[line.index].text == line.text
        guard let index = isThere ? line.index : kept.lines.firstIndex(where: { $0.text == line.text }) else { return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { kept.lines.remove(at: index) } else { kept.lines[index].text = text }
        keep(kept, of: line.sound, in: notebook)
    }
}
