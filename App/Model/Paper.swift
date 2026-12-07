import Foundation
#if canImport(UIKit)
import UIKit
#endif

nonisolated enum Paper: String, Codable, CaseIterable, Identifiable {
    case blank, lined, grid, dotted, cornell
    var id: Self { self }

    var title: String {
        switch self {
        case .blank: "ריק"
        case .lined: "שורות"
        case .grid: "משבצות"
        case .dotted: "נקודות"
        case .cornell: "קורנל"
        }
    }
}

nonisolated enum PaperColor: String, Codable, CaseIterable, Identifiable {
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
/// Draws a page's paper in page coordinates. Used on screen, in thumbnails and in PDF export
/// (through `PageImage`), so they always match.
nonisolated enum PaperRenderer {
    static let lineSpacing: CGFloat = 32
    static let gridSpacing: CGFloat = 24
    static let topMargin: CGFloat = 96

    /// Cornell paper: a column for cues at the side where a right-to-left page starts, and a
    /// band for a summary at the foot.
    static let cueWidth: CGFloat = 200
    static let summaryHeight: CGFloat = 160

    /// `coarse` spreads the ruling and `weight` thickens it, for a picture too small to show
    /// the paper as it is.
    static func draw(_ paper: Paper, color: PaperColor, in ctx: CGContext, size: CGSize = PageGeometry.size,
                     coarse: CGFloat = 1, weight: CGFloat = 1) {
        ctx.setFillColor(color.fill.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setStrokeColor(color.rule.cgColor)
        ctx.setFillColor(color.rule.cgColor)
        ctx.setLineWidth(weight)
        let lineSpacing = Self.lineSpacing * coarse, gridSpacing = Self.gridSpacing * coarse

        switch paper {
        case .blank:
            break
        case .lined, .cornell:
            var y = topMargin
            while y < size.height {
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: size.width, y: y))
                y += lineSpacing
            }
            ctx.strokePath()
            guard paper == .cornell else { break }
            // The two lines that divide the page, heavier than the ruling.
            let foot = size.height - summaryHeight
            ctx.setLineWidth(2 * weight)
            ctx.move(to: CGPoint(x: size.width - cueWidth, y: 0))
            ctx.addLine(to: CGPoint(x: size.width - cueWidth, y: foot))
            ctx.move(to: CGPoint(x: 0, y: foot))
            ctx.addLine(to: CGPoint(x: size.width, y: foot))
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
            let dot = max(2.5, 2 * weight)
            var y = gridSpacing
            while y < size.height {
                var x = gridSpacing
                while x < size.width {
                    ctx.fillEllipse(in: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot))
                    x += gridSpacing
                }
                y += gridSpacing
            }
        }
    }

    /// A whole page of the paper as a small picture, for choosing a paper by its look.
    static func sample(_ paper: Paper, color: PaperColor, width: CGFloat) -> UIImage {
        let zoom = width / PageGeometry.size.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let size = CGSize(width: width, height: (PageGeometry.size.height * zoom).rounded())
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.scaleBy(x: zoom, y: zoom)
            // A little taller than the page, so the rounded height has paper to its last row.
            draw(paper, color: color, in: context.cgContext, size: CGSize(width: PageGeometry.size.width, height: PageGeometry.size.height + 8),
                 coarse: 3.5, weight: 7)
        }
    }
}
#endif
