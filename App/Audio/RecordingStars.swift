import Foundation

/// The moments of a recording that the student marked with a star. A star is of a second of a
/// file, so it stays on what was said when the recording is trimmed, split or joined.
nonisolated extension RecordingBook {
    struct Star: Codable, Equatable, Sendable, Identifiable {
        var id = UUID()
        let sound: UUID
        let second: Double
    }

    /// A star where the student sees it: at a second of a recording.
    struct Mark: Equatable, Sendable, Identifiable {
        let id: UUID
        let second: Double
    }

    /// The stars of a recording in the order they are heard.
    func marks(in recording: UUID) -> [Mark] {
        guard let stars, let recording = self.recording(recording) else { return [] }
        return stars
            .compactMap { star in recording.second(of: .init(sound: star.sound, second: star.second)).map { Mark(id: star.id, second: $0) } }
            .sorted { $0.second < $1.second }
    }

    /// The star the student stands on.
    func mark(near second: Double, in recording: UUID) -> Mark? {
        marks(in: recording).filter { abs($0.second - second) <= 1 }.min { abs($0.second - second) < abs($1.second - second) }
    }

    mutating func star(_ moment: Moment) {
        stars = (stars ?? []) + [Star(sound: moment.sound, second: moment.second)]
    }

    mutating func unstar(_ id: UUID) {
        stars?.removeAll { $0.id == id }
    }
}

nonisolated extension RecordingBook.Recording {
    /// Which second of which file is heard at a second of the recording.
    func moment(at second: Double) -> RecordingBook.Moment? {
        var start = 0.0
        for clip in clips {
            if second <= start + clip.seconds { return .init(sound: clip.sound, second: clip.from + max(0, second - start)) }
            start += clip.seconds
        }
        return clips.last.map { .init(sound: $0.sound, second: $0.to) }
    }
}
