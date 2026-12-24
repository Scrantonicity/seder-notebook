import SwiftUI
import UIKit

/// What of the recordings stands open in a notebook.
struct RecordingOpen: Equatable {
    var list = false
    /// The words of the recording, beside the page.
    var words = false

    private static let closedKey = "transcript.closed"

    /// They open by themselves, unless the student closed them.
    mutating func offerWords() {
        if !Launch.toolDefaults.bool(forKey: Self.closedKey) { words = true }
    }

    /// The student's own key: closed by it, they stay closed until it opens them.
    mutating func turnWords(_ on: Bool) {
        words = on
        Launch.toolDefaults.set(!on, forKey: Self.closedKey)
    }
}

extension Binding<RecordingOpen> {
    /// For the keys that open and close the words.
    var wordsByHand: Binding<Bool> { Binding<Bool>(get: { wrappedValue.words }, set: { wrappedValue.turnWords($0) }) }
}

/// Over the page: the player, and what has to be said about a recording.
struct RecordingRows: View {
    let desk: SoundDesk
    let notebookID: UUID
    @Binding var open: RecordingOpen
    var hasWords = true
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: Space.s2) {
            if let notice = desk.recorder.notice {
                line(notice.words, "mic.slash", key: notice == .notAllowed ? "להגדרות" : nil) {
                    if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                } close: { desk.recorder.notice = nil }
            }
            if let wordless = desk.wordless { line(wordless, "text.quote", key: nil) {} close: { desk.wordless = nil } }
            if let found = desk.shelf.found[notebookID], let recording = desk.shelf.book(notebookID).recording(found) {
                line("הקלטה שנקטעה נשמרה: \(recording.title), \(soundTime(recording.seconds))", "waveform", key: "השמעה") {
                    desk.shelf.found[notebookID] = nil
                    Task { await desk.play(found, in: notebookID) }
                } close: { desk.shelf.found[notebookID] = nil }
            }
            if desk.player.notebook == notebookID {
                PlayerBar(desk: desk, list: { open.list = true }, wordsOpen: $open.wordsByHand, hasWords: hasWords)
                    .transition(Motion.opens(from: .top))
            }
        }
        .frame(maxWidth: Size.player)
        .animation(Motion.calm, value: desk.recorder.notice)
        .animation(Motion.calm, value: desk.wordless)
        .animation(Motion.move, value: desk.player.notebook)
    }

    private func line(_ words: String, _ icon: String, key: String?, act: @escaping () -> Void, close: @escaping () -> Void) -> some View {
        HStack(spacing: Space.s3) {
            Image(icon: icon).font(.iconRow).foregroundStyle(Color.text2)
            Text(words)
                .font(.app(.label))
                .foregroundStyle(Color.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let key {
                Button(action: act) { Text(key).modifier(LinkLook()) }.buttonStyle(PressStyle())
            }
            BarKey("סגירה", "xmark", action: close)
        }
        .padding(.leading, Space.s4)
        .padding(.vertical, Space.s1)
        .modifier(FloatBox())
        .padding(.horizontal, Space.s4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recording.notice")
        .transition(.opacity.lettingGo)
    }
}

/// All that the recordings add to the screen of a notebook besides its bars: the ink that waits
/// for its moment, and the list.
struct RecordingScreens: ViewModifier {
    let desk: SoundDesk?
    let notebookID: UUID
    let canvas: CanvasHandle
    @Binding var open: RecordingOpen

    func body(content: Content) -> some View {
        if let desk {
            let shown = desk.player.notebook == notebookID ? desk.player.recording.flatMap { desk.shelf.book(notebookID).recording($0) } : nil
            let running = desk.recorder.notebook == notebookID ? desk.recorder.recording : nil
            content
                .onAppear { desk.shelf.open(notebookID) }
                .onChange(of: running != nil && desk.live.isOn, initial: true) { _, on in
                    if on { open.offerWords() }
                }
                // The words that were read while it was made stay on screen when it ends.
                .onChange(of: running) { old, new in
                    if let old, new == nil, open.words { Task { await desk.play(old, in: notebookID, playing: false) } }
                }
                .onDisappear { if desk.player.notebook == notebookID { desk.player.close() } }
                .onChange(of: shown) { old, new in
                    if old?.id != new?.id {
                        if let new {
                            desk.transcriber.open(new.id, in: notebookID)
                            if !desk.transcriber.lines(of: new).isEmpty { open.offerWords() }
                        }
                        if new == nil {
                            canvas.view?.veil = nil
                            open.words = false
                        } else if let veil = canvas.view?.veil {
                            veil.refresh(after: .zero)
                        } else {
                            canvas.view?.veil = InkVeil(desk: desk, notebook: notebookID)
                        }
                    } else if old?.clips != new?.clips || old?.deleted != new?.deleted {
                        // Trimmed, split, merged or deleted while it is open.
                        Task {
                            await desk.player.reload()
                            canvas.view?.veil?.refresh(after: .zero)
                        }
                    }
                }
                .sheet(isPresented: $open.list, onDismiss: { canvas.view?.showTools() }) {
                    RecordingList(desk: desk, notebookID: notebookID, flush: { canvas.view?.flush() },
                                  editing: Launch.sample == "sound-clip" ? desk.shelf.book(notebookID).live.first?.id : nil)
                        .environment(\.layoutDirection, .rightToLeft)
                        .environment(\.locale, Locale(identifier: "he"))
                }
        } else {
            content
        }
    }
}
