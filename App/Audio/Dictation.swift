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

    /// Takes sound as it comes from the microphone, on the microphone's thread.
    nonisolated struct Ear: Sendable {
        let take: @Sendable (AVAudioPCMBuffer) -> Void
        /// No more sound will come. The last answer comes a moment later.
        let close: @Sendable () -> Void
    }

    /// This iPad knows the language with no help from outside.
    var knows: (_ language: String) -> Bool
    var allowed: () async -> Bool
    /// The words of a stretch of sound, with seconds from its beginning. Empty when nobody speaks.
    var words: (_ sound: AVAudioPCMBuffer, _ language: String) async throws -> [Word]

    /// Listens while the sound still comes. `heard` gets all the words so far, again and again as
    /// they are understood better, and once as the last time. Nil when this iPad cannot.
    var listen: (_ language: String, _ heard: @escaping @MainActor @Sendable (_ words: [Word], _ isLast: Bool) -> Void) -> Ear? = { _, _ in nil }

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
                return try await hear(recognizer, request)
            },
            listen: { language, heard in
                guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)), recognizer.supportsOnDeviceRecognition else { return nil }
                let request = SFSpeechAudioBufferRecognitionRequest()
                request.requiresOnDeviceRecognition = true
                request.shouldReportPartialResults = true
                request.addsPunctuation = true
                return follow(Following(recognizer: recognizer, request: request), heard)
            })
    }

    /// The system takes sound for a request from any thread, and nothing else is done with it here.
    nonisolated private struct Following: @unchecked Sendable {
        let recognizer: SFSpeechRecognizer
        let request: SFSpeechAudioBufferRecognitionRequest
    }

    nonisolated private static func follow(_ following: Following, _ heard: @escaping @MainActor @Sendable ([Word], Bool) -> Void) -> Ear {
        let once = Once()
        following.recognizer.recognitionTask(with: following.request) { result, error in
            let words = result.map(said) ?? []
            let isLast = result?.isFinal ?? (error != nil)
            guard !isLast || once.first() else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { heard(words, isLast) } }
        }
        return Ear(take: { following.request.append($0) }, close: { following.request.endAudio() })
    }

    nonisolated private static func said(_ result: SFSpeechRecognitionResult) -> [Word] {
        result.bestTranscription.segments.map { Word(from: $0.timestamp, to: $0.timestamp + $0.duration, text: $0.substring) }
    }

    nonisolated private static func ask() async -> Bool {
        await withCheckedContinuation { answer in
            SFSpeechRecognizer.requestAuthorization { answer.resume(returning: $0 == .authorized) }
        }
    }

    nonisolated private static func hear(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest) async throws -> [Word] {
        let once = Once()
        return try await withCheckedThrowingContinuation { answer in
            recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    if once.first() { answer.resume(returning: said(result)) }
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
