import UIKit

/// The ruler as it is drawn: clear, with the marks along both edges, the two triangles on the upper
/// one and the key of its menu. Moving and turning it draws nothing anew.
final class RulerFace: UIView {
    let choices = UIButton(type: .system)
    private let ends = (CAShapeLayer(), CAShapeLayer())
    /// Everything the drawing depends on.
    private struct Look: Equatable {
        var size: CGSize
        var reach: CGFloat
        var metres: Double
        var paper: Double
        var metric: Bool
        var dark: Bool
        /// It lies upside down: the numbers are turned to be read.
        var flipped: Bool
    }
    private var look: Look?
    private var marks = RulerMarks(length: 0, metres: 1, paper: 1, metric: true)
    private var named: String?
    private var key = CGSize.zero
    /// Turned by a swipe of VoiceOver.
    var onTurn: (CGFloat) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        isOpaque = false
        semanticContentAttribute = .forceLeftToRight
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        layer.cornerRadius = Radius.surface
        layer.masksToBounds = false
        for end in [ends.0, ends.1] {
            end.actions = ["position": NSNull(), "path": NSNull()]
            layer.addSublayer(end)
        }
        var look = UIButton.Configuration.plain()
        look.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: Space.s2, bottom: 0, trailing: Space.s2)
        look.titleLineBreakMode = .byClipping
        choices.configuration = look
        choices.showsMenuAsPrimaryAction = true
        choices.accessibilityLabel = RulerWords.choices
        choices.accessibilityIdentifier = "ruler.choices"
        addSubview(choices)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    override func accessibilityIncrement() { onTurn(Ruler.round) }
    override func accessibilityDecrement() { onTurn(-Ruler.round) }

    /// `ruler` as it lies on the screen, where a point is `metres` of what it measures and `paper` metres of the sheet.
    func show(_ ruler: Ruler, metres: Double, paper: Double, metric: Bool, scale: Double, dark: Bool) {
        // Longer than twice the screen nothing of it would be seen, and it would be drawn for nothing.
        let half = min(ruler.reach, RulerLook.longest)
        let turned = (ruler.turn.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let next = Look(size: CGSize(width: 2 * half, height: 2 * ruler.half), reach: ruler.reach, metres: metres, paper: paper, metric: metric, dark: dark,
                        flipped: turned > 90 && turned <= 270)
        bounds.size = next.size
        center = ruler.middle
        transform = CGAffineTransform(rotationAngle: -ruler.turn * .pi / 180)
        if next != look {
            if look.map({ ($0.reach, $0.metres, $0.paper, $0.metric) != (next.reach, next.metres, next.paper, next.metric) }) ?? true {
                marks = RulerMarks(length: 2 * ruler.reach, metres: metres, paper: paper, metric: metric)
            }
            look = next
            layer.backgroundColor = UIColor.rulerGround(dark: dark).cgColor
            layer.borderWidth = Size.hair
            layer.borderColor = UIColor.objectLine(dark: dark).withAlphaComponent(0.3).cgColor
            setNeedsDisplay()
        }
        for (end, x) in [(ends.0, ruler.from), (ends.1, ruler.to)] {
            // Its foot is in the edge, under the marks' line.
            let path = CGMutablePath()
            let (wide, high) = (RulerLook.triangle.width, RulerLook.triangle.height)
            path.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: wide / 2, y: high), CGPoint(x: -wide / 2, y: high)])
            path.closeSubpath()
            end.path = path
            end.fillColor = UIColor.found.cgColor
            end.strokeColor = UIColor.objectLine(dark: dark).cgColor
            end.lineWidth = Size.hair
            end.position = CGPoint(x: half + x, y: 0)
        }
        let name = "\(marks.unit.short) \u{2066}\(RulerScale.name(scale))\u{2069}"
        if name != named {
            named = name
            choices.configuration?.attributedTitle = AttributedString(name, attributes: AttributeContainer([.font: UIFont.app(.small, .medium)]))
            choices.accessibilityValue = "\(marks.unit.name), \(RulerScale.name(scale))"
            key = CGSize(width: max(Size.control, choices.sizeThatFits(CGSize(width: 200, height: Size.control)).width), height: Size.control)
        }
        choices.tintColor = .objectLine(dark: dark)
        choices.transform = .identity
        choices.frame = CGRect(x: half + RulerLook.compass / 2 + Space.s2, y: ruler.half - key.height / 2, width: key.width, height: key.height)
        choices.transform = next.flipped ? CGAffineTransform(rotationAngle: .pi) : .identity
    }

    override func draw(_ rect: CGRect) {
        guard let look, let ctx = UIGraphicsGetCurrentContext() else { return }
        let ink = UIColor.objectLine(dark: look.dark)
        // The marks count from the ruler's own beginning, which may lie outside what is drawn of it.
        let from = look.size.width / 2 - look.reach
        let words: [NSAttributedString.Key: Any] = [.font: UIFont.app(.small, .medium), .foregroundColor: ink]
        ctx.setStrokeColor(ink.withAlphaComponent(0.7).cgColor)
        ctx.setLineWidth(1 / max(1, contentScaleFactor) * 2)
        for mark in marks.marks {
            let x = from + mark.at
            guard x >= 0, x <= look.size.width else { continue }
            let long = switch mark.rank { case .small: RulerLook.marks.small; case .middle: RulerLook.marks.middle; case .whole: RulerLook.marks.whole }
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: long))
            ctx.move(to: CGPoint(x: x, y: look.size.height))
            ctx.addLine(to: CGPoint(x: x, y: look.size.height - long))
        }
        ctx.strokePath()
        for mark in marks.marks {
            let x = from + mark.at
            guard let number = mark.number, x >= 0, x <= look.size.width else { continue }
            let word = NSAttributedString(string: number, attributes: words), size = word.size()
            // A number that would be cut by the ruler's end is left out.
            guard x - size.width / 2 >= 0, x + size.width / 2 <= look.size.width else { continue }
            for y in [RulerLook.marks.whole + size.height / 2 + 1, look.size.height - RulerLook.marks.whole - size.height / 2 - 1] {
                ctx.saveGState()
                ctx.translateBy(x: x, y: y)
                if look.flipped { ctx.rotate(by: .pi) }
                word.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
                ctx.restoreGState()
            }
        }
    }
}

/// The round in the ruler's middle: how far it is turned, and the angle that is measured. It stays
/// upright however the ruler lies.
final class RulerCompass: UIView {
    private let ring = CAShapeLayer()
    private let needle = CAShapeLayer()
    private let slice = CAShapeLayer()
    private let words = UILabel()
    private var isDark: Bool?

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: RulerLook.compass, height: RulerLook.compass))
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.cornerRadius = RulerLook.compass / 2
        for part in [slice, ring, needle] {
            part.frame = bounds
            part.fillColor = nil
            part.actions = ["path": NSNull(), "hidden": NSNull()]
            layer.addSublayer(part)
        }
        let path = CGMutablePath(), middle = RulerLook.compass / 2
        for degrees in stride(from: 0, to: 360, by: 15) {
            let angle = CGFloat(degrees) * .pi / 180, long: CGFloat = degrees % 90 == 0 ? Space.s2 : degrees % 45 == 0 ? 6 : Space.s1
            path.move(to: CGPoint(x: middle + cos(angle) * (middle - 1), y: middle + sin(angle) * (middle - 1)))
            path.addLine(to: CGPoint(x: middle + cos(angle) * (middle - long), y: middle + sin(angle) * (middle - long)))
        }
        ring.path = path
        ring.lineWidth = Size.hair
        needle.lineWidth = Size.ring
        needle.lineCap = .round
        slice.fillColor = UIColor.found.withAlphaComponent(0.35).cgColor
        slice.isHidden = true
        words.font = .app(.label, .medium)
        words.adjustsFontSizeToFitWidth = true
        words.textAlignment = .center
        words.frame = bounds.insetBy(dx: Space.s3, dy: Space.s3)
        words.isAccessibilityElement = false
        addSubview(words)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    func show(_ ruler: Ruler, degrees: Int, angle: RulerAngle?, dark: Bool) {
        center = ruler.middle
        words.text = "\u{2066}\(degrees)°\u{2069}"
        if dark != isDark {
            isDark = dark
            let ink = UIColor.objectLine(dark: dark)
            backgroundColor = UIColor.objectHandle(dark: dark)
            layer.borderWidth = Size.hair
            layer.borderColor = ink.withAlphaComponent(0.4).cgColor
            ring.strokeColor = ink.withAlphaComponent(0.5).cgColor
            words.textColor = ink
        }
        let middle = CGPoint(x: bounds.midX, y: bounds.midY), radius = RulerLook.compass / 2
        func edge(_ turn: CGFloat, _ far: CGFloat) -> CGPoint { CGPoint(x: middle.x + cos(turn * .pi / 180) * far, y: middle.y - sin(turn * .pi / 180) * far) }
        // Two short strokes at the rim, where the ruler goes through it.
        let through = CGMutablePath()
        for turn in [ruler.turn, ruler.turn + 180] {
            through.move(to: edge(turn, radius - Space.s2))
            through.addLine(to: edge(turn, radius - 1))
        }
        needle.path = through
        needle.strokeColor = UIColor.found.cgColor
        slice.isHidden = angle == nil
        guard let angle else { return }
        // From where the angle began to where the ruler is; the completing one goes on from there.
        let whole = CGFloat(Ruler.whole(ruler.turn - angle.reference))
        let (from, by) = angle.completes ? (angle.reference + whole, 180 - whole) : (angle.reference, whole)
        let path = CGMutablePath()
        path.move(to: middle)
        path.addArc(center: middle, radius: radius, startAngle: -from * .pi / 180, endAngle: -(from + by) * .pi / 180, clockwise: true)
        path.closeSubpath()
        slice.path = path
    }
}
