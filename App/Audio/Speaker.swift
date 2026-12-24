import AVFoundation
import Foundation

/// What plays a recording, as the few things to ask of it. The app has a player of the
/// system's; a test gives one that is silent and whose time it sets.
struct Speaker {
    /// Makes these parts of these files ready to be heard as one sound.
    var load: (_ clips: [RecordingBook.Clip], _ files: [UUID: URL]) async throws -> Void
    var play: (_ rate: Double) throws -> Void
    var pause: () -> Void
    /// Returns when the sound is there.
    var seek: (_ second: Double) async -> Void
    /// What is heard now.
    var second: () -> Double
    /// A voice from the far end of the room is made louder.
    var boost: (Bool) -> Void
    /// Lets go of the sound, and lets other apps go on with theirs.
    var close: () -> Void
}

extension Speaker {
    /// The iPad's speaker, or the headphones.
    static func ofDevice() -> Speaker {
        let player = AVPlayer()
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = false // the file is here
        var sound: AVComposition?
        return Speaker(
            load: { clips, files in
                let made = await SoundTrack.joined(clips, files: files)
                guard made.tracks(withMediaType: .audio).contains(where: { $0.segments.contains { !$0.isEmpty } }) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let item = AVPlayerItem(asset: made)
                item.audioTimePitchAlgorithm = .timeDomain // a voice keeps its pitch at every speed
                sound = made
                player.replaceCurrentItem(with: item)
            },
            play: { rate in
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
                try AVAudioSession.sharedInstance().setActive(true)
                player.rate = Float(rate)
            },
            pause: { player.pause() },
            seek: { second in
                await player.seek(to: SoundTrack.time(second), toleranceBefore: .zero, toleranceAfter: .zero)
            },
            second: { player.currentTime().seconds },
            boost: { on in
                player.currentItem?.audioMix = on ? sound.flatMap(SoundTrack.louder) : nil
            },
            close: {
                player.pause()
                player.replaceCurrentItem(with: nil)
                sound = nil
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            })
    }
}

/// A recording as one sound, put together from its clips without writing a file: what is
/// played, and what is exported.
nonisolated enum SoundTrack {
    static func time(_ second: Double) -> CMTime { CMTime(seconds: max(0, second), preferredTimescale: 48_000) }

    /// Each clip takes its own length also when its file is shorter or missing: a second of the
    /// recording is then silence, and the ink after it keeps its moment.
    static func joined(_ clips: [RecordingBook.Clip], files: [UUID: URL]) async -> AVMutableComposition {
        let whole = AVMutableComposition()
        guard let track = whole.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return whole }
        var read: [UUID: (asset: AVURLAsset, track: AVAssetTrack, range: CMTimeRange)] = [:]
        var at = CMTime.zero
        for clip in clips {
            let end = at + time(clip.seconds)
            if read[clip.sound] == nil, let url = files[clip.sound] {
                // Sound in packets has no table of contents: the exact second is found by reading through.
                let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
                if let source = try? await asset.loadTracks(withMediaType: .audio).first,
                   let range = try? await source.load(.timeRange) {
                    read[clip.sound] = (asset, source, range)
                }
            }
            if let source = read[clip.sound] {
                let part = CMTimeRange(start: time(clip.from), end: time(clip.to)).intersection(source.range)
                if part.duration > .zero { try? track.insertTimeRange(part, of: source.track, at: at) }
            }
            let there = whole.duration
            if there < end { whole.insertEmptyTimeRange(CMTimeRange(start: there, end: end)) }
            at = end
        }
        return whole
    }

    /// How much louder: about 8 dB.
    static let boost: Float = 2.5

    /// ponytail: all of it louder by the same amount, so a loud part may be cut at the top; a
    /// tap that presses loud parts together and lifts quiet ones is the way up.
    static func louder(_ sound: AVComposition) -> AVAudioMix? {
        let mix = AVMutableAudioMix()
        mix.inputParameters = sound.tracks(withMediaType: .audio).map {
            let track = AVMutableAudioMixInputParameters(track: $0)
            track.setVolume(boost, at: .zero)
            return track
        }
        return mix
    }
}
