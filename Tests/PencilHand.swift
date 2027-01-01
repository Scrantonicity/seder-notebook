#if canImport(UIKit)
import PencilKit
import UIKit
@testable import SederNotebook

/// The pencil, as it tells of itself.
@MainActor
final class Pencil: UITouch {
    var at = CGPoint.zero, press: CGFloat = 0.5, seconds: TimeInterval = 0, stage = UITouch.Phase.began
    var isFinger = false, isGuess = false
    override var type: UITouch.TouchType { isFinger ? .direct : .pencil }
    override var phase: UITouch.Phase { stage }
    override var force: CGFloat { press }
    override var timestamp: TimeInterval { seconds }
    override var altitudeAngle: CGFloat { 1 }
    override var estimatedPropertiesExpectingUpdates: UITouch.Properties { isGuess ? .force : [] }
    var index = 7
    override var estimationUpdateIndex: NSNumber? { index as NSNumber }
    override func azimuthAngle(in view: UIView?) -> CGFloat { 0 }
    override func location(in view: UIView?) -> CGPoint { at }
    override func preciseLocation(in view: UIView?) -> CGPoint {
        let zoom = (view as? UIScrollView)?.zoomScale ?? 1
        return CGPoint(x: at.x * zoom, y: at.y * zoom)
    }
}

/// One frame of the pencil: every place it told since the last one, and where the system takes it to go next.
@MainActor
final class Frame: UIEvent {
    var told: [Pencil] = [], guess: [Pencil] = []
    override func coalescedTouches(for touch: UITouch) -> [UITouch]? { told }
    override func predictedTouches(for touch: UITouch) -> [UITouch]? { guess }
}

/// PencilKit's own steps, on a canvas it cannot be asked to draw on here: each is of a view inside
/// the canvas, and does nothing once the app has set another drawing than the one it was made on.
@MainActor
final class Landing: UIView, PKCanvasViewDelegate {
    final class Command: NSObject {
        let (ink, sets): (PKDrawing, Int)
        init(_ ink: PKDrawing, _ sets: Int) { (self.ink, self.sets) = (ink, sets) }
    }

    private unowned let canvas: PKCanvasView
    /// The view around the canvas, which holds the canvas and so this one.
    private weak var owner: (any PKCanvasViewDelegate)?
    private(set) var sets = 0
    private var mine = false

    init(_ canvas: PKCanvasView) {
        (self.canvas, owner) = (canvas, canvas.delegate)
        super.init(frame: .zero)
        canvas.addSubview(self)
        canvas.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    /// `under`: it lies under the last stroke of the drawing. `between`: what the app does after PencilKit made its step
    /// and before it tells of the ink.
    func land(_ stroke: PKStroke, under: Bool = false, between: () -> Void = {}) {
        let steps = canvas.undoManager
        steps?.asOneStep { steps?.registerUndo(withTarget: self, selector: #selector(goBack), object: Command(canvas.drawing, sets)) }
        between()
        var strokes = canvas.drawing.strokes
        strokes.insert(stroke, at: max(0, strokes.count - (under ? 1 : 0)))
        set(PKDrawing(strokes: strokes))
    }

    @objc private func goBack(to command: Command) {
        guard command.sets == sets else { return }
        canvas.undoManager?.registerUndo(withTarget: self, selector: #selector(goBack), object: Command(canvas.drawing, sets))
        set(command.ink)
    }

    private func set(_ ink: PKDrawing) {
        mine = true
        canvas.drawing = ink
        mine = false
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { owner?.canvasViewDidBeginUsingTool?(canvasView) }
    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) { owner?.canvasViewDidEndUsingTool?(canvasView) }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { owner?.scrollViewDidZoom?(scrollView) }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { owner?.scrollViewDidScroll?(scrollView) }
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        if !mine { sets += 1 }
        owner?.canvasViewDrawingDidChange?(canvasView)
    }
}

/// A view inside another one that tells as the two leave the window, before the outer one is told that it left: that is
/// when the system takes the touch away from a canvas that goes.
final class Going: UIView {
    var onGo: (() -> Void)?
    override func willMove(toWindow window: UIWindow?) {
        super.willMove(toWindow: window)
        guard window == nil, let go = onGo else { return }
        onGo = nil
        go()
    }
}

/// The hand on one canvas: its touches, and what PencilKit makes of them.
@MainActor
final class Writer {
    let canvas: PKCanvasView
    private let watcher: RestWatcher, landing: Landing
    private(set) var touch = Pencil()
    private var steps: [(place: CGPoint, force: CGFloat)] = []
    private var begun = Date()
    /// When each touch came down, and how many times the app had set the drawing by then.
    private var downs: [(begun: Date, sets: Int)] = []
    /// PencilKit has the stroke: its own drawing was on when the touch came down.
    private(set) var isPencilKits = true

    /// The pencil comes down for the next stroke before PencilKit has told that this one ended.
    func upAndDownAgain(at: CGPoint, force: CGFloat) {
        touch.stage = .ended
        watcher.touchesEnded([touch], with: UIEvent())
        touchDown(at, force: force)
        move(to: CGPoint(x: at.x, y: at.y + 4), force: force + 0.1)
    }

    init(_ canvas: PKCanvasView) {
        self.canvas = canvas
        watcher = canvas.gestureRecognizers!.compactMap { $0 as? RestWatcher }.first!
        landing = Landing(canvas)
    }

    /// `early`: PencilKit tells of the stroke before the touch is seen.
    func down(_ at: CGPoint, force: CGFloat, finger: Bool = false, early: Bool = false, at time: TimeInterval? = nil) {
        isPencilKits = canvas.drawingGestureRecognizer.isEnabled
        if early, isPencilKits { canvas.delegate?.canvasViewDidBeginUsingTool?(canvas) }
        touchDown(at, force: force, finger: finger, time: time)
        if !early, isPencilKits { canvas.delegate?.canvasViewDidBeginUsingTool?(canvas) }
        begun = Date()
        downs.append((begun, landing.sets))
    }

    private func touchDown(_ at: CGPoint, force: CGFloat, finger: Bool = false, time: TimeInterval? = nil) {
        touch = Pencil()
        (touch.at, touch.press, touch.isFinger, touch.seconds) = (at, force, finger, time ?? ProcessInfo.processInfo.systemUptime)
        steps = [(at, force)]
        watcher.touchesBegan([touch], with: UIEvent())
        isPencilKits = canvas.drawingGestureRecognizer.isEnabled
    }

    func move(to at: CGPoint, force: CGFloat) {
        (touch.at, touch.press, touch.stage) = (at, force, .moved)
        touch.seconds += 0.01
        steps.append((at, force))
        watcher.touchesMoved([touch], with: UIEvent())
    }

    /// What the pencil told in one frame, each place with its own time, and what is expected of it.
    func go(_ told: [Pencil], guess: [Pencil] = []) {
        guard let last = told.last else { return }
        (touch.at, touch.press, touch.seconds, touch.stage) = (last.at, last.press, last.seconds, .moved)
        steps += told.map { ($0.at, $0.press) }
        let frame = Frame()
        (frame.told, frame.guess) = (told, guess)
        watcher.touchesMoved([touch], with: frame)
    }

    /// The force of some of what was told is known now.
    func tells(_ told: [Pencil]) {
        if !told.isEmpty { watcher.touchesEstimatedPropertiesUpdated(Set<UITouch>(told)) }
    }

    /// The pencil is found to be gone, elsewhere than where it was seen last.
    func up(at: CGPoint, after time: TimeInterval) {
        touch.at = at
        touch.seconds += time
        up()
    }

    /// Another finger comes down beside the one that writes.
    func join() {
        let other = Pencil()
        (other.at, other.isFinger, other.seconds) = (CGPoint(x: 500, y: 200), true, ProcessInfo.processInfo.systemUptime)
        watcher.touchesBegan([other], with: UIEvent())
    }

    func tells(force: CGFloat) {
        touch.press = force
        watcher.touchesEstimatedPropertiesUpdated([touch])
    }

    /// `told`: PencilKit tells that its stroke ended.
    func up(told: Bool = true) {
        touch.stage = .ended
        watcher.touchesEnded([touch], with: UIEvent())
        guard told, isPencilKits else { return }
        watcher.drew() // its gesture ends first
        canvas.delegate?.canvasViewDidEndUsingTool?(canvas)
    }

    func cancel() {
        touch.stage = .cancelled
        watcher.touchesCancelled([touch], with: UIEvent())
        if isPencilKits { canvas.delegate?.canvasViewDidEndUsingTool?(canvas) }
    }

    /// The stroke PencilKit makes of it, with the pen the canvas has.
    var stroke: PKStroke {
        let tool = canvas.tool as! PKInkingTool
        let points = steps.enumerated().map { i, step in
            PKStrokePoint(location: step.place, timeOffset: Double(i) * 0.01, size: CGSize(width: 2 + tool.width / 3, height: 2 + tool.width / 3), opacity: 1, force: step.force, azimuth: 0, altitude: 1)
        }
        return PKStroke(ink: tool.ink, path: PKStrokePath(controlPoints: points, creationDate: begun))
    }

    /// It comes to the drawing; nothing does when PencilKit had no part in it, nor when the app has set the drawing since
    /// the touch came down: PencilKit drops the stroke by that. `anyway`: as if it did not. Then it lies over or `under` what
    /// the app put there meanwhile: both were seen, and which of them it is differs from one time to the next.
    func land(_ made: PKStroke? = nil, anyway: Bool = false, under: Bool = false, between: () -> Void = {}) {
        guard isPencilKits else { return }
        let stroke = made ?? stroke, date = stroke.path.creationDate
        let sets = downs.last { abs($0.begun.timeIntervalSince(date)) < 0.001 }?.sets ?? landing.sets
        if anyway || sets == landing.sets { landing.land(stroke, under: under, between: between) }
    }

    /// A line down the page, 30 steps long.
    func write(at x: CGFloat, as press: Press = .rising, finger: Bool = false, then lift: (Writer) -> Void = { $0.up() }) {
        down(CGPoint(x: x, y: 200), force: press.at(0), finger: finger)
        for i in 1...30 { move(to: CGPoint(x: x + CGFloat(i % 3), y: 200 + CGFloat(i) * 4), force: press.at(CGFloat(i) / 30)) }
        lift(self)
    }

    /// How hard the hand presses along the line, light to firm or the same all along.
    enum Press {
        case rising, level
        func at(_ part: CGFloat) -> CGFloat { self == .rising ? 0.4 + 1.6 * part : 1 }
    }
}

/// The picture of a view or of ink, and how much of each row of it is not see-through, in points.
@MainActor
struct Picture {
    let pixels: [UInt8], wide: Int, scale: CGFloat
    init(_ size: CGSize, scale: CGFloat = 4, _ draw: (CGContext) -> Void) {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (scale, false)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }.cgImage!
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        (self.pixels, wide, self.scale) = (pixels, image.width, scale)
    }
    /// The ink of the row at `y`: where its middle lies, how wide it is, and how light.
    func row(_ y: CGFloat) -> (middle: CGFloat, width: CGFloat, light: CGFloat) {
        let row = Int(y * scale) * wide * 4
        var (sum, places, light) = (CGFloat(0), CGFloat(0), CGFloat(0))
        for x in 0..<wide {
            let there = CGFloat(pixels[row + x * 4 + 3]) / 255
            sum += there
            places += there * (CGFloat(x) + 0.5)
            light += CGFloat(pixels[row + x * 4]) / 255
        }
        return sum > 0 ? (places / sum / scale, sum / scale, light / sum) : (0, 0, 0)
    }
}

extension NotebookCanvasView {
    /// A pencil that comes down on the paper writes: PencilKit's stroke, or the app's.
    var pencilWrites: Bool {
        paper.drawingGestureRecognizer.isEnabled || things.appWrites() && things.pencilUse(at: CGPoint(x: -1e5, y: -1e5)) == .ink
    }
}

#endif
