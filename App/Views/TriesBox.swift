import SwiftUI
import UIKit

/// The small box on the first page after the opening: one thing to try, and once it was done what
/// happened. It is not over the pen: it goes to the other end of the page when a pen or a finger
/// comes near, and all of it but its key lets a touch through.
struct TriesBox: View {
    let canvas: CanvasHandle
    let tools: ToolState
    /// Goes up with each thing that is put on the page, and a line that straightened is one.
    let things: Int
    /// How far from the page's top and bottom, past what lies there.
    let top, bottom: CGFloat
    @Binding var at: Int

    @State private var done = Launch.sample == "try-done"
    @State private var isUp = false
    @State private var place = CGRect.zero
    /// What stood when this try came: the words do not change under the student's eyes.
    @State private var hand = Tries.Hand()
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityVoiceOverEnabled) private var isHeard

    var body: some View {
        let words = Tries.words(at, done: done, hand)
        ViewThatFits(in: .horizontal) {
            if !textSize.isAccessibilitySize { content(words, isWide: true).frame(width: 704) }
            content(words, isWide: false)
        }
        .background(done ? CourseTones(colour: "blue", shade: nil).stage : .clear, in: RoundedRectangle(cornerRadius: Radius.surface, style: .continuous))
        .modifier(FloatBox())
        .allowsHitTesting(false)
        .overlay(alignment: .topTrailing) { if !done { skip } }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place = $0 }
        .background { PenWatch { came(near: $0, in: $1) } }
        .padding(.horizontal, ToolBarLayout.edge)
        .padding(.top, top)
        .padding(.bottom, bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isUp ? .top : .bottom)
        .onChange(of: at, initial: true) {
            hand = Tries.Hand(snaps: tools.snapsOnHold)
            say()
            look()
        }
        .onChange(of: canvas.canUndo) { look() }
        .onChange(of: canvas.canRedo) { look() }
        .onChange(of: things) { if at == 3, hand.holds, canvas.canUndo, !canvas.canRedo { did() } }
        .onChange(of: tools.tool) { if at == 3, !hand.holds { did() } }
        .task(id: done) {
            guard done, Launch.sample == nil else { return }
            // Time to read it, and with VoiceOver to hear it.
            try? await Task.sleep(for: .seconds(isHeard ? 5 : 1.4))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.calm) { (done, at) = (false, Tries.after(at)) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tries")
    }

    /// The first two are seen on the canvas, also when they were done while the last words stood.
    private func look() { if at == 1 && canvas.canUndo || at == 2 && canvas.canRedo { did() } }

    private func did() {
        guard !done else { return }
        withAnimation(Motion.calm) { done = true }
        say()
    }

    private func say() {
        guard at > 0 else { return }
        let words = Tries.words(at, done: done, hand)
        AccessibilityNotification.Announcement([words.title, words.line].filter { !$0.isEmpty }.joined(separator: ". ")).post()
    }

    private func came(near point: CGPoint, in height: CGFloat) {
        // Away from the half the pen is in, so that it does not come back while it still moves.
        let up = point.y > height / 2
        guard up != isUp, place.insetBy(dx: -Space.steps(12), dy: -Space.steps(12)).contains(point), !skipPlace.contains(point) else { return }
        withAnimation(Motion.move) { isUp = up }
    }

    /// The corner the key is in: a hand that comes for it finds it.
    private var skipPlace: CGRect { CGRect(x: place.minX, y: place.minY, width: Space.steps(28), height: Size.control + Space.s4) }

    // MARK: What is in it

    private func content(_ words: (title: String, line: String), isWide: Bool) -> some View {
        HStack(alignment: .center, spacing: isWide ? Space.s6 : Space.s4) {
            if !textSize.isAccessibilitySize { sign.frame(width: isWide ? 70 : 48, height: isWide ? 66 : 46).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("שלב \(at) מתוך \(Tries.count)").font(type(.medium, isWide ? 18 : 15, .subheadline)).foregroundStyle(quiet)
                Text(words.title).font(type(.bold, isWide ? 28 : 21, .title2)).foregroundStyle(Color.text)
                if !words.line.isEmpty { Text(words.line).font(type(.regular, isWide ? 23 : 17, .body)).foregroundStyle(quiet) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tries.words")
            Spacer(minLength: isWide ? Space.steps(28) : 0)
        }
        // Under the key, where there is no room beside it.
        .padding(.top, isWide ? 0 : Space.s6)
        .padding(isWide ? Space.s6 : Space.s4)
        .frame(minHeight: isWide ? 164 : 0)
        .overlay(alignment: .bottomTrailing) { dots.padding(isWide ? Space.s6 : Space.s4) }
    }

    private var quiet: Color { done ? Color(UIColor.pair(0x2A3B57, 0xDCE5F7)) : .text2 }

    private func type(_ weight: OpeningFit.Weight, _ size: CGFloat, _ style: Font.TextStyle) -> Font { .custom(weight.rawValue, size: size, relativeTo: style) }

    private var skip: some View {
        Button { withAnimation(Motion.calm) { at = 0 } } label: {
            Text("לדלג").font(type(.medium, 19, .body)).foregroundStyle(Color.link)
                .padding(.horizontal, Space.s6)
                .frame(minHeight: Size.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("לדלג על ההסברים")
        .accessibilityIdentifier("tries.skip")
        .padding(.top, Space.s2)
    }

    private var dots: some View {
        HStack(spacing: Space.s2) {
            ForEach(1...Tries.count, id: \.self) { step in
                Capsule().fill(step <= at ? (done ? Color.text : .accent) : Color(UIColor.pair(done ? 0x7F9FD6 : 0xD5DDEB, done ? 0x5F7DB0 : 0x4A566C)))
                    .frame(width: step == (done ? Tries.after(at) : at) ? 36 : 12, height: 12)
            }
        }
        .accessibilityHidden(true)
    }

    private var sign: some View {
        let accent = Color.accent, circleOfDone = Color.iconOn, tick = CourseTones(colour: "blue", shade: nil).stage
        return Canvas { [at, done, hand] context, size in
            let scale = min(size.width / 62, size.height / 58), blue = GraphicsContext.Shading.color(accent)
            context.translateBy(x: (size.width - 62 * scale) / 2, y: (size.height - 58 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
            func finger(_ x: CGFloat, _ y: CGFloat) {
                context.fill(circle(x, y, 15), with: .color(accent.opacity(0.2)))
                context.fill(circle(x, y, 8), with: blue)
            }
            func line(_ way: String, _ colour: Color, _ width: CGFloat) {
                context.stroke(Glyph.Part(way).path, with: .color(colour), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            if done {
                context.fill(circle(31, 29, 28), with: .color(circleOfDone))
                line("M18.500 30C22 32.500 25 35.500 27.500 40C31 30 37 22 45 16.500", tick, 4.500)
            } else if at == 1 {
                line("M4 40C14 8 24 10 22 30C20 50 34 46 38 30C41 18 50 20 58 34", accent, 5)
            } else if at == 2, hand.twoFingers {
                finger(17, 37)
                finger(45, 21)
            } else if at == 2 {
                line("M20 12L8 24L20 36M8 24L40 24C60 24 60 50 40 50L28 50", accent, 5)
            } else if hand.holds {
                line("M56 46L20 18", accent, 5)
                finger(18, 16)
            } else {
                for (x, colour) in [(12.0, accent), (31, accent.opacity(0.55)), (50, accent.opacity(0.25))] { context.fill(circle(x, 29, 8), with: .color(colour)) }
            }
        }
    }
}

/// Where a pen or a finger is over the window, and where a pen is held just above it. It only
/// watches, and takes nothing from the page.
private struct PenWatch: UIViewRepresentable {
    /// The place, and how high the window is.
    let near: (CGPoint, CGFloat) -> Void

    func makeUIView(context: Context) -> Watcher { Watcher() }
    func updateUIView(_ view: Watcher, context: Context) { view.near = near }

    final class Watcher: UIView {
        var near: (CGPoint, CGFloat) -> Void = { _, _ in }
        private lazy var touch = Touch(target: nil, action: nil)
        private lazy var hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered))

        override func willMove(toWindow new: UIWindow?) {
            super.willMove(toWindow: new)
            for watcher in [touch, hover] as [UIGestureRecognizer] {
                watcher.view?.removeGestureRecognizer(watcher)
                watcher.cancelsTouchesInView = false
                watcher.delaysTouchesEnded = false
                new?.addGestureRecognizer(watcher)
            }
            touch.at = { [weak self] in self?.tell($0) }
        }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

        @objc private func hovered(_ hover: UIHoverGestureRecognizer) {
            if hover.state == .began || hover.state == .changed { tell(hover.location(in: nil)) }
        }

        private func tell(_ point: CGPoint) { if let window { near(point, window.bounds.height) } }
    }

    /// Never recognises: it stands beside whatever takes the touch.
    final class Touch: UIGestureRecognizer {
        var at: (CGPoint) -> Void = { _ in }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { tell(touches) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { tell(touches) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

        private func tell(_ touches: Set<UITouch>) { if let touch = touches.first { at(touch.location(in: nil)) } }
    }
}
