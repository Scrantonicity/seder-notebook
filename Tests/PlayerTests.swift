#if canImport(UIKit)
import AVFoundation
import Foundation
import Testing
@testable import SederNotebook

/// A speaker nobody hears: the test moves its time and the clock together.
@MainActor
final class FakeSpeaker {
    var clock = Date(timeIntervalSince1970: 2_000_000)
    private(set) var at = 0.0
    private(set) var rate = 0.0
    private(set) var loaded: [RecordingBook.Clip] = []
    private(set) var tone = SoundTone()

    var speaker: Speaker {
        Speaker(load: { clips, _ in (self.loaded, self.at) = (clips, 0) }, play: { self.rate = $0 }, pause: { self.rate = 0 },
                seek: { self.at = $0 }, second: { self.at }, tune: { self.tone = $0 }, close: { self.rate = 0 })
    }

    func pass(_ seconds: Double) {
        clock.addTimeInterval(seconds)
        at += seconds * rate
    }
}

@MainActor
struct PlayerTests {
    let shelf: RecordingShelf
    let ear = FakeSpeaker()
    let player: Player
    let notebook: UUID
    let sound = UUID()
    let recording: UUID
    let settings: UserDefaults

    init() {
        let store = NotebookStore(directory: tempDirectory())
        shelf = RecordingShelf(store: store)
        notebook = store.create(title: "מחברת").id
        settings = UserDefaults(suiteName: "player-\(UUID().uuidString)")!
        let ear = ear
        player = Player(shelf: shelf, speaker: ear.speaker, settings: settings, now: { ear.clock })
        let made = RecordingBook.Recording(title: "הקלטה 1", made: Date(timeIntervalSince1970: 1_000_000),
                                           clips: [.init(sound: sound, from: 0, to: 100)])
        recording = made.id
        let sound = sound
        shelf.change(notebook) {
            $0.sounds = [.init(id: sound, file: "a.aac", seconds: 100)]
            $0.spans = [.init(sound: sound, at: Date(timeIntervalSince1970: 1_000_000), seconds: 100)]
            $0.recordings = [made]
        }
    }

    @Test func playsPausesAndJumps() async {
        await player.open(recording, in: notebook)
        #expect(!player.isPlaying)
        #expect(player.length == 100)
        player.play()
        ear.pass(12)
        player.look()
        #expect(player.second == 12)
        await player.skip(Player.jump)
        #expect(player.second == 22)
        #expect(player.isPlaying)
        await player.skip(-30)
        #expect(player.second == 0)
        player.pause()
        #expect(ear.rate == 0)
    }

    @Test func atTheEndItStopsAndStartsOver() async throws {
        await player.open(recording, in: notebook, at: 95, playing: true)
        ear.pass(5)
        player.look()
        #expect(!player.isPlaying)
        #expect(player.second == 100)
        player.play()
        for _ in 0..<20 where !player.isPlaying { try await Task.sleep(for: .milliseconds(5)) }
        #expect(player.isPlaying)
        #expect(player.second == 0)
    }

    /// Ink written while a recording plays belongs to the second that was heard, at any speed,
    /// before a pause and after a jump.
    @Test func whatIsWrittenWhilePlayingIsTiedToWhatWasHeard() async {
        await player.open(recording, in: notebook, at: 10, playing: true)
        ear.pass(4)
        let first = ear.clock // at second 14
        ear.pass(2)
        #expect(player.map.moment(at: first)?.second.rounded() == 14, "known already while it plays")
        player.setRate(2)
        ear.pass(5)
        let second = ear.clock // 16 + 10
        ear.pass(1)
        await player.seek(to: 60)
        ear.pass(3)
        let third = ear.clock // 60 + 6
        ear.pass(1)
        player.pause()
        ear.pass(30)
        let nothing = ear.clock

        let map = shelf.book(notebook).map
        #expect(map.moment(at: first)?.second.rounded() == 14)
        #expect(map.moment(at: second)?.second.rounded() == 26)
        #expect(map.moment(at: third)?.second.rounded() == 66)
        #expect(map.moment(at: nothing) == nil)
        #expect(map.moment(at: first)?.sound == sound)
    }

    @Test func aDraggedPositionIsHeardOnlyWhenLetGo() async {
        await player.open(recording, in: notebook, at: 10, playing: true)
        ear.pass(5)
        var shown: [Double] = []
        player.onSecond = { shown.append($0) }
        player.drag(to: 40)
        player.drag(to: 50)
        ear.pass(1)
        player.look()
        #expect(shown == [40, 50], "the ink follows the finger, not the sound")
        #expect(ear.at == 16)
        await player.seek(to: 50)
        #expect(ear.at == 50)
        ear.pass(1)
        player.look()
        #expect(player.second == 51)
    }

    @Test func aTrimmedRecordingPlaysWhatIsLeft() async {
        await player.open(recording, in: notebook, at: 90)
        shelf.arrange(notebook) { $0.trim(recording, from: 20, to: 60) }
        await player.reload()
        #expect(player.length == 40)
        #expect(player.second == 40)
        #expect(ear.loaded == [.init(sound: sound, from: 20, to: 60)])
        shelf.trash([recording], in: notebook)
        await player.reload()
        #expect(player.recording == nil)
    }

    @Test func speedAndBoostAreRemembered() async {
        await player.open(recording, in: notebook)
        player.setRate(1.5)
        let tone = SoundTone(voice: 0.6, bands: [-3, 0, 0, 4, 0])
        player.setTone(tone)
        #expect(ear.tone == tone)
        let again = Player(shelf: shelf, speaker: ear.speaker, settings: settings)
        #expect(again.rate == 1.5)
        #expect(again.tone == tone)
        // The one step of an earlier build is a place on the slider.
        settings.removeObject(forKey: "soundTone")
        #expect(Player(shelf: shelf, speaker: ear.speaker, settings: settings).tone == SoundTone(voice: SoundTone.earlier))
    }
}

/// The sound that is put together from clips, read as samples and never played.
struct SoundTrackTests {
    /// Loudness of each half second of what would be heard.
    private func halves(_ sound: AVComposition, mix: AVAudioMix? = nil) throws -> [Float] {
        let reader = try AVAssetReader(asset: sound)
        let output = AVAssetReaderAudioMixOutput(audioTracks: sound.tracks(withMediaType: .audio), audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
        ])
        output.audioMix = mix
        reader.add(output)
        #expect(reader.startReading())
        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var part = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: part.count * 4, destination: &part)
            samples += part
        }
        return stride(from: 0, to: samples.count, by: 24_000).map { start in
            let part = samples[start..<min(start + 24_000, samples.count)]
            return (part.reduce(0) { $0 + $1 * $1 } / Float(part.count)).squareRoot()
        }
    }

    @Test func clipsAreHeardInTheirOrderAndAMissingFileIsSilence() async throws {
        let folder = tempDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (quiet, loud, gone) = (UUID(), UUID(), UUID())
        var files: [UUID: URL] = [gone: folder.appending(path: "gone.aac")]
        for (id, level) in [(quiet, Float(0.1)), (loud, Float(0.4))] {
            let url = folder.appending(path: "\(id).aac")
            let writer = try SoundWriter(url: url, rate: 48_000)
            for part in 0..<40 { writer.write(tone(from: part * 4800, frames: 4800, loud: level)) }
            writer.close()
            files[id] = url
        }
        let clips: [RecordingBook.Clip] = [.init(sound: loud, from: 1, to: 2), .init(sound: gone, from: 0, to: 1), .init(sound: quiet, from: 0.5, to: 2.5)]
        let sound = await SoundTrack.joined(clips, files: files)
        #expect(abs(sound.duration.seconds - 4) < 0.02)
        let heard = try halves(sound)
        #expect(heard.count >= 8)
        #expect(heard[0] > 0.2 && heard[1] > 0.2)
        #expect(heard[3] < 0.02)
        #expect(heard[5] > 0.05 && heard[5] < 0.1)
        // Louder, by the amount said.
        let (dial, tone) = (ToneDial(), SoundTone(voice: SoundTone.earlier))
        dial.set(tone)
        let louder = try halves(sound, mix: SoundTap.mix(sound, dial: dial))
        #expect(abs(louder[5] / heard[5] - Float(tone.lift)) < 0.3, "\(louder[5]) of \(heard[5])")
        // What is loud already is not cut at the top.
        #expect(louder[0] < 0.72 && louder[0] > heard[0], "\(louder[0]) of \(heard[0])")
    }
}
#endif
