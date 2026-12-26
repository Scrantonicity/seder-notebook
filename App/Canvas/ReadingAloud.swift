import AVFoundation
import NaturalLanguage

/// Letters read aloud, each line in the language it is in, at the pace the student chose; to the
/// end, or for as long as they said.
enum ReadingAloud {
    /// How fast the voice reads.
    enum Pace: String, CaseIterable {
        case slow, usual, fast, faster

        var title: String {
            switch self {
            case .slow: "לאט"
            case .usual: "רגיל"
            case .fast: "מהר"
            case .faster: "מהר מאוד"
            }
        }

        /// ponytail: by ear and not by a measure; the voices of other languages may need their own.
        var rate: Float {
            switch self {
            case .slow: 0.4
            case .usual: AVSpeechUtteranceDefaultSpeechRate
            case .fast: 0.55
            case .faster: 0.6
            }
        }
    }

    /// Minutes after which it stops by itself.
    static let times = [5, 10, 15, 30, 60]

    static func pace(_ settings: UserDefaults = .standard) -> Pace { settings.string(forKey: "text.pace").flatMap(Pace.init(rawValue:)) ?? .usual }
    static func keep(_ pace: Pace, _ settings: UserDefaults = .standard) { settings.set(pace.rawValue, forKey: "text.pace") }

    /// Nil: it reads to the end.
    static func minutes(_ settings: UserDefaults = .standard) -> Int? {
        let kept = settings.integer(forKey: "text.stopsAfter")
        return times.contains(kept) ? kept : nil
    }

    static func keep(minutes: Int?, _ settings: UserDefaults = .standard) { settings.set(minutes ?? 0, forKey: "text.stopsAfter") }

    /// What the voice is given: a line at a time, and nothing for an empty one.
    static func said(_ words: String, _ pace: Pace) -> [AVSpeechUtterance] {
        words.split(whereSeparator: \.isNewline).filter { $0.contains { $0.isLetter || $0.isNumber } }.map { line in
            let said = AVSpeechUtterance(string: String(line))
            said.voice = NLLanguageRecognizer.dominantLanguage(for: String(line)).flatMap { AVSpeechSynthesisVoice(language: $0.rawValue) }
            said.rate = pace.rate
            return said
        }
    }

    /// Made when something is first read: making it takes long, and every notebook that closes asks it to stop.
    private static var voice: AVSpeechSynthesizer?
    private static var timer: Task<Void, Never>?

    static var isReading: Bool { voice?.isSpeaking == true }

    static func read(_ words: String) {
        stop()
        let voice = voice ?? AVSpeechSynthesizer()
        self.voice = voice
        for line in said(words, pace()) { voice.speak(line) }
        guard let minutes = minutes() else { return }
        timer = Task {
            try? await Task.sleep(for: .seconds(minutes * 60))
            // At the end of a word, as a person would.
            if !Task.isCancelled { voice.stopSpeaking(at: .word) }
        }
    }

    static func stop() {
        timer?.cancel()
        timer = nil
        if isReading { voice?.stopSpeaking(at: .immediate) }
    }
}
