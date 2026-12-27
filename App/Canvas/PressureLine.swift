#if canImport(UIKit)
import PencilKit
import UIKit

/// The pen in hand and the width the student gave it. PencilKit has no ballpoint finer than 0.88
/// and says so of any that is asked for; the app's own widths go below that (`PenPressure`).
struct Nib {
    var tool: PKInkingTool
    var width: CGFloat
    var line: LineStyle

    init(_ tool: PKInkingTool, width: CGFloat? = nil, line: LineStyle = .solid) { (self.tool, self.width, self.line) = (tool, width ?? tool.width, line) }

    /// What the app writes of a stroke with this pen: the stroke, or its dashes or dots, without the first `known`.
    func cut(_ stroke: PKStroke, known: Int = 0) -> [PKStroke] {
        StrokeProcessor.dashed(stroke, line: line, steady: PenPressure.size(ofWidth: PenPressure.middle(width)), known: known) ?? [stroke]
    }

    var inkType: PKInkingTool.InkType { tool.inkType }
    var color: UIColor { tool.color }
    /// Finer than PencilKit can write: each stroke has to get its width from the app, a finger's too.
    var isFine: Bool { inkType == .pen && width < PKInk.InkType.pen.validWidthRange.lowerBound }
}

/// The pen's line while the app writes it (`PenPressure`): what is seen from the first touch until the
/// canvas shows the stroke that was put in its drawing. Both are made of the same spots, so nothing
/// changes when the one takes the place of the other. It takes no touch.
final class PressureLine: UIView {
    /// The notebook's points; moved and zoomed as the canvas is.
    private let sheet = CALayer()
    /// Lines whose strokes are in the drawing, for the moment until the canvas shows it.
    private var lifted: [CALayer] = []
    private var live: Live?
    /// How many times the canvas has told that it shows its drawing.
    private var renders = 0

    /// Draws the line as it is known now, or only as far as the pencil has been.
    var redraw: (_ ahead: Bool) -> Void = { _ in }
    /// The frames while a pencil writes: a `UIUpdateLink`. Nil before iPadOS 18.
    private var frames: AnyObject?
    /// There is more to draw in this frame.
    private var waits = false
    /// When the line was last drawn further than the pencil has been.
    private var guessedAt: TimeInterval?

    private struct Live {
        let whole = CALayer()
        let colour: CGColor
        /// The end of the line, which is drawn anew with each step. What lies before the spot `sealed` is
        /// done: it stays as it is when the line goes on.
        var tail: CAShapeLayer
        var sealed = 0
        /// What that spot was. A pencil that corrects its force further back has the line drawn anew.
        /// Of a line in dashes or dots `sealed` counts them, and this is where the last of those ends.
        var seam: PenPressure.Spot?
    }

    /// How many spots the tail has at most, and how many are sealed at once.
    private static let longest = PenPressure.settled + seals, seals = 24

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        clipsToBounds = true
        sheet.anchorPoint = .zero
        layer.addSublayer(sheet)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    /// Nothing is shown, neither under the pencil nor lifted.
    var isEmpty: Bool { (sheet.sublayers ?? []).isEmpty }

    func follow(_ canvas: UIScrollView) {
        frame = canvas.frame
        guard canvas.zoomScale > 0 else { return }
        still {
            sheet.position = CGPoint(x: -canvas.contentOffset.x, y: -canvas.contentOffset.y)
            sheet.transform = CATransform3DMakeScale(canvas.zoomScale, canvas.zoomScale, 1)
        }
    }

    // MARK: Frames

    /// While a pencil writes, what it tells is asked for late in the frame and shown without waiting for another.
    func keepUp(_ on: Bool) {
        waits = false
        #if !targetEnvironment(macCatalyst)
        guard #available(iOS 18, *) else { return }
        if on, frames == nil {
            let link = UIUpdateLink(view: self)
            link.wantsLowLatencyEventDispatch = true
            link.wantsImmediatePresentation = true
            link.requiresContinuousUpdates = true
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.addAction { [weak self] _, _ in self?.takeBack() }
            frames = link
        }
        (frames as? UIUpdateLink)?.isEnabled = on
        #endif
    }

    /// There is more to know of the line. It is drawn once in a frame, however often it was told in it.
    func told() {
        guard keepsUp, window != nil else { return redraw(true) }
        waits = true
        setNeedsLayout()
    }

    private var keepsUp: Bool {
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 18, *) { return (frames as? UIUpdateLink)?.isEnabled == true }
        #endif
        return false
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard waits else { return }
        waits = false
        redraw(true)
    }

    /// A pencil that told nothing for three frames stands: it did not go where it was expected to.
    private func takeBack() {
        guard let at = guessedAt, CACurrentMediaTime() - at > 0.025 else { return }
        guessedAt = nil
        redraw(false)
    }

    /// The line under the pencil is that of `steps`, all of it, and is expected to go on through `ahead`.
    func go(_ steps: [HeldFigure.Step], ahead: [HeldFigure.Step] = [], with pen: Nib, smoothing: Smoothing, on canvas: PKCanvasView) {
        guessedAt = ahead.isEmpty ? nil : CACurrentMediaTime()
        let colour = canvas.overrideUserInterfaceStyle == .dark ? PKInkingTool.convertColor(pen.color, from: .light, to: .dark) : pen.color
        guard pen.line == .solid else {
            guard let whole = PenPressure.stroke(steps + ahead, pen: pen, zoom: canvas.zoomScale, smoothing: smoothing, begun: .distantPast) else { return }
            // A point of a stroke moves the line up to two points before it.
            let quiet = whole.path.count - ahead.count - PenPressure.settled - 3
            return go(whole, cutBy: pen, until: quiet > 0 ? whole.path[quiet].timeOffset : 0, zoom: canvas.zoomScale, colour: colour)
        }
        let spots = PenPressure.spots((steps + ahead).map(\.mark), pen: pen.width, zoom: canvas.zoomScale, smoothing: smoothing)
        go(spots, zoom: canvas.zoomScale, colour: colour)
    }

    /// The dashes or the dots of a line, as the strokes they will be. Those that end before the time `until`
    /// lie still.
    private func go(_ whole: PKStroke, cutBy pen: Nib, until: TimeInterval, zoom: CGFloat, colour: UIColor) {
        func spot(_ point: PKStrokePoint) -> PenPressure.Spot { .init(place: point.location, width: PenPressure.width(ofSize: point.size.width), mark: 0) }
        func outline(_ dashes: ArraySlice<PKStroke>) -> CGPath {
            let way = CGMutablePath()
            for dash in dashes { way.addPath(PenPressure.outline(dash.path.map(spot), zoom: zoom)) }
            return way
        }
        still {
            let known = live?.sealed ?? 0
            var dashes = pen.cut(whole, known: max(0, known - 1))[...]
            if known > 0, dashes.popFirst()?.path.last.map(spot) != live?.seam {
                drop()
                dashes = pen.cut(whole)[...]
            }
            var line = begun(colour)
            let done = dashes.prefix { ($0.path.last?.timeOffset ?? .infinity) < until }
            if done.count >= Self.seals {
                line.tail.path = outline(done)
                line.tail = shape(line.colour)
                line.whole.addSublayer(line.tail)
                (line.sealed, line.seam) = (line.sealed + done.count, done.last?.path.last.map(spot))
                dashes = dashes.dropFirst(done.count)
            }
            line.tail.path = outline(dashes)
            live = line
        }
    }

    /// The line under the pencil, or a new one where there is none.
    private func begun(_ colour: UIColor) -> Live {
        if let live { return live }
        let line = Live(colour: colour.cgColor, tail: shape(colour.cgColor))
        line.whole.addSublayer(line.tail)
        sheet.addSublayer(line.whole)
        return line
    }

    func go(_ spots: [PenPressure.Spot], zoom: CGFloat = 1, colour: UIColor) {
        guard !spots.isEmpty else { return }
        still {
            if let live, live.sealed > 0, !spots.indices.contains(live.sealed) || spots[live.sealed] != live.seam { drop() }
            var line = begun(colour)
            while spots.count - line.sealed > Self.longest {
                let next = line.sealed + Self.seals
                line.tail.path = PenPressure.outline(spots, line.sealed...next, zoom: zoom)
                line.tail = shape(line.colour)
                line.whole.addSublayer(line.tail)
                (line.sealed, line.seam) = (next, spots[next])
            }
            line.tail.path = PenPressure.outline(spots, line.sealed...(spots.count - 1), zoom: zoom)
            live = line
        }
    }

    /// The stroke under the pencil is something else now, or was taken away.
    func drop() {
        live?.whole.removeFromSuperlayer()
        live = nil
    }

    /// What lifted is not in the drawing any more, or lies elsewhere.
    func clear() {
        lifted.forEach { $0.removeFromSuperlayer() }
        lifted = []
    }

    /// The canvas told that it shows its drawing.
    func rendered() { renders += 1 }

    /// The pencil lifted and its stroke is in the drawing: the line goes once the canvas shows that.
    /// ponytail: a canvas may tell of the drawing before, so it also stays 150 ms, and one that never tells
    /// does not hold it for long. A layer of the canvas' own that tells which strokes it shows would do without.
    func lift() {
        guard let gone = live?.whole else { return }
        live = nil
        lifted.append(gone)
        let seen = renders
        Task { [weak self] in
            for _ in 1...7 {
                try? await Task.sleep(for: .milliseconds(150))
                if self?.renders != seen { break }
            }
            gone.removeFromSuperlayer()
            self?.lifted.removeAll { $0 === gone }
        }
    }

    private func shape(_ colour: CGColor) -> CAShapeLayer {
        let shape = CAShapeLayer()
        shape.fillColor = colour
        shape.contentsScale = max(1, traitCollection.displayScale) * max(1, sheet.transform.m11)
        return shape
    }

    /// Moves layers at once, with none of their animations.
    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

extension PenPressure {
    /// The finished stroke of `steps`, to put in a drawing: it draws what `PressureLine` shows of them.
    static func stroke(_ steps: [HeldFigure.Step], pen: Nib, zoom: CGFloat, smoothing: Smoothing, begun: Date) -> PKStroke? {
        guard let first = steps.first else { return nil }
        var points = spots(steps.map(\.mark), pen: pen.width, zoom: zoom, smoothing: smoothing).map { spot in
            let step = steps[spot.mark], size = size(ofWidth: spot.width)
            return PKStrokePoint(location: spot.place, timeOffset: step.time - first.time, size: CGSize(width: size, height: size), opacity: 1, force: step.force,
                                 azimuth: step.azimuth, altitude: step.altitude)
        }
        if points.count == 1 { points += points } // a touch that never moved is a dot
        return PKStroke(ink: pen.tool.ink, path: PKStrokePath(controlPoints: points, creationDate: begun))
    }
}
#endif
