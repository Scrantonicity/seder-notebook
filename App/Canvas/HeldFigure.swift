import PencilKit
import UIKit

/// The pencil rests at the end of a stroke, and the stroke becomes the line or the figure it
/// clearly draws while the pencil is still down. From there the pencil sizes and turns it, and
/// it goes on the page when the pencil lifts.
///
/// PencilKit does not say what a stroke looks like before it is over, so the stroke is read from
/// the touch that draws it (`RestWatcher.steps`). Once it became a figure PencilKit is told to
/// let go of it, and the page has the stroke as it was drawn one step back (`PKCanvasView.add`).
/// A stroke that is not clearly a figure is left to PencilKit, which never knew.
final class HeldFigure {
    /// Where the touch was, on the page, and how the pencil was held.
    struct Step: Equatable {
        var place: CGPoint
        var time: TimeInterval
        var force: CGFloat = 1
        var azimuth: CGFloat = 0
        var altitude: CGFloat = .pi / 2
        /// What the pen's line is made of.
        var mark: PenPressure.Mark { (place, time, force) }
    }

    private let canvas: PKCanvasView
    /// The pen in hand. The canvas' own may be a wider one (`Nib`).
    lazy var pen: () -> Nib? = { [weak canvas] in (canvas?.tool as? PKInkingTool).map { Nib($0) } }
    private let feeler: Feeler
    private let preview = CAShapeLayer()
    private var watching: Task<Void, Never>?
    private var figure: (shape: RecognizedShape, from: CGPoint, now: RecognizedShape, drawn: PKStroke, pages: [CGRect])?
    /// The stroke in hand became a figure.
    var onTake: () -> Void = {}
    /// The pencil lifted from a figure: the stroke as it was drawn, the figure as a stroke, and
    /// what it is. Whoever is told lets PencilKit draw again.
    var onMade: (PKStroke, PKStroke, RecognizedShape) -> Void = { _, _, _ in }

    /// Where a figure lies better than the hand put it: a line along the ruler.
    var settled: (RecognizedShape) -> RecognizedShape = { $0 }

    init(canvas: PKCanvasView, over view: UIView, feeler: Feeler) {
        (self.canvas, self.feeler) = (canvas, feeler)
        preview.fillColor = nil
        preview.lineJoin = .round
        preview.isHidden = true
        preview.actions = ["path": NSNull(), "hidden": NSNull(), "lineWidth": NSNull(), "strokeColor": NSNull()]
        view.layer.addSublayer(preview)
    }

    /// The stroke in hand became a figure, and the pencil has not lifted from it.
    var isOn: Bool { figure != nil }

    /// Waits for the pencil to have rested for `hold`. Nothing is read before that.
    func watch(hold: TimeInterval, rested: @escaping () -> TimeInterval, steps: @escaping () -> [Step], pages: [CGRect]) {
        watching?.cancel()
        watching = Task { [weak self] in
            var left = hold
            while (try? await Task.sleep(for: .seconds(max(0.03, left)))) != nil {
                left = hold - rested()
                guard left <= 0 else { continue }
                guard let self, !self.make(steps(), pages: pages) else { return }
                left = hold // it is not a figure yet: the pencil may go on, and rest again
            }
        }
    }

    /// The pencil lifted from a stroke, or the stroke is over.
    func stopWatching() {
        watching?.cancel()
        watching = nil
    }

    /// Makes the stroke of `steps` the figure it clearly draws. False when it draws none.
    @discardableResult
    func make(_ steps: [Step], pages: [CGRect]) -> Bool {
        guard figure == nil, canvas.tool is PKInkingTool, let tool = pen(), let last = steps.last?.place,
              let drawn = Self.stroke(steps, tool: tool), StrokeProcessor.snapped(drawn, zoom: canvas.zoomScale, pages: pages) != nil,
              let clear = ShapeRecognizer.recognize(drawn, zoom: canvas.zoomScale) else { return false }
        let shape = settle(clear, pages)
        stopWatching()
        figure = (shape, last, shape, drawn, pages)
        onTake()
        // PencilKit lets go of the stroke, and takes no other until the pencil has lifted.
        canvas.drawingGestureRecognizer.isEnabled = false
        show()
        feeler.made(at: onScreen(last))
        return true
    }

    /// The pencil went on to `place`, on the page.
    func go(to place: CGPoint) {
        guard let figure else { return }
        // The hand is never quite still: a figure nobody moved stays as it was made.
        let still = hypot(place.x - figure.from.x, place.y - figure.from.y) * canvas.zoomScale <= 2 * Rest.slack
        let now = still ? figure.shape : settle(figure.shape.carried(from: figure.from, to: place), figure.pages)
        // It never leaves its page.
        guard now != figure.now, StrokeProcessor.onOnePage(ShapeRecognizer.outline(of: now), figure.pages) else { return }
        self.figure?.now = now
        show()
        feeler.snapped(still ? nil : now.eighth, at: onScreen(place))
    }

    /// It is settled only where that keeps it on its page.
    private func settle(_ shape: RecognizedShape, _ pages: [CGRect]) -> RecognizedShape {
        let other = settled(shape)
        return StrokeProcessor.onOnePage(ShapeRecognizer.outline(of: other), pages) ? other : shape
    }

    /// The pencil lifted, or its touch was taken away: either way the figure is on the page.
    func finish() {
        stopWatching()
        guard let figure else { return }
        self.figure = nil
        preview.isHidden = true
        onMade(figure.drawn, ShapeRecognizer.stroke(for: figure.now, like: figure.drawn), figure.now)
    }

    /// Draws the figure where it is now, also after the page moved under it.
    func show() {
        guard let figure, let tool = pen() else { return }
        let zoom = canvas.zoomScale, offset = canvas.contentOffset
        let path = CGMutablePath()
        path.addLines(between: ShapeRecognizer.outline(of: figure.now),
                      transform: CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: -offset.x, ty: -offset.y))
        let dark = canvas.overrideUserInterfaceStyle == .dark
        preview.path = path
        let points = figure.drawn.path, isLine = [.pen, .monoline].contains(tool.inkType) && !points.isEmpty
        preview.lineWidth = (isLine ? PenPressure.width(ofSize: points[points.count / 2].size.width) : tool.width) * zoom
        preview.lineCap = tool.inkType == .marker ? .butt : .round
        preview.strokeColor = (dark ? PKInkingTool.convertColor(tool.color, from: .light, to: .dark) : tool.color).cgColor
        preview.opacity = tool.inkType == .marker ? 0.5 : 1
        preview.isHidden = false
    }

    private func onScreen(_ place: CGPoint) -> CGPoint { CGPoint(x: place.x * canvas.zoomScale, y: place.y * canvas.zoomScale) }

    /// The stroke PencilKit would have made of the touch.
    /// ponytail: the pencil's and the marker's are as wide as the tool all along; if that differs
    /// from the ink around it on an iPad, take the size from a stroke of the same tool.
    static func stroke(_ steps: [Step], tool: PKInkingTool) -> PKStroke? { stroke(steps, tool: Nib(tool)) }

    static func stroke(_ steps: [Step], tool: Nib, begun: Date = Date()) -> PKStroke? {
        guard let first = steps.first else { return nil }
        var before: CGPoint?
        // Of these inks PencilKit draws a line as wide as `PenPressure.width(ofSize:)`, and none of 2 or less.
        let isLine = [.pen, .monoline].contains(tool.inkType), size = isLine ? PenPressure.size(ofWidth: 2 * tool.width) : tool.width
        let points = steps.compactMap { step -> PKStrokePoint? in
            // A resting pencil tells of the same place over and over.
            if let before, hypot(step.place.x - before.x, step.place.y - before.y) < 0.5 { return nil }
            before = step.place
            return PKStrokePoint(location: step.place, timeOffset: step.time - first.time, size: CGSize(width: size, height: size), opacity: 1,
                                 force: step.force, azimuth: step.azimuth, altitude: step.altitude)
        }
        let stroke = PKStroke(ink: tool.tool.ink, path: PKStrokePath(controlPoints: points, creationDate: begun))
        return tool.inkType == .pen ? PenPressure.shaped(stroke, pen: tool.width) ?? stroke : stroke
    }
}
