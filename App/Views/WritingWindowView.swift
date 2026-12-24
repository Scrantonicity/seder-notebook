import PencilKit
import SwiftUI

/// The writing window at the bottom of the notebook's screen: its keys, and under them the
/// strip that is written in (`WritingWindow`).
///
/// Nothing but the strip is under the writing hand: the grips and the keys are all in the row
/// above it, so a stroke at the strip's edge is never taken for a pull of a grip.
struct WritingWindowView: View {
    let writing: WritingWindow
    let rulerOn: Bool
    /// The strip's height, and the zone's share, when a finger took hold of their grips.
    @State private var heightHeld: CGFloat?
    @State private var zoneHeld: CGFloat?

    private var leftward: Bool { writing.frame?.leftward ?? true }

    var body: some View {
        VStack(spacing: 0) {
            keys
            Strip(strip: writing.strip, rulerOn: rulerOn)
                .frame(height: writing.height)
        }
        .background(Color.side.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Color.hair.frame(height: Size.hair) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WindowWords.title)
    }

    // MARK: The keys

    private var keys: some View {
        HStack(spacing: 0) {
            Capsule().fill(Color.outline)
                .frame(width: Size.grip.width, height: Size.grip.height)
                .frame(width: Size.control, height: Size.control)
                .accessibilityElement()
                .accessibilityLabel(WindowWords.height)
                .accessibilityAdjustableAction { writing.setHeight(writing.height + ($0 == .increment ? Space.s10 : -Space.s10)) }
                .accessibilityIdentifier("window.height")
            // The arrows stay in their places and point where they go: which of them is on and
            // which is back is by the direction of the writing.
            BarKey(leftward ? WindowWords.back : WindowWords.on, "arrow.right") { leftward ? writing.back() : writing.advance() }
                .accessibilityIdentifier("window.right")
            BarKey(leftward ? WindowWords.on : WindowWords.back, "arrow.left") { leftward ? writing.advance() : writing.back() }
                .accessibilityIdentifier("window.left")
            BarKey(WindowWords.newLine, leftward ? "arrow.turn.down.right" : "arrow.turn.down.left") { writing.newLine() }
                .accessibilityIdentifier("window.newLine")
            BarKey(WindowWords.rightward, "arrow.left.arrow.right", on: !leftward) { writing.turn() }
                .accessibilityIdentifier("window.direction")
            BarKey(WindowWords.close, "xmark") { withAnimation(Motion.calm) { writing.close() } }
                .accessibilityIdentifier("window.close")
        }
        .frame(maxWidth: .infinity)
        .frame(height: Size.field)
        .contentShape(Rectangle())
        .gesture(heightDrag) // by the whole row, not only by its grip
        .overlay { GeometryReader { row in zoneGrip(in: row.size) }.environment(\.layoutDirection, .leftToRight) }
        .overlay(alignment: .bottom) { Color.hair.frame(height: Size.hair) }
    }

    private var heightDrag: some Gesture {
        DragGesture(minimumDistance: Space.s1, coordinateSpace: .global)
            .onChanged { drag in
                let start = heightHeld ?? writing.height
                heightHeld = start
                writing.setHeight(start - drag.translation.height)
            }
            .onEnded { _ in heightHeld = nil }
    }

    /// Over the zone's inner edge, which it moves.
    private func zoneGrip(in row: CGSize) -> some View {
        let zone = writing.frame?.zone ?? WritingWindowFrame.zoneShare
        return Image(systemName: "arrow.left.and.right")
            .font(.iconSmall)
            .foregroundStyle(Color.link)
            .frame(width: Size.control, height: Size.control)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = zoneHeld ?? zone
                        zoneHeld = start
                        writing.setZone(start + (leftward ? drag.translation.width : -drag.translation.width) / max(row.width, 1))
                    }
                    .onEnded { _ in zoneHeld = nil }
            )
            .accessibilityElement()
            .accessibilityLabel(WindowWords.zone)
            .accessibilityValue(Text(Double(zone), format: .percent.precision(.fractionLength(0))))
            .accessibilityAdjustableAction { writing.setZone(zone + ($0 == .increment ? 0.02 : -0.02)) }
            .accessibilityIdentifier("window.zone")
            .position(x: leftward ? row.width * zone : row.width * (1 - zone), y: row.height / 2)
    }

    // MARK: The strip

    private struct Strip: UIViewRepresentable {
        let strip: WritingWindowStrip
        let rulerOn: Bool

        func makeUIView(context: Context) -> WritingWindowStrip { strip }

        func updateUIView(_ strip: WritingWindowStrip, context: Context) {
            if strip.canvas.isRulerActive != rulerOn { strip.canvas.isRulerActive = rulerOn }
        }
    }
}

/// The words of the writing window.
enum WindowWords {
    static let title = "חלון כתיבה"
    static let strip = "כאן כותבים בגדול, והכתב נכנס קטן לדף"
    static let target = "המקום של חלון הכתיבה בדף"
    static let targetHint = "החלקה למעלה או למטה מזיזה אותו לאורך השורה"
    static let larger = "הצגת חלק גדול יותר מהדף"
    static let smaller = "הצגת חלק קטן יותר מהדף"
    static let back = "חזרה לאורך השורה"
    static let on = "המשך השורה"
    static let newLine = "שורה חדשה"
    static let rightward = "כתיבה משמאל לימין"
    static let close = "סגירת חלון הכתיבה"
    static let height = "גובה חלון הכתיבה"
    static let zone = "רוחב האזור שמעביר הלאה"
}
