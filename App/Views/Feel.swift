import SwiftUI

// How the notebook's own screen opens, lifts and is felt. These values are the look's, and belong
// with the others in Tokens.swift.

extension Motion {
    /// A box opens out of the key that was pressed, and goes back into it a little faster. It can be
    /// turned on its way in both directions.
    static func opens(from key: UnitPoint) -> AnyTransition {
        let out = AnyTransition.modifier(active: Opening(key: key, isOpen: false), identity: Opening(key: key, isOpen: true))
        return .asymmetric(insertion: out.animation(box(0.15)), removal: out.animation(box(0.12)))
    }

    /// The tool in hand stands this much higher than the others, as a pen drawn from its case.
    static var drawn: CGFloat { isStill ? 0 : 6 }
    /// The key under the tip of the pencil, in the arc.
    static var underTip: CGFloat { isStill ? 1 : 1.08 }

    /// What is held follows the finger. Caught again while it springs back, it comes to the finger
    /// from where it is, and does not jump there.
    static let held = Animation.interactiveSpring(response: 0.05, dampingFraction: 1)

    /// How much is seen of the empty page that waits after the last, and how long it takes to become
    /// a page like the others once something is written on it.
    static let waitingPage = 0.55
    static let fills = 0.2

    private static func box(_ seconds: Double) -> Animation { isStill ? .easeOut(duration: 0.15) : .spring(duration: seconds, bounce: 0) }
}

/// A box on its way out of a key. The key's place counts from the left, whatever the language.
private struct Opening: ViewModifier {
    let key: UnitPoint
    let isOpen: Bool
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        content
            .environment(\.layoutDirection, direction)
            .scaleEffect(isOpen || Motion.isStill ? 1 : 0.96, anchor: key)
            .environment(\.layoutDirection, .leftToRight)
            .opacity(isOpen ? 1 : 0)
            .modifier(Leaving(isGone: !isOpen))
    }
}

/// From the moment a thing starts to leave it is not there any more: the pencil writes on the page
/// under it, a second tap finds the key that opened it, and VoiceOver goes on from there.
private struct Leaving: ViewModifier {
    let isGone: Bool

    func body(content: Content) -> some View { content.allowsHitTesting(!isGone).accessibilityHidden(isGone) }
}

extension AnyTransition {
    /// The same, for a thing that fades or slides away over the page.
    var lettingGo: AnyTransition { combined(with: .modifier(active: Leaving(isGone: true), identity: Leaving(isGone: false))) }
}

extension View {
    /// One tick for one change, in the frame the change is seen in, unless the student turned them
    /// off. It is felt in a pencil or a trackpad that has it: an iPad does not vibrate.
    func felt<Change: Equatable>(_ what: SensoryFeedback, _ change: Change, when: @escaping (Change, Change) -> Bool = { _, _ in true }) -> some View {
        sensoryFeedback(trigger: change) { old, new in Feel.isOn(.standard) && when(old, new) ? what : nil }
    }
}
