import Foundation
import Testing
@testable import SederNotebook

/// The samples as the filter leaves them, and the stars on what was said.
struct SoundToneTests {
    /// How loud a tone comes out, after the filter settled.
    private func loudness(of hertz: Double, at level: Float, _ tone: SoundTone) -> Float {
        var filter = ToneFilter(rate: 48_000, channels: 1)
        filter.set(tone)
        var samples = (0..<48_000).map { level * Float(sin(2 * Double.pi * hertz * Double($0) / 48_000)) }
        samples.withUnsafeMutableBufferPointer { filter.pass($0, channel: 0) }
        return samples[24_000...].map(abs).max() ?? 0
    }

    @Test func aQuietVoiceIsLiftedAndALoudOneIsNotCut() {
        let tone = SoundTone(voice: 1)
        #expect(abs(loudness(of: 1000, at: 0.05, tone) - 0.05 * Float(SoundTone.most)) < 0.02)
        let loud = loudness(of: 1000, at: 0.9, tone)
        #expect(loud > 0.85 && loud <= 1)
        #expect(abs(loudness(of: 1000, at: 0.5, SoundTone()) - 0.5) < 0.01)
    }

    @Test func aBandChangesItsOwnPartOfTheSound() {
        let tone = SoundTone(bands: [-12, 0, 0, 0, 0]) // the hum of the room goes down
        #expect(loudness(of: 125, at: 0.2, tone) < 0.06)
        #expect(abs(loudness(of: 2500, at: 0.2, tone) - 0.2) < 0.02)
        #expect(abs(loudness(of: 2500, at: 0.1, SoundTone(bands: [0, 0, 0, 6, 0])) - 0.2) < 0.02)
    }

    @Test func aStarStaysOnWhatWasSaid() throws {
        let (a, b) = (UUID(), UUID())
        var book = RecordingBook()
        book.sounds = [.init(id: a, file: "a.aac", seconds: 100), .init(id: b, file: "b.aac", seconds: 60)]
        book.recordings = [.init(title: "1", made: .now, clips: [.init(sound: a, from: 0, to: 100), .init(sound: b, from: 0, to: 60)])]
        let id = book.recordings[0].id
        for second in [120.0, 30, 70] { book.star(try #require(book.recordings[0].moment(at: second))) }
        #expect(book.marks(in: id).map(\.second) == [30, 70, 120])
        #expect(book.mark(near: 70.5, in: id)?.second == 70)
        #expect(book.mark(near: 75, in: id) == nil)

        book.trim(id, from: 50, to: 160)
        #expect(book.marks(in: id).map(\.second) == [20, 70])
        let cut = book.split(id, at: 60)
        let rest = try #require(cut)
        #expect(book.marks(in: id).map(\.second) == [20])
        #expect(book.marks(in: rest).map(\.second) == [10])

        // Kept on disk, and a list of an earlier build has none.
        let read = try JSONDecoder().decode(RecordingBook.self, from: JSONEncoder().encode(book))
        #expect(read == book)
        book.unstar(book.marks(in: rest)[0].id)
        #expect(book.marks(in: rest).isEmpty)
        let old = try JSONDecoder().decode(RecordingBook.self, from: JSONEncoder().encode(RecordingBook()))
        #expect(old.stars == nil)
    }
}
