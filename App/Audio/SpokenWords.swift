import Foundation

/// The words of one sound file, as `<notebook>/audio/<id>.words.json` keeps them. They belong
/// to the file and not to the recording, as moments do: a trim, a split and a merge show the
/// words of what is left, and need nothing done to them.
nonisolated struct SoundWords: Codable, Equatable, Sendable {
    struct Line: Codable, Equatable, Sendable {
        /// Seconds of the file.
        var from: Double
        var to: Double
        var text: String
    }

    var version = 1
    var language: String
    /// How much of the file was gone over: what was stopped in the middle goes on from here.
    var upTo = 0.0
    var lines: [Line] = []
}

/// A line of a recording's words, where the recording is heard now.
nonisolated struct SpokenLine: Identifiable, Equatable, Sendable {
    /// Which sound it is of, and where among its lines.
    let sound: UUID
    let index: Int
    let second: Double
    let text: String
    var id: String { "\(sound)\(index)" }
}

nonisolated extension RecordingBook.Recording {
    /// The words of what is heard in this recording, in order.
    func lines(_ words: (UUID) -> SoundWords?) -> [SpokenLine] {
        var start = 0.0
        var lines: [SpokenLine] = []
        for clip in clips {
            for (index, line) in (words(clip.sound)?.lines ?? []).enumerated() {
                // A line that was cut in the middle stays where more than half of it is.
                let middle = (line.from + line.to) / 2
                guard middle >= clip.from, middle < clip.to else { continue }
                lines.append(SpokenLine(sound: clip.sound, index: index, second: start + max(0, line.from - clip.from), text: line.text))
            }
            start += clip.seconds
        }
        return lines
    }
}
