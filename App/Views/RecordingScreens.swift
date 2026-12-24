import SwiftUI
import UIKit

/// What of the recordings stands open in a notebook.
struct RecordingOpen: Equatable {
    var list = false
    /// The words of the recording, beside the page.
    var words = false
}

/// Under the bar of a notebook: the player, and what has to be said about a recording.
struct RecordingRows: View {
    let desk: SoundDesk
    let notebookID: UUID
    @Binding var open: RecordingOpen
    var hasWords = true
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            if let notice = desk.recorder.notice {
                line(notice.words, "mic.slash", key: notice == .notAllowed ? "להגדרות" : nil) {
                    if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                } close: { desk.recorder.notice = nil }
            }
            if let found = desk.shelf.found[notebookID], let recording = desk.shelf.book(notebookID).recording(found) {
                line("הקלטה שנקטעה נשמרה: \(recording.title), \(soundTime(recording.seconds))", "waveform", key: "השמעה") {
                    desk.shelf.found[notebookID] = nil
                    Task { await desk.play(found, in: notebookID) }
                } close: { desk.shelf.found[notebookID] = nil }
            }
            if desk.player.notebook == notebookID {
                PlayerBar(desk: desk, list: { open.list = true }, wordsOpen: $open.words, hasWords: hasWords)
            }
        }
        .animation(Motion.calm, value: desk.recorder.notice)
    }

    private func line(_ words: String, _ icon: String, key: String?, act: @escaping () -> Void, close: @escaping () -> Void) -> some View {
        HStack(spacing: Space.s3) {
            Image(systemName: icon).font(.iconRow).foregroundStyle(Color.text2)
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
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
        .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recording.notice")
    }
}

/// All that the recordings add to the screen of a notebook besides its bars: the ink that waits
/// for its moment, the list, and the recording key while only the page is shown.
struct RecordingScreens: ViewModifier {
    let desk: SoundDesk?
    let notebookID: UUID
    let canvas: CanvasHandle
    let focused: Bool
    @Binding var open: RecordingOpen

    func body(content: Content) -> some View {
        if let desk {
            let shown = desk.player.notebook == notebookID ? desk.player.recording.flatMap { desk.shelf.book(notebookID).recording($0) } : nil
            content
                .overlay(alignment: .topTrailing) {
                    // A recording can be ended from the page alone too.
                    if focused, desk.recorder.isOn {
                        RecordingKeys(desk: desk, notebookID: notebookID) { open.list = true }
                            .modifier(BarBox())
                            .fixedSize()
                            .padding(Space.s4)
                    }
                }
                .onAppear { desk.shelf.open(notebookID) }
                .onDisappear { if desk.player.notebook == notebookID { desk.player.close() } }
                .onChange(of: shown) { old, new in
                    if old?.id != new?.id {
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
