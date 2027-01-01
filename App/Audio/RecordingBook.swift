import Foundation

/// The recordings of one notebook, as `<notebook>/audio/recordings.json` keeps them.
///
/// Three things are kept apart, and all else follows from it:
/// - `sounds`: the files. A file is written once and never changed.
/// - `recordings`: what the student sees. Each is a line of clips, and a clip is a part of a
///   file. Trimming, splitting and merging change clips only, so nothing recorded is lost by
///   them and each can be taken back.
/// - `spans`: at which time of day which second of which file was heard, both while it was
///   recorded and each time it was played. A stroke carries the time it was made
///   (`PKStrokePath.creationDate`) and keeps it through undo, a move to another page and a copy
///   of the notebook. So the time of day is all that ties ink to sound: nothing is written per
///   stroke, and the ink's files know nothing of recordings.
nonisolated struct RecordingBook: Codable, Equatable, Sendable {
    static let current = 1

    var version = RecordingBook.current
    /// In the order the student sees them.
    var recordings: [Recording] = []
    var sounds: [Sound] = []
    var spans: [Span] = []
    /// When a text or a picture was put on a page, by its id: unlike ink it carries no time of
    /// its own. Kept only for those added while something was recorded or played.
    var added: [String: Date] = [:]
    /// The moments marked with a star. Nil in a list of an earlier build.
    var stars: [Star]?

    /// A file in the notebook's `audio` folder.
    struct Sound: Codable, Equatable, Sendable, Identifiable {
        let id: UUID
        let file: String
        /// Its length. Zero while it is being recorded: after a crash the file itself tells.
        var seconds: Double = 0
        var imported = false
    }

    /// From `at` on, for `seconds` of the file, second `from` and on of `sound` was heard.
    struct Span: Codable, Equatable, Sendable {
        let sound: UUID
        var at: Date
        var from: Double = 0
        var seconds: Double
        /// How fast it was played: 1 while it was recorded.
        var rate: Double = 1

        /// How long hearing it took.
        var lasted: TimeInterval { seconds / rate }
    }

    /// A second of a file.
    struct Moment: Hashable, Sendable {
        let sound: UUID
        let second: Double
    }

    struct Clip: Codable, Equatable, Sendable {
        let sound: UUID
        var from: Double
        var to: Double
        var seconds: Double { max(0, to - from) }
    }

    struct Recording: Codable, Equatable, Sendable, Identifiable {
        var id = UUID()
        var title: String
        var made: Date
        var clips: [Clip] = []
        /// When it went to the trash.
        var deleted: Date?
        /// It is being recorded, or was when the app was closed on it.
        var running: Bool?
    }

    /// Puts what another book of the same notebook has, and this one does not, after what is here.
    mutating func add(_ other: RecordingBook) {
        recordings += other.recordings
        sounds += other.sounds
        spans += other.spans
        added.merge(other.added) { $1 }
        if let new = other.stars { stars = (stars ?? []) + new }
    }
}

// MARK: Time

nonisolated extension RecordingBook.Recording {
    var seconds: Double { clips.reduce(0) { $0 + $1.seconds } }

    /// Where in this recording a second of a file is heard. Nil when it was trimmed away, or
    /// is of another recording.
    func second(of moment: RecordingBook.Moment) -> Double? {
        var start = 0.0
        for clip in clips {
            if clip.sound == moment.sound, moment.second >= clip.from, moment.second <= clip.to {
                return start + moment.second - clip.from
            }
            start += clip.seconds
        }
        return nil
    }

    /// The clips heard from second `from` to second `to` of the recording, as clips.
    func part(from: Double, to: Double) -> [RecordingBook.Clip] {
        var start = 0.0
        return clips.compactMap { clip in
            defer { start += clip.seconds }
            var cut = clip
            cut.from = clip.from + max(0, from - start)
            cut.to = clip.from + min(clip.seconds, to - start)
            return cut.seconds > 0 ? cut : nil
        }
    }

    /// What was heard when this recording was played from second `from` to `to`, at `rate`,
    /// beginning at `date`.
    func spans(from: Double, to: Double, at date: Date, rate: Double) -> [RecordingBook.Span] {
        var heard = 0.0
        return part(from: from, to: to).map { clip in
            defer { heard += clip.seconds }
            return .init(sound: clip.sound, at: date.addingTimeInterval(heard / rate), from: clip.from, seconds: clip.seconds, rate: rate)
        }
    }
}

/// Which second of which file was heard at a time of day.
nonisolated struct TimeMap: Sendable {
    private let spans: [RecordingBook.Span]

    init(_ spans: [RecordingBook.Span]) {
        self.spans = spans.sorted { $0.at < $1.at }
    }

    var isEmpty: Bool { spans.isEmpty }

    /// Only one thing is heard at a time, so the last span that began by `date` is the one.
    func moment(at date: Date) -> RecordingBook.Moment? {
        var (low, high) = (0, spans.count)
        while low < high {
            let middle = (low + high) / 2
            if spans[middle].at <= date { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return nil }
        let span = spans[low - 1]
        let passed = date.timeIntervalSince(span.at)
        guard passed <= span.lasted else { return nil }
        return .init(sound: span.sound, second: span.from + passed * span.rate)
    }
}

// MARK: Arranging

nonisolated extension RecordingBook {
    /// The recordings that are not in the trash.
    var live: [Recording] { recordings.filter { $0.deleted == nil } }
    var trashed: [Recording] { recordings.filter { $0.deleted != nil } }

    func recording(_ id: UUID) -> Recording? { recordings.first { $0.id == id } }

    var map: TimeMap { TimeMap(spans) }

    /// The first "הקלטה N" that no recording here has, in the trash included: a recording that
    /// comes back does not meet another of its name.
    var nextTitle: String {
        let taken = Set(recordings.map(\.title))
        return (1...).lazy.map { "הקלטה \($0)" }.first { !taken.contains($0) } ?? ""
    }

    /// The recording a moment is heard in, `first` before the others, and where in it.
    func place(of moment: Moment, first: UUID? = nil) -> (recording: UUID, second: Double)? {
        let ordered = live.filter { $0.id == first } + live.filter { $0.id != first }
        for recording in ordered {
            if let second = recording.second(of: moment) { return (recording.id, second) }
        }
        return nil
    }

    private mutating func change(_ id: UUID, _ change: (inout Recording) -> Void) {
        guard let i = recordings.firstIndex(where: { $0.id == id }) else { return }
        change(&recordings[i])
    }

    /// A name of nothing but spaces changes nothing.
    mutating func rename(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { change(id) { $0.title = title } }
    }

    /// The live recordings in a new order; those in the trash keep to the end.
    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var order = live
        let moved = source.map { order[$0] }
        let target = destination - source.filter { $0 < destination }.count
        for i in source.reversed() { order.remove(at: i) }
        order.insert(contentsOf: moved, at: target)
        recordings = order + trashed
    }

    mutating func trash(_ ids: Set<UUID>, at date: Date) {
        for id in ids { change(id) { if $0.running == nil { $0.deleted = date } } }
    }

    mutating func restore(_ id: UUID) {
        change(id) { $0.deleted = nil }
    }

    /// Keeps only what is heard from second `from` to `to`. A file that nothing is heard of any more, as
    /// one of several that were joined, would go at the next launch (`purge`): what was heard of it goes
    /// to the trash as a recording of its own, for the days the trash keeps it.
    mutating func trim(_ id: UUID, from: Double, to: Double, at date: Date = .now) {
        guard let whole = recording(id) else { return }
        let kept = whole.part(from: from, to: to)
        guard !kept.isEmpty else { return }
        change(id) { $0.clips = kept }
        let used = Set(recordings.flatMap { $0.clips.map(\.sound) })
        let cut = whole.clips.filter { !used.contains($0.sound) }
        if !cut.isEmpty { recordings.append(Recording(title: "\(whole.title), מה שנחתך", made: whole.made, clips: cut, deleted: date)) }
    }

    /// Two recordings where there was one, cut at `second`. Returns the second one.
    @discardableResult
    mutating func split(_ id: UUID, at second: Double) -> UUID? {
        guard let i = recordings.firstIndex(where: { $0.id == id }) else { return nil }
        let whole = recordings[i]
        let (head, tail) = (whole.part(from: 0, to: second), whole.part(from: second, to: whole.seconds))
        guard !head.isEmpty, !tail.isEmpty else { return nil }
        recordings[i].clips = head
        let rest = Recording(title: nextTitle, made: whole.made.addingTimeInterval(second), clips: tail)
        recordings.insert(rest, at: i + 1)
        return rest.id
    }

    /// One recording out of several, in the order they are listed, under the first one's name.
    mutating func merge(_ ids: Set<UUID>) {
        let parts = live.filter { ids.contains($0.id) && $0.running == nil }
        guard parts.count > 1 else { return }
        change(parts[0].id) { $0.clips = parts.flatMap(\.clips) }
        let gone = Set(parts.dropFirst().map(\.id))
        recordings.removeAll { gone.contains($0.id) }
    }

    /// Lets go for good of what went to the trash before `date`, and returns the files that no
    /// recording needs any more.
    mutating func purge(before date: Date) -> [String] {
        recordings.removeAll { ($0.deleted ?? .distantFuture) < date }
        let used = Set(recordings.flatMap { $0.clips.map(\.sound) })
        let gone = sounds.filter { !used.contains($0.id) }
        sounds.removeAll { !used.contains($0.id) }
        spans.removeAll { !used.contains($0.sound) }
        stars?.removeAll { !used.contains($0.sound) }
        return gone.map(\.file)
    }
}
