import UIKit

/// Draws what a page's `form` names, in page coordinates, over the page's own colour. Everything
/// is lines and words, so it is as sharp in print and at any zoom as the paper is, takes no
/// place on disk, and fits every sheet, upright and turned.
nonisolated enum FormRenderer {
    /// False for a name this build does not know: the page then shows the paper beside it.
    static func draw(_ name: String, page: Page, in ctx: CGContext, coarse: CGFloat, weight: CGFloat) -> Bool {
        if let cover = Cover(name: name) {
            CoverRenderer.draw(cover, page: page, in: ctx)
            return true
        }
        if let diary = DiaryPage(form: name) {
            DiaryRenderer.draw(diary, page: page, in: ctx, weight: weight)
            return true
        }
        guard let form = PaperForm(rawValue: name) else { return false }
        if form.isRuling {
            rule(form, page: page, in: ctx, coarse: coarse, weight: weight)
        } else {
            let pen = FormPen(page: page, ctx: ctx, weight: weight)
            pen.draw(form.layout, in: page.formRect)
        }
        return true
    }

    // MARK: Rulings

    private static func rule(_ form: PaperForm, page: Page, in ctx: CGContext, coarse: CGFloat, weight: CGFloat) {
        let size = page.size, top = page.topMargin
        let step = page.distance(own: form.spacing) * coarse
        switch form {
        case .college, .narrowRule:
            PaperRenderer.lines(from: top, every: step, in: ctx, size: size)
            // The margin is where a right-to-left line starts.
            let x = size.width - (page.printedMargin ?? 0)
            ctx.setStrokeColor(UIColor(red: 0.86, green: 0.35, blue: 0.38, alpha: page.paperColor.isDark ? 0.55 : 0.45).cgColor)
            line(ctx, CGPoint(x: x, y: 0), CGPoint(x: x, y: size.height))
        case .columns2, .columns3:
            PaperRenderer.lines(from: top, every: step, in: ctx, size: size)
            let count = form == .columns2 ? 2 : 3
            ctx.setLineWidth(2 * weight)
            for i in 1..<count {
                let x = size.width * CGFloat(i) / CGFloat(count)
                line(ctx, CGPoint(x: x, y: 0), CGPoint(x: x, y: size.height))
            }
        case .engineering:
            PaperRenderer.squares(every: step, in: ctx, size: size)
            ctx.setLineWidth(2 * weight)
            PaperRenderer.squares(every: 5 * step, in: ctx, size: size)
        case .cornellGrid:
            PaperRenderer.squares(every: step, in: ctx, size: size)
            PaperRenderer.cues(in: ctx, size: size, weight: weight)
        case .cornellDots:
            PaperRenderer.dots(every: step, of: max(2.5, 2 * weight), in: ctx, size: size)
            PaperRenderer.cues(in: ctx, size: size, weight: weight)
        case .hexagons: hexagons(side: step, in: ctx, size: size)
        case .isometric: isometric(side: step, in: ctx, size: size)
        case .letters:
            // Four lines for a row of letters, the middle one broken, and a gap before the next row.
            for y in stride(from: top, to: size.height - 3 * step, by: 4.5 * step) {
                for i in 0..<4 {
                    if i == 1 { ctx.setLineDash(phase: 0, lengths: [6 * weight, 5 * weight]) }
                    line(ctx, CGPoint(x: 0, y: y + CGFloat(i) * step), CGPoint(x: size.width, y: y + CGFloat(i) * step))
                    ctx.setLineDash(phase: 0, lengths: [])
                }
            }
        case .mizige, .tianzige: cells(diagonals: form == .mizige, side: step, in: ctx, size: size, weight: weight)
        case .staves:
            for y in stride(from: top, to: size.height - 4 * step, by: 11 * step) {
                for i in 0..<5 { line(ctx, CGPoint(x: 32, y: y + CGFloat(i) * step), CGPoint(x: size.width - 32, y: y + CGFloat(i) * step)) }
            }
        default: break
        }
    }

    static func line(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint) {
        ctx.move(to: a)
        ctx.addLine(to: b)
        ctx.strokePath()
    }

    /// Hexagons that stand on a point. Each draws the three of its sides that no other draws.
    private static func hexagons(side: CGFloat, in ctx: CGContext, size: CGSize) {
        let half = side * 3.0.squareRoot() / 2
        var odd = false
        for y in stride(from: -side, to: size.height + side, by: 1.5 * side) {
            for x in stride(from: odd ? 0 : -half, to: size.width + half, by: 2 * half) {
                ctx.move(to: CGPoint(x: x - half, y: y + side / 2))
                ctx.addLine(to: CGPoint(x: x - half, y: y - side / 2))
                ctx.addLine(to: CGPoint(x: x, y: y - side))
                ctx.addLine(to: CGPoint(x: x + half, y: y - side / 2))
            }
            odd.toggle()
        }
        ctx.strokePath()
    }

    /// Upright lines, and lines that climb and fall by thirty degrees through where they cross.
    private static func isometric(side: CGFloat, in ctx: CGContext, size: CGSize) {
        ctx.saveGState()
        ctx.clip(to: CGRect(origin: .zero, size: size))
        for x in stride(from: 0, through: size.width, by: side * 3.0.squareRoot() / 2) {
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: size.height))
        }
        let rise = size.width / 3.0.squareRoot()
        for y in stride(from: -(rise / side).rounded(.up) * side, to: size.height + rise, by: side) {
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: size.width, y: y + rise))
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: size.width, y: y - rise))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Squares to practise a character in, each with a cross, and with diagonals as well.
    private static func cells(diagonals: Bool, side: CGFloat, in ctx: CGContext, size: CGSize, weight: CGFloat) {
        let across = max(1, ((size.width - 48) / side).rounded(.down)), down = max(1, ((size.height - 48) / side).rounded(.down))
        let box = CGRect(x: (size.width - across * side) / 2, y: (size.height - down * side) / 2, width: across * side, height: down * side)
        ctx.saveGState()
        ctx.setLineDash(phase: 0, lengths: [4 * weight, 4 * weight])
        for x in stride(from: box.minX, to: box.maxX - 1, by: side) {
            for y in stride(from: box.minY, to: box.maxY - 1, by: side) {
                ctx.move(to: CGPoint(x: x + side / 2, y: y)); ctx.addLine(to: CGPoint(x: x + side / 2, y: y + side))
                ctx.move(to: CGPoint(x: x, y: y + side / 2)); ctx.addLine(to: CGPoint(x: x + side, y: y + side / 2))
                guard diagonals else { continue }
                ctx.move(to: CGPoint(x: x, y: y)); ctx.addLine(to: CGPoint(x: x + side, y: y + side))
                ctx.move(to: CGPoint(x: x + side, y: y)); ctx.addLine(to: CGPoint(x: x, y: y + side))
            }
        }
        ctx.strokePath()
        ctx.restoreGState()
        ctx.setLineWidth(2 * weight)
        for i in 0...Int(across) { ctx.move(to: CGPoint(x: box.minX + CGFloat(i) * side, y: box.minY)); ctx.addLine(to: CGPoint(x: box.minX + CGFloat(i) * side, y: box.maxY)) }
        for i in 0...Int(down) { ctx.move(to: CGPoint(x: box.minX, y: box.minY + CGFloat(i) * side)); ctx.addLine(to: CGPoint(x: box.maxX, y: box.minY + CGFloat(i) * side)) }
        ctx.strokePath()
    }
}

nonisolated extension Page {
    /// The distance between the rows one writes on, or nil on a page without any.
    var rows: CGFloat? {
        if let known { return known.isRuling ? distance(own: known.spacing) : nil }
        return switch paper {
        case .lined, .cornell: distance(own: PaperRenderer.lineSpacing)
        case .grid, .dotted: distance(own: PaperRenderer.gridSpacing)
        case .blank: nil
        }
    }

    /// The width of the margin that is printed at the right, where a line begins.
    var printedMargin: CGFloat? {
        switch known {
        case .college, .narrowRule: narrow == true ? 48 : 104
        case .cornellGrid, .cornellDots: PaperRenderer.cueWidth
        case nil: paper == .cornell ? PaperRenderer.cueWidth : nil
        default: nil
        }
    }

    /// The width of the sheet it is printed on, in points of an inch. A slide's own size is
    /// printed as wide as an A4.
    var printedWidth: CGFloat {
        let sheet = PaperSize.of(size, named: named).map { $0.sheet.millimetres(sideways: $0.sideways) } ?? PaperSize.a4.millimetres(sideways: false)
        return sheet.width * 72 / 25.4
    }

    /// The part of the page a form lies in.
    var formRect: CGRect {
        let edge: CGFloat = narrow == true ? 20 : 40
        return CGRect(origin: .zero, size: size).insetBy(dx: edge, dy: edge)
    }
}

/// A part of a form. Rows are laid from the right, as Hebrew is read.
nonisolated indirect enum FormBlock {
    enum Inside { case empty, lines, grid, dots }

    /// How high a part of a stack is, or how wide a part of a row: in points, or a share of what is left.
    enum Room { case points(CGFloat), share(CGFloat) }

    /// The form's name at its head, and beside it things to fill in.
    case head(String, [String])
    /// Names with a line after each.
    case fields([String])
    /// A frame with its name at the head.
    case box(String, Inside)
    /// A frame that holds other parts.
    case frame(String, FormBlock)
    /// Boxes to tick, each with a line.
    case checks(String)
    /// Named columns, the first at the right, with their shares of the width; and named rows, or
    /// so many without a name.
    case table([(String, CGFloat)], rows: [String])
    case row([(Room, FormBlock)])
    case stack([(Room, FormBlock)])
    /// A name in the middle with branches to empty boxes around it.
    case branches
    /// So many frames for a picture, each with lines under it.
    case story(across: Int, down: Int)
    case space

    static func empty(_ count: Int) -> [String] { Array(repeating: "", count: count) }
}

/// Draws the parts of a form with the page's own colours.
nonisolated struct FormPen {
    let ctx: CGContext
    let weight: CGFloat
    let rule: UIColor
    let words: UIColor
    let quiet: UIColor
    /// The ground behind the names of a table's columns.
    let wash: UIColor

    static let gap: CGFloat = 16
    static let lineHeight: CGFloat = 30

    init(page: Page, ctx: CGContext, weight: CGFloat) {
        let dark = PaperTint.rgb(of: page.tint).map { PaperTint.lightness($0) < 0.45 } ?? page.paperColor.isDark
        (self.ctx, self.weight) = (ctx, weight)
        rule = dark ? UIColor(white: 1, alpha: 0.28) : UIColor(red: 0.30, green: 0.38, blue: 0.52, alpha: 0.42)
        words = dark ? UIColor(white: 1, alpha: 0.86) : UIColor(red: 0.16, green: 0.20, blue: 0.29, alpha: 1)
        quiet = dark ? UIColor(white: 1, alpha: 0.55) : UIColor(red: 0.30, green: 0.36, blue: 0.47, alpha: 0.85)
        wash = dark ? UIColor(white: 1, alpha: 0.07) : UIColor(red: 0.30, green: 0.42, blue: 0.66, alpha: 0.08)
    }

    // MARK: Words and lines

    enum Side { case start, middle, end }

    /// One line of words in the middle of the height of `rect`, made smaller when it does not fit.
    func text(_ string: String, in rect: CGRect, size: CGFloat, bold: Bool = false, color: UIColor? = nil, side: Side = .start) {
        guard !string.isEmpty, rect.width > 4 else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = .rightToLeft
        paragraph.alignment = switch side { case .start: .right; case .middle: .center; case .end: .left }
        paragraph.lineBreakMode = .byClipping
        func styled(_ size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [.font: UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
                                                            .foregroundColor: color ?? words, .paragraphStyle: paragraph])
        }
        var drawn = styled(size), needs = drawn.size()
        if needs.width > rect.width {
            drawn = styled(max(4, size * rect.width / needs.width * 0.98))
            needs = drawn.size()
        }
        UIGraphicsPushContext(ctx)
        drawn.draw(with: CGRect(x: rect.minX, y: rect.midY - needs.height / 2, width: rect.width, height: needs.height + 1),
                   options: [.usesLineFragmentOrigin], context: nil)
        UIGraphicsPopContext()
    }

    func width(_ string: String, size: CGFloat, bold: Bool = false) -> CGFloat {
        NSAttributedString(string: string, attributes: [.font: UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)]).size().width
    }

    func line(_ a: CGPoint, _ b: CGPoint, heavy: Bool = false) {
        ctx.setStrokeColor(rule.cgColor)
        ctx.setLineWidth((heavy ? 2 : 1) * weight)
        FormRenderer.line(ctx, a, b)
    }

    func frame(_ rect: CGRect, corner: CGFloat = 8) {
        ctx.setStrokeColor(rule.cgColor)
        ctx.setLineWidth(weight)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: min(corner, rect.width / 2, rect.height / 2), cornerHeight: min(corner, rect.width / 2, rect.height / 2), transform: nil))
        ctx.strokePath()
    }

    func fill(_ rect: CGRect, _ color: UIColor) {
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)
    }

    /// The ruling inside a frame. As many lines as fit, spread over the height.
    func fill(_ inside: FormBlock.Inside, in rect: CGRect) {
        switch inside {
        case .empty: break
        case .lines:
            let count = Int(rect.height / Self.lineHeight)
            guard count > 0 else { return }
            for i in 1...count {
                let y = rect.minY + rect.height * CGFloat(i) / CGFloat(count) - (i == count ? 8 : 0)
                line(CGPoint(x: rect.minX, y: y), CGPoint(x: rect.maxX, y: y))
            }
        case .grid, .dots:
            let step: CGFloat = 20
            ctx.saveGState()
            ctx.clip(to: rect)
            ctx.translateBy(x: rect.minX, y: rect.minY)
            ctx.setStrokeColor(rule.withAlphaComponent(0.22).cgColor)
            ctx.setFillColor(rule.cgColor)
            ctx.setLineWidth(weight)
            if inside == .grid { PaperRenderer.squares(every: step, in: ctx, size: rect.size) } else { PaperRenderer.dots(every: step, of: 2.5, in: ctx, size: rect.size) }
            ctx.restoreGState()
        }
    }

    // MARK: Parts

    func draw(_ block: FormBlock, in rect: CGRect) {
        guard rect.width > 0, rect.height > 0 else { return }
        switch block {
        case .space: break
        case .head(let title, let names):
            let wide = min(rect.width, width(title, size: 26, bold: true) + 2)
            text(title, in: CGRect(x: rect.maxX - wide, y: rect.minY, width: wide, height: rect.height), size: 26, bold: true)
            let left = rect.width - wide - 2 * Self.gap
            if !names.isEmpty, left > 80 { fields(names, in: CGRect(x: rect.minX, y: rect.minY, width: left, height: rect.height)) }
        case .fields(let names): fields(names, in: rect)
        case .box(let title, let inside): fill(inside, in: titled(title, rect))
        case .frame(let title, let block): draw(block, in: titled(title, rect))
        case .checks(let title):
            let room = titled(title, rect), count = max(1, Int(room.height / Self.lineHeight)), step = room.height / CGFloat(count)
            for i in 0..<count {
                let y = room.minY + step * CGFloat(i), side = min(15, step * 0.55)
                frame(CGRect(x: room.maxX - side, y: y + (step - side) / 2, width: side, height: side), corner: 3)
                line(CGPoint(x: room.minX, y: y + step - 5), CGPoint(x: room.maxX - side - 10, y: y + step - 5))
            }
        case .table(let columns, let rows): table(columns, rows, in: rect)
        case .row(let parts):
            var x = rect.maxX
            for (width, block) in Self.sizes(parts.map(\.0), in: rect.width).enumerated().map({ ($1, parts[$0].1) }) {
                draw(block, in: CGRect(x: x - width, y: rect.minY, width: width, height: rect.height))
                x -= width + Self.gap
            }
        case .stack(let parts):
            var y = rect.minY
            for (height, block) in Self.sizes(parts.map(\.0), in: rect.height).enumerated().map({ ($1, parts[$0].1) }) {
                draw(block, in: CGRect(x: rect.minX, y: y, width: rect.width, height: height))
                y += height + Self.gap
            }
        case .branches: branches(in: rect)
        case .story(let across, let down): story(across, down, in: rect)
        }
    }

    /// What each part gets of `length`, after the gaps between them and the fixed ones.
    static func sizes(_ rooms: [FormBlock.Room], in length: CGFloat) -> [CGFloat] {
        var fixed = gap * CGFloat(max(0, rooms.count - 1)), shares: CGFloat = 0
        for room in rooms {
            switch room {
            case .points(let points): fixed += points
            case .share(let share): shares += share
            }
        }
        let left = max(0, length - fixed)
        return rooms.map { room in
            switch room {
            case .points(let points): points
            case .share(let share): left * share / max(shares, 0.001)
            }
        }
    }

    /// A frame with its name, and the room that is left in it.
    private func titled(_ title: String, _ rect: CGRect) -> CGRect {
        frame(rect)
        guard !title.isEmpty else { return rect.insetBy(dx: 12, dy: 10) }
        text(title, in: CGRect(x: rect.minX + 12, y: rect.minY + 7, width: rect.width - 24, height: 22), size: 15, bold: true)
        return CGRect(x: rect.minX + 12, y: rect.minY + 32, width: rect.width - 24, height: max(0, rect.height - 38))
    }

    private func fields(_ names: [String], in rect: CGRect) {
        let each = (rect.width - Self.gap * CGFloat(names.count - 1)) / CGFloat(names.count)
        for (i, name) in names.enumerated() {
            let right = rect.maxX - CGFloat(i) * (each + Self.gap)
            let wide = min(each * 0.6, width(name, size: 15) + 2)
            text(name, in: CGRect(x: right - wide, y: rect.minY, width: wide, height: rect.height), size: 15, color: quiet)
            let y = rect.midY + 10
            line(CGPoint(x: right - each, y: y), CGPoint(x: right - wide - 8, y: y))
        }
    }

    private func table(_ columns: [(String, CGFloat)], _ rows: [String], in rect: CGRect) {
        let head: CGFloat = columns.contains { !$0.0.isEmpty } ? min(28, rect.height / 3) : 0
        fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: head), wash)
        frame(rect, corner: 0)
        let shares = columns.reduce(0) { $0 + $1.1 }
        var x = rect.maxX
        var first: CGFloat = 0
        for (i, column) in columns.enumerated() {
            let width = rect.width * column.1 / shares
            if i == 0 { first = width }
            text(column.0, in: CGRect(x: x - width + 2, y: rect.minY, width: width - 4, height: head), size: 13, bold: true, side: .middle)
            x -= width
            if i < columns.count - 1 { line(CGPoint(x: x, y: rect.minY), CGPoint(x: x, y: rect.maxY)) }
        }
        let step = (rect.height - head) / CGFloat(max(1, rows.count))
        for (i, name) in rows.enumerated() {
            let y = rect.minY + head + CGFloat(i) * step
            if y > rect.minY { line(CGPoint(x: rect.minX, y: y), CGPoint(x: rect.maxX, y: y)) }
            text(name, in: CGRect(x: rect.maxX - first + 4, y: y, width: first - 8, height: step), size: min(13, step * 0.7), color: quiet, side: .middle)
        }
    }

    private func branches(in rect: CGRect) {
        let middle = CGRect(x: rect.midX - 100, y: rect.midY - 44, width: 200, height: 88)
        let box = CGSize(width: min(190, rect.width * 0.27), height: min(96, rect.height * 0.17))
        for column in 0..<2 {
            for row in 0..<4 {
                let x = column == 0 ? rect.minX : rect.maxX - box.width
                let y = rect.minY + (rect.height - box.height) * CGFloat(row) / 3
                let leaf = CGRect(origin: CGPoint(x: x, y: y), size: box)
                let from = CGPoint(x: column == 0 ? leaf.maxX : leaf.minX, y: leaf.midY)
                let to = CGPoint(x: column == 0 ? middle.minX : middle.maxX, y: middle.minY + middle.height * (CGFloat(row) + 0.5) / 4)
                ctx.setStrokeColor(rule.cgColor)
                ctx.setLineWidth(1.5 * weight)
                ctx.move(to: from)
                ctx.addCurve(to: to, control1: CGPoint(x: (from.x + to.x) / 2, y: from.y), control2: CGPoint(x: (from.x + to.x) / 2, y: to.y))
                ctx.strokePath()
                frame(leaf, corner: 16)
            }
        }
        frame(middle, corner: 44)
        text("הנושא", in: CGRect(x: middle.minX, y: middle.minY + 6, width: middle.width, height: 20), size: 13, color: quiet, side: .middle)
    }

    private func story(_ across: Int, _ down: Int, in rect: CGRect) {
        let wide = (rect.width - Self.gap * CGFloat(across - 1)) / CGFloat(across), high = (rect.height - Self.gap * CGFloat(down - 1)) / CGFloat(down)
        for i in 0..<across * down {
            let x = rect.maxX - wide - CGFloat(i % across) * (wide + Self.gap), y = rect.minY + CGFloat(i / across) * (high + Self.gap)
            let words = min(high * 0.35, 96)
            let picture = CGRect(x: x, y: y, width: wide, height: high - words)
            frame(picture)
            text("\(i + 1)", in: CGRect(x: picture.maxX - 34, y: picture.minY + 4, width: 26, height: 20), size: 13, color: quiet)
            fill(.lines, in: CGRect(x: x, y: picture.maxY, width: wide, height: words))
        }
    }
}

/// The feel of paper: small specks or threads, drawn by the app from a fixed run of numbers, so
/// that a page looks the same each time.
nonisolated enum PaperTexture {
    private static let side = 192

    /// Shared by every reader: NSCache may be used from any thread at once.
    private nonisolated(unsafe) static let tiles = NSCache<NSString, CGImage>()

    static func draw(_ texture: PaperTint.Texture, in ctx: CGContext, size: CGSize) {
        guard let tile = tile(texture) else { return }
        ctx.saveGState()
        ctx.clip(to: CGRect(origin: .zero, size: size))
        for x in stride(from: 0, to: size.width, by: CGFloat(side)) {
            for y in stride(from: 0, to: size.height, by: CGFloat(side)) {
                ctx.draw(tile, in: CGRect(x: x, y: y, width: CGFloat(side), height: CGFloat(side)))
            }
        }
        ctx.restoreGState()
    }

    /// One tile that meets itself at every side.
    static func tile(_ texture: PaperTint.Texture) -> CGImage? {
        let key = "\(texture)" as NSString
        if let made = tiles.object(forKey: key) { return made }
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        /// The next number of a xorshift run, from 0 to 1.
        func next() -> CGFloat {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return CGFloat(seed % 10_000) / 10_000
        }
        let edge = CGFloat(side)
        func specks(_ count: Int, _ size: ClosedRange<CGFloat>, dark: CGFloat, light: CGFloat) {
            for _ in 0..<count {
                let white = next() < 0.4, wide = size.lowerBound + next() * (size.upperBound - size.lowerBound)
                ctx.setFillColor(UIColor(white: white ? 1 : 0.25, alpha: (white ? light : dark) * next()).cgColor)
                ctx.fillEllipse(in: CGRect(x: next() * (edge - wide), y: next() * (edge - wide), width: wide, height: wide))
            }
        }
        switch texture {
        case .grain: specks(5_000, 0.8...1.6, dark: 0.07, light: 0.5)
        case .coarse: specks(9_000, 0.8...2.2, dark: 0.22, light: 0.6)
        case .flecks: specks(260, 1.2...3, dark: 0.45, light: 0)
        case .weave:
            // Threads that climb, over threads that lie: the side is a whole number of both.
            for i in stride(from: CGFloat(-side), to: edge, by: 4) {
                ctx.setStrokeColor(UIColor(white: 1, alpha: 0.05 + 0.10 * CGFloat(Int(i / 4 + edge) % 3) / 3).cgColor)
                ctx.setLineWidth(1.2)
                ctx.move(to: CGPoint(x: i, y: 0)); ctx.addLine(to: CGPoint(x: i + edge, y: edge))
                ctx.strokePath()
            }
            for y in stride(from: CGFloat(0), to: edge, by: 3) {
                ctx.setStrokeColor(UIColor(white: 0, alpha: 0.10).cgColor)
                ctx.setLineWidth(0.8)
                ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: edge, y: y))
                ctx.strokePath()
            }
        }
        guard let made = ctx.makeImage() else { return nil }
        tiles.setObject(made, forKey: key)
        return made
    }
}
