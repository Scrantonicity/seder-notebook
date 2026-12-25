import AVFAudio
import MediaPlayer
import SwiftUI
import UIKit

/// The recorder, the player and the recordings of the app, and what the system does to them.
/// One in the app, so that a recording goes on when the notebook on screen changes.
@Observable
final class SoundDesk {
    let shelf: RecordingShelf
    let recorder: Recorder
    let player: Player
    let transcriber: Transcriber
    /// The words of the recording that runs, as they are said.
    let live: LiveWords
    /// What has to be told once: this iPad makes no words of recordings.
    var wordless: String?
    @ObservationIgnored private let settings: UserDefaults

    init(store: NotebookStore, microphone: Microphone, speaker: Speaker, dictation: Dictation = .ofDevice(), settings: UserDefaults = .standard) {
        let shelf = RecordingShelf(store: store)
        self.shelf = shelf
        recorder = Recorder(shelf: shelf, microphone: microphone)
        player = Player(shelf: shelf, speaker: speaker, settings: settings)
        transcriber = Transcriber(shelf: shelf, dictation: dictation)
        live = LiveWords(transcriber: transcriber)
        self.settings = settings
        recorder.listener = { [door = live.door] in door.take($0) }
        transcriber.mayWork = { [recorder] in recorder.state != .running }
        store.tieNewElements = { [weak self] notebook in
            guard let self, self.hears(in: notebook) else { return nil }
            return { ids in
                guard !ids.isEmpty else { return }
                self.shelf.change(notebook) { book in
                    for id in ids where book.added[id.uuidString] == nil { book.added[id.uuidString] = Date() }
                }
            }
        }
    }

    /// Something is recorded or played in the notebook: what is put on its pages now has a moment.
    private func hears(in notebook: UUID) -> Bool {
        (recorder.state == .running && recorder.notebook == notebook) || isHeard(in: notebook)
    }

    /// A recording of the notebook plays now.
    func isHeard(in notebook: UUID) -> Bool { player.isPlaying && player.notebook == notebook }

    /// The microphone's key. While a recording plays in the notebook it is a pause key, and once it
    /// is held the key records again.
    func tapMicrophone(in notebook: UUID) async {
        if isHeard(in: notebook) { player.pause() } else { await record(in: notebook) }
    }

    static func ofDevice(store: NotebookStore) -> SoundDesk {
        let desk = SoundDesk(store: store, microphone: .ofDevice(), speaker: .ofDevice())
        desk.followSystem()
        desk.showOnLockScreen()
        return desk
    }

    /// One tap: a recording starts in this notebook, or the one that runs ends. A recording
    /// that a call holds goes on.
    func record(in notebook: UUID) async {
        switch recorder.state {
        case .running:
            recorder.stop()
            wordless = nil
        case .held: recorder.resume()
        case .idle:
            player.close()
            await recorder.start(in: notebook)
            listenAlong()
        }
    }

    /// The words of the recording that just began, for as long as it runs. When it ends, better
    /// ones are made of the whole sound and take their place.
    private func listenAlong() {
        guard recorder.state == .running, let recording = recorder.recording, let notebook = recorder.notebook else { return }
        let language = settings.string(forKey: Transcriber.languageKey) ?? Dictation.languages[0]
        guard transcriber.dictation.knows(language) else {
            // Once, and the recording goes on.
            if !settings.bool(forKey: Self.wordlessKey) { wordless = "האייפד הזה לא יודע לתמלל \(Transcriber.name(language)) בעצמו, ולכן ההקלטה תהיה בלי תמלול." }
            settings.set(true, forKey: Self.wordlessKey)
            return
        }
        Task {
            guard await transcriber.dictation.allowed() else { return }
            await live.follow(recorder, recording, language: language)
            guard !recorder.isOn, shelf.book(notebook).live.contains(where: { $0.id == recording }) else { return }
            transcriber.start(recording, in: notebook, language: language)
        }
    }

    private static let wordlessKey = "transcript.none.told"

    /// Opens a recording in the player. Not while one is being recorded.
    func play(_ recording: UUID, in notebook: UUID, at second: Double = 0, playing: Bool = true) async {
        guard !recorder.isOn else { return }
        await player.open(recording, in: notebook, at: second, playing: playing)
    }

    // MARK: The system

    private func followSystem() {
        follow(AVAudioSession.interruptionNotification) { desk, info in
            switch info[AVAudioSessionInterruptionTypeKey].flatMap(AVAudioSession.InterruptionType.init) {
            case .began:
                desk.recorder.interrupted()
                desk.player.pause()
            case .ended:
                desk.recorder.resume(last: false)
            default: break
            }
        }
        follow(AVAudioSession.routeChangeNotification) { desk, info in
            // The headphones were pulled out: a lecture does not start to be heard by the whole room.
            if info[AVAudioSessionRouteChangeReasonKey].flatMap(AVAudioSession.RouteChangeReason.init) == .oldDeviceUnavailable {
                desk.player.pause()
            }
        }
        follow(UIApplication.didBecomeActiveNotification) { desk, _ in desk.recorder.resume() }
        follow(UIApplication.didEnterBackgroundNotification) { desk, _ in desk.player.keep() }
        follow(UIApplication.willTerminateNotification) { desk, _ in
            desk.recorder.stop()
            desk.player.close()
        }
    }

    /// Whatever thread the system tells of it on, it is dealt with on the main one.
    private func follow(_ name: Notification.Name, _ act: @escaping @MainActor (SoundDesk, [String: UInt]) -> Void) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
            var info: [String: UInt] = [:]
            for (key, value) in notification.userInfo ?? [:] {
                if let key = key as? String, let value = value as? UInt { info[key] = value }
            }
            MainActor.assumeIsolated { [info] in
                if let self { act(self, info) }
            }
        }
    }

    /// The recording that plays, on the lock screen and in the control centre, with its keys.
    private func showOnLockScreen() {
        let keys = MPRemoteCommandCenter.shared()
        func answer(_ key: MPRemoteCommand, _ act: @escaping @MainActor (Player, Double) -> Void) {
            key.addTarget { [weak self] event in
                let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? 0
                return MainActor.assumeIsolated {
                    guard let player = self?.player, player.recording != nil else { return .noSuchContent }
                    act(player, position)
                    return .success
                }
            }
        }
        answer(keys.playCommand) { player, _ in player.play() }
        answer(keys.pauseCommand) { player, _ in player.pause() }
        answer(keys.togglePlayPauseCommand) { player, _ in player.toggle() }
        keys.skipBackwardCommand.preferredIntervals = [NSNumber(value: Player.jump)]
        keys.skipForwardCommand.preferredIntervals = [NSNumber(value: Player.jump)]
        answer(keys.skipBackwardCommand) { player, _ in Task { await player.skip(-Player.jump) } }
        answer(keys.skipForwardCommand) { player, _ in Task { await player.skip(Player.jump) } }
        answer(keys.changePlaybackPositionCommand) { player, position in Task { await player.seek(to: position) } }
        player.onState = { [weak self] in
            guard let player = self?.player, let notebook = player.notebook,
                  let recording = player.recording.flatMap({ self?.shelf.book(notebook).recording($0) }) else {
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                return
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = [
                MPMediaItemPropertyTitle: recording.title,
                MPMediaItemPropertyArtist: self?.shelf.store.notebook(notebook)?.title ?? "",
                MPMediaItemPropertyPlaybackDuration: player.length,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: player.second,
                MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? player.rate : 0,
            ]
        }
    }
}
