import SwiftUI

/// The corner the one key of focus lies in. On the screen, not by the side a line starts at:
/// it is where the student's hand is not.
enum FocusCorner: String, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    static let key = "view.focusCorner"

    /// The corner nearest to where the key was let go.
    init(nearest place: CGPoint, in size: CGSize) {
        self = switch (place.y < size.height / 2, place.x < size.width / 2) {
        case (true, true): .topLeft
        case (true, false): .topRight
        case (false, true): .bottomLeft
        case (false, false): .bottomRight
        }
    }

    /// In a view that is laid out from left to right.
    var alignment: Alignment {
        switch self {
        case .topLeft: .topLeading
        case .topRight: .topTrailing
        case .bottomLeft: .bottomLeading
        case .bottomRight: .bottomTrailing
        }
    }

    var name: String {
        switch self {
        case .topLeft: "למעלה משמאל"
        case .topRight: "למעלה מימין"
        case .bottomLeft: "למטה משמאל"
        case .bottomRight: "למטה מימין"
        }
    }
}

/// What is left over the page in focus: the tool in hand, whose key brings the bars back and is
/// dragged to any corner, and a small key that tells what the fingers do.
struct FocusTools: View {
    let name: String
    let icon: String
    /// What the tool writes in, for one that writes.
    let colour: UIColor?
    /// With the hand not even the key is left, as long as there is another way back.
    let isHand: Bool
    let back: () -> Void
    @AppStorage(FocusCorner.key) private var corner = FocusCorner.bottomLeft
    @AppStorage(InputSettings.focusHelp) private var help = true
    @AppStorage(InputSettings.fourFingerFocus) private var fourFingers = true
    @AppStorage(InputSettings.twoFingerUndo) private var twoFingers = true
    @AppStorage(InputSettings.threeFingerRedo) private var threeFingers = true
    @AppStorage(InputSettings.pinchZoom) private var pinch = true
    @AppStorage(InputSettings.switcher) private var switcher = true
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    /// How far the key was pulled from its corner.
    @State private var pull = CGSize.zero
    @State private var explaining = false

    private static let area = "focus"

    var body: some View {
        GeometryReader { area in
            ZStack {
                if !isHand || !fourFingers || voiceOver {
                    key(in: area.size).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
                }
                if help {
                    // In the top right corner, or beside it when the tool is there.
                    helpKey.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner == .topRight ? .topLeading : .topTrailing)
                }
            }
            .padding(Space.s6)
        }
        .coordinateSpace(.named(Self.area))
        .environment(\.layoutDirection, .leftToRight)
    }

    private func key(in size: CGSize) -> some View {
        Button(action: back) {
            HStack(spacing: Space.s2) {
                if let colour { Circle().fill(Color(colour)).frame(width: Size.dot, height: Size.dot) }
                Image(icon: icon).font(.iconRow).foregroundStyle(Color.text2)
                Text(name)
                Image(icon: "arrow.down.right.and.arrow.up.left").font(.iconSmall).foregroundStyle(Color.text2)
            }
            .font(.app(.label, .medium))
            .foregroundStyle(Color.text)
            .padding(.horizontal, Space.s3)
            .frame(height: Size.control)
            .modifier(FloatBox())
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .environment(\.layoutDirection, .rightToLeft)
        .offset(pull)
        .highPriorityGesture(DragGesture(minimumDistance: Space.s3, coordinateSpace: .named(Self.area))
            .onChanged { drag in withAnimation(Motion.held) { pull = drag.translation } }
            .onEnded { drag in
                withAnimation(Motion.land) { (corner, pull) = (FocusCorner(nearest: drag.location, in: size), .zero) }
            })
        .accessibilityLabel("להחזיר את הכלים")
        .accessibilityValue(name)
        .accessibilityActions {
            ForEach(FocusCorner.allCases.filter { $0 != corner }, id: \.self) { other in
                Button("להזיז \(other.name)") { corner = other }
            }
        }
        .accessibilityIdentifier("notebook.focusChip")
    }

    private var helpKey: some View {
        BarKey("מה עושות האצבעות", "questionmark") { explaining = true }
            .modifier(BarBox())
            .fixedSize()
            .accessibilityIdentifier("notebook.focusHelp")
            .popover(isPresented: $explaining) {
                VStack(alignment: .leading, spacing: Space.s4) {
                    if fourFingers { row("rectangle.expand.vertical", "ארבע אצבעות", "הקשה מחזירה את הסרגלים.") }
                    if twoFingers { row("arrow.uturn.left", "שתי אצבעות", "הקשה מבטלת את הקו האחרון.") }
                    if threeFingers { row("arrow.uturn.right", "שלוש אצבעות", "הקשה מחזירה את מה שבוטל.") }
                    if pinch { row("arrow.up.left.and.arrow.down.right", "צביטה", "מגדילה ומקטינה את הדף.") }
                    if switcher { row("rectangle.righthalf.inset.filled.arrow.right", "החלקה מהקצה", "פותחת את רשימת המחברות.") }
                    Button("להסתיר את הכפתור הזה") { (explaining, help) = (false, false) }
                        .buttonStyle(KeyStyle())
                        .accessibilityHint("אפשר להחזיר אותו בהגדרות")
                }
                .padding(Space.s6)
                .frame(maxWidth: 360)
                .environment(\.layoutDirection, .rightToLeft)
                .presentationCompactAdaptation(.popover)
            }
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        SettingRow(icon: icon, title: title, text: text)
    }
}

/// The page on screen and how many there are, over the page for as long as it is being changed: arrows to the one before and the
/// one after, and in the middle the way to any page by its number. Of a page that is larger or smaller than the screen is
/// wide also how much, and a touch on that brings it back.
struct PageCounter: View {
    /// From 1.
    let page: Int
    let count: Int
    /// The pages there are to go to: one more than `count` when an empty one waits at the end.
    let last: Int
    /// How large the page is shown, as the pinch says it; empty while it is as wide as the screen.
    var size = ""
    var toWidth: () -> Void = {}
    let go: (Int) -> Void
    @State private var asking = false
    @State private var typed = ""
    /// It comes with another page and goes by itself: while the student writes, only the page is there.
    @State private var isShown = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        let shows = isShown || asking || voiceOver
        keys
            .opacity(shows ? 1 : 0)
            .scaleEffect(shows || Motion.isStill ? 1 : 0.9)
            .allowsHitTesting(shows)
            .animation(Motion.calm, value: shows)
            .task(id: "\(page) \(size)") {
                isShown = true
                try? await Task.sleep(for: .seconds(size.isEmpty ? 2 : 4)) // the way back to the width takes a hand longer to reach
                if !Task.isCancelled { isShown = false }
            }
    }

    private var keys: some View {
        HStack(spacing: 0) {
            BarKey("לדף הקודם", "chevron.up") { go(page - 1) }
                .disabled(page <= 1)
                .accessibilityIdentifier("counter.up")
            Button { (typed, asking) = ("", true) } label: {
                Text("\(page) מתוך \(count)")
                    .font(.app(.label, .medium))
                    .monospacedDigit()
                    .foregroundStyle(Color.text)
                    .padding(.horizontal, Space.s2)
                    .frame(minWidth: Size.control, minHeight: Size.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("דף \(page) מתוך \(count), מעבר לפי מספר")
            .accessibilityIdentifier("counter.page")
            BarKey("לדף הבא", "chevron.down") { go(page + 1) }
                .disabled(page >= last)
                .accessibilityIdentifier("counter.down")
            if !size.isEmpty {
                Color.hair.frame(width: Size.hair, height: Space.s5)
                Button(action: toWidth) {
                    Text(size)
                        .font(.app(.label, .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.link)
                        .padding(.horizontal, Space.s2)
                        .frame(minWidth: Size.control, minHeight: Size.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("גודל הדף \(size), חזרה לרוחב המסך")
                .accessibilityIdentifier("counter.size")
            }
        }
        .modifier(BarBox())
        .fixedSize()
        .alert("לאיזה דף לעבור?", isPresented: $asking) {
            TextField("מספר הדף", text: $typed).keyboardType(.numberPad)
            Button("מעבר") { if let number = Self.page(typed, of: last) { go(number) } }
            Button("ביטול", role: .cancel) {}
        } message: {
            Text("במחברת יש \(count) דפים.")
        }
    }

    /// The size in words, for a page that is not as wide as the screen. Before the canvas has a size there is none.
    static func size(_ zoom: CGFloat, fit: CGFloat) -> String {
        let words = Words.zoom(zoom, fit: fit)
        return words == "100%" ? "" : words
    }

    /// The page a number stands for: past the end is the last one. Nil for what is no number.
    static func page(_ typed: String, of last: Int) -> Int? {
        Int(typed.trimmingCharacters(in: .whitespaces)).map { min(max(1, $0), max(1, last)) }
    }
}

/// A line that says what just happened, for a few seconds.
struct PassingWords: View {
    @Binding var words: String?

    var body: some View {
        if let words {
            Text(words)
                .font(.app(.label, .medium))
                .foregroundStyle(Color.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s2)
                .frame(minHeight: Size.control)
                .modifier(FloatBox())
                .modifier(FlicksAway { self.words = nil })
                .accessibilityIdentifier("notebook.passing")
                .transition(Motion.opens(from: .top))
                .task(id: words) {
                    AccessibilityNotification.Announcement(words).post()
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { self.words = nil }
                }
        }
    }
}

/// Asked once of who writes with no pencil the iPad knows: a finger, or a plain stylus.
struct WhatWrites: View {
    let answer: (Bool) -> Void

    var body: some View {
        HStack(spacing: Space.s2) {
            Text("בלי Apple Pencil?").font(.app(.label, .medium)).foregroundStyle(Color.text)
            Button("לכתוב באצבע או בעט אחר") { answer(true) }
                .buttonStyle(PressStyle())
                .font(.app(.label, .medium))
                .foregroundStyle(Color.link)
                .frame(minHeight: Size.control)
                .accessibilityIdentifier("writes.finger")
            BarKey("רק Apple Pencil כותב", "xmark") { answer(false) }
                .accessibilityIdentifier("writes.pencil")
        }
        .padding(.leading, Space.s4)
        .modifier(FloatBox())
        .accessibilityElement(children: .contain)
    }
}

/// In the place of the bar of tools while the notebook is shown in a way that is not for
/// writing: which one it is, and the way back.
struct NotWriting: View {
    let title: String
    let icon: String
    let back: () -> Void

    var body: some View {
        Button(action: back) {
            HStack(spacing: Space.s2) {
                Image(icon: icon).font(.iconRow).foregroundStyle(Color.text2)
                Text(title)
                Text("חזרה לכתיבה").foregroundStyle(Color.link)
            }
            .font(.app(.label, .medium))
            .foregroundStyle(Color.text)
            .padding(.horizontal, Space.s4)
            .frame(height: Size.control)
            .modifier(FloatBox())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("notebook.write")
    }
}
