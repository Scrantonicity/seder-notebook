import SwiftUI

extension SoundDesk {
    /// The stars of the recording that is open in the player.
    var marks: [RecordingBook.Mark] {
        guard let notebook = player.notebook, let recording = player.recording else { return [] }
        return shelf.book(notebook).marks(in: recording)
    }

    /// Marks what is recorded now, or what the player stands on. On a star it takes it away.
    /// Returns whether there is a star now.
    @discardableResult
    func star() -> Bool {
        if let notebook = recorder.notebook, let moment = recorder.moment {
            shelf.change(notebook) { $0.star(moment) }
            return true
        }
        guard let notebook = player.notebook, let id = player.recording, let recording = shelf.book(notebook).recording(id) else { return false }
        if let mark = shelf.book(notebook).mark(near: player.second, in: id) {
            shelf.change(notebook) { $0.unstar(mark.id) }
            return false
        }
        guard let moment = recording.moment(at: player.second) else { return false }
        shelf.change(notebook) { $0.star(moment) }
        return true
    }
}

/// While something is recorded: one tap marks the moment, to find it again when listening.
struct RecordingStarKey: View {
    let desk: SoundDesk
    @State private var count = 0
    /// The star is full for a moment after each tap.
    @State private var isFresh = false

    var body: some View {
        BarKey("סימון הרגע בכוכב", isFresh ? "star.fill" : "star", on: isFresh) {
            guard desk.star() else { return }
            count += 1
        }
        .sensoryFeedback(.success, trigger: count)
        .task(id: count) {
            guard count > 0 else { return }
            isFresh = true
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { isFresh = false }
        }
        .accessibilityIdentifier("notebook.star")
    }
}

/// In the player: a tap puts a star on the second that is heard, or takes away the one that is
/// there. Held, it lists them all.
struct PlayerStarKey: View {
    let desk: SoundDesk

    var body: some View {
        // The position changes many times a second, and the menu only when a star is reached.
        let marks = desk.marks
        let second = desk.player.second
        PlayerStarMenu(desk: desk, marks: marks, on: marks.contains { abs($0.second - second) <= 1 })
    }
}

private struct PlayerStarMenu: View {
    let desk: SoundDesk
    let marks: [RecordingBook.Mark]
    let on: Bool

    var body: some View {
        Menu {
            Section(marks.isEmpty ? "עוד אין כאן כוכבים" : "רגעים שסומנו") {
                ForEach(marks) { mark in
                    Button(soundTime(mark.second), systemImage: "star") { Task { await desk.player.seek(to: mark.second) } }
                        .accessibilityLabel(spokenTime(mark.second))
                }
            }
            if on { Button("הסרת הכוכב", systemImage: "star.slash", role: .destructive) { desk.star() } }
        } label: {
            Image(systemName: on ? "star.fill" : "star").modifier(BarKeyLook(on: on))
        } primaryAction: {
            desk.star()
        }
        .accessibilityLabel(on ? "הסרת הכוכב מהרגע הזה" : "סימון הרגע בכוכב")
        .accessibilityIdentifier("player.star")
    }
}

/// Far voices louder, and the sound tuned band by band.
struct PlayerToneKey: View {
    let player: Player
    @State private var isOpen = false

    var body: some View {
        BarKey("כוונון הצליל", "slider.vertical.3", on: !player.tone.isPlain) { isOpen.toggle() }
            .accessibilityIdentifier("player.boost")
            .popover(isPresented: $isOpen) {
                PlayerTone(player: player).presentationCompactAdaptation(.popover)
            }
            .task {
                guard Launch.sample == "sound-tone" else { return }
                try? await Task.sleep(for: .seconds(1)) // the bar has its place by now
                isOpen = true
            }
    }
}

struct PlayerTone: View {
    let player: Player

    private static let names = ["זמזום ובס", "גוף הקול", "דיבור", "עיצורים", "רחש ושריקה"]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("הגברת קולות רחוקים").font(.app(.label, .medium))
            Slider(value: Binding(get: { player.tone.voice }, set: { voice in change { $0.voice = voice } }), in: 0...1) {
                Text("הגברת קולות רחוקים")
            }
            .frame(minHeight: Size.control)
            .accessibilityIdentifier("tone.voice")
            Divider()
            Text("כוונון תדרים").font(.app(.label, .medium))
            ForEach(SoundTone.middles.indices, id: \.self) { band in
                HStack(spacing: Space.s3) {
                    Text(Self.names[band]).font(.app(.label)).foregroundStyle(Color.text2).frame(width: Space.steps(24), alignment: .leading)
                    Slider(value: Binding(get: { player.tone.bands[band] }, set: { gain in change { $0.bands[band] = gain } }),
                           in: -SoundTone.reach...SoundTone.reach, step: 1) { Text(Self.names[band]) }
                        .frame(minHeight: Size.control)
                        .accessibilityValue("\(Int(player.tone.bands[band])) דציבל")
                }
            }
            Button { player.setTone(SoundTone()) } label: { Text("חזרה לצליל הרגיל").modifier(LinkLook()) }
                .buttonStyle(PressStyle())
                .disabled(player.tone.isPlain)
                .accessibilityIdentifier("tone.reset")
        }
        .padding(Space.s4)
        .frame(width: Space.steps(85))
        .foregroundStyle(Color.text)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func change(_ change: (inout SoundTone) -> Void) {
        var tone = player.tone
        change(&tone)
        player.setTone(tone)
    }
}
