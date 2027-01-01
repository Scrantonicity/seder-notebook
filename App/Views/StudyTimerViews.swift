import os
import SwiftUI

extension StudyClock {
    /// One for the whole app: two windows, and two notebooks beside each other, show the same timer.
    static let shared = StudyClock(defaults: Launch.studyDefaults, bell: Launch.isOrdinary ? .ofDevice(.timer) : .silent) {
        AccessibilityNotification.Announcement($0).post()
    }
}

// MARK: Setting up

/// How long a round is, how many there are, and the break between them. It opens on the last choice.
struct StudySheet: View {
    @Environment(\.dismiss) private var dismiss
    /// The window is, as the screen under the sheet says it: inside a sheet the iPad calls every width narrow.
    let isNarrow: Bool
    @State private var plan = StudyClock.shared.plan
    /// How tall what it holds is.
    @State private var tall: CGFloat = 320

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "שעון לימוד") { RoundKey("ביטול", "xmark") { dismiss() } } trailing: {}
            ScrollView {
                content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(idealHeight: tall, maxHeight: isNarrow ? .infinity : tall)
            // Under what scrolls: with the largest letters it is still in sight.
            Button("התחלה") {
                StudyClock.shared.start(plan)
                dismiss()
            }
            .buttonStyle(KeyStyle(filled: true, wide: true))
            .accessibilityIdentifier("timer.start")
            .padding(.horizontal, Space.s6)
            .padding(.vertical, Space.s5)
        }
        .animation(Motion.calm, value: plan.rounds == 1)
        .frame(idealWidth: Size.smallSheet)
        .frame(maxHeight: isNarrow ? .infinity : nil, alignment: .top)
        .background(Color.box)
        .fittedSheet()
        .presentationDetents(isNarrow ? [.medium, .large] : [.large])
        // A long exam becomes a round among others: no longer than a round can be.
        .onChange(of: plan.rounds) { plan = plan.fitting }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.s5) {
            StudyAmount(title: "דקות לימוד", offered: StudyPlan.studies, range: plan.studyRange, step: StudyPlan.step,
                        words: StudyTimer.words(minutes:), amount: $plan.study)
            StudyAmount(title: "סבבים", offered: StudyPlan.counts, range: StudyPlan.countRange, step: 1,
                        words: { $0 == 1 ? "סבב אחד" : "\($0) סבבים" }, amount: $plan.rounds)
            // One round is an exam, with no break in it. The last row, so that nothing moves when it goes.
            if plan.rounds > 1 {
                StudyAmount(title: "דקות הפסקה", offered: StudyPlan.rests, range: StudyPlan.restRange, step: StudyPlan.step,
                            words: StudyTimer.words(minutes:), amount: $plan.rest)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.s6)
        .padding(.top, Space.s2)
    }
}

/// A few amounts to choose from, and a key to any other.
private struct StudyAmount: View {
    let title: String
    let offered: [Int]
    let range: ClosedRange<Int>
    let step: Int
    let words: (Int) -> String
    @Binding var amount: Int
    @State private var isOwn: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    /// Stands for an amount of one's own.
    private static let own = 0

    init(title: String, offered: [Int], range: ClosedRange<Int>, step: Int, words: @escaping (Int) -> String, amount: Binding<Int>) {
        (self.title, self.offered, self.range, self.step, self.words) = (title, offered, range, step, words)
        _amount = amount
        _isOwn = State(initialValue: !offered.contains(amount.wrappedValue))
    }

    var body: some View {
        let choice = Binding(get: { isOwn ? Self.own : amount }, set: { chosen in
            isOwn = chosen == Self.own
            if !isOwn { amount = chosen }
        })
        let options = offered.map { ($0, "\($0)") } + [(Self.own, "אחר")]
        VStack(alignment: .leading, spacing: Space.s2) {
            FormLabel(title)
            if textSize.isAccessibilitySize {
                // So many keys have no room beside each other in the largest letters.
                Picker(title, selection: choice) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }
                    .pickerStyle(.menu)
                    .frame(minHeight: Size.control)
            } else {
                ChoiceRow(options: options, choice: choice)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(title)
            }
            if isOwn {
                Stepper(words(amount), value: $amount, in: range, step: step)
                    .font(.app(.body))
                    .foregroundStyle(Color.text)
                    .frame(minHeight: Size.control)
                    .transition(.opacity)
            }
        }
        .animation(Motion.calm, value: isOwn)
    }
}

// MARK: Over the page

/// How far down the bar at the top of the page reaches, with what is said under it. Only the card
/// reads it, so the screen that measures it is not drawn again.
@Observable
final class StudyCardRoom {
    var above: CGFloat = 0
}

/// The running timer in a corner of the page. All that is outside the box itself is the page's: a
/// pencil or a palm that comes down there writes, or rests, as if there were no timer.
struct StudyCard: View {
    let place: StudyCardPlace
    let room: StudyCardRoom
    /// Of two notebooks beside each other, the one in use shows it.
    let isHere: Bool

    private let clock = StudyClock.shared
    @AppStorage("study.corner", store: Launch.studyDefaults) private var corner = FocusCorner.bottomLeft
    @AppStorage(FocusCorner.key) private var focusCorner = FocusCorner.bottomLeft
    @AppStorage(InputSettings.focusHelp) private var focusHelp = true
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var textSize
    /// How far the card was pulled from its corner.
    @State private var pull = CGSize.zero
    @State private var width: CGFloat = 0

    private static let area = "study"

    private var isOpen: Bool { clock.isOpen && !place.focused }
    /// A key of focus lies in this corner: the one that brings the bars back, or the one that explains.
    private var isTaken: Bool {
        place.focused && (corner == focusCorner || focusHelp && corner == (focusCorner == .topRight ? .topLeft : .topRight))
    }

    var body: some View {
        GeometryReader { area in
            ZStack {
                if isHere, clock.timer != nil || clock.said != nil {
                    let inset = inset(in: area.size)
                    card(in: area.size)
                        .padding(corner.isRight ? .trailing : .leading, inset.width)
                        .padding(corner.isTop ? .top : .bottom, inset.height)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
                        .transition(.opacity.lettingGo)
                }
            }
            .animation(Motion.move, value: isOpen)
            .animation(Motion.calm, value: clock.said)
            .animation(Motion.calm, value: clock.timer == nil)
            .animation(Motion.calm, value: place)
            .animation(Motion.calm, value: room.above)
        }
        .coordinateSpace(.named(Self.area))
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: phase, initial: true) { if phase == .active { clock.catchUp() } }
    }

    private func inset(in size: CGSize) -> CGSize {
        var place = place
        (place.width, place.above) = (size.width, room.above)
        // What lies in the middle of the foot grows with the letters, to the whole width.
        if textSize.isAccessibilitySize, place.middle.height > 0 { place.middle = CGSize(width: size.width, height: place.middle.height * 2) }
        return place.inset(card: width, top: corner.isTop, right: corner.isRight, taken: isTaken)
    }

    private func card(in size: CGSize) -> some View {
        VStack(spacing: 0) {
            if let said = clock.said {
                Text(said.words)
                    .font(.app(.note, .medium))
                    .foregroundStyle(Color.text)
                    .multilineTextAlignment(.center)
                    .frame(width: textSize.isAccessibilitySize ? Size.studyLineLarge : Size.studyLine)
                    .padding(.horizontal, Space.s3)
                    .padding(.vertical, Space.s3)
                    .accessibilityIdentifier("timer.said")
            }
            if let timer = clock.timer {
                HStack(spacing: 0) {
                    face(timer, in: size)
                    if !place.focused {
                        if timer.isHeld {
                            BarKey("המשך", "play.fill") { clock.go() }.accessibilityIdentifier("timer.go")
                        } else {
                            BarKey("השהיה", "pause.fill") { clock.hold() }.accessibilityIdentifier("timer.hold")
                        }
                        BarKey(isOpen ? "קיפול" : "פתיחה", isOpen == corner.isTop ? "chevron.up" : "chevron.down") { clock.isOpen.toggle() }
                            .accessibilityIdentifier("timer.open")
                    }
                }
                .frame(maxWidth: .infinity)
                if isOpen { more(timer) }
            }
        }
        .fixedSize()
        .modifier(FloatBox())
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timer.card")
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { new in
            withAnimation(width == 0 ? nil : Motion.move) { width = new }
        }
        .offset(pull)
        .felt(.success, clock.turns)
        // The end of a round is said here, so the iPad does not say it too.
        .onAppear { ReminderTap.cards.withLock { $0 += 1 } }
        .onDisappear { ReminderTap.cards.withLock { $0 -= 1 } }
        // What was said while the app was away waits until the student is back to read it.
        .task(id: [clock.turns, phase == .active ? 1 : 0]) {
            guard clock.said != nil, phase == .active, Launch.sample == nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { clock.heard() }
        }
    }

    /// The grip and the time beside it: what the card is dragged by.
    private func face(_ timer: StudyTimer, in size: CGSize) -> some View {
        HStack(spacing: Space.s3) {
            if !place.focused {
                Capsule().fill(Color.text3).frame(width: Size.grip.height, height: Size.grip.width)
                if timer.isRest { Text("הפסקה").font(.app(.note)).foregroundStyle(Color.text2) }
            }
            StudyTime(timer: timer)
        }
        .padding(.horizontal, Space.s3)
        .frame(minWidth: Size.control, minHeight: Size.control)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: Space.s2, coordinateSpace: .named(Self.area))
            .onChanged { drag in withAnimation(Motion.held) { pull = drag.translation } }
            .onEnded { drag in
                // Thrown, it goes on to the corner it was thrown at.
                withAnimation(Motion.land) { (corner, pull) = (FocusCorner(nearest: drag.predictedEndLocation, in: size), .zero) }
            })
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            ForEach(FocusCorner.allCases.filter { $0 != corner }, id: \.self) { other in
                Button("להזיז \(other.name)") { corner = other }
            }
        }
        .accessibilityIdentifier("timer.left")
    }

    /// The rounds, and the keys that are not needed at every moment.
    private func more(_ timer: StudyTimer) -> some View {
        let keys = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.s2)) : AnyLayout(HStackLayout(spacing: Space.s2))
        return VStack(spacing: Space.s3) {
            StudyRounds(timer: timer)
            keys {
                if timer.isRest {
                    // The longer of the two keeps to one line, and the other gives way.
                    Button { clock.endRest() } label: { Text("לסבב הבא").fixedSize() }
                        .buttonStyle(KeyStyle(wide: true))
                        .accessibilityHint("ההפסקה נגמרת עכשיו")
                        .accessibilityIdentifier("timer.endRest")
                }
                Button("סיום") { clock.end() }
                    .buttonStyle(KeyStyle(wide: true))
                    .accessibilityHint("השעון נעצר ונסגר")
                    .accessibilityIdentifier("timer.end")
            }
        }
        .padding([.horizontal, .bottom], Space.s3)
        .padding(.top, Space.s1)
        .transition(.opacity.lettingGo)
    }
}

/// The time that is left. This and the rounds are all that is drawn again as time passes.
private struct StudyTime: View {
    let timer: StudyTimer

    var body: some View {
        ZStack {
            // As wide as the part's longest time, so that nothing moves as it gets shorter.
            Text(soundTime(timer.length)).hidden()
            switch timer.clock {
            case .runs(let end):
                TimelineView(.periodic(from: end.addingTimeInterval(-timer.length), by: 1)) { time($0.date) }
            case .held:
                time(.now).foregroundStyle(Color.text2)
            }
        }
        .font(.app(.heading, .medium))
        .monospacedDigit()
        .foregroundStyle(Color.text)
        .fixedSize()
    }

    private func time(_ now: Date) -> some View {
        Text(soundTime(timer.left(at: now).rounded()))
            // In whole minutes: a reader does not hear every second.
            .accessibilityLabel(timer.isRest ? "עד סוף ההפסקה" : "עד סוף הסבב")
            .accessibilityValue(timer.leftInWords(at: now))
    }
}

/// A line for each round, which fills as the round goes by.
private struct StudyRounds: View {
    let timer: StudyTimer

    var body: some View {
        // The line is short and a round is long: it has no more to show than this.
        TimelineView(.periodic(from: .now, by: 10)) { time in
            HStack(spacing: Space.s1) {
                // The first is at the right. Laid out from left to right, so that the side it fills from is certain.
                ForEach((1...timer.plan.rounds).reversed(), id: \.self) { round in
                    Color.field
                        .overlay { Color.keyFill.scaleEffect(x: timer.filled(round, at: time.date), anchor: .trailing) }
                        .clipShape(Capsule())
                        .frame(maxWidth: .infinity)
                        .frame(height: Size.track)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("סבב \(timer.round) מתוך \(timer.plan.rounds)")
    }
}

private extension FocusCorner {
    var isTop: Bool { self == .topLeft || self == .topRight }
    var isRight: Bool { self == .topRight || self == .bottomRight }
}
