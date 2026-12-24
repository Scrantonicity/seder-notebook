import SwiftUI

/// One recording, shortened by its two ends or split where it is heard. Nothing is lost by
/// either: the sound file stays whole, and each step can be taken back.
struct RecordingClip: View {
    let desk: SoundDesk
    let notebookID: UUID
    let recording: RecordingBook.Recording
    @State private var from = 0.0
    @State private var to = 0.0
    /// Where the finger that holds an end was last.
    @State private var held: CGFloat?

    /// Less than this is not a recording.
    private static let shortest = 1.0

    var body: some View {
        let player = desk.player
        let length = recording.seconds
        VStack(spacing: Space.s6) {
            VStack(spacing: Space.s2) {
                GeometryReader { area in strip(area.size.width, length) }
                    .frame(height: Size.clipEdge.height + Space.s2)
                HStack {
                    Text(soundTime(from))
                    Spacer()
                    ClipClock(player: player)
                    Spacer()
                    Text(soundTime(to))
                }
                .font(.app(.small))
                .monospacedDigit()
                .foregroundStyle(Color.text2)
            }
            .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: Space.s2) {
                Button { player.toggle() } label: { Label(player.isPlaying ? "השהיה" : "ניגון", systemImage: player.isPlaying ? "pause.fill" : "play.fill") }
                    .buttonStyle(KeyStyle(wide: true))
                Button { split() } label: { Label("פיצול כאן", systemImage: "square.split.2x1") }
                    .buttonStyle(KeyStyle(wide: true))
                    .accessibilityHint("מחלק את ההקלטה לשתיים במקום שבו הנגן עומד")
                    .accessibilityIdentifier("clip.split")
                Button { shorten() } label: { Label("קיצור", systemImage: "scissors") }
                    .buttonStyle(KeyStyle(filled: true, wide: true))
                    .disabled(from == 0 && to == length)
                    .accessibilityHint("משאיר רק את מה שבין שני הקצוות")
                    .accessibilityIdentifier("clip.trim")
            }
            Text("גוררים את הקצוות ומקצרים, או עומדים על רגע ומפצלים. הדיו נשאר קשור לרגעים שלו.")
                .font(.app(.note))
                .foregroundStyle(Color.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(Space.s6)
        .frame(minHeight: Space.steps(75))
        .task(id: recording.clips) {
            (from, to) = (0, recording.seconds)
            if desk.player.recording != recording.id { await desk.play(recording.id, in: notebookID, playing: false) }
        }
    }

    private func strip(_ width: CGFloat, _ length: Double) -> some View {
        let room = max(1, width - 2 * Size.clipEdge.width)
        let scale = length > 0 ? room / length : 0
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: Radius.key).fill(Color.field)
            Rectangle().fill(Color.outline)
                .frame(width: max(0, (to - from) * scale))
                .offset(x: Size.clipEdge.width + from * scale)
            ClipNeedle(player: desk.player, scale: scale)
                .offset(x: Size.clipEdge.width)
            edge("תחילת ההקלטה", $from, 0...max(0, to - Self.shortest), length, room)
                .offset(x: from * scale)
            edge("סוף ההקלטה", $to, min(length, from + Self.shortest)...length, length, room)
                .offset(x: Size.clipEdge.width + to * scale)
        }
        .contentShape(Rectangle())
        // A tap between the ends moves the player there.
        .onTapGesture { place in
            Task { await desk.player.seek(to: min(max(0, (place.x - Size.clipEdge.width) / room * length), length)) }
        }
    }

    private func edge(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ length: Double, _ room: CGFloat) -> some View {
        func set(_ second: Double) { value.wrappedValue = min(max(second, range.lowerBound), range.upperBound) }
        return RoundedRectangle(cornerRadius: Radius.small)
            .fill(Color.keyFill)
            .frame(width: Size.clipEdge.width, height: Size.clipEdge.height)
            .padding(.horizontal, (Size.control - Size.clipEdge.width) / 2)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { finger in
                    let step = (finger.location.x - (held ?? finger.startLocation.x)) / room * length
                    set(value.wrappedValue + step * PlayerTime.pace(away: abs(finger.translation.height)))
                    held = finger.location.x
                    desk.player.drag(to: value.wrappedValue)
                }
                .onEnded { _ in
                    held = nil
                    Task { await desk.player.seek(to: value.wrappedValue) }
                })
            .padding(.horizontal, -(Size.control - Size.clipEdge.width) / 2)
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(spokenTime(value.wrappedValue))
            .accessibilityAdjustableAction { set(value.wrappedValue + ($0 == .increment ? 1 : -1)) }
    }

    private func shorten() {
        desk.shelf.arrange(notebookID) { $0.trim(recording.id, from: from, to: to) }
    }

    private func split() {
        let second = desk.player.second
        desk.shelf.arrange(notebookID) { _ = $0.split(recording.id, at: second) }
    }
}

/// Where the player is, drawn apart: it moves many times a second.
private struct ClipNeedle: View {
    let player: Player
    let scale: Double

    var body: some View {
        Capsule().fill(Color.danger).frame(width: Size.ring).offset(x: player.second * scale - Size.ring / 2).accessibilityHidden(true)
    }
}

private struct ClipClock: View {
    let player: Player
    var body: some View { Text(soundTime(player.second)).foregroundStyle(Color.text).accessibilityLabel("הנגן עומד ב־\(spokenTime(player.second))") }
}
