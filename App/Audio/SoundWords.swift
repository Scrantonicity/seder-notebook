import AVFAudio
import Foundation

nonisolated extension SoundWords {
    /// What was heard between two seconds, in the place of what stood there: the words that were
    /// caught while it was recorded.
    mutating func put(_ words: [Dictation.Word], from: Double, to: Double) {
        lines.removeAll { $0.from >= from && $0.from < to }
        add(words)
    }

    /// Adds what was heard in one stretch. A pause, or a line that is long enough, begins a new one.
    mutating func add(_ words: [Dictation.Word]) {
        var line: Line?
        for word in words {
            if let open = line, word.from - open.to < 0.8, open.text.count < 90 {
                line?.text = open.text + " " + word.text
                line?.to = word.to
            } else {
                if let line { lines.append(line) }
                line = Line(from: word.from, to: word.to, text: word.text)
            }
        }
        if let line { lines.append(line) }
        lines.sort { $0.from < $1.from }
    }
}

/// A sound file taken in stretches short enough for the system to listen to, each cut where it
/// is quiet, so that no word is halved.
nonisolated enum SoundStretch {
    static let longest = 50.0
    /// The cut is looked for in the last seconds of a stretch.
    static let slack = 10.0

    /// The sound from second `start` on, and where the next stretch begins. Nil at the end.
    static func read(_ url: URL, from start: Double) throws -> (sound: AVAudioPCMBuffer, next: Double)? {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        let first = AVAudioFramePosition(start * rate)
        guard first < file.length else { return nil }
        file.framePosition = first
        let room = AVAudioFrameCount(min(Double(file.length - first), longest * rate))
        guard room > 0, let sound = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: room) else { return nil }
        try file.read(into: sound, frameCount: room)
        guard sound.frameLength > 0 else { return nil }
        if first + AVAudioFramePosition(sound.frameLength) < file.length {
            sound.frameLength = quietest(sound, from: Int((longest - slack) * rate), step: Int(rate / 5))
        }
        return (sound, start + Double(sound.frameLength) / rate)
    }

    /// The middle of the quietest fifth of a second after `from`.
    static func quietest(_ sound: AVAudioPCMBuffer, from: Int, step: Int) -> AVAudioFrameCount {
        guard let samples = sound.floatChannelData?[0], step > 0 else { return sound.frameLength }
        var (best, at) = (Float.infinity, Int(sound.frameLength))
        for start in stride(from: from, to: Int(sound.frameLength) - step, by: step) {
            var loud: Float = 0
            // Every fourth sample is enough to tell speech from none.
            for i in stride(from: start, to: start + step, by: 4) { loud += abs(samples[i]) }
            if loud < best { (best, at) = (loud, start + step / 2) }
        }
        return AVAudioFrameCount(at)
    }
}
