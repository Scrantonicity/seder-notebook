import AVFAudio
import Foundation

/// The microphone, as three things to do with it. The app has the iPad's own; a test gives made-up sound.
struct Microphone {
    /// Whether the student lets the app listen. Asks the first time.
    var allowed: () async -> Bool
    /// Starts listening. Is told the microphone's rate, and answers with who takes the sound:
    /// that one is called on a thread of the system's, many times a second.
    var start: (_ taker: (Double) throws -> @Sendable (AVAudioPCMBuffer) -> Void) throws -> Void
    var stop: () -> Void
    /// Whether it still listens. The system stops it when another microphone is connected or
    /// this one is taken away.
    var listens: () -> Bool
    /// The microphones there are to choose from, and the choice of one by its id.
    var choices: () -> [Choice] = { [] }
    var choose: (String) -> Void = { _ in }

    struct Choice: Identifiable {
        let id: String
        let name: String
        let used: Bool
    }
}

nonisolated enum MicrophoneError: Error {
    /// No microphone is connected, or another app holds it.
    case none
}

extension Microphone {
    /// The iPad's microphone, or the headset, the cable or the wireless one the system chose
    /// in its place. The session goes on while the app is behind another or the screen is
    /// locked (`UIBackgroundModes: audio`).
    static func ofDevice() -> Microphone {
        var engine: AVAudioEngine?
        let stop = {
            engine?.stop()
            engine?.inputNode.removeTap(onBus: 0)
            engine = nil
        }
        return Microphone(
            allowed: { await AVAudioApplication.requestRecordPermission() },
            start: { taker in
                stop()
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .defaultToSpeaker])
                try session.setActive(true)
                let made = AVAudioEngine()
                let format = made.inputNode.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else { throw MicrophoneError.none }
                listen(made.inputNode, format, try taker(format.sampleRate))
                made.prepare()
                do {
                    try made.start()
                } catch {
                    made.inputNode.removeTap(onBus: 0)
                    throw error
                }
                engine = made
            },
            stop: {
                stop()
                // Music that was playing before may go on.
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            },
            listens: { engine?.isRunning ?? false },
            choices: {
                let session = AVAudioSession.sharedInstance()
                let used = session.currentRoute.inputs.first?.uid
                return (session.availableInputs ?? []).map { Choice(id: $0.uid, name: $0.portName, used: $0.uid == used) }
            },
            // The recording goes on from this one: the system stops the one in use, and the recorder sees it.
            choose: { id in
                let session = AVAudioSession.sharedInstance()
                try? session.setPreferredInput(session.availableInputs?.first { $0.uid == id })
            })
    }

    /// Apart from the rest so that the block belongs to no actor: the system calls it on a thread of its own.
    nonisolated private static func listen(_ input: AVAudioInputNode, _ format: AVAudioFormat, _ taker: @escaping @Sendable (AVAudioPCMBuffer) -> Void) {
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { sound, _ in taker(sound) }
    }
}
