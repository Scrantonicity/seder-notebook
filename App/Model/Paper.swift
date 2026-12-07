import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum Paper: String, Codable, CaseIterable, Identifiable {
    case blank, lined, grid, dotted
    var id: Self { self }

    var title: String {
        switch self {
        case .blank: "ריק"
        case .lined: "שורות"
        case .grid: "משבצות"
        case .dotted: "נקודות"
        }
    }
}

enum PaperColor: String, Codable, CaseIterable, Identifiable {
    case white, cream, yellow, gray, dark
    var id: Self { self }

    var title: String {
        switch self {
        case .white: "לבן"
        case .cream: "שמנת"
        case .yellow: "צהוב"
        case .gray: "אפור"
        case .dark: "כהה"
        }
    }

    var isDark: Bool { self == .dark }

    #if canImport(UIKit)
    var fill: UIColor {
        switch self {
        case .white: UIColor(white: 1, alpha: 1)
        case .cream: UIColor(red: 0.984, green: 0.969, blue: 0.933, alpha: 1)
        case .yellow: UIColor(red: 1, green: 0.976, blue: 0.859, alpha: 1)
        case .gray: UIColor(red: 0.945, green: 0.949, blue: 0.957, alpha: 1)
        case .dark: UIColor(red: 0.118, green: 0.122, blue: 0.141, alpha: 1)
        }
    }

    /// Ruling colour: quiet enough to write over, visible enough to write on.
    var rule: UIColor {
        isDark ? UIColor(white: 1, alpha: 0.14) : UIColor(red: 0.42, green: 0.55, blue: 0.75, alpha: 0.30)
    }
    #endif
}

#if canImport(UIKit)
/// Draws a page's paper in page coordinates. Used on screen and in PDF export,
/// so both always match.
enum PaperRenderer {
    static let lineSpacing: CGFloat = 32
    static let gridSpacing: CGFloat = 24
    static let topMargin: CGFloat = 96

    static func draw(_ paper: Paper, color: PaperColor, in ctx: CGContext, size: CGSize = PageGeometry.size) {
        ctx.setFillColor(color.fill.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setStrokeColor(color.rule.cgColor)
        ctx.setFillColor(color.rule.cgColor)
        ctx.setLineWidth(1)

        switch paper {
        case .blank:
            break
        case .lined:
            var y = topMargin
            while y < size.height {
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: size.width, y: y))
                y += lineSpacing
            }
            ctx.strokePath()
        case .grid:
            var x = gridSpacing
            while x < size.width {
                ctx.move(to: CGPoint(x: x, y: 0))
                ctx.addLine(to: CGPoint(x: x, y: size.height))
                x += gridSpacing
            }
            var y = gridSpacing
            while y < size.height {
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: size.width, y: y))
                y += gridSpacing
            }
            ctx.strokePath()
        case .dotted:
            var y = gridSpacing
            while y < size.height {
                var x = gridSpacing
                while x < size.width {
                    ctx.fillEllipse(in: CGRect(x: x - 1.25, y: y - 1.25, width: 2.5, height: 2.5))
                    x += gridSpacing
                }
                y += gridSpacing
            }
        }
    }
}

/// The paper behind the transparent ink canvas. It covers the visible screen only and
/// draws the part of the page the canvas shows, at the canvas' zoom and scroll.
/// ponytail: redrawn on every scroll step; move to a CATiledLayer if scrolling drops frames.
final class PaperView: UIView {
    var paper: Paper = .lined { didSet { setNeedsDisplay() } }
    var color: PaperColor = .white { didSet { setNeedsDisplay() } }
    var contentOffset: CGPoint = .zero { didSet { setNeedsDisplay() } }
    var zoomScale: CGFloat = 1 { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = true
        backgroundColor = .secondarySystemBackground
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(UIColor.secondarySystemBackground.cgColor)
        ctx.fill(bounds)
        ctx.translateBy(x: -contentOffset.x, y: -contentOffset.y)
        ctx.scaleBy(x: zoomScale, y: zoomScale)
        ctx.clip(to: CGRect(origin: .zero, size: PageGeometry.size))
        PaperRenderer.draw(paper, color: color, in: ctx)
    }
}
#endif
