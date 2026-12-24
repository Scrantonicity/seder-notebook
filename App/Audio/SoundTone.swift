import Foundation

/// How a recording is heard, of the student's own choice: far voices lifted, and each band of
/// the sound louder or quieter. The file is never touched.
nonisolated struct SoundTone: Codable, Equatable, Sendable {
    /// The middle of each band, in hertz: the hum of a room, the body of a voice, a voice, its
    /// consonants, a hiss.
    static let middles = [125.0, 400, 1000, 2500, 6000]
    /// How far a band goes to each side, in decibels.
    static let reach = 12.0
    /// How many times louder a quiet voice is at the most.
    static let most = 6.0
    /// What the one step of earlier builds, 2.5 times, is on the slider.
    static let earlier = 0.3

    /// How much far voices are lifted: 0 is not at all, 1 the most.
    var voice = 0.0
    /// Decibels, one for each of `middles`.
    var bands = [Double](repeating: 0, count: SoundTone.middles.count)

    var isPlain: Bool { voice <= 0 && bands.allSatisfy { $0 == 0 } }
    /// How many times louder a quiet part is.
    var lift: Double { 1 + min(max(0, voice), 1) * (Self.most - 1) }

    // MARK: Between runs

    static func kept(in settings: UserDefaults) -> SoundTone {
        if let data = settings.data(forKey: "soundTone"), let kept = try? JSONDecoder().decode(SoundTone.self, from: data),
           kept.bands.count == middles.count {
            return kept
        }
        // Before there was a slider the far voice was louder or not.
        return SoundTone(voice: settings.bool(forKey: "voiceBoost") ? earlier : 0)
    }

    func keep(in settings: UserDefaults) {
        settings.set(try? JSONEncoder().encode(self), forKey: "soundTone")
        settings.set(voice > 0, forKey: "voiceBoost") // an earlier build reads this one
    }
}

/// Changes the samples as they pass, a stretch at a time, and remembers what it needs of the
/// stretch before.
///
/// Quiet parts are lifted by the whole amount and loud ones by less, so that a lecturer far
/// away is heard and a door that slams is not cut at the top.
nonisolated struct ToneFilter {
    /// One bell of the equaliser.
    nonisolated private struct Bell {
        var b0, b1, b2, a1, a2: Float

        init(_ middle: Double, gain: Double, rate: Double) {
            let a = pow(10, gain / 40), turn = 2 * Double.pi * middle / rate
            let wide = sin(turn) / 2, whole = 1 + wide / a // about an octave and a half
            b0 = Float((1 + wide * a) / whole)
            b1 = Float(-2 * cos(turn) / whole)
            b2 = Float((1 - wide * a) / whole)
            a1 = b1
            a2 = Float((1 - wide / a) / whole)
        }
    }

    private static let top: Float = 0.95

    private let rate: Double
    private let fall: Float
    private var bells: [Bell] = []
    private var lift: Float = 1
    /// Two for each bell of each channel.
    private var memory: [[SIMD2<Float>]]
    /// How loud each channel was a moment ago.
    private var loud: [Float]
    private(set) var tone = SoundTone()

    init(rate: Double, channels: Int) {
        self.rate = rate
        fall = Float(exp(-1 / (0.2 * rate)))
        memory = Array(repeating: Array(repeating: .zero, count: SoundTone.middles.count), count: channels)
        loud = Array(repeating: 0, count: channels)
    }

    mutating func set(_ tone: SoundTone) {
        guard tone != self.tone else { return }
        self.tone = tone
        lift = Float(tone.lift)
        // A band above what the file holds is left as it is.
        bells = zip(SoundTone.middles, tone.bands).map { Bell($0, gain: $0 < rate * 0.45 ? $1 : 0, rate: rate) }
    }

    /// `step` is how far apart the samples of one channel are.
    mutating func pass(_ samples: UnsafeMutableBufferPointer<Float>, channel: Int, step: Int = 1) {
        guard !tone.isPlain, memory.indices.contains(channel) else { return }
        // ponytail: the lift gives way at once and comes back over a fifth of a second; looking
        // a few milliseconds ahead is the way up if a loud beginning is heard to scratch.
        for i in stride(from: 0, to: samples.count, by: step) {
            var x = samples[i]
            for (b, bell) in bells.enumerated() {
                let y = bell.b0 * x + memory[channel][b].x
                memory[channel][b].x = bell.b1 * x - bell.a1 * y + memory[channel][b].y
                memory[channel][b].y = bell.b2 * x - bell.a2 * y
                x = y
            }
            loud[channel] = max(abs(x), loud[channel] * fall)
            samples[i] = x * min(lift, Self.top / max(loud[channel], 0.000_1))
        }
    }
}
