import SwiftUI

// How the notebook's own screen opens, lifts and is felt. These values are the look's, and belong
// with the others in Tokens.swift.

extension Motion {
    /// A box opens out of the key that was pressed, and goes back into it a little faster. It can be
    /// turned on its way in both directions. `seed`: how small it starts.
    static func opens(from key: UnitPoint, seed: CGFloat = 0.96) -> AnyTransition {
        let out = AnyTransition.modifier(active: Opening(key: key, seed: seed, isOpen: false), identity: Opening(key: key, seed: seed, isOpen: true))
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
    let seed: CGFloat
    let isOpen: Bool
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        content
            .environment(\.layoutDirection, direction)
            .scaleEffect(isOpen || Motion.isStill ? 1 : seed, anchor: key)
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
    /// off. It is felt in a pencil that has it: an iPad does not vibrate. It is given where the
    /// pencil touches; `at` is for a pencil that is held over the screen, on this view.
    func felt<Change: Equatable>(_ what: SensoryFeedback, _ change: Change, at: CGPoint? = nil,
                                 when: @escaping (Change, Change) -> Bool = { _, _ in true }) -> some View {
        modifier(Felt(what: what, change: change, at: at, when: when))
    }
}

/// SwiftUI's own feedback goes to the device that shows the change, and an iPad has nothing to
/// vibrate with. Only a generator of the view the pencil touches, told of the pencil's own place, reaches it.
private struct Felt<Change: Equatable>: ViewModifier {
    let what: SensoryFeedback
    let change: Change
    let at: CGPoint?
    let when: (Change, Change) -> Bool
    @State private var view = FeltView()

    func body(content: Content) -> some View {
        if #available(iOS 17.5, *) {
            content
                .background(FeltPlace(view: view).accessibilityHidden(true))
                .onChange(of: change) { old, new in
                    if Feel.isOn(.standard), when(old, new) { view.tick(done: what == .success, at: at) }
                }
        } else {
            content.sensoryFeedback(trigger: change) { old, new in Feel.isOn(.standard) && when(old, new) ? what : nil }
        }
    }
}

/// Nothing to see and nothing to touch: it tells where on the screen a change is felt.
private struct FeltPlace: UIViewRepresentable {
    let view: FeltView

    func makeUIView(context: Context) -> FeltView { view }
    func updateUIView(_ view: FeltView, context: Context) {}
}

private final class FeltView: UIView {
    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window { Touched.in(window).places.add(self) }
    }

    func tick(done: Bool, at place: CGPoint?) {
        guard let window else { return }
        let under = Touched.in(window)
        if let place, !under.isDown {
            // A pencil over the screen touches nothing: the view it would come down on.
            guard let holder = sequence(first: self as UIView, next: \.superview).first(where: \.isUserInteractionEnabled) else { return }
            under.tick(done: done, in: holder, at: convert(place, to: holder))
        } else {
            under.tick(done: done, else: self)
        }
    }
}

/// What the pencil, or a finger, touches in a window, and the tick that is given there. It watches,
/// and takes no touch from anyone.
final class Touched: UIGestureRecognizer {
    /// Where a tick may be asked for: a touch that comes down on one of them finds its tick ready.
    fileprivate let places = NSHashTable<UIView>.weakObjects()
    /// Gives one tick (`done`: something was completed), in a view and at a place on it.
    var give: ((_ done: Bool, _ view: UIView, _ place: CGPoint) -> Void)?
    private weak var last: UITouch?
    private weak var touched: UIView?
    /// On `touched`: where the touch was when it was last seen.
    private var place = CGPoint.zero
    private var generator: UIFeedbackGenerator?
    private weak var generatorView: UIView?

    static func `in`(_ window: UIWindow) -> Touched {
        if let here = window.gestureRecognizers?.lazy.compactMap({ $0 as? Touched }).first { return here }
        let new = Touched(target: nil, action: nil)
        (new.cancelsTouchesInView, new.delaysTouchesBegan, new.delaysTouchesEnded) = (false, false, false)
        window.addGestureRecognizer(new)
        return new
    }

    var isDown: Bool { last.map { $0.phase != .ended && $0.phase != .cancelled } ?? false }

    /// Where the touch is, or was when it lifted; before there was any, the middle of `other`.
    fileprivate func tick(done: Bool, else other: UIView) {
        if let touched, touched.window != nil { return tick(done: done, in: touched, at: isDown ? last?.location(in: touched) ?? place : place) }
        guard let holder = sequence(first: other, next: \.superview).first(where: \.isUserInteractionEnabled) else { return }
        tick(done: done, in: holder, at: other.convert(CGPoint(x: other.bounds.midX, y: other.bounds.midY), to: holder))
    }

    fileprivate func tick(done: Bool, in view: UIView, at place: CGPoint) {
        if let give { return give(done, view, place) }
        guard #available(iOS 17.5, *), let pencil = ready(view) as? UICanvasFeedbackGenerator else { return }
        if done { pencil.pathCompleted(at: place) } else { pencil.alignmentOccurred(at: place) }
        pencil.prepare() // the next stop of a slider comes at once
    }

    /// The generator of `view`: one at a time, made anew when another view is touched.
    @available(iOS 17.5, *) @discardableResult private func ready(_ view: UIView) -> UIFeedbackGenerator? {
        if generator == nil || generatorView !== view {
            if let old = generator as? UIInteraction { generatorView?.removeInteraction(old) }
            (generator, generatorView) = (UICanvasFeedbackGenerator(view: view), view)
        }
        return generator
    }

    // MARK: The touch

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // The hand that rests beside the pencil does not take its place.
        guard let touch = touches.first(where: { $0.type == .pencil }) ?? touches.first, !(isDown && last?.type == .pencil), let view = touch.view else { return }
        (last, touched, place) = (touch, view, touch.location(in: view))
        guard #available(iOS 17.5, *), give == nil, Feel.isOn(.standard) else { return }
        // On the page the ink's own ticks are given by the canvas.
        if places.allObjects.contains(where: { $0.window != nil && $0.bounds.contains(touch.location(in: $0)) }) { ready(view)?.prepare() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches, event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches, event) }

    private func lifted(_ touches: Set<UITouch>, _ event: UIEvent) {
        if let last, let touched, touches.contains(last) { place = last.location(in: touched) }
        // Another hand may still rest on the screen.
        if event.allTouches?.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) != false { state = .failed }
    }
}
