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

    // What PencilKit itself gives a line of each ink, measured from its own lines on an iPad. Every line that
    // the app makes takes it from here, and so does the sample beside the slider of widths.

    /// How large the points are. A fountain pen's are 2 + its width down the page and smaller across it: these are
    /// between the two, and never as small as 2, of which nothing is seen.
    var pointSize: CGFloat {
        switch inkType {
        case .pen, .monoline: PenPressure.size(ofWidth: 2 * width)
        case .fountainPen: 2 + 0.8 * width
        case .marker: width * 2 / 3
        case .pencil: (12 + 3.5 * width) / 17
        default: width
        }
    }
    var pointOpacity: CGFloat { inkType == .pencil ? 0.433 : 1 }

    /// How thick the line is on the page: the ballpoint's under a middle hand. The fountain pen and the
    /// calligraphy pen are thinner across the page than this and thicker down it.
    var drawn: CGFloat {
        switch inkType {
        case .pen: PenPressure.middle(width)
        case .monoline: 2 * width
        case .marker: 0.85 * width
        case .pencil: min(0.46 * pow(pointSize, 2.5), 0.35 + 0.36 * width) // a wide one grows evenly
        default: width
        }
    }

    /// Finer than PencilKit can write: each stroke has to get its width from the app, a finger's too.
    var isFine: Bool { inkType == .pen && width < PKInk.InkType.pen.validWidthRange.lowerBound }

    // MARK: The pen that wrote a line

    /// Up to this size nothing is seen of a point.
    private var unseen: CGFloat { [.pen, .monoline, .fountainPen].contains(inkType) ? 2 : 0 }

    /// The points of `line`, what is seen of the size of each, all together: as they are, and as this pen
    /// has them under the hand that wrote it.
    private func sums(_ line: [PKStroke]) -> (now: CGFloat, own: CGFloat) {
        let now = line.reduce(0) { sum, piece in sum + InkPick.scale(of: piece.transform) * piece.path.reduce(0) { $0 + max(0, $1.size.width - unseen) } }
        let points = line.flatMap { Array($0.path) }
        guard inkType == .pen else { return (now, CGFloat(points.count) * (pointSize - unseen)) }
        let widths = PenPressure.widths(points.map { ($0.location, $0.timeOffset, $0.force) }, pen: width) ?? points.map { _ in PenPressure.middle(width) }
        return (now, widths.reduce(0) { $0 + PenPressure.size(ofWidth: $1) - unseen })
    }

    private static func like(_ stroke: PKStroke, width: CGFloat) -> Nib { Nib(PKInkingTool(stroke.ink.inkType, color: stroke.ink.color, width: width), width: width) }

    /// Which of its tool's widths wrote a line, given by all its pieces: the one whose points are nearest to
    /// what it has. The size of a point is not the pen's width, and in no two inks is it the same part of it.
    static func width(of line: [PKStroke]) -> CGFloat {
        guard let first = line.first else { return 0 }
        let nearest = ToolKind(inkType: first.ink.inkType.rawValue).allWidths.map { width in
            let sums = like(first, width: width).sums(line)
            return (width, off: abs(sums.now - sums.own))
        }.min { $0.off < $1.off }
        return nearest?.0 ?? 0
    }

    /// The line as a pen of this width writes it: where the hand pressed more or less it stays so.
    static func wide(_ line: [PKStroke], _ width: CGFloat) -> [PKStroke] {
        guard let first = line.first else { return line }
        let nib = like(first, width: width), sums = nib.sums(line)
        guard sums.now > 0, sums.own > 0 else { return line }
        return line.map { InkRestyle.wide($0, by: sums.own / sums.now, over: nib.unseen) }
    }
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

    /// The line under the pencil is that of `steps`, all of it.
    func go(_ steps: [HeldFigure.Step], with pen: Nib, smoothing: Smoothing, on canvas: PKCanvasView) {
        let colour = canvas.overrideUserInterfaceStyle == .dark ? PKInkingTool.convertColor(pen.color, from: .light, to: .dark) : pen.color
        guard pen.line == .solid else {
            guard let whole = PenPressure.stroke(steps, pen: pen, zoom: canvas.zoomScale, smoothing: smoothing, begun: .distantPast) else { return }
            // A point of a stroke moves the line up to two points before it.
            let quiet = whole.path.count - PenPressure.settled - 3
            return go(whole, cutBy: pen, until: quiet > 0 ? whole.path[quiet].timeOffset : 0, zoom: canvas.zoomScale, colour: colour)
        }
        let spots = PenPressure.spots(steps.map { $0.mark }, pen: pen.width, zoom: canvas.zoomScale, smoothing: smoothing)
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
        still { live?.whole.removeFromSuperlayer() }
        live = nil
    }

    /// What lifted is not in the drawing any more, or lies elsewhere.
    func clear() {
        still { lifted.forEach { $0.removeFromSuperlayer() } }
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
            self?.still { gone.removeFromSuperlayer() } // a layer that is taken out fades by itself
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
        var points = spots(steps.map { $0.mark }, pen: pen.width, zoom: zoom, smoothing: smoothing).map { spot in
            let step = steps[spot.mark], size = size(ofWidth: spot.width)
            return PKStrokePoint(location: spot.place, timeOffset: step.time - first.time, size: CGSize(width: size, height: size), opacity: 1, force: step.force,
                                 azimuth: step.azimuth, altitude: step.altitude)
        }
        if points.count == 1 { points += points } // a touch that never moved is a dot
        return PKStroke(ink: pen.tool.ink, path: PKStrokePath(controlPoints: points, creationDate: begun))
    }
}
#endif
