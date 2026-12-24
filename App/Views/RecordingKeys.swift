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

/// In the bar of a notebook. One key starts a recording, and while it runs shows how loud it
/// hears and for how long, and ends it; held, it offers the microphones. The key beside it
/// opens the player on the last recording.
struct RecordingKeys: View {
    /// What it takes of the bar's width, whether something is recorded or not.
    static let room: CGFloat = 2 * Size.control + Space.s4

    let desk: SoundDesk
    let notebookID: UUID
    /// Asks for the list of recordings.
    let list: () -> Void

    var body: some View {
        let recorder = desk.recorder
        let last = desk.shelf.book(notebookID).live.last { $0.running == nil }
        HStack(spacing: 0) {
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
                switch recorder.state {
                case .idle:
                    Image(systemName: "mic").modifier(BarKeyLook())
                case .running:
                    HStack(spacing: Space.s2) {
                        LevelMeter(recorder: recorder)
                        RecordingClock(recorder: recorder)
                        Image(systemName: "stop.fill").font(.iconRow)
                    }
                    .foregroundStyle(Color.danger)
                    .padding(.horizontal, Space.s3)
                    .frame(height: Size.control)
                    .contentShape(Rectangle())
                case .held:
                    HStack(spacing: Space.s2) {
                        Image(systemName: "mic.slash").font(.iconRow)
                        Text("מושהית").font(.app(.label, .medium))
                    }
                    .foregroundStyle(Color.caution)
                    .padding(.horizontal, Space.s3)
                    .frame(height: Size.control)
                    .contentShape(Rectangle())
                }
            } primaryAction: {
                record()
            }
            .background {
                // A menu takes no shortcut of its own.
                Button("", action: record).keyboardShortcut("r").opacity(0).accessibilityHidden(true)
            }
            .accessibilityLabel(recorder.state == .idle ? "הקלטה" : recorder.state == .running ? "עצירת ההקלטה" : "להמשיך את ההקלטה")
            .accessibilityValue(recorder.state == .running ? spokenTime(Double(recorder.clock)) : "")
            .accessibilityIdentifier("notebook.record")
            if recorder.state == .running { RecordingStarKey(desk: desk) }
            if !recorder.isOn, let last {
                let open = desk.player.notebook == notebookID
                BarKey(open ? "סגירת הנגן" : "השמעת ההקלטה", "play.circle", on: open) {
                    if open { desk.player.close() } else { Task { await desk.play(last.id, in: notebookID) } }
                }
                .accessibilityIdentifier("notebook.play")
            }
        }
    }

    private func record() { Task { await desk.record(in: notebookID) } }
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
