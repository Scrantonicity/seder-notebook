import SwiftUI

// What the screens of the opening are drawn with. They are larger than the rest of the app: a title
// is seen across a table, and a cover is a picture. The numbers are those of a window of 1024 by
// 1366 points, and `OpeningFit` makes them smaller with the window.

/// How the opening fits its window.
struct OpeningFit: Equatable {
    let window: CGSize
    let insets: EdgeInsets
    /// The reader's text is one of the largest sizes: things stand under each other, and pictures give way.
    let isLarge: Bool

    /// Wider than it is high: the picture stands beside the words, and not over them.
    var isAcross: Bool { window.width > window.height && window.width >= 900 }
    /// A third or a half of an iPad.
    var isNarrow: Bool { window.width < 600 }

    /// A length of the drawing, in this window.
    func at(_ length: CGFloat) -> CGFloat { length * scale }
    private var scale: CGFloat {
        let drawn = isAcross ? CGSize(width: 1366, height: 1024) : CGSize(width: 1024, height: 1366)
        return min(max(window.width / drawn.width, isNarrow ? 0.6 : 0), max(window.height / drawn.height, 0.6), 1.2)
    }

    var margin: CGFloat { isNarrow ? Space.s5 : at(104) }
    var top: CGFloat { max(at(80), insets.top + Space.s4) }
    var bottom: CGFloat { max(at(56), insets.bottom + Space.s4) }

    enum Weight: String { case regular = "Assistant-Regular", medium = "Assistant-SemiBold", bold = "Assistant-Bold" }

    /// The steps of type, with the size under which each is hard to read.
    enum Step {
        case first, title, card, key, name, line, note

        var size: (drawn: CGFloat, least: CGFloat) {
            switch self {
            case .first: (100, 46)
            case .title: (58, 32)
            case .card: (62, 32)
            case .key: (32, 21)
            case .line: (24, 17)
            case .name: (22, 16)
            case .note: (20, 15)
            }
        }
        var style: Font.TextStyle {
            switch self {
            case .first, .title, .card: .largeTitle
            case .key: .title2
            case .line, .name: .body
            case .note: .callout
            }
        }
    }

    func type(_ step: Step, _ weight: Weight = .regular) -> Font {
        .custom(weight.rawValue, size: max(step.size.least, at(step.size.drawn)), relativeTo: step.style)
    }
}

extension Color {
    /// The ground of the picture on the first screen of the opening.
    static let openingSky = Color(UIColor.pair(0xE3EAF7, 0x16233B))
}

extension CourseTones {
    /// The ground of a large card in the colour of a course, and the words on it.
    var card: Color { Color(UIColor { [pale, soft, ink, deep] in $0.userInterfaceStyle == .dark ? ink.mixed(with: deep, 0.4) : pale.mixed(with: soft, 0.38) }) }
    var cardWords: Color { Color(UIColor { [soft, ink] in $0.userInterfaceStyle == .dark ? soft : ink }) }
    /// The ground of the card the opening ends on.
    var stage: Color { Color(UIColor { [soft, deep] in $0.userInterfaceStyle == .dark ? deep : soft }) }
}

/// A drawing of the opening, in the middle of its frame.
struct OpeningArt: View {
    let name: String
    var size = CGSize(width: 196, height: 164)
    var tones = CourseTones.plain

    var body: some View {
        Canvas { context, box in
            let scale = min(box.width / size.width, box.height / size.height)
            context.translateBy(x: (box.width - size.width * scale) / 2, y: (box.height - size.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            for mark in CourseArt.marks(opening: name) { mark.draw(in: &context, tones) }
        }
        .accessibilityHidden(true)
    }
}

/// The line a pencil drew under a word.
struct OpeningLine: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x / 301 * rect.width, y: rect.minY + y / 40 * rect.height) }
        path.move(to: at(301, 8))
        path.addCurve(to: at(3, 20), control1: at(217, -2), control2: at(109, 2))
        path.addCurve(to: at(283, 26), control1: at(97, 8), control2: at(187, 10))
        path.addCurve(to: at(109, 38), control1: at(217, 22), control2: at(157, 26))
        return path
    }
}

/// The tick on what was chosen.
struct OpeningTick: View {
    let size: CGFloat

    var body: some View {
        Circle().fill(Color.accent)
            // Drawn, because the set's own mark comes in one weight, too light to be seen on a cover.
            .overlay {
                Path { $0.addLines([CGPoint(x: size * 0.29, y: size * 0.52), CGPoint(x: size * 0.44, y: size * 0.67), CGPoint(x: size * 0.71, y: size * 0.36)]) }
                    .stroke(.white, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round, lineJoin: .round))
                    .environment(\.layoutDirection, .leftToRight)
            }
            .frame(width: size, height: size)
            .transition(.scale(scale: Motion.seed).combined(with: .opacity))
            .accessibilityHidden(true)
    }
}

extension View {
    /// The ring around what was chosen, clear of its edge.
    func openingRing(_ on: Bool, corner: CGFloat) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: corner + Space.s1 + Space.nudge, style: .continuous)
                .strokeBorder(Color.accent, lineWidth: Space.nudge + 1)
                .padding(-Space.s1 - Space.nudge)
                .opacity(on ? 1 : 0)
        }
    }

    /// Words of the opening, that never lose their end to a narrow window.
    func openingWords() -> some View { fixedSize(horizontal: false, vertical: true) }
}

/// The key that goes on.
struct OpeningKeyStyle: ButtonStyle {
    let fit: OpeningFit

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(fit.type(.name, .medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, Space.s5)
            .padding(.vertical, Space.s2)
            .frame(maxWidth: .infinity, minHeight: max(fit.at(68), Size.field))
            .background(Color.keyFill, in: RoundedRectangle(cornerRadius: Radius.surface, style: .continuous))
            .scaleEffect(configuration.isPressed ? Motion.press : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(configuration.isPressed ? Motion.quick : Motion.give, value: configuration.isPressed)
    }
}
