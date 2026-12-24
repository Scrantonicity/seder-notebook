import Foundation

/// Plays a recording of the notebook that is open, and keeps what was heard when: ink written
/// while a recording plays is tied to the second that was heard.
@Observable
final class Player {
    static let rates = [0.7, 1, 1.25, 1.5, 2]
    /// How far one tap goes back or on.
    static let jump = 10.0

    private(set) var notebook: UUID?
    /// What is open in the player. Nil when there is no player.
    private(set) var recording: UUID?
    private(set) var isPlaying = false
    /// Where in the recording it is. Changes many times a second while playing.
    private(set) var second = 0.0
    private(set) var length = 0.0
    private(set) var rate: Double
    private(set) var boost: Bool
    /// A recording that could not be played.
    var failed = false

    @ObservationIgnored private let shelf: RecordingShelf
    @ObservationIgnored private let speaker: Speaker
    @ObservationIgnored private let settings: UserDefaults
    @ObservationIgnored private let now: () -> Date
    /// Where the stretch that is being heard began. Nil when nothing is heard.
    @ObservationIgnored private var heardFrom: Double?
    /// The finger holds the position: the sound's own is not shown.
    @ObservationIgnored private var held = false
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// Counts the openings: only the last one goes on once its sound is ready.
    @ObservationIgnored private var turn = 0
    /// The sound is loaded; until then `wanted` remembers that it is to be played.
    @ObservationIgnored private var isReady = false
    @ObservationIgnored private var wanted = false
    /// Told when it starts, stops, jumps or changes speed: the lock screen shows it too.
    @ObservationIgnored var onState: (() -> Void)?
    /// Told of each new position: the ink that waits for its moment follows it.
    @ObservationIgnored var onSecond: ((Double) -> Void)?

    init(shelf: RecordingShelf, speaker: Speaker, settings: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        (self.shelf, self.speaker, self.settings, self.now) = (shelf, speaker, settings, now)
        let kept = settings.double(forKey: "playRate")
        rate = Self.rates.contains(kept) ? kept : 1
        boost = settings.bool(forKey: "voiceBoost")
    }

    /// Opens the player on a recording, or goes to another place in the one that is open.
    func open(_ id: UUID, in notebook: UUID, at start: Double = 0, playing: Bool = false) async {
        if id == recording, notebook == self.notebook {
            await seek(to: start)
            if playing { play() }
            return
        }
        stopHearing()
        guard let opened = shelf.book(notebook).recording(id), opened.running == nil else { return }
        (self.notebook, recording, length, failed) = (notebook, id, opened.seconds, false)
        show(start)
        await ready(opened, at: start, playing: playing)
    }

    /// The recording was trimmed, split or merged while it is open, or is gone.
    func reload() async {
        guard let notebook, let recording else { return }
        guard let changed = shelf.book(notebook).recording(recording), changed.deleted == nil else { return close() }
        let was = isPlaying
        pause()
        length = changed.seconds
        show(min(second, length))
        await ready(changed, at: second, playing: was)
    }

    private func ready(_ recording: RecordingBook.Recording, at start: Double, playing: Bool) async {
        turn += 1
        (isReady, wanted) = (false, playing)
        let turn = turn
        guard let notebook else { return }
        let sounds = Set(recording.clips.map(\.sound))
        let files = Dictionary(uniqueKeysWithValues: sounds.compactMap { id in shelf.url(of: id, in: notebook).map { (id, $0) } })
        do {
            try await speaker.load(recording.clips, files)
        } catch {
            failed = true
        }
        guard turn == self.turn else { return }
        speaker.boost(boost)
        if start > 0 { await speaker.seek(start) }
        guard turn == self.turn else { return }
        isReady = true
        if wanted { play() }
        onState?()
    }

    func play() {
        guard recording != nil, !isPlaying, length > 0.05 else { return }
        guard isReady else {
            wanted = true
            return
        }
        if second >= length - 0.05 { // at the end: from the beginning again
            show(0)
            Task {
                await speaker.seek(0)
                play()
            }
            return
        }
        do {
            try speaker.play(rate)
        } catch {
            failed = true
            return
        }
        isPlaying = true
        heardFrom = second
        onState?()
        watch?.cancel()
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, self.isPlaying else { return }
                self.look()
            }
        }
    }

    func pause() {
        wanted = false
        guard isPlaying else { return }
        speaker.pause()
        stopHearing()
        onState?()
    }

    func toggle() {
        if isPlaying || wanted { pause() } else { play() }
    }

    /// Where the sound is now, and whether it ended.
    func look() {
        guard isPlaying, !held else { return }
        show(speaker.second())
        if second >= length - 0.05 {
            pause()
            show(length)
        }
    }

    private func show(_ second: Double) {
        self.second = min(max(0, second), length)
        onSecond?(self.second)
    }

    func seek(to second: Double) async {
        keep()
        (held, heardFrom) = (true, nil)
        show(second)
        let target = self.second
        await speaker.seek(target)
        guard self.second == target else { return } // a newer place was asked for meanwhile
        held = false
        if isPlaying { heardFrom = target }
        onState?()
    }

    func skip(_ seconds: Double) async { await seek(to: second + seconds) }

    /// The finger drags the position: the ink follows it, and the sound waits for `seek`.
    func drag(to second: Double) {
        if !held { keep() }
        (held, heardFrom) = (true, nil)
        show(second)
    }

    func setRate(_ rate: Double) {
        guard rate != self.rate else { return }
        keep()
        self.rate = rate
        settings.set(rate, forKey: "playRate")
        if isPlaying { try? speaker.play(rate) }
        onState?()
    }

    func setBoost(_ on: Bool) {
        boost = on
        settings.set(on, forKey: "voiceBoost")
        speaker.boost(on)
    }

    func close() {
        guard recording != nil else { return }
        stopHearing()
        turn += 1
        speaker.close()
        (isReady, wanted) = (false, false)
        (notebook, recording, second, length, held) = (nil, nil, 0, 0, false)
        onState?()
    }

    // MARK: What was heard when

    /// The stretch that is being heard now, as it would be kept. Its beginning is counted back
    /// from now, so the moment the sound took to start does not shift the ink.
    private var heard: [RecordingBook.Span] {
        guard let from = heardFrom, let notebook, let recording, let playing = shelf.book(notebook).recording(recording) else { return [] }
        let to = min(speaker.second(), length)
        guard to > from else { return [] }
        return playing.spans(from: from, to: to, at: now().addingTimeInterval((from - to) / rate), rate: rate)
    }

    /// Every stretch of sound this notebook heard, to this very second.
    var map: TimeMap { TimeMap((notebook.map { shelf.book($0).spans } ?? []) + heard) }

    /// Writes down what was heard up to now. Also when the app goes behind another, where the
    /// system may end it.
    func keep() {
        let spans = heard
        if let notebook, spans.reduce(0, { $0 + $1.seconds }) >= 0.5 {
            shelf.change(notebook) { $0.spans += spans }
            heardFrom = speaker.second()
        }
    }

    private func stopHearing() {
        keep()
        (isPlaying, heardFrom) = (false, nil)
        watch?.cancel()
    }
}
