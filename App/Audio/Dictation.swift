import AVFAudio
import Foundation
import Speech

/// What turns speech into words. On the iPad itself, or not at all: sound never leaves it.
struct Dictation {
    struct Word: Equatable, Sendable {
        let from: Double
        let to: Double
        let text: String
    }

    /// This iPad knows the language with no help from outside.
    var knows: (_ language: String) -> Bool
    var allowed: () async -> Bool
    /// The words of a stretch of sound, with seconds from its beginning. Empty when nobody speaks.
    var words: (_ sound: AVAudioPCMBuffer, _ language: String) async throws -> [Word]

    /// The languages that are offered, in this order.
    static let languages = ["he-IL", "en-US"]

    static func ofDevice() -> Dictation {
        Dictation(
            knows: { SFSpeechRecognizer(locale: Locale(identifier: $0))?.supportsOnDeviceRecognition ?? false },
            allowed: { await ask() },
            words: { sound, language in
                guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)),
                      // Asked again before every stretch: without this the system would send the sound out.
                      recognizer.supportsOnDeviceRecognition else { throw CocoaError(.featureUnsupported) }
                let request = SFSpeechAudioBufferRecognitionRequest()
                request.requiresOnDeviceRecognition = true
                request.shouldReportPartialResults = false
                request.addsPunctuation = true
                request.append(sound)
                request.endAudio()
                return try await listen(recognizer, request)
            })
    }

    nonisolated private static func ask() async -> Bool {
        await withCheckedContinuation { answer in
            SFSpeechRecognizer.requestAuthorization { answer.resume(returning: $0 == .authorized) }
        }
    }

    nonisolated private static func listen(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest) async throws -> [Word] {
        let once = Once()
        return try await withCheckedThrowingContinuation { answer in
            recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let words = result.bestTranscription.segments.map { Word(from: $0.timestamp, to: $0.timestamp + $0.duration, text: $0.substring) }
                    if once.first() { answer.resume(returning: words) }
                } else if let error {
                    guard once.first() else { return }
                    // "No speech detected" is an answer, not a fault.
                    let said = error as NSError
                    if said.domain == "kAFAssistantErrorDomain", [203, 1110].contains(said.code) {
                        answer.resume(returning: [])
                    } else {
                        answer.resume(throwing: error)
                    }
                }
            }
        }
    }

    /// The system may answer and then fail, on any thread; only the first is taken.
    nonisolated private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var taken = false
        func first() -> Bool {
            lock.withLock {
                defer { taken = true }
                return !taken
            }
        }
    }
}
