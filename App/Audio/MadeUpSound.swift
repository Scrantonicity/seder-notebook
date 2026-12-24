import AVFAudio
import Foundation

// The recorder and the player of a launch that is looked at by a machine: they behave as the
// iPad's own do, and neither listens nor makes a sound.

extension Microphone {
    /// A voice that is not there: a tone that swells and fades, twenty times a second.
    static func madeUp() -> Microphone {
        var talk: Task<Void, Never>?
        return Microphone(
            allowed: { true },
            start: { taker in
                let rate = 16_000.0
                let take = try taker(rate)
                guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { throw MicrophoneError.none }
                talk?.cancel()
                talk = Task {
                    var turn = 0
                    while !Task.isCancelled {
                        if let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800), let samples = sound.floatChannelData?[0] {
                            sound.frameLength = 800
                            let loud = 0.05 + 0.25 * abs(sin(Float(turn) / 5))
                            for i in 0..<800 { samples[i] = loud * sin(Float(i) * 0.1) }
                            take(sound)
                        }
                        turn += 1
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                }
            },
            stop: {
                talk?.cancel()
                talk = nil
            },
            listens: { talk != nil })
    }
}

extension Speaker {
    /// Time passes as it does when a recording plays, and nothing is heard.
    static func silent() -> Speaker {
        var (from, rate) = (0.0, 0.0)
        var began = Date()
        let second = { from + (rate > 0 ? Date().timeIntervalSince(began) * rate : 0) }
        return Speaker(
            load: { _, _ in (from, rate) = (0, 0) },
            play: { (from, rate, began) = (second(), $0, Date()) },
            pause: { (from, rate) = (second(), 0) },
            seek: { (from, began) = ($0, Date()) },
            second: second,
            boost: { _ in },
            close: { (from, rate) = (0, 0) })
    }
}

extension Dictation {
    /// Knows every language and hears the same few words in every stretch.
    static func madeUp() -> Dictation {
        Dictation(knows: { _ in true }, allowed: { true }, words: { _, _ in [Word(from: 0, to: 2, text: "דיבור לדוגמה")] })
    }
}
