import SwiftUI

/// The way a length of sound is said: "0:42", "12:04", "1:02:03".
func soundTime(_ seconds: Double) -> String {
    let whole = Int(seconds.isFinite ? max(0, seconds) : 0)
    let (hours, minutes, rest) = (whole / 3600, whole / 60 % 60, whole % 60)
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
}

/// The same for a screen reader: "2 דקות ו־5 שניות".
func spokenTime(_ seconds: Double) -> String {
    Duration.seconds(Int(max(0, seconds)))
        .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(Locale(identifier: "he")))
}

/// In the box of tools: a tap starts a recording, and another ends it. While a recording of the
/// notebook plays, it is the pause key. Held, it offers the microphones and what was recorded before.
struct RecordKey: View {
    let desk: SoundDesk
    let notebookID: UUID
    var upright = false
    /// Asks for the list of recordings.
    let list: () -> Void

    var body: some View {
        let recorder = desk.recorder, isHeard = desk.isHeard(in: notebookID)
        Menu {
            let microphones = recorder.microphone.choices()
            if recorder.isOn, let other = recorder.notebook, other != notebookID, let name = desk.shelf.store.notebook(other)?.title {
                Section("מקליטים במחברת \(name)") { EmptyView() }
            }
            if microphones.count > 1 {
                Section("מיקרופון") {
                    ForEach(microphones) { microphone in
                        Button { recorder.microphone.choose(microphone.id) } label: {
                            if microphone.used { Label(microphone.name, systemImage: "checkmark") } else { Text(microphone.name) }
                        }
                    }
                }
            }
            Button("כל ההקלטות", systemImage: "list.bullet", action: list)
        } label: {
            GlyphView(glyph: .mic, on: recorder.isOn)
                .opacity(isHeard ? 0 : 1)
                .overlay { Image(systemName: "pause.fill").font(.iconBar).foregroundStyle(Color.iconOn).opacity(isHeard ? 1 : 0) }
                .animation(Motion.quick, value: isHeard)
                // While it runs the key says so, wherever the eye is.
                .overlay(alignment: .topTrailing) {
                    if recorder.isOn { Circle().fill(Color.danger).frame(width: Size.dot, height: Size.dot).transition(.scale.combined(with: .opacity)) }
                }
                .animation(Motion.open, value: recorder.isOn)
                .modifier(BarPlace(upright: upright))
        } primaryAction: {
            Task { await desk.tapMicrophone(in: notebookID) }
        }
        .menuStyle(.button)
        .buttonStyle(PressStyle(isKey: true))
        .accessibilityLabel(isHeard ? "השהיית ההשמעה" : recorder.state == .idle ? "הקלטה" : recorder.state == .running ? "עצירת ההקלטה" : "להמשיך את ההקלטה")
        .accessibilityValue(recorder.state == .running ? spokenTime(Double(recorder.clock)) : "")
        .accessibilityIdentifier("notebook.record")
    }
}

/// Beside it in a notebook that has a recording: opens the player on the last one, and closes it.
struct PlayKey: View {
    let desk: SoundDesk
    let notebookID: UUID
    var upright = false

    /// The recording it plays. While one is made there is none to play.
    static func last(of notebook: UUID, on desk: SoundDesk) -> UUID? {
        desk.recorder.isOn ? nil : desk.shelf.book(notebook).live.last { $0.running == nil }?.id
    }

    var body: some View {
        let open = desk.player.notebook == notebookID
        Button {
            if open { desk.player.close() } else if let last = Self.last(of: notebookID, on: desk) {
                Task { await desk.play(last, in: notebookID) }
            }
        } label: {
            Image(systemName: open ? "play.circle.fill" : "play.circle")
                .font(.iconBar)
                .foregroundStyle(open ? Color.iconOn : Color.icon)
                .modifier(BarPlace(upright: upright))
        }
        .buttonStyle(PressStyle(isKey: true))
        .accessibilityLabel(open ? "סגירת הנגן" : "השמעת ההקלטה")
        .accessibilityIdentifier("notebook.play")
    }
}

/// Over the page while something is recorded: how loud it is heard and for how long, a key that
/// marks the moment, and the one that ends it. Held back by a call, it says so and goes on with a tap.
struct RecordingNow: View {
    let desk: SoundDesk
    let notebookID: UUID
    /// The words stand open beside the page. Nil where there is no place for them.
    var words: Binding<Bool>?

    var body: some View {
        let recorder = desk.recorder
        HStack(spacing: 0) {
            if recorder.state == .running {
                HStack(spacing: Space.s2) {
                    LevelMeter(recorder: recorder)
                    RecordingClock(recorder: recorder)
                }
                .foregroundStyle(Color.danger)
                .padding(.leading, Space.s4)
                RecordingStarKey(desk: desk)
                if let words, desk.live.isOn, recorder.notebook == notebookID {
                    BarKey("תמלול", "text.quote", on: words.wrappedValue) { words.wrappedValue.toggle() }
                        .accessibilityIdentifier("recording.words")
                }
            } else {
                HStack(spacing: Space.s2) {
                    Image(systemName: "mic.slash").font(.iconRow)
                    Text("מושהית").font(.app(.label, .medium))
                }
                .foregroundStyle(Color.caution)
                .padding(.horizontal, Space.s4)
            }
            BarKey(recorder.state == .running ? "עצירת ההקלטה" : "להמשיך את ההקלטה", recorder.state == .running ? "stop.fill" : "record.circle") {
                Task { await desk.record(in: notebookID) }
            }
            .accessibilityIdentifier("recording.stop")
        }
        .frame(height: Size.control)
        .modifier(FloatBox(corner: Size.control / 2))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recording.now")
    }
}

/// How loud the microphone hears. A view of its own, so that only it is drawn ten times a second.
struct LevelMeter: View {
    let recorder: Recorder

    var body: some View {
        HStack(spacing: Space.nudge) {
            // The middle bars reach higher, as the letters of a voice do.
            ForEach(Array([0.55, 0.85, 1, 0.7].enumerated()), id: \.offset) { _, share in
                Capsule().frame(width: Size.meterBar, height: height(share))
            }
        }
        .frame(height: Size.meter.upperBound)
        .animation(Motion.quick, value: recorder.level)
        .accessibilityHidden(true)
    }

    private func height(_ share: Double) -> CGFloat {
        let room = Size.meter.upperBound - Size.meter.lowerBound
        return Size.meter.lowerBound + room * CGFloat(recorder.level) * share
    }
}

struct RecordingClock: View {
    let recorder: Recorder

    var body: some View {
        Text(soundTime(Double(recorder.clock)))
            .font(.app(.label, .medium))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }
}
