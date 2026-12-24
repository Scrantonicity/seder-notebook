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

/// How far apart the lines, squares or dots of a paper are, from close to far: the paper's own
/// distance, or a distance that a ruler measures on the printed sheet.
nonisolated enum LineSpacing: String, Codable, CaseIterable, Identifiable {
    case mm5, quarterInch, regular, mm10, halfInch, mm15, threeQuarterInch, mm20, inch, mm30, inchAndHalf
    var id: Self { self }

    var title: String {
        switch self {
        case .regular: "רגיל"
        case .mm5: "5 מ״מ"
        case .quarterInch: "¼ אינץ׳"
        case .mm10: "10 מ״מ"
        case .halfInch: "½ אינץ׳"
        case .mm15: "15 מ״מ"
        case .threeQuarterInch: "¾ אינץ׳"
        case .mm20: "20 מ״מ"
        case .inch: "אינץ׳"
        case .mm30: "30 מ״מ"
        case .inchAndHalf: "1½ אינץ׳"
        }
    }

    /// Nil for the paper's own distance.
    var millimetres: CGFloat? {
        switch self {
        case .regular: nil
        case .mm5: 5
        case .quarterInch: 25.4 / 4
        case .mm10: 10
        case .halfInch: 25.4 / 2
        case .mm15: 15
        case .threeQuarterInch: 25.4 * 3 / 4
        case .mm20: 20
        case .inch: 25.4
        case .mm30: 30
        case .inchAndHalf: 25.4 * 3 / 2
        }
    }

    /// The distance in canvas points on a page of this size. A slide's own size counts as an upright
    /// A4. `named`: the sheet, when it is one its size does not tell from an A4.
    func points(own: CGFloat, on size: CGSize, sheet named: PaperSize? = nil) -> CGFloat {
        guard let millimetres else { return own }
        let sheet = PaperSize.of(size, named: named).map { $0.sheet.millimetres(sideways: $0.sideways) } ?? PaperSize.a4.millimetres(sideways: false)
        return millimetres * PageGeometry.size.width / sheet.width
    }
}

/// The sheet a new page is. Every page is as wide as the canvas counts, and the sheet gives its
/// height, so pages of every size lie one under the other.
nonisolated enum PaperSize: String, Codable, CaseIterable, Identifiable {
    case a3, a4, a5, a6, a7, letter, legal, tabloid, wide
    var id: Self { self }

    /// The sheets with the proportions of an A4. On the canvas they are the same page, so a page
    /// keeps the sheet by its name (`Page.sheet`), and is printed at that size.
    var isNamed: Bool { [.a3, .a5, .a6, .a7].contains(self) }

    var title: String {
        switch self {
        case .a3: "A3"
        case .a4: "A4"
        case .a5: "A5"
        case .a6: "A6"
        case .a7: "A7"
        case .letter: "Letter"
        case .legal: "Legal"
        case .tabloid: "Tabloid"
        case .wide: "16:9"
        }
    }

    /// The sheet itself. The wide one is as long as an A4.
    func millimetres(sideways: Bool) -> CGSize {
        let upright = switch self {
        case .a3: CGSize(width: 297, height: 420)
        case .a4: CGSize(width: 210, height: 297)
        case .a5: CGSize(width: 148, height: 210)
        case .a6: CGSize(width: 105, height: 148)
        case .a7: CGSize(width: 74, height: 105)
        case .letter: CGSize(width: 215.9, height: 279.4)
        case .legal: CGSize(width: 215.9, height: 355.6)
        case .tabloid: CGSize(width: 279.4, height: 431.8)
        case .wide: CGSize(width: 297.0 * 9 / 16, height: 297)
        }
        return sideways ? CGSize(width: upright.height, height: upright.width) : upright
    }

    /// The page's size in canvas points.
    func points(sideways: Bool) -> CGSize {
        let sheet = (isNamed ? .a4 : self).millimetres(sideways: sideways), width = PageGeometry.size.width
        return CGSize(width: width, height: (width * sheet.height / sheet.width).rounded())
    }

    /// The sheet a page of this size is, and which way it lies. Nil for a slide's own size.
    /// `named`: the sheet the page keeps by its name.
    static func of(_ size: CGSize, named: PaperSize? = nil) -> (sheet: PaperSize, sideways: Bool)? {
        for sheet in allCases where !sheet.isNamed {
            for sideways in [false, true] where sheet.points(sideways: sideways) == size {
                return (sheet == .a4 ? named ?? .a4 : sheet, sideways)
            }
        }
        return nil
    }
}

/// All that is chosen for a new page.
nonisolated struct PageStyle: Codable, Hashable {
    var paper = Paper.lined
    var color = PaperColor.white
    var spacing = LineSpacing.regular
    var size = PaperSize.a4
    var sideways = false
    /// A ruling or a form beyond `paper`, a colour beyond `color`, and narrow margins, as a page
    /// keeps them.
    var form: String?
    var tint: String?
    var narrow: Bool?

    /// An empty page of this style.
    func page() -> Page {
        var page = Page(id: UUID(), size: size.points(sideways: sideways), paper: paper, paperColor: color)
        page.wear(self)
        page.sheet = size.isNamed ? size.rawValue : nil
        return page
    }
}

nonisolated extension PageStyle {
    /// The style for a new page like one that is there. A page of a slide's own size makes A4
    /// pages. There is one cover and one page for each day, so those are not made again.
    init(of page: Page) {
        self = page.style
        if page.isCover || page.isDiary { form = nil }
        if page.isCover { tint = nil }
    }
}

nonisolated extension Paper {
    /// Between two dots, or two lines of squares.
    static let gridSpacing: CGFloat = 24
}

#if canImport(UIKit)
/// Draws a page's paper in page coordinates. Used on screen, in thumbnails and in PDF export
/// (through `PageImage`), so they always match.
nonisolated enum PaperRenderer {
    static let lineSpacing: CGFloat = 32
    static let gridSpacing = Paper.gridSpacing
    static let topMargin: CGFloat = 96

    /// Cornell paper: a column for cues at the side where a right-to-left page starts, and a
    /// band for a summary at the foot.
    static let cueWidth: CGFloat = 200
    static let summaryHeight: CGFloat = 160

    /// `coarse` spreads the ruling and `weight` thickens it, for a picture too small to show
    /// the paper as it is.
    static func draw(_ paper: Paper, color: PaperColor, in ctx: CGContext, size: CGSize = PageGeometry.size,
                     spacing: LineSpacing = .regular, coarse: CGFloat = 1, weight: CGFloat = 1) {
        draw(Page(id: UUID(), size: size, paper: paper, paperColor: color, spacing: spacing), in: ctx, coarse: coarse, weight: weight)
    }

    /// The paper of a page: its colour, with its texture, and its ruling or its form.
    static func draw(_ page: Page, in ctx: CGContext, coarse: CGFloat = 1, weight: CGFloat = 1) {
        let size = page.size
        ctx.setFillColor(page.ground.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        if let texture = page.tint.flatMap(PaperTint.init)?.texture { PaperTexture.draw(texture, in: ctx, size: size) }
        let rule = page.rule
        ctx.setStrokeColor(rule.cgColor)
        ctx.setFillColor(rule.cgColor)
        ctx.setLineWidth(weight)
        if let form = page.form, FormRenderer.draw(form, page: page, in: ctx, coarse: coarse, weight: weight) { return }
        switch page.paper {
        case .blank:
            break
        case .lined:
            lines(from: page.topMargin, every: page.distance(own: lineSpacing) * coarse, in: ctx, size: size)
        case .cornell:
            lines(from: page.topMargin, every: page.distance(own: lineSpacing) * coarse, in: ctx, size: size)
            cues(in: ctx, size: size, weight: weight)
        case .grid:
            squares(every: page.distance(own: gridSpacing) * coarse, in: ctx, size: size)
        case .dotted:
            dots(every: page.distance(own: gridSpacing) * coarse, of: max(2.5, 2 * weight), in: ctx, size: size)
        }
    }

    static func lines(from first: CGFloat, every distance: CGFloat, in ctx: CGContext, size: CGSize) {
        for y in stride(from: first, to: size.height, by: distance) {
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: size.width, y: y))
        }
        ctx.strokePath()
    }

    /// The two lines that divide a Cornell page, heavier than the ruling.
    static func cues(in ctx: CGContext, size: CGSize, weight: CGFloat) {
        let foot = size.height - summaryHeight
        ctx.setLineWidth(2 * weight)
        ctx.move(to: CGPoint(x: size.width - cueWidth, y: 0))
        ctx.addLine(to: CGPoint(x: size.width - cueWidth, y: foot))
        ctx.move(to: CGPoint(x: 0, y: foot))
        ctx.addLine(to: CGPoint(x: size.width, y: foot))
        ctx.strokePath()
    }

    static func squares(every distance: CGFloat, in ctx: CGContext, size: CGSize) {
        for x in stride(from: distance, to: size.width, by: distance) {
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: size.height))
        }
        for y in stride(from: distance, to: size.height, by: distance) {
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: size.width, y: y))
        }
        ctx.strokePath()
    }

    static func dots(every distance: CGFloat, of dot: CGFloat, in ctx: CGContext, size: CGSize) {
        for y in stride(from: distance, to: size.height, by: distance) {
            for x in stride(from: distance, to: size.width, by: distance) {
                ctx.fillEllipse(in: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot))
            }
        }
    }

    /// A whole page of the paper as a small picture, for choosing a paper by its look.
    static func sample(_ paper: Paper, color: PaperColor, spacing: LineSpacing = .regular, width: CGFloat) -> UIImage {
        sample(PageStyle(paper: paper, color: color, spacing: spacing), width: width)
    }

    /// The same for any style, always as an upright A4. A form is drawn as it is, with its lines
    /// a little heavier.
    static func sample(_ style: PageStyle, width: CGFloat) -> UIImage {
        let zoom = width / PageGeometry.size.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let size = CGSize(width: width, height: (PageGeometry.size.height * zoom).rounded())
        var page = style.page()
        // A little taller than the page, so the rounded height has paper to its last row.
        page.size = CGSize(width: PageGeometry.size.width, height: PageGeometry.size.height + 8)
        let ruled = style.known?.isRuling ?? (style.form == nil)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.scaleBy(x: zoom, y: zoom)
            draw(page, in: context.cgContext, coarse: ruled ? 3.5 : 1, weight: ruled ? 7 : 3)
        }
    }
}

nonisolated extension Page {
    /// The colour of its paper.
    var ground: UIColor {
        PaperTint.rgb(of: tint).map(UIColor.init(rgb:)) ?? paperColor.fill
    }

    /// The colour of its lines: the usual one on pale paper, else one its paper's colour carries.
    var rule: UIColor {
        guard let rgb = PaperTint.rgb(of: tint) else { return paperColor.rule }
        let lightness = PaperTint.lightness(rgb)
        return lightness < 0.45 ? UIColor(white: 1, alpha: 0.2) : lightness < 0.86 ? UIColor(white: 0, alpha: 0.16) : PaperColor.white.rule
    }
}

nonisolated extension UIColor {
    convenience init(rgb: UInt32) {
        let part = { (shift: UInt32) in CGFloat((rgb >> shift) & 0xFF) / 255 }
        self.init(red: part(16), green: part(8), blue: part(0), alpha: 1)
    }
}
#endif
