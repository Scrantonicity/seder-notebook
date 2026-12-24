import CoreGraphics
import CoreText
import Foundation

/// A formula as it is drawn: one path, so it is as sharp in a PDF and under a pinch as letters
/// are. It always runs from the left, and `ascent` and `descent` are from the line it stands on.
nonisolated struct FormulaLayout: @unchecked Sendable { // a CGPath that is made once does not change
    /// Up is up here; whoever draws on a page turns it over.
    let path: CGPath
    let width, ascent, descent: CGFloat

    /// `alone`: on a line of its own, where sums and fractions have the room to be large.
    init(_ formula: Formula, size: CGFloat, alone: Bool) {
        let box = Setter(size: size).box(formula.root, alone ? .display : .text)
        // Never lower than a line of letters: an empty part would leave nothing to hold.
        (path, width, ascent, descent) = (box.path, max(box.width, 1), max(box.ascent, size * 0.7), max(box.descent, size * 0.2))
    }

    /// Draws it with the left end of its line at `point` of a page whose y goes down.
    func draw(at point: CGPoint, colour: CGColor, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: point.x, y: point.y)
        context.scaleBy(x: 1, y: -1)
        context.addPath(path)
        context.setFillColor(colour)
        context.fillPath()
        context.restoreGState()
    }
}

private nonisolated struct Box {
    var width: CGFloat = 0, ascent: CGFloat = 0, descent: CGFloat = 0
    /// How far its last sign leans out over what stands above and after it.
    var lean: CGFloat = 0
    var path = CGMutablePath()

    var height: CGFloat { ascent + descent }

    /// Puts `box` with its left end at `x`, its line `y` over this one's.
    mutating func add(_ box: Box, x: CGFloat, y: CGFloat = 0) {
        path.addPath(box.path, transform: CGAffineTransform(translationX: x, y: y))
        width = max(width, x + box.width)
        ascent = max(ascent, box.ascent + y)
        descent = max(descent, box.descent - y)
    }

    func scaled(_ x: CGFloat, _ y: CGFloat) -> Box {
        let box = Box(width: width * x, ascent: ascent * y, descent: descent * y, lean: lean * x)
        box.path.addPath(path, transform: CGAffineTransform(scaleX: x, y: y))
        return box
    }
}

/// The rules of setting mathematics, after those TeX made known: what is larger, what stands
/// where, and how much room there is between two signs.
private nonisolated struct Setter {
    enum Style: Int { case display, text, script, small
        var inScript: Style { self == .display || self == .text ? .script : .small }
        var part: Style { switch self { case .display: .text; case .text: .script; default: .small } }
        var scale: CGFloat { switch self { case .display, .text: 1; case .script: 0.72; case .small: 0.55 } }
    }

    let size: CGFloat

    private func em(_ style: Style) -> CGFloat { size * style.scale }
    private func axis(_ style: Style) -> CGFloat { em(style) * 0.258 }
    private func rule(_ style: Style) -> CGFloat { max(0.5, em(style) * 0.055) }

    // MARK: Letters

    /// Letters as the system sets them, with a font that has each of them.
    private func letters(_ string: String, _ size: CGFloat, words: Bool = false) -> Box {
        let font = Self.font(size, words: words)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        var box = Box()
        var (up, down): (CGFloat, CGFloat) = (0, 0)
        box.width = CGFloat(CTLineGetTypographicBounds(line, &up, &down, nil))
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard let used = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] else { continue }
            let own = used as! CTFont // what a run says its font is, is a font
            if (CTFontCopyPostScriptName(own) as String) == "LastResort" { return plain(string, size) ?? box }
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &places)
            for (glyph, place) in zip(glyphs, places) {
                guard let path = CTFontCreatePathForGlyph(own, glyph, nil) else { continue }
                box.path.addPath(path, transform: CGAffineTransform(translationX: place.x, y: place.y))
            }
        }
        let bounds = box.path.boundingBoxOfPath
        guard !bounds.isNull else { return box }
        (box.ascent, box.descent) = (max(0, bounds.maxY), max(0, -bounds.minY))
        box.lean = max(0, bounds.maxX - box.width)
        return box
    }

    /// An iPad without a font for mathematics still has the letters themselves.
    private func plain(_ string: String, _ size: CGFloat) -> Box? {
        let plain = string.applyingTransform(StringTransform("NFKD"), reverse: false) ?? string
        return plain == string ? nil : letters(plain, size, words: true)
    }

    private static func font(_ size: CGFloat, words: Bool) -> CTFont {
        CTFontCreateWithName((words ? "STIXTwoText" : "STIXTwoMath-Regular") as CFString, size, nil)
    }

    // MARK: Parts

    func box(_ node: Formula.Node, _ style: Style) -> Box {
        switch node {
        case .sign(let sign, _): return letters(sign, em(style))
        case .words(let words): return letters(words, em(style), words: true)
        case .space(let part): return Box(width: part * em(style))
        case .row(let parts): return row(parts, style)
        case .fraction(let over, let under, let line, let size):
            return fraction(over, under, line: line, size == .asAround ? style : size == .large ? .display : .text)
        case .root(let inside, let index): return root(inside, index, style)
        case .large(let sign, _): return large(sign, style)
        case .scripts(let base, let below, let above, let limits):
            return limits && style == .display || limits && !Self.isNamed(base) ? stacked(base, below, above, style) : scripts(base, below, above, style)
        case .fenced(let opening, let inside, let closing): return fenced(opening, inside, closing, style)
        case .table(let rows, let kind): return table(rows, kind, style)
        case .accent(let sign, let inside): return accent(sign, inside, style)
        case .line(let inside, let above):
            var made = box(inside, style)
            let thick = rule(style), gap = 3 * thick
            let y = above ? made.ascent + gap : -made.descent - gap - thick
            made.path.addRect(CGRect(x: 0, y: y, width: made.width, height: thick))
            if above { made.ascent += gap + thick } else { made.descent += gap + thick }
            return made
        }
    }

    /// Within a line of letters the limits of a sum stand beside it, so the line keeps its height.
    private static func isNamed(_ node: Formula.Node) -> Bool {
        switch node { case .large, .words: true; default: false }
    }

    private func kind(_ node: Formula.Node) -> Formula.Kind? {
        switch node {
        case .sign(_, let kind): kind
        case .words, .large: .function
        case .scripts(let base, _, _, _): kind(base) ?? .letter
        case .space: nil
        default: .letter
        }
    }

    private func row(_ parts: [Formula.Node], _ style: Style) -> Box {
        var made = Box(), x: CGFloat = 0
        var last: Formula.Kind?
        var kinds = parts.map(kind)
        for at in kinds.indices where kinds[at] == .operation {
            // A sign of its number and not between two: `-1`, `(-x`, `= -2`.
            let before = kinds[..<at].last { $0 != nil } ?? nil, after = kinds[(at + 1)...].first { $0 != nil } ?? nil
            if [nil, .operation, .relation, .opening, .comma, .function].contains(before) || [nil, .relation, .closing, .comma].contains(after) { kinds[at] = .letter }
        }
        for (part, kind) in zip(parts, kinds) {
            if let last, let kind { x += room(last, kind, style) * em(style) }
            let box = box(part, style)
            made.add(box, x: x)
            x += box.width
            // Words end where they end: before a sign that is no bracket there is a little room.
            if let kind { last = kind }
            made.lean = max(0, x + box.lean - max(x, 0))
        }
        made.width = max(0, x)
        return made
    }

    private func room(_ left: Formula.Kind, _ right: Formula.Kind, _ style: Style) -> CGFloat {
        let tight = style == .script || style == .small
        let (thin, middle, thick): (CGFloat, CGFloat, CGFloat) = (3 / 18, tight ? 0 : 4 / 18, tight ? 0 : 5 / 18)
        return switch (left, right) {
        case (.relation, .relation): 0
        case (.relation, .closing), (.relation, .comma), (.opening, _): 0
        case (.relation, _), (_, .relation): left == .comma ? thin : thick
        case (.operation, _), (_, .operation): middle
        case (.function, .opening), (.function, .closing), (.function, .comma): 0
        case (.function, _), (.letter, .function), (.closing, .function): thin
        case (.comma, _): tight ? 0 : thin
        default: 0
        }
    }

    private func fraction(_ over: Formula.Node, _ under: Formula.Node, line: Bool, _ style: Style) -> Box {
        let top = box(over, style.part), bottom = box(under, style.part)
        let thick = rule(style), middle = axis(style), side = em(style) * 0.12
        let gap = (style == .display ? 3 : 1.6) * thick
        let width = max(top.width, bottom.width) + 2 * thick
        var made = Box()
        made.add(top, x: side + (width - top.width) / 2, y: middle + thick / 2 + gap + top.descent)
        made.add(bottom, x: side + (width - bottom.width) / 2, y: middle - thick / 2 - gap - bottom.ascent)
        if line { made.path.addRect(CGRect(x: side, y: middle - thick / 2, width: width, height: thick)) }
        made.width = width + 2 * side
        return made
    }

    private func root(_ inside: Formula.Node, _ index: Formula.Node?, _ style: Style) -> Box {
        let body = box(inside, style), thick = rule(style), em = em(style)
        let gap = style == .display ? thick + em * 0.12 : 1.6 * thick
        let top = max(body.ascent, em * 0.45) + gap, bottom = -max(body.descent, em * 0.05) - gap * 0.4
        let height = top - bottom, sign = em * 0.5 + min(height * 0.06, em * 0.25)
        var made = Box(), start: CGFloat = 0
        if let index {
            let small = box(index, .small), lift = bottom + height * 0.55
            start = max(0, small.width - sign * 0.45)
            made.add(small, x: max(0, sign * 0.45 - small.width), y: lift + small.descent)
        }
        // The tick, the thick stroke down, the thin one up, and the line over all that is inside.
        let ink = CGMutablePath()
        func stroke(_ points: [(CGFloat, CGFloat)], _ width: CGFloat) {
            let line = CGMutablePath()
            line.addLines(between: points.map { CGPoint(x: start + sign * $0.0, y: $0.1) })
            ink.addPath(line.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .miter, miterLimit: 10))
        }
        let knee = bottom + min(height * 0.5, em * 0.62)
        stroke([(0, knee - em * 0.06), (0.24, knee)], thick)
        stroke([(0.2, knee + thick * 0.2), (0.52, bottom)], thick * 1.9)
        stroke([(0.5, bottom), (0.97, top + thick / 2), (1.02, top + thick / 2)], thick)
        ink.addRect(CGRect(x: start + sign, y: top, width: body.width + em * 0.08, height: thick))
        made.path.addPath(ink)
        made.add(body, x: start + sign)
        made.width = start + sign + body.width + em * 0.1
        made.ascent = max(made.ascent, top + thick + em * 0.05)
        made.descent = max(made.descent, -bottom + thick)
        return made
    }

    private func large(_ sign: String, _ style: Style) -> Box {
        let bends = "∫∬∭∮∯".contains(sign)
        let glyph = letters(sign, em(style) * (style == .display ? bends ? 1.75 : 1.45 : 1.1))
        var made = Box()
        made.add(glyph, x: 0, y: axis(style) - (glyph.ascent - glyph.descent) / 2)
        (made.width, made.lean) = (glyph.width, bends ? em(style) * (style == .display ? 0.28 : 0.16) : 0)
        return made
    }

    private func scripts(_ base: Formula.Node, _ below: Formula.Node?, _ above: Formula.Node?, _ style: Style) -> Box {
        var made = box(base, style)
        let em = em(style), small = style.inScript
        // Beside one letter they stand at the height of a letter; beside what is higher, at its ends.
        let isLetter = if case .sign = base { true } else if case .row([]) = base { true } else { false }
        let lean = made.lean, width = made.width
        let high = above.map { box($0, small) }, low = below.map { box($0, small) }
        var up = max(isLetter ? 0 : made.ascent - em * 0.28, em * (style == .display ? 0.41 : 0.36), (high?.descent ?? 0) + em * 0.12)
        var down = max(isLetter ? 0 : made.descent + em * 0.1, em * (high == nil ? 0.16 : 0.25), (low?.ascent ?? 0) - em * 0.38)
        if let high, let low {
            let short = 4 * rule(style) - ((up - high.descent) - (low.ascent - down))
            if short > 0 { (up, down) = (up + short / 2, down + short / 2) }
        }
        let bends = if case .large(_, false) = base { true } else { false }
        if let high { made.add(high, x: width + (bends ? 0 : lean) + em * 0.04, y: up) }
        if let low { made.add(low, x: width - (bends ? lean : 0) + em * 0.02, y: -down) }
        made.width += em * 0.05
        made.lean = 0
        return made
    }

    private func stacked(_ base: Formula.Node, _ below: Formula.Node?, _ above: Formula.Node?, _ style: Style) -> Box {
        var body = box(base, style)
        let high = above.map { box($0, style.inScript) }, low = below.map { box($0, style.inScript) }
        let gap = em(style) * 0.14, width = max(body.width, high?.width ?? 0, low?.width ?? 0)
        // An arrow is as long as what is written along it.
        if case .sign(let sign, _) = base, "⟶⟵".contains(sign), body.width > 0 { body = body.scaled(width / body.width, 1) }
        var made = Box()
        made.add(body, x: (width - body.width) / 2)
        if let high { made.add(high, x: (width - high.width) / 2, y: body.ascent + gap + high.descent) }
        if let low { made.add(low, x: (width - low.width) / 2, y: -body.descent - gap - low.ascent) }
        made.width = width
        return made
    }

    private func accent(_ sign: String, _ inside: Formula.Node, _ style: Style) -> Box {
        var made = box(inside, style)
        let em = em(style), body = made.width
        if sign == "¯" { return box(.line(inside, above: true), style) }
        var mark = letters(sign, em * (sign == "→" || sign == "←" ? 0.62 : 1))
        let seen = mark.path.boundingBoxOfPath
        guard !seen.isNull, seen.width > 0 else { return made }
        // Over more than a letter an arrow and a hat are as wide as what they stand over.
        let wide = "→←ˆ˜".contains(sign) && body > seen.width * 1.3 ? body / seen.width : 1
        if wide > 1 { mark = mark.scaled(wide, sign == "ˆ" || sign == "˜" ? min(wide, 1.6) : 1) }
        let shown = mark.path.boundingBoxOfPath
        let tilt = if case .sign = inside { em * 0.05 } else { CGFloat(0) } // a slanted letter's top is to its right
        let x = (body - shown.width) / 2 - shown.minX + tilt, y = max(made.ascent, em * 0.44) + em * 0.07 - shown.minY
        made.path.addPath(mark.path, transform: CGAffineTransform(translationX: x, y: y))
        made.ascent = y + shown.maxY
        return made
    }

    private func table(_ rows: [[Formula.Node]], _ kind: Formula.Table, _ style: Style) -> Box {
        let inner: Style = kind == .pairs ? style : style == .display ? .text : style
        let boxes = rows.map { $0.map { box($0, inner) } }, em = em(style)
        let across = boxes.map(\.count).max() ?? 0
        let widths = (0..<across).map { column in boxes.map { $0.indices.contains(column) ? $0[column].width : 0 }.max() ?? 0 }
        let ups = boxes.map { max(em * 0.7, $0.map(\.ascent).max() ?? 0) }, downs = boxes.map { max(em * 0.25, $0.map(\.descent).max() ?? 0) }
        let gap = em * 0.3, height = zip(ups, downs).reduce(0) { $0 + $1.0 + $1.1 } + gap * CGFloat(boxes.count - 1)
        var made = Box(), y = axis(style) + height / 2
        for (row, parts) in boxes.enumerated() {
            y -= ups[row]
            var x: CGFloat = 0
            for (column, part) in parts.enumerated() {
                let free = widths[column] - part.width
                let from: CGFloat = switch kind {
                case .middle: free / 2
                case .left: 0
                case .pairs: across == 1 || column.isMultiple(of: 2) ? free : 0
                }
                made.add(part, x: x + (across == 1 && kind == .pairs ? free / 2 : from), y: y)
                x += widths[column] + (kind == .pairs ? column.isMultiple(of: 2) ? em * 0.28 : em * 1.5 : em)
            }
            y -= downs[row] + gap
        }
        made.width = widths.reduce(0, +) + (0..<max(0, across - 1)).reduce(0) { $0 + (kind == .pairs ? $1.isMultiple(of: 2) ? em * 0.28 : em * 1.5 : em) }
        return made
    }

    // MARK: Brackets

    private func fenced(_ opening: String, _ inside: Formula.Node, _ closing: String, _ style: Style) -> Box {
        let body = box(inside, style), middle = axis(style), em = em(style)
        let reach = max(body.ascent - middle, body.descent + middle, em * 0.36) + em * 0.04
        var made = Box(), x: CGFloat = 0
        func add(_ sign: String) {
            guard !sign.isEmpty else { return x += em * 0.1 }
            let box = fence(sign, reach, style)
            made.add(box, x: x)
            x += box.width
        }
        add(opening)
        made.add(body, x: x)
        x += body.width
        add(closing)
        made.width = x
        return made
    }

    /// A bracket that reaches as far over the middle of the line as under it. Its strokes keep
    /// their width however high it is, as far as its shape lets them.
    private func fence(_ sign: String, _ reach: CGFloat, _ style: Style) -> Box {
        let em = em(style), middle = axis(style), thick = max(rule(style) * 1.15, 0.6)
        var made = Box()
        (made.ascent, made.descent) = (middle + reach, reach - middle)
        let (top, bottom) = (middle + reach, middle - reach)
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) { made.path.addRect(CGRect(x: x, y: y, width: width, height: height)) }
        let side = em * 0.09
        switch sign {
        case "|", "‖":
            bar(side, bottom, thick, 2 * reach)
            if sign == "‖" { bar(side + thick + em * 0.11, bottom, thick, 2 * reach) }
            made.width = 2 * side + thick + (sign == "‖" ? thick + em * 0.11 : 0)
        case "[", "]", "⌊", "⌋", "⌈", "⌉":
            let arm = em * 0.2, left = "[⌊⌈".contains(sign), x = left ? side * 1.3 : side * 0.6
            bar(left ? x : x + arm - thick, bottom, thick, 2 * reach)
            if "[]⌈⌉".contains(sign) { bar(x, top - thick, arm, thick) }
            if "[]⌊⌋".contains(sign) { bar(x, bottom, arm, thick) }
            made.width = arm + side * 1.9
        default:
            let glyph = letters(sign, em), seen = glyph.path.boundingBoxOfPath
            guard !seen.isNull, seen.height > 0 else { return made }
            let tall = 2 * reach / seen.height, wide = min(max(1, tall.squareRoot()), 1.7)
            made.path.addPath(glyph.path, transform: CGAffineTransform(translationX: 0, y: middle).scaledBy(x: wide, y: tall).translatedBy(x: 0, y: -seen.midY))
            made.width = glyph.width * wide
        }
        return made
    }
}
