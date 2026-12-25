import UIKit

/// One element by itself, while a finger holds it, while a picture is cropped, and under the
/// letters of a note being typed: drawn as the page draws it, once, and from then on only moved.
/// It is as large as the element on the page, in the page's points; whoever shows it scales and
/// turns it into its place.
final class LiftedElement: UIView {
    /// No more pixels than this to a side: a picture as wide as the page, zoomed far in, is held
    /// a little less sharp than it lies.
    static let longestSide: CGFloat = 2048
    /// Letters may reach over the edge of their box.
    private static let bleed: CGFloat = 8

    private(set) var element: PageElement
    private let paper: PaperColor
    private let media: URL?

    init(_ element: PageElement, paper: PaperColor, media: URL?) {
        (self.element, self.paper, self.media) = (element, paper, media)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        size()
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    private var bleed: CGFloat {
        if let picture = element.picture { return picture.reach(in: element.frame) }
        // The letters on a line may be wider and higher than the box between its ends.
        return element.gap.map { max($0.width, $0.height) } ?? Self.bleed
    }

    private func size() {
        bounds.size = CGSize(width: element.frame.width + 2 * bleed, height: element.frame.height + 2 * bleed)
    }

    /// The element as it is now. A picture is stretched as it is; letters are laid out again.
    func show(_ new: PageElement) {
        let old = element
        element = new
        guard new.frame.size != old.frame.size || new.kind != old.kind else { return }
        size()
        // A figure's line stays as thick as it is while its box grows.
        if new.kind != old.kind || new.picture?.look != nil || new.pictureFile == nil { setNeedsDisplay() }
    }

    /// Puts it with its middle at `centre`, `zoom` times its size on the page, sharp on a screen of `scale`.
    func place(at centre: CGPoint, zoom: CGFloat, scale: CGFloat) {
        let sharp = min(zoom * scale, Self.longestSide / max(bounds.width, bounds.height, 1))
        // Not at every step of a pinch or of a corner's drag: that would draw it each time.
        if contentScaleFactor < sharp * 0.7 || contentScaleFactor > sharp * 2 { contentScaleFactor = sharp }
        self.center = centre
        transform = CGAffineTransform(rotationAngle: element.angle * .pi / 180).scaledBy(x: zoom, y: zoom)
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        var upright = element
        upright.angle = 0
        ctx.translateBy(x: bleed - element.frame.minX, y: bleed - element.frame.minY)
        PageImage.draw(upright, on: paper, media: media, in: ctx)
    }
}

/// The line around the chosen element and its handles, and what a crop leaves out in shade. It
/// lies over the ink, in the screen's points, so a line is as thin and a handle as large at
/// every zoom. Its middle is the point the element turns around.
final class ElementFrame: UIView {
    private let shade = CAShapeLayer(), line = CAShapeLayer(), handles = CAShapeLayer()
    /// The row or the column of a table that is dragged, and the line where it lands.
    private let carried = CALayer(), landing = CALayer()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for part in [shade, line, handles] {
            part.fillColor = nil
            part.lineWidth = Thing.line
            layer.addSublayer(part)
        }
        for part in [carried, landing] {
            part.isHidden = true
            layer.addSublayer(part)
        }
        shade.fillColor = UIColor(white: 0, alpha: Thing.cropShade).cgColor
        shade.fillRule = .evenOdd
        shade.lineWidth = 0
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    func carry(_ box: CGRect?, landing line: CGRect?, dark: Bool) {
        guard box != nil || !carried.isHidden else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let ink = UIColor.objectLine(dark: dark)
        (carried.isHidden, landing.isHidden) = (box == nil, line == nil)
        (carried.frame, landing.frame) = (box ?? .zero, line ?? .zero)
        (carried.backgroundColor, landing.backgroundColor) = (ink.withAlphaComponent(0.12).cgColor, ink.cgColor)
    }

    /// The dashes go around what the lasso chose, for as long as it is chosen.
    func march(_ on: Bool) {
        guard on else { return line.removeAnimation(forKey: Self.marching) }
        guard line.animation(forKey: Self.marching) == nil else { return }
        let steps = CABasicAnimation(keyPath: "lineDashPhase")
        (steps.fromValue, steps.toValue) = (0, Thing.dash.reduce(0) { $0 + $1.doubleValue })
        (steps.duration, steps.repeatCount, steps.isRemovedOnCompletion) = (Thing.march, .infinity, false)
        line.add(steps, forKey: Self.marching)
    }

    private static let marching = "marching"

    /// `box` is around the element, or the part of a picture that stays, from the point it turns
    /// around; `whole` the picture while it is cropped.
    func show(_ box: CGRect, whole: CGRect?, grips: [ElementGeometry.Grip], locked: Bool, dark: Bool) {
        let ink = UIColor.objectLine(dark: dark).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true) // it is where the finger is, not on its way there
        defer { CATransaction.commit() }
        (line.strokeColor, handles.strokeColor, handles.fillColor) = (ink, ink, UIColor.objectHandle(dark: dark).cgColor)
        line.lineDashPattern = locked ? Thing.dash : nil
        // A line has its two ends and no box around it.
        let isLine = if case .end = grips.first { true } else { false }
        let around = isLine ? UIBezierPath() : UIBezierPath(rect: box), dots = UIBezierPath()
        for grip in grips {
            let at = ElementGeometry.point(of: grip, on: box, stem: Thing.turnStem)
            if grip == .turn {
                around.move(to: CGPoint(x: box.midX, y: box.maxY))
                around.addLine(to: at)
            }
            dots.append(UIBezierPath(ovalIn: CGRect(x: at.x - Thing.handle / 2, y: at.y - Thing.handle / 2, width: Thing.handle, height: Thing.handle)))
        }
        line.path = around.cgPath
        handles.path = dots.cgPath
        shade.path = whole.map { whole in
            let path = UIBezierPath(rect: whole)
            path.append(UIBezierPath(rect: box))
            return path.cgPath
        }
    }
}
