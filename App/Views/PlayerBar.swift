import SwiftUI

/// Over the page while a recording is open: plays it, moves in it, and says
/// where it is. It stays when only the page is shown, for writing along with what is heard.
struct PlayerBar: View {
    let desk: SoundDesk
    /// Asks for the list of recordings.
    let list: () -> Void
    @Binding var wordsOpen: Bool
    /// Words of a recording stand beside a page, which a board has none of.
    var hasWords = true

    private var player: Player { desk.player }

    var body: some View {
        // In half an iPad the line of time has a row of its own.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s2) {
                name
                moves
                PlayerTime(player: player, marks: desk.marks).frame(minWidth: Space.steps(75))
                choices
            }
            VStack(spacing: 0) {
                PlayerTime(player: player, marks: desk.marks)
                HStack(spacing: Space.s2) {
                    name
                    Spacer(minLength: 0)
                    moves
                    Spacer(minLength: 0)
                    choices
                }
            }
        }
        .padding(.horizontal, Space.s2)
        .padding(.vertical, Space.s1)
        .modifier(FloatBox())
        .padding(.horizontal, Space.s4)
    }

    /// Which recording it is. A tap shows them all.
    private var name: some View {
        let recording = player.notebook.flatMap { desk.shelf.book($0).recording(player.recording ?? $0) }
        return Button(action: list) {
            HStack(spacing: Space.s1) {
                Text(player.failed ? "ההקלטה לא נפתחה" : recording?.title ?? "")
                    .font(.app(.label, .medium))
                    .foregroundStyle(player.failed ? Color.danger : Color.text)
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.iconSmall).foregroundStyle(Color.text3)
            }
            .padding(.horizontal, Space.s2)
            .frame(maxWidth: Space.steps(45), minHeight: Size.control, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityHint("כל ההקלטות")
        .accessibilityIdentifier("player.name")
    }

    private var moves: some View {
        // Back is on the left and on is on the right, as time is on the line beside them.
        HStack(spacing: 0) {
            BarKey("10 שניות אחורה", "gobackward.10") { Task { await player.skip(-Player.jump) } }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .shift], localization: .withoutMirroring)
                .accessibilityIdentifier("player.back")
            BarKey(player.isPlaying ? "השהיה" : "ניגון", player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityIdentifier("player.toggle")
            BarKey("10 שניות קדימה", "goforward.10") { Task { await player.skip(Player.jump) } }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift], localization: .withoutMirroring)
                .accessibilityIdentifier("player.on")
        }
        .environment(\.layoutDirection, .leftToRight)
        // The same two with ⌃ in place of ⌘. An arrow is a direction in time, so none is mirrored in Hebrew.
        .background {
            Group {
                Button("") { Task { await player.skip(-Player.jump) } }.keyboardShortcut(.leftArrow, modifiers: [.control, .shift], localization: .withoutMirroring)
                Button("") { Task { await player.skip(Player.jump) } }.keyboardShortcut(.rightArrow, modifiers: [.control, .shift], localization: .withoutMirroring)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    private var choices: some View {
        HStack(spacing: 0) {
            Menu {
                Picker("מהירות", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                    ForEach(Player.rates, id: \.self) { Text(speed($0)).tag($0) }
                }
            } label: {
                Text(speed(player.rate))
                    .font(.app(.label, .medium))
                    .monospacedDigit()
                    .foregroundStyle(Color.text2)
                    .environment(\.layoutDirection, .leftToRight)
                    .modifier(TapTarget())
            }
            .accessibilityLabel("מהירות")
            .accessibilityValue(speed(player.rate))
            .accessibilityIdentifier("player.speed")
            PlayerToneKey(player: player)
            PlayerStarKey(desk: desk)
            if hasWords {
                BarKey("תמלול", "text.quote", on: wordsOpen) { wordsOpen.toggle() }
                    .accessibilityIdentifier("player.words")
            }
            BarKey("סגירת הנגן", "xmark") { player.close() }
                .accessibilityIdentifier("player.close")
        }
    }

    private func speed(_ rate: Double) -> String { rate.formatted(.number.locale(Locale(identifier: "en"))) + "×" }
}

/// The time that passed, the line that is dragged, and the whole length. Time runs from left
/// to right, as in every player on the iPad. A view of its own: it alone is drawn anew as the
/// recording plays.
struct PlayerTime: View {
    let player: Player
    /// The stars on the line. A tap beside one goes right to it.
    var marks: [RecordingBook.Mark] = []
    /// Where the finger was last, while it holds the line.
    @State private var held: CGFloat?

    var body: some View {
        HStack(spacing: Space.s2) {
            time(player.second)
            GeometryReader { area in line(area.size.width) }
                .frame(minWidth: Space.steps(20), minHeight: Size.control, maxHeight: Size.control)
            time(player.length)
        }
        .padding(.horizontal, Space.s2)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("המקום בהקלטה")
        .accessibilityValue("\(spokenTime(player.second)) מתוך \(spokenTime(player.length))")
        .accessibilityAdjustableAction { way in
            Task { await player.skip(way == .increment ? Player.jump : -Player.jump) }
        }
        .accessibilityIdentifier("player.time")
    }

    private func time(_ seconds: Double) -> some View {
        Text(soundTime(seconds)).font(.app(.small)).monospacedDigit().foregroundStyle(Color.text2).lineLimit(1).fixedSize()
    }

    private func line(_ width: CGFloat) -> some View {
        let room = max(1, width - Size.knob)
        let at = player.length > 0 ? room * player.second / player.length : 0
        return ZStack(alignment: .leading) {
            Capsule().fill(Color.outline).frame(height: Size.track)
            Capsule().fill(Color.text).frame(width: at + Size.knob / 2, height: Size.track)
            ForEach(marks) { mark in
                Image(systemName: "star.fill")
                    .font(.iconSmall)
                    .foregroundStyle(Color.text2)
                    .frame(width: Size.knob, height: Size.knob)
                    .offset(x: player.length > 0 ? room * mark.second / player.length : 0, y: -Size.knob)
            }
            Circle().fill(Color.text).frame(width: Size.knob, height: Size.knob).offset(x: at)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { finger in
                if let last = held {
                    let step = (finger.location.x - last) / room * player.length
                    player.drag(to: player.second + step * Self.pace(away: abs(finger.translation.height)))
                } else {
                    player.drag(to: (finger.startLocation.x - Size.knob / 2) / room * player.length)
                }
                held = finger.location.x
            }
            .onEnded { finger in
                held = nil
                let isTap = abs(finger.translation.width) < Space.s1 && abs(finger.translation.height) < Space.s1
                let reach = Double(Size.knob / room) * player.length
                let star = isTap ? marks.min { abs($0.second - player.second) < abs($1.second - player.second) } : nil
                let place = star.flatMap { abs($0.second - player.second) <= reach ? $0.second : nil } ?? player.second
                Task { await player.seek(to: place) }
            })
    }

    /// The farther the finger is from the line, the finer it moves: an hour on a line a hand
    /// wide is twenty seconds to a point.
    nonisolated static func pace(away: CGFloat) -> Double {
        switch away {
        case ..<50: 1
        case ..<100: 0.5
        case ..<150: 0.25
        default: 0.1
        }
    }
}
