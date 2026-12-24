import PDFKit
import PencilKit
import UIKit

/// A page as it looks: its paper, its slide, its typed text and pictures, its ink. The screen,
/// the thumbnails and the PDF export all draw a page here, so they always match. Everything is
/// in page space, with the origin at the top left, and may be called off the main actor.
///
/// `elements` are the page's text and pictures and `media` the folder its pictures are in
/// (`NotebookStore.mediaFolder`). A page that has none is drawn as it was before there were any.
nonisolated enum PageImage {
    /// Paper, slide, elements and ink. The ink is a picture at twice the page's size; text is
    /// drawn as text, so in a PDF it can be selected and searched.
    /// ponytail: raster ink. Draw the strokes as paths if an exported PDF is zoomed or printed large.
    /// `packing` is for a file that has to be light: how its pictures are packed.
    static func draw(_ page: Page, ink: PKDrawing, source: PDFDocument?, elements: [PageElement] = [], media: URL? = nil,
                     packing: Packing? = nil, in ctx: CGContext) {
        draw(page, ink: ink, source: source, elements: elements, media: media, packing: packing, in: ctx, inkScale: packing?.ink ?? 2)
    }

    /// Pixels for each point of the page, in the page's pictures and in its ink, and how
    /// tightly the pictures are packed.
    struct Packing: Sendable {
        let pictures: CGFloat, quality: CGFloat, ink: CGFloat

        /// The picture with no more pixels than it needs at `size`, as a JPEG, which a PDF keeps
        /// as it is. One that can be seen through stays so, and only loses pixels. `weight` is what
        /// the picture weighs as it is: flat colours are lighter as they are than as a JPEG.
        func pack(_ image: UIImage, at size: CGSize, weight: Int = .max) -> UIImage {
            let has = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
            guard has.width > 0, has.height > 0 else { return image }
            let part = min(1, max(size.width / has.width, size.height / has.height) * pictures)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = image.cgImage?.isOpaque ?? false
            guard format.opaque || part < 1 else { return image } // nothing to take off it
            let small = CGSize(width: max(1, (has.width * part).rounded()), height: max(1, (has.height * part).rounded()))
            let drawn = UIGraphicsImageRenderer(size: small, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: small)) }
            guard format.opaque, let data = drawn.jpegData(compressionQuality: quality) else { return drawn }
            guard data.count < weight else { return image }
            guard let provider = CGDataProvider(data: data as CFData),
                  let packed = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return drawn }
            return UIImage(cgImage: packed)
        }
    }

    /// The page as a picture `width` points wide.
    static func image(_ page: Page, ink: PKDrawing, source: PDFDocument?, elements: [PageElement] = [], media: URL? = nil,
                      width: CGFloat, scale: CGFloat) -> UIImage {
        let zoom = width / page.size.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let size = CGSize(width: width, height: (page.size.height * zoom).rounded())
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            // The picture's height is rounded to whole points: paper under the last row too.
            context.cgContext.setFillColor(page.paperColor.fill.cgColor)
            context.cgContext.fill(CGRect(origin: .zero, size: size))
            context.cgContext.scaleBy(x: zoom, y: zoom)
            // The ink at the picture's own pixels: a thumbnail needs no more.
            draw(page, ink: ink, source: source, elements: elements, media: media, in: context.cgContext, inkScale: zoom * scale)
        }
    }

    /// Paper, slide and elements, without ink: what lies behind the canvas on screen. A picture
    /// made of this is good for one `Page.elementsRevision`.
    static func drawBackground(_ page: Page, source: PDFDocument?, elements: [PageElement] = [], media: URL? = nil,
                               packing: Packing? = nil, in ctx: CGContext) {
        PaperRenderer.draw(page.paper, color: page.paperColor, in: ctx, size: page.size, spacing: page.lineSpacing)
        drawSlide(of: page, source: source, in: ctx)
        guard !elements.isEmpty else { return }
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        for element in PageElements.pile(elements) where element.tape == nil { draw(element, on: page.paperColor, media: media, packing: packing, in: ctx) }
    }

    /// One element, turned as it is, in the current context: its place is the page's own.
    static func draw(_ element: PageElement, on paper: PaperColor, media: URL?, packing: Packing? = nil, in ctx: CGContext) {
        let frame = element.frame
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if element.angle != 0 {
            ctx.translateBy(x: frame.midX, y: frame.midY)
            ctx.rotate(by: element.angle * .pi / 180)
            ctx.translateBy(x: -frame.midX, y: -frame.midY)
        }
        switch element.kind {
        case .text(let text):
            if let note = text.note {
                let ground = UIBezierPath(roundedRect: frame, cornerRadius: Thing.noteCorner)
                UIColor.note(note, dark: paper.isDark).setFill()
                ground.fill()
                UIColor.noteEdge(dark: paper.isDark).setStroke()
                ground.stroke()
            }
            // The box's height is not a bound: a text is never cut where its box ends.
            if let letters = element.laidLetters(dark: paper.isDark) { letters.layout.draw(at: letters.at) }
        case .picture(let picture):
            let whole = ElementGeometry.whole(frame, crop: picture.crop)
            if let media, let image = Self.picture(named: picture.file, in: media) {
                if picture.crop != nil { ctx.clip(to: frame) }
                if picture.mirrored == true {
                    ctx.translateBy(x: 2 * frame.midX, y: 0)
                    ctx.scaleBy(x: -1, y: 1)
                }
                (packing?.pack(image, at: whole.size, weight: Self.weight(of: picture.file, in: media)) ?? image).draw(in: whole)
            } else {
                // The file is not there: its place is shown, so that it is not taken for nothing.
                paper.rule.setFill()
                UIRectFill(frame)
            }
        case .shape(let shape):
            let letters = element.laidLetters(dark: paper.isDark)
            ctx.saveGState()
            if let gap = element.gap {
                // The line stops at its letters, whatever paper is under them.
                ctx.addRect(frame.union(gap).insetBy(dx: -PageElement.farthest, dy: -PageElement.farthest))
                ctx.addRect(gap)
                ctx.clip(using: .evenOdd)
            }
            shape.draw(in: frame, ink: { colour($0, dark: paper.isDark).cgColor }, on: ctx)
            ctx.restoreGState()
            if let letters { letters.layout.draw(at: letters.at) }
        case .tape(let tape): tape.draw(in: frame, on: ctx)
        case .unknown: break
        }
    }

    /// The colour a text is drawn in. Kept as it looks on light paper; on dark paper it is
    /// turned as PencilKit turns ink, so black writing is white there.
    static func colour(_ rgba: [CGFloat], dark: Bool) -> UIColor {
        let part = { (i: Int) in rgba.indices.contains(i) ? rgba[i] : (i == 3 ? 1 : 0) }
        let colour = UIColor(red: part(0), green: part(1), blue: part(2), alpha: part(3))
        return dark ? PKInkingTool.convertColor(colour, from: .light, to: .dark) : colour
    }

    /// What a PNG weighs, which is about what a PDF makes of it. A PDF opens up other kinds, so
    /// their files say nothing about it.
    private static func weight(of file: String, in media: URL) -> Int {
        guard file.hasSuffix(".png") else { return .max }
        return (try? media.appending(path: URL(fileURLWithPath: file).lastPathComponent).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
    }

    /// A picture from the notebook's media. A file is named by the hash of its bytes, so it
    /// never changes under its name; the system drops entries when memory is short.
    /// ponytail: decoded whole, also for a small picture of the page; read it at the size
    /// drawn (ImageIO) if a page strip of photographs is slow.
    static func picture(named file: String, in media: URL) -> UIImage? {
        let url = media.appending(path: URL(fileURLWithPath: file).lastPathComponent)
        if let kept = pictures.object(forKey: url as NSURL) { return kept }
        guard let image = UIImage(contentsOfFile: url.path(percentEncoded: false)) else { return nil }
        pictures.setObject(image, forKey: url as NSURL)
        return image
    }

    /// Shared by every reader: NSCache may be used from any thread at once.
    private nonisolated(unsafe) static let pictures = NSCache<NSURL, UIImage>()

    private static func drawSlide(of page: Page, source: PDFDocument?, in ctx: CGContext) {
        guard let background = page.background, let slide = source?.page(at: background.pageIndex) else { return }
        guard let place = background.placing(of: slide) else { return }
        let rect = background.slideRect
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.setFillColor(UIColor.white.cgColor) // a PDF page is white where it draws nothing
        ctx.fill(rect)
        // PDF space starts at the bottom left. Drawn as a PDF page, so it stays sharp at any zoom
        // and stays vector in an export.
        ctx.concatenate(place)
        slide.draw(with: .cropBox, to: ctx)
        ctx.restoreGState()
    }

    private static func draw(_ page: Page, ink: PKDrawing, source: PDFDocument?, elements: [PageElement], media: URL?,
                             packing: Packing? = nil, in ctx: CGContext, inkScale: CGFloat) {
        drawBackground(page, source: source, elements: elements, media: media, packing: packing, in: ctx)
        // A strip that covers part of the page covers the writing too.
        defer { for tape in PageElements.pile(elements) where tape.tape != nil { draw(tape, on: page.paperColor, media: nil, in: ctx) } }
        guard !ink.strokes.isEmpty else { return }
        let rect = CGRect(origin: .zero, size: page.size)
        var picture = UIImage()
        // On dark paper PencilKit turns black ink white, as on screen.
        UITraitCollection(userInterfaceStyle: page.paperColor.isDark ? .dark : .light).performAsCurrent {
            picture = ink.image(from: rect, scale: inkScale)
        }
        UIGraphicsPushContext(ctx)
        picture.draw(in: rect)
        UIGraphicsPopContext()
    }
}

extension PageBackground {
    /// From the slide as it is read in its own file (upright, its origin at the bottom left) to
    /// where it lies on the page, with the quarter turns the student gave it.
    nonisolated func placing(of slide: PDFPage) -> CGAffineTransform? {
        let box = slide.bounds(for: .cropBox)
        // A page its file turns a quarter is as wide as it was tall.
        let size = slide.rotation % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
        guard size.width > 0, size.height > 0 else { return nil }
        let (w, h, rect) = (size.width, size.height, slideRect)
        switch (turn ?? 0) % 4 {
        case 1: return CGAffineTransform(a: 0, b: rect.height / w, c: rect.width / h, d: 0, tx: rect.minX, ty: rect.minY)
        case 2: return CGAffineTransform(a: -rect.width / w, b: 0, c: 0, d: rect.height / h, tx: rect.maxX, ty: rect.minY)
        case 3: return CGAffineTransform(a: 0, b: -rect.height / w, c: -rect.width / h, d: 0, tx: rect.maxX, ty: rect.maxY)
        default: return CGAffineTransform(a: rect.width / w, b: 0, c: 0, d: -rect.height / h, tx: rect.minX, ty: rect.maxY)
        }
    }
}

nonisolated extension PageElement {
    /// Its letters as they are set, and the corner their first line starts from, before it is turned.
    func laidLetters(dark: Bool = false) -> (layout: TextLayout, at: CGPoint)? {
        guard let letters else { return nil }
        let room = room, layout = TextLayout(letters, width: room.width, dark: dark)
        return (layout, CGPoint(x: room.minX, y: shape == nil ? room.minY : room.midY - layout.height / 2))
    }

    /// Farther than a line's width or its arrow heads reach out of its frame.
    static let farthest: CGFloat = 200

    /// Where a line is not drawn: behind the letters on it.
    var gap: CGRect? {
        guard shape?.isLine == true, let letters, let laid = laidLetters() else { return nil }
        let wide = laid.layout.widthOnOneLineEach ?? room.width
        let x = room.minX + (room.width - wide) * (ElementGeometry.anchor(of: letters) + 1) / 2
        return CGRect(x: x, y: laid.at.y, width: wide, height: laid.layout.height).insetBy(dx: -4, dy: 0)
    }
}

/// A typed text as it is laid out in a box `width` wide: its lines start at the side the text
/// says, and Hebrew, English and digits in one line take their places by the rules of
/// two-directional text. The box that edits the text shows it by the same rules (the same
/// font, no padding at the sides), so nothing moves when the editing ends.
nonisolated struct TextLayout {
    private let storage: NSTextStorage
    private let manager = NSLayoutManager()
    private let container: NSTextContainer

    init(_ text: TextBody, width: CGFloat, dark: Bool = false) {
        storage = NSTextStorage(attributedString: Self.styled(text, dark: dark))
        container = NSTextContainer(size: CGSize(width: max(1, width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    /// How the text is set: the system's font at the text's size, its colour, and lines that
    /// start at its side and lie where the student put them.
    static func attributes(_ text: TextBody, dark: Bool = false) -> [NSAttributedString.Key: Any] {
        [.font: UIFont.systemFont(ofSize: text.size), .foregroundColor: PageImage.colour(text.colour, dark: dark),
         .paragraphStyle: paragraph(text)]
    }

    private static func paragraph(_ text: TextBody, indent: CGFloat = 0) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = text.rightToLeft ? .rightToLeft : .leftToRight
        paragraph.alignment = switch text.alignment ?? (text.rightToLeft ? .right : .left) {
        case .right: .right
        case .middle: .center
        case .left: .left
        }
        paragraph.headIndent = indent
        return paragraph
    }

    static func bold(_ size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .bold) }

    /// The text with everything it has: bold and underlined letters, and in a list the lines
    /// under each other and not under the mark.
    static func styled(_ text: TextBody, dark: Bool = false) -> NSAttributedString {
        let styled = NSMutableAttributedString(string: text.string, attributes: attributes(text, dark: dark))
        for range in TextBody.ranges(text.bold, in: styled.length) { styled.addAttribute(.font, value: bold(text.size), range: range) }
        for range in TextBody.ranges(text.underlined, in: styled.length) {
            styled.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        }
        for line in TextList.lines(of: text.string) {
            guard let mark = TextList.mark(of: line.text) else { continue }
            if mark.list == .checks {
                styled.addAttribute(.font, value: checkFont(text.size), range: NSRange(location: line.start, length: 1))
            }
            let width = styled.attributedSubstring(from: NSRange(location: line.start, length: mark.length)).size().width
            styled.addAttribute(.paragraphStyle, value: paragraph(text, indent: width),
                                range: NSRange(location: line.start, length: line.text.utf16.count))
        }
        return styled
    }

    /// A box to tick, as a sign in the text's colour: by itself the system may put a coloured
    /// little picture in its place.
    private static func checkFont(_ size: CGFloat) -> UIFont { UIFont(name: "AppleSymbols", size: size * 1.2) ?? .systemFont(ofSize: size) }

    /// The parts of `styled` that are bold, and those that are underlined: `styled` read back.
    static func spans(of styled: NSAttributedString) -> (bold: [TextBody.Span], underlined: [TextBody.Span]) {
        var bold: [TextBody.Span] = [], underlined: [TextBody.Span] = []
        /// Two parts that touch are one.
        func add(_ range: NSRange, to spans: inout [TextBody.Span]) {
            if let last = spans.last, last.start + last.length == range.location { spans[spans.count - 1].length += range.length } else {
                spans.append(TextBody.Span(start: range.location, length: range.length))
            }
        }
        styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attributes, range, _ in
            if let font = attributes[.font] as? UIFont, font.fontDescriptor.symbolicTraits.contains(.traitBold) { add(range, to: &bold) }
            if attributes[.underlineStyle] as? Int ?? 0 != 0 { add(range, to: &underlined) }
        }
        return (bold, underlined)
    }

    /// The width its widest line takes, for a box that ends where its text does; nil when a
    /// line goes on in the next one, so that the box's width is part of how the text looks.
    var widthOnOneLineEach: CGFloat? {
        manager.ensureLayout(for: container)
        var lines = 0, width: CGFloat = 0
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { _, used, _, _, _ in
            lines += 1
            width = max(width, used.width)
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

    /// The height the lines take, for a box that grows with its text.
    var height: CGFloat {
        manager.ensureLayout(for: container)
        return manager.usedRect(for: container).height.rounded(.up)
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

/// The PDFs open on the main actor, by file. A source is named by the hash of its bytes, so a
/// file never changes under its name. The system drops entries when memory is short.
private let openSources = NSCache<NSURL, PDFDocument>()

extension NotebookStore {
    /// The PDF behind a notebook's slide pages: `<notebook>/sources/<source>`. Nil when the
    /// file is missing or is not a PDF. For the main actor; a reader elsewhere opens its own.
    func sourceDocument(notebook: UUID, source: String) -> PDFDocument? {
        let url = sourceURL(notebook: notebook, source: source)
        if let open = openSources.object(forKey: url as NSURL) { return open }
        guard let document = PDFDocument(url: url) else { return nil }
        openSources.setObject(document, forKey: url as NSURL)
        return document
    }
}
