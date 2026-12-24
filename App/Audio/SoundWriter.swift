import AVFAudio
import Foundation

/// Writes sound to a file as it comes, so that whatever was heard is on disk a moment later.
///
/// The file is AAC in ADTS: a line of small packets, each whole in itself, with no table at the
/// end that a killed app would never get to write. Cut anywhere, it plays up to the cut.
///
/// `write` is called on the microphone's own thread and never on the main one, so recording
/// costs the pen nothing but a look at `progress` ten times a second. The lock guards the few
/// numbers and the file, and is why the class may be shared.
nonisolated final class SoundWriter: @unchecked Sendable {
    struct Progress: Sendable {
        /// How much is in the file.
        var seconds = 0.0
        /// How loud it was just now: 0 is silence, 1 the loudest.
        var level: Float = 0
        /// When the first sound was heard.
        var began: Date?
        /// Writing failed, and nothing was written since.
        var failure: (any Error)?
    }

    private let lock = NSLock()
    private var file: AVAudioFile?
    private var now = Progress()
    private var frames: AVAudioFramePosition = 0
    /// A microphone faster than the file can be gives one sample of the file for several of its own.
    private let step: Int
    private let rate: Double

    /// `rate` is the microphone's. Throws when the file cannot be made.
    init(url: URL, rate: Double) throws {
        step = max(1, Int((rate / 48_000).rounded(.up)))
        self.rate = rate / Double(step)
        var settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: self.rate, AVNumberOfChannelsKey: 1]
        // About 29 MB an hour, plenty for a voice across a room. A telephone-like microphone
        // (a headset's) has a lower ceiling, and gets what the system thinks right for it.
        if self.rate >= 32_000 { settings[AVEncoderBitRateKey] = 64_000 }
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    var progress: Progress { lock.withLock { now } }

    func write(_ sound: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let file, now.failure == nil, let mono = mixed(sound, as: file.processingFormat) else { return }
        do {
            try file.write(from: mono)
        } catch {
            now.failure = error
            self.file = nil
            return
        }
        frames += AVAudioFramePosition(mono.frameLength)
        now.seconds = Double(frames) / rate
        now.level = Self.level(of: mono)
        if now.began == nil { now.began = Date(timeIntervalSinceNow: -now.seconds) }
    }

    /// Nothing is written after this. With a `failure`, the recorder tells the student why.
    func close(_ failure: (any Error)? = nil) {
        lock.withLock { (file, now.failure) = (nil, failure ?? now.failure) }
    }

    /// All the microphone's channels as one, at the file's rate.
    private func mixed(_ sound: AVAudioPCMBuffer, as format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let count = Int(sound.frameLength) / step
        let channels = Int(sound.format.channelCount)
        guard count > 0, channels > 0, let source = sound.floatChannelData,
              let mono = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let target = mono.floatChannelData?[0] else { return nil }
        mono.frameLength = AVAudioFrameCount(count)
        let share = 1 / Float(channels * step)
        for i in 0..<count {
            var sum: Float = 0
            for channel in 0..<channels {
                for k in 0..<step { sum += source[channel][(i * step + k) * sound.stride] }
            }
            target[i] = sum * share
        }
        return mono
    }

    /// The strength of a voice as an ear grades it: -50 dB and below is 0.
    private static func level(of sound: AVAudioPCMBuffer) -> Float {
        guard let samples = sound.floatChannelData?[0], sound.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(sound.frameLength) { sum += samples[i] * samples[i] }
        let power = 10 * log10(max(sum / Float(sound.frameLength), 1e-10))
        return min(1, max(0, (power + 50) / 50))
    }

    /// How long a sound file is. Nil when it cannot be read or holds nothing.
    static func seconds(of url: URL) -> Double? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        return Double(file.length) / file.fileFormat.sampleRate
    }
}
