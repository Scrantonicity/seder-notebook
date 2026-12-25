import AVFoundation
import CoreAudio
import MediaToolbox
import os

/// What the slider says now, read by the sound as it passes.
nonisolated final class ToneDial: Sendable {
    private let tone = OSAllocatedUnfairLock(initialState: SoundTone())

    func set(_ new: SoundTone) { tone.withLock { $0 = new } }
    /// Nil while it is being turned: the sound does not wait.
    var now: SoundTone? { tone.withLockIfAvailable { $0 } }
}

/// Puts a `ToneFilter` in the way of a sound that is played or read.
nonisolated enum SoundTap {
    /// Used by the system's sound thread alone, from `prepare` to `finalize`.
    nonisolated private final class Way {
        let dial: ToneDial
        var filter: ToneFilter?
        init(_ dial: ToneDial) { self.dial = dial }

        static func of(_ tap: MTAudioProcessingTap) -> Way {
            Unmanaged<Way>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
        }
    }

    static func mix(_ sound: AVComposition, dial: ToneDial) -> AVAudioMix {
        let mix = AVMutableAudioMix()
        mix.inputParameters = sound.tracks(withMediaType: .audio).map {
            let track = AVMutableAudioMixInputParameters(track: $0)
            track.audioTapProcessor = tap(dial)
            return track
        }
        return mix
    }

    private static func tap(_ dial: ToneDial) -> MTAudioProcessingTap? {
        let way = Unmanaged.passRetained(Way(dial))
        var calls = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: way.toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in Unmanaged<Way>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in
                let format = format.pointee
                // The system hands over floats; anything else passes as it is.
                let isRead = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
                Way.of(tap).filter = isRead ? ToneFilter(rate: format.mSampleRate, channels: Int(format.mChannelsPerFrame)) : nil
            },
            unprepare: { tap in Way.of(tap).filter = nil },
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                let way = Way.of(tap)
                if let tone = way.dial.now { way.filter?.set(tone) }
                var channel = 0
                for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                    let samples = UnsafeMutableBufferPointer<Float>(buffer)
                    let step = max(1, Int(buffer.mNumberChannels))
                    for c in 0..<step where c < samples.count {
                        way.filter?.pass(UnsafeMutableBufferPointer(rebasing: samples[c...]), channel: channel, step: step)
                        channel += 1
                    }
                }
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &calls, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr else {
            way.release()
            return nil
        }
        return tap
    }
}
