import PencilKit
import SwiftUI
import UIKit

/// A probe, not to be merged: what PencilKit does with a stroke that is on its way to the drawing when the
/// drawing is set, the canvas leaves the window, or the app leaves the screen. A bare canvas and its log.
/// `-inkProbe <what>` asks for it, `-inkProbeTool marker` takes the highlighter.
struct InkProbe: UIViewRepresentable {
    static let what = UserDefaults.standard.string(forKey: "inkProbe")
    func makeUIView(context: Context) -> InkProbeView { InkProbeView(Self.what ?? "") }
    func updateUIView(_ view: InkProbeView, context: Context) {}
}

final class InkProbeView: UIView, PKCanvasViewDelegate {
    private final class Touches: UIGestureRecognizer {
        var tell: (String) -> Void = { _ in }
        private func tell(_ word: String, _ touches: Set<UITouch>) { tell("touch \(word) x\(touches.count)") }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { tell("began", touches) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { tell("ended", touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { tell("cancelled", touches) }
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }

    private let what: String
    private let canvas = PKCanvasView(), log = UILabel()
    private var lines: [String] = [], begun: Date?, done = false

    init(_ what: String) {
        self.what = what
        super.init(frame: .zero)
        backgroundColor = .white
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(UserDefaults.standard.string(forKey: "inkProbeTool") == "marker" ? .marker : .pen, color: .black, width: 6)
        canvas.contentSize = CGSize(width: 2000, height: 3000)
        canvas.maximumZoomScale = 3
        canvas.delegate = self
        canvas.isAccessibilityElement = true
        canvas.accessibilityIdentifier = "probe.canvas"
        canvas.accessibilityTraits.insert(.allowsDirectInteraction)
        log.accessibilityIdentifier = "probe.log"
        log.numberOfLines = 0
        log.font = .systemFont(ofSize: 9)
        log.text = "ready"
        let touches = Touches()
        (touches.cancelsTouchesInView, touches.delaysTouchesEnded) = (false, false)
        touches.tell = { [weak self] word in
            guard let self else { return }
            if begun == nil {
                begun = Date()
                watch()
            }
            say(word)
        }
        canvas.addGestureRecognizer(touches)
        canvas.drawingGestureRecognizer.addTarget(self, action: #selector(drawn))
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification, UIApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(told), name: name, object: nil)
        }
        addSubview(canvas)
        addSubview(log)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if canvas.superview === self { canvas.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height * 0.6) }
        log.frame = CGRect(x: 0, y: bounds.height * 0.6, width: bounds.width, height: bounds.height * 0.4)
    }

    private func say(_ word: String) {
        lines.append("\(Int(Date().timeIntervalSince(begun ?? Date()) * 1000)) ms: \(word)")
        log.text = lines.joined(separator: "\n")
    }

    private var ink: String {
        let strokes = canvas.drawing.strokes
        return "\(strokes.count) strokes " + strokes.map { "(\(Int($0.renderBounds.minX)) \(Int($0.renderBounds.minY)) \(Int($0.renderBounds.width))x\(Int($0.renderBounds.height)), \($0.path.count) points)" }.joined(separator: " ")
    }

    /// The first touch came: what is done while it is down, and what is there after a while.
    private func watch() {
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            if what.hasSuffix("Down") { act() }
            for wait in [1500, 2000, 4000] {
                try? await Task.sleep(for: .milliseconds(wait))
                say("there: \(ink), in a window: \(canvas.window != nil)")
            }
        }
    }

    private func act() {
        guard !done else { return }
        done = true
        say("now: \(what), \(ink)")
        switch what.replacingOccurrences(of: "Down", with: "").replacingOccurrences(of: "Lift", with: "") {
        case "set":
            let points = [CGPoint(x: 60, y: 60), CGPoint(x: 120, y: 60)].map { PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1) }
            canvas.drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .red), path: PKStrokePath(controlPoints: points, creationDate: Date()))])
        case "off": canvas.removeFromSuperview()
        case "disable": canvas.drawingGestureRecognizer.isEnabled = false
        case "suspend": UIApplication.shared.perform(NSSelectorFromString("suspend"))
        default: break
        }
        say("done: \(ink)")
    }

    @objc private func drawn(_ gesture: UIGestureRecognizer) { say("drawing gesture \(gesture.state.rawValue)") } // 1 began, 2 changed, 3 ended, 4 cancelled, 5 failed
    @objc private func told(_ note: Notification) { if begun != nil { say(note.name.rawValue) } }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { say("begins using the tool") }
    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        say("ends using the tool, \(ink)")
        if what.hasSuffix("Lift") { act() }
    }
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { say("drawing changed: \(ink)") }
    func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) { say("rendered") }
}
