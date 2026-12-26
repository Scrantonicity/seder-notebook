#if canImport(UIKit)
import PencilKit
import UIKit

/// The pen of a stroke whose line answers the hand's force, and whether PencilKit draws it with
/// the finer one (`PenPressure.thin`).
struct PenPress {
    var pen: Nib
    var thin: Bool
}

/// The pen in hand and the width the student gave it. PencilKit has no ballpoint finer than 0.88
/// and says so of any that is asked for; the app's own widths go below that (`PenPressure`).
struct Nib {
    var tool: PKInkingTool
    var width: CGFloat

    init(_ tool: PKInkingTool, width: CGFloat? = nil) { (self.tool, self.width) = (tool, width ?? tool.width) }

    var inkType: PKInkingTool.InkType { tool.inkType }
    var color: UIColor { tool.color }
    /// Finer than PencilKit can write: each stroke has to get its width from the app, a finger's too.
    var isFine: Bool { inkType == .pen && width < PKInk.InkType.pen.validWidthRange.lowerBound }
}

/// The pen's line while it is written, as wide as the hand presses (`PenPressure`).
///
/// PencilKit goes on writing the same stroke under it, in the same colour and a little finer, so
/// nothing here is ever the only place where ink is: taking this view away shows the stroke as
/// PencilKit has it. Once a stroke that lifted has its own widths in the drawing, its line goes.
/// It takes no touch.
final class PressureLine: UIView {
    /// The notebook's points; moved and zoomed as the canvas is.
    private let sheet = CALayer()
    /// Lines whose strokes lifted, and wait to get their widths in the drawing.
    private var lifted: [CALayer] = []
    /// Those whose strokes have them, for the moment until the canvas shows it.
    private var going: [CALayer] = []
    private var live: Live?

    private struct Live {
        let whole = CALayer()
        let colour: CGColor
        /// The end of the line, which is drawn anew with each step. What lies before `sealed` is
        /// done: a width depends only on what came before it.
        var tail: CAShapeLayer
        var sealed = 0
    }

    /// How many steps the tail has at most, and how many are sealed at once. A pencil that corrects
    /// its force does so within the tail.
    private static let longest = 56, seals = 24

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

    func go(_ steps: [HeldFigure.Step], ahead: [HeldFigure.Step], with press: PenPress, on canvas: PKCanvasView) {
        let colour = press.pen.color, dark = canvas.overrideUserInterfaceStyle == .dark
        go(steps.map { ($0.place, $0.time, $0.force) }, ahead: ahead.map { ($0.place, $0.time, $0.force) }, pen: press.pen.width,
           colour: dark ? PKInkingTool.convertColor(colour, from: .light, to: .dark) : colour, always: press.thin)
    }

    /// The line under the pencil is `marks`, all of it, and is expected to go on through `ahead`.
    /// `always`: also while its force has not changed yet.
    func go(_ marks: [PenPressure.Mark], ahead: [PenPressure.Mark] = [], pen: CGFloat, colour: UIColor, always: Bool) {
        let all = marks + ahead
        guard !marks.isEmpty, let widths = PenPressure.widths(all, pen: pen) ?? (always ? all.map { _ in PenPressure.middle(pen) } : nil) else { return }
        still {
            var line = live ?? Live(colour: colour.cgColor, tail: shape(colour.cgColor))
            if live == nil {
                line.whole.addSublayer(line.tail)
                sheet.addSublayer(line.whole)
            }
            func way(_ part: Range<Int>) -> CGPath { PenPressure.outline(part.map { (all[$0].place, widths[$0]) }) }
            while marks.count - line.sealed > Self.longest {
                let next = line.sealed + Self.seals
                // A step more: the line bends towards the one after its last.
                line.tail.path = way(line.sealed..<next + 2)
                line.tail = shape(line.colour)
                line.whole.addSublayer(line.tail)
                line.sealed = next
            }
            line.tail.path = way(max(0, line.sealed - 1)..<all.count)
            live = line
        }
    }

    /// The pencil lifted: the line waits for its stroke.
    func lift() {
        if let live { lifted.append(live.whole) }
        live = nil
    }

    /// The stroke under the pencil is something else now, or was taken away.
    func drop() {
        live?.whole.removeFromSuperlayer()
        live = nil
    }

    /// What lifted is not in the drawing any more, or lies elsewhere.
    func clear() {
        (lifted + going).forEach { $0.removeFromSuperlayer() }
        (lifted, going) = ([], [])
    }

    /// The strokes that lifted have their widths in the drawing: their lines go once the canvas shows them.
    func settled() {
        let gone = lifted
        lifted = []
        guard !gone.isEmpty else { return }
        going += gone
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            gone.forEach { $0.removeFromSuperlayer() }
            self?.going.removeAll { layer in gone.contains { $0 === layer } }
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
#endif
