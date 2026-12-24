import UIKit

nonisolated extension NSAttributedString.Key {
    /// What the letters and the lines of a text being typed have, as `TextBody` says it: read back
    /// from here, and not guessed from a font.
    static let look = NSAttributedString.Key("study.seder.notebook.look")
    static let line = NSAttributedString.Key("study.seder.notebook.line")
}

/// The room a formula takes in its line. What is seen of it is drawn by the lines (`TextGroundManager`)
/// as a path, so it stays sharp in a PDF; a picture in its place would not.
nonisolated final class FormulaAttachment: NSTextAttachment {
    let formula: FormulaLayout

    init(_ formula: FormulaLayout, said: String) {
        self.formula = formula
        super.init(data: nil, ofType: nil)
        accessibilityLabel = said
    }

    required init?(coder: NSCoder) { nil }

    override func attachmentBounds(for container: NSTextContainer?, proposedLineFragment line: CGRect, glyphPosition: CGPoint, characterIndex: Int) -> CGRect {
        // One wider than its box is as large as fits.
        let by = min(1, max(1, line.width) / formula.width)
        return CGRect(x: 0, y: -formula.descent * by, width: formula.width * by, height: (formula.ascent + formula.descent) * by)
    }

    override func image(forBounds bounds: CGRect, textContainer: NSTextContainer?, characterIndex: Int) -> UIImage? { Self.nothing }
    private static let nothing = UIImage()
}

/// What lies behind the letters of a line of its own kind: a bar beside words that are quoted, a
/// ground under code. One for the page and for the box that types, so both look the same.
nonisolated final class TextGroundManager: NSLayoutManager {
    var dark = false
    /// How large the letters of code are, whose lines are numbered at their side; nil: no code.
    var counts: CGFloat?

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        if let counts { number(size: counts, at: origin) }
        if let storage = textStorage, let container = textContainers.first, let context = UIGraphicsGetCurrentContext() {
            let letters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            storage.enumerateAttribute(.line, in: letters) { value, range, _ in
                guard let line = value as? TextBody.Line, line.style == .quote || line.style == .code else { return }
                var rows = CGRect.null
                enumerateLineFragments(forGlyphRange: glyphRange(forCharacterRange: range, actualCharacterRange: nil)) { row, _, _, _, _ in
                    rows = rows.union(row)
                }
                guard !rows.isNull else { return }
                let side = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
                let right = side?.baseWritingDirection == .rightToLeft
                let deep = CGFloat(line.indent) * TextBody.Line.step
                context.saveGState()
                if line.style == .quote {
                    let x = right ? container.size.width - deep - TextLook.quoteBar : deep
                    context.setFillColor(TextLook.quiet(dark: dark, 0.55).cgColor)
                    context.fill(CGRect(x: x, y: rows.minY, width: TextLook.quoteBar, height: rows.height).offsetBy(dx: origin.x, dy: origin.y))
                } else {
                    context.setFillColor(TextLook.quiet(dark: dark, 0.07).cgColor)
                    context.fill(CGRect(x: 0, y: rows.minY, width: container.size.width, height: rows.height).offsetBy(dx: origin.x, dy: origin.y))
                }
                context.restoreGState()
            }
        }
        super.drawBackground(forGlyphRange: glyphs, at: origin)
    }

    private func number(size: CGFloat, at origin: CGPoint) {
        guard let string = textStorage?.string else { return }
        let has: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedDigitSystemFont(ofSize: size * TextLook.codeNumber, weight: .regular),
                                                  .foregroundColor: TextLook.quiet(dark: dark, 0.5)]
        let end = TextLook.codeGutter(size) - size * TextLook.codeNumber
        for (place, line) in TextList.lines(of: string).enumerated() {
            let row = line.start < string.utf16.count ? lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: line.start), effectiveRange: nil) : extraLineFragmentRect
            let number = NSAttributedString(string: "\(place + 1)", attributes: has), room = number.size()
            if row.height > 0 { number.draw(at: CGPoint(x: origin.x + end - room.width, y: origin.y + row.midY - room.height / 2)) }
        }
    }

    override func drawGlyphs(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        super.drawGlyphs(forGlyphRange: glyphs, at: origin)
        guard let storage = textStorage, let context = UIGraphicsGetCurrentContext() else { return }
        storage.enumerateAttribute(.attachment, in: characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)) { value, range, _ in
            guard let formula = (value as? FormulaAttachment)?.formula else { return }
            let glyph = glyphIndexForCharacter(at: range.location), size = attachmentSize(forGlyphAt: glyph)
            guard size.width > 0 else { return }
            let row = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil), place = location(forGlyphAt: glyph), by = size.width / formula.width
            context.saveGState()
            // Its place is the foot of its room, which is under the line the letters stand on by the
            // part of it that hangs there.
            context.translateBy(x: origin.x + row.minX + place.x, y: origin.y + row.minY + place.y - formula.descent * by)
            context.scaleBy(x: by, y: by)
            formula.draw(at: .zero, colour: (storage.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? UIColor ?? .black).cgColor, in: context)
            context.restoreGState()
        }
    }
}

/// A typed text as it is laid out in a box `width` wide: its lines start at the side the text
/// says, and Hebrew, English and digits in one line take their places by the rules of
/// two-directional text. The box that edits the text shows it by the same rules (the same
/// font, no padding at the sides), so nothing moves when the editing ends.
nonisolated struct TextLayout {
    private let storage: NSTextStorage
    private let manager = TextGroundManager()
    private let container: NSTextContainer
    /// Whether every line lies as the text does, so that a narrower box moves none of them.
    private let isEven: Bool

    init(_ text: TextBody, width: CGFloat, dark: Bool = false) {
        storage = NSTextStorage(attributedString: Self.styled(text, dark: dark))
        container = NSTextContainer(size: CGSize(width: max(1, width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.exclusionPaths = text.gaps
        isEven = text.lines.values.allSatisfy { $0.rightToLeft == nil && $0.alignment == nil && $0.style != .code }
        manager.dark = dark
        manager.counts = text.code == nil ? nil : text.size
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    // MARK: How a text is set

    /// How letters are set: their font at their size, their colour, and lines that start at their
    /// side and lie where the student put them.
    static func attributes(_ text: TextBody, _ look: TextBody.Look = .init(), _ line: TextBody.Line = .init(), dark: Bool = false) -> [NSAttributedString.Key: Any] {
        let size = look.size ?? text.size(of: line)
        var made: [NSAttributedString.Key: Any] = [.font: font(text, look, line), .paragraphStyle: paragraph(text, line)]
        made[.foregroundColor] = look.link != nil && look.colour == nil ? TextLook.link(dark: dark) : PageImage.colour(look.colour ?? text.colour, dark: dark)
        if look != TextBody.Look() { made[.look] = look }
        if line != TextBody.Line() { made[.line] = line }
        if look.underlined || look.link != nil { made[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if look.struck { made[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        // Hebrew letters have no slanted font of their own: all are slanted the same way.
        if look.italic { made[.obliqueness] = TextLook.slant }
        if let script = look.script { made[.baselineOffset] = size * (script == .above ? 0.35 : -0.15) }
        if let behind = look.behind { made[.backgroundColor] = PageImage.ground(behind, dark: dark) }
        else if look.code { made[.backgroundColor] = TextLook.quiet(dark: dark, 0.09) }
        return made
    }

    static func font(_ text: TextBody, _ look: TextBody.Look = .init(), _ line: TextBody.Line = .init()) -> UIFont {
        let size = (look.size ?? text.size(of: line)) * (look.script == nil ? 1 : TextLook.script)
        let bold = look.bold || line.style?.isBold == true
        if look.code || line.style == .code || text.code != nil { return .monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular) }
        if let family = look.font ?? text.font, let font = font(family: family, size: size, bold: bold) { return font }
        return .systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    /// Nil when the family is not on this iPad: the system's font stands in for it.
    static func font(family: String, size: CGFloat, bold: Bool = false) -> UIFont? {
        let names = UIFont.fontNames(forFamilyName: family)
        guard !names.isEmpty else { return nil }
        let plain = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: family]), size: size)
        return bold ? plain.fontDescriptor.withSymbolicTraits(.traitBold).map { UIFont(descriptor: $0, size: size) } ?? plain : plain
    }

    private static func paragraph(_ text: TextBody, _ line: TextBody.Line = .init(), indent: CGFloat = 0) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        // Code is read from the left, whatever is around it.
        let right = line.style == .code || text.code != nil ? false : line.rightToLeft ?? text.rightToLeft
        paragraph.baseWritingDirection = right ? .rightToLeft : .leftToRight
        let own = line.alignment ?? (line.rightToLeft == nil && line.style != .code ? text.alignment : nil)
        paragraph.alignment = switch own ?? (right ? .right : .left) {
        case .right: .right
        case .middle: .center
        case .left: .left
        }
        let deep = CGFloat(line.indent) * TextBody.Line.step + (line.style == .quote ? TextBody.Line.step : line.style == .code ? TextLook.codeInset : 0)
            + (text.code == nil ? 0 : TextLook.codeGutter(text.size))
        (paragraph.firstLineHeadIndent, paragraph.headIndent) = (deep, deep + indent)
        if let spacing = line.spacing, spacing > 1 { paragraph.lineSpacing = ((spacing - 1) * font(text, .init(), line).lineHeight).rounded() }
        return paragraph
    }

    /// The text with everything it has: the look of its letters and its lines, and in a list the
    /// rows under each other and not under the mark.
    static func styled(_ text: TextBody, dark: Bool = false) -> NSAttributedString {
        let styled = NSMutableAttributedString(string: text.string, attributes: attributes(text, dark: dark))
        let runs = text.runs
        for (place, line) in TextList.lines(of: text.string).enumerated() {
            let own = text.lines[place] ?? TextBody.Line(), letters = line.text.utf16.count
            // The end of the line is of the line.
            let all = NSRange(location: line.start, length: min(letters + 1, styled.length - line.start))
            if own != TextBody.Line() { styled.setAttributes(attributes(text, own, dark: dark), range: all) }
            for run in runs {
                let part = NSIntersectionRange(NSRange(location: run.start, length: run.length), all)
                guard part.length > 0 else { continue }
                styled.setAttributes(attributes(text, run.look, own, dark: dark), range: part)
                if let latex = run.look.formula { set(latex, in: part, of: styled, size: run.look.size ?? text.size(of: own), line: line.text) }
            }
            guard text.code == nil, let mark = TextList.mark(of: line.text) else { continue }
            if mark.list == .checks {
                styled.addAttribute(.font, value: checkFont(text.size(of: own)), range: NSRange(location: line.start, length: 1))
            }
            let width = styled.attributedSubstring(from: NSRange(location: line.start, length: mark.length)).size().width
                - CGFloat(own.indent) * TextBody.Line.step
            styled.addAttribute(.paragraphStyle, value: paragraph(text, own, indent: max(0, width)), range: NSRange(location: line.start, length: letters))
        }
        for mark in text.code?.marks(in: text.string) ?? [] { styled.addAttribute(.foregroundColor, value: TextLook.code(mark.mark, dark: dark), range: mark.range) }
        return styled
    }

    /// The letters of `range` that stand for a formula have its room; by itself in its line it is larger.
    private static func set(_ latex: String, in range: NSRange, of styled: NSMutableAttributedString, size: CGFloat, line: String) {
        let alone = line.dropFirst(TextList.mark(of: line)?.length ?? 0).trimmingCharacters(in: .whitespaces) == Formula.mark
        guard let formula = FormulaLayout.of(latex, size: size, alone: alone) else { return }
        for at in range.location..<NSMaxRange(range) where (styled.string as NSString).character(at: at) == 0xFFFC {
            styled.addAttribute(.attachment, value: FormulaAttachment(formula, said: latex), range: NSRange(location: at, length: 1))
        }
    }

    private static func attributes(_ text: TextBody, _ line: TextBody.Line, dark: Bool) -> [NSAttributedString.Key: Any] {
        attributes(text, TextBody.Look(), line, dark: dark)
    }

    /// A box to tick, as a sign in the text's colour: by itself the system may put a coloured
    /// little picture in its place.
    private static func checkFont(_ size: CGFloat) -> UIFont { UIFont(name: "AppleSymbols", size: size * 1.2) ?? .systemFont(ofSize: size) }

    /// `styled` read back: what its letters have.
    static func spans(of styled: NSAttributedString) -> (bold: [TextBody.Span], underlined: [TextBody.Span], looks: [TextBody.Run]) {
        var runs: [TextBody.Run] = []
        styled.enumerateAttribute(.look, in: NSRange(location: 0, length: styled.length)) { value, range, _ in
            guard let look = value as? TextBody.Look else { return }
            guard look.formula != nil else { return runs.append(TextBody.Run(start: range.location, length: range.length, look: look)) }
            // Letters that were typed by a formula are none, whatever they took from it.
            for at in range.location..<NSMaxRange(range) {
                var own = look
                if (styled.string as NSString).character(at: at) != 0xFFFC { own.formula = nil }
                if own != TextBody.Look() { runs.append(TextBody.Run(start: at, length: 1, look: own)) }
            }
        }
        var body = TextBody(string: styled.string)
        body.take(runs)
        return (body.bold, body.underlined, body.looks)
    }

    /// `styled` read back: what its lines have. `last`: the one after the last end of a line, which
    /// has no letter to carry it.
    static func lines(of styled: NSAttributedString, last: TextBody.Line) -> [Int: TextBody.Line] {
        var lines: [Int: TextBody.Line] = [:]
        for (place, line) in TextList.lines(of: styled.string).enumerated() {
            let own = line.start < styled.length ? styled.attribute(.line, at: line.start, effectiveRange: nil) as? TextBody.Line : last
            if let own, own != TextBody.Line() { lines[place] = own }
        }
        return lines
    }

    // MARK: How it lies

    /// The width its widest line takes, for a box that ends where its text does; nil when a
    /// line goes on in the next one, so that the box's width is part of how the text looks.
    var widthOnOneLineEach: CGFloat? { isEven ? widestLine : nil }

    /// The same where some lines lie at another side than the rest, for a box whose ground is seen:
    /// it closes in on them, and they come nearer to each other.
    var widestLine: CGFloat? {
        guard container.exclusionPaths.isEmpty else { return nil }
        manager.ensureLayout(for: container)
        var lines = 0, width: CGFloat = 0
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { [storage, manager] _, used, _, glyphs, _ in
            lines += 1
            let at = manager.characterIndexForGlyph(at: glyphs.location)
            let deep = at < storage.length ? (storage.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle)?.firstLineHeadIndent ?? 0 : 0
            width = max(width, used.width + deep)
        }
        let string = storage.string
        let paragraphs = string.components(separatedBy: "\n").count - (string.hasSuffix("\n") || string.isEmpty ? 1 : 0)
        return lines == paragraphs ? width.rounded(.up) + 1 : nil
    }

    /// Where in the text the box to tick is that lies at `point` of the text's own space, or
    /// within `reach` of it.
    func check(at point: CGPoint, reach: CGFloat) -> Int? {
        TextList.lines(of: storage.string).first { line in
            TextList.mark(of: line.text)?.list == .checks
                && rect(of: NSRange(location: line.start, length: 1)).insetBy(dx: -reach, dy: 0).contains(point)
        }?.start
    }

    /// The letter under `point`; nil beside the letters.
    func letter(at point: CGPoint) -> Int? {
        guard storage.length > 0 else { return nil }
        let glyph = manager.glyphIndex(for: point, in: container)
        guard manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(point) else { return nil }
        return manager.characterIndexForGlyph(at: glyph)
    }

    /// The height the lines take, for a box that grows with its text.
    var height: CGFloat {
        manager.ensureLayout(for: container)
        return manager.usedRect(for: container).height.rounded(.up)
    }

    /// The letter that starts the first line which ends below `height`; the text's length when that
    /// is the empty line after its last end. Nil: all of it ends above. One line always stays.
    func cut(at height: CGFloat) -> Int? {
        manager.ensureLayout(for: container)
        var cut: Int?, lines = 0
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { [manager] _, used, _, glyphs, stop in
            lines += 1
            guard lines > 1, used.maxY > height + 0.5 else { return }
            cut = manager.characterIndexForGlyph(at: glyphs.location)
            stop.pointee = true
        }
        guard cut == nil, lines > 0, manager.extraLineFragmentRect.height > 0, manager.extraLineFragmentRect.maxY > height + 0.5 else { return cut }
        return storage.length
    }

    /// The lines as they lie, each with its letters. The empty one after the last end has none.
    var rows: [(box: CGRect, letters: NSRange)] {
        manager.ensureLayout(for: container)
        var rows: [(box: CGRect, letters: NSRange)] = []
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { [manager] _, used, _, glyphs, _ in
            rows.append((used, manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)))
        }
        return rows
    }

    /// Where the characters in `range` (of the text as UTF-16) lie, in the box's own space.
    /// As a selection of them would be marked; over several lines, the rectangle around all of it.
    func rect(of range: NSRange) -> CGRect {
        var around = CGRect.null
        manager.enumerateEnclosingRects(forGlyphRange: manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil),
                                        withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
            around = around.union(rect)
        }
        return around
    }

    /// Draws the text with the box's top left corner at `origin`, in the current context.
    func draw(at origin: CGPoint) {
        let glyphs = manager.glyphRange(for: container)
        manager.drawBackground(forGlyphRange: glyphs, at: origin)
        manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
    }
}

nonisolated extension TextBody.Ground {
    /// Draws what lies under the text, over the whole of `box`.
    func draw(in box: CGRect, dark: Bool, on context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let corner = square == true ? 0 : Thing.noteCorner
        context.addPath(UIBezierPath(roundedRect: box, cornerRadius: corner).cgPath)
        context.clip()
        if let colour {
            context.setFillColor(PageImage.ground(colour, dark: dark).cgColor)
            context.fill(box)
        }
        let step = TextLook.groundStep
        context.setStrokeColor(TextLook.quiet(dark: dark, 0.2).cgColor)
        context.setFillColor(TextLook.quiet(dark: dark, 0.35).cgColor)
        context.setLineWidth(0.5)
        if pattern == .lines || pattern == .grid {
            for y in stride(from: box.minY + step, to: box.maxY, by: step) { context.strokeLineSegments(between: [CGPoint(x: box.minX, y: y), CGPoint(x: box.maxX, y: y)]) }
        }
        if pattern == .grid {
            for x in stride(from: box.minX + step, to: box.maxX, by: step) { context.strokeLineSegments(between: [CGPoint(x: x, y: box.minY), CGPoint(x: x, y: box.maxY)]) }
        }
        if pattern == .dots {
            for y in stride(from: box.minY + step, to: box.maxY, by: step) {
                for x in stride(from: box.minX + step, to: box.maxX, by: step) { context.fillEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)) }
            }
        }
        context.addPath(UIBezierPath(roundedRect: box.insetBy(dx: 0.25, dy: 0.25), cornerRadius: corner).cgPath)
        context.setStrokeColor(UIColor.noteEdge(dark: dark).cgColor)
        context.strokePath()
    }
}

// MARK: - Letters from elsewhere

nonisolated extension TextBody {
    /// The letters of `range` by themselves, with all they have.
    func part(_ range: NSRange) -> TextBody {
        var part = self
        let range = NSIntersectionRange(range, NSRange(location: 0, length: string.utf16.count))
        part.string = (string as NSString).substring(with: range)
        part.take(runs.compactMap { run in
            let inside = NSIntersectionRange(NSRange(location: run.start, length: run.length), range)
            return inside.length > 0 ? Run(start: inside.location - range.location, length: inside.length, look: run.look) : nil
        })
        let first = lines(in: range).lowerBound
        part.lines = Dictionary(uniqueKeysWithValues: lines.filter { lines(in: range).contains($0.key) }.map { ($0.key - first, $0.value) })
        return part
    }

    /// What another app's styled letters have that a page can keep.
    init(styled: NSAttributedString) {
        // A picture among the letters is not one of them; a space keeps the places of the rest.
        self.init(string: styled.string.replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: Formula.mark, with: " "))
        var runs: [Run] = []
        styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { has, range, _ in
            var look = Look()
            if let font = has[.font] as? UIFont {
                let traits = font.fontDescriptor.symbolicTraits
                (look.bold, look.italic, look.code) = (traits.contains(.traitBold), traits.contains(.traitItalic), traits.contains(.traitMonoSpace))
            }
            look.underlined = has[.underlineStyle] as? Int ?? 0 != 0
            look.struck = has[.strikethroughStyle] as? Int ?? 0 != 0
            if let raised = has[.superscript] as? Int ?? (has[.baselineOffset] as? Double).map({ $0 > 0 ? 1 : $0 < 0 ? -1 : 0 }), raised != 0 { look.script = raised > 0 ? .above : .below }
            if let link = has[.link] { look.link = (link as? URL)?.absoluteString ?? link as? String }
            if let behind = (has[.backgroundColor] as? UIColor)?.parts, behind[3] > 0, behind[0...2] != [1, 1, 1] { look.behind = behind }
            // Black and white are how a page of the other app looks, and not a colour of the letters.
            if look.link == nil, let colour = (has[.foregroundColor] as? UIColor)?.parts, Set(colour[0...2]).count > 1 { look.colour = colour }
            if look != Look() { runs.append(Run(start: range.location, length: range.length, look: look)) }
        }
        take(runs)
    }

    /// Styled letters that were copied, here or in another app; nil when there are none.
    init?(from board: UIPasteboard) {
        if let own = board.data(forPasteboardType: "study.seder.notebook.text"), let text = try? JSONDecoder().decode(TextBody.self, from: own) {
            self = text
            return
        }
        for (type, kind) in [("com.apple.flat-rtfd", NSAttributedString.DocumentType.rtfd), ("public.rtf", .rtf)] {
            if let data = board.data(forPasteboardType: type), let styled = Self.read(data, kind) {
                self.init(styled: styled)
                return
            }
        }
        return nil
    }

    static func read(_ data: Data, _ kind: NSAttributedString.DocumentType) -> NSAttributedString? {
        try? NSAttributedString(data: data, options: [.documentType: kind], documentAttributes: nil)
    }
}

private nonisolated extension NSAttributedString.Key {
    static let superscript = NSAttributedString.Key("NSSuperScript")
}

nonisolated extension UIColor {
    /// Red, green, blue and how solid it is, as a page keeps a colour.
    var parts: [CGFloat] {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 1)
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue, alpha].map { (min(max(0, $0), 1) * 1000).rounded() / 1000 }
    }
}
