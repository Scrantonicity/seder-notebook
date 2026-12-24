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
        /// as it is. One that can be seen through stays so, and only loses pixels.
        func pack(_ image: UIImage, at size: CGSize) -> UIImage {
            let has = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
            guard has.width > 0, has.height > 0 else { return image }
            let part = min(1, max(size.width / has.width, size.height / has.height) * pictures)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = image.cgImage.map { [.none, .noneSkipFirst, .noneSkipLast].contains($0.alphaInfo) } ?? false
            let small = CGSize(width: max(1, (has.width * part).rounded()), height: max(1, (has.height * part).rounded()))
            let drawn = UIGraphicsImageRenderer(size: small, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: small)) }
            guard format.opaque, let data = drawn.jpegData(compressionQuality: quality), let provider = CGDataProvider(data: data as CFData),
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
        PaperRenderer.draw(page.paper, color: page.paperColor, in: ctx, size: page.size)
        drawSlide(of: page, source: source, in: ctx)
        guard !elements.isEmpty else { return }
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        // The lowest first; two at one height in the order they were put on the page.
        for (_, element) in elements.enumerated().sorted(by: { ($0.element.z, $0.offset) < ($1.element.z, $1.offset) }) {
            switch element.kind {
            case .text(let text):
                // The box's height is not a bound: a text is never cut where its box ends.
                TextLayout(text, width: element.frame.width, dark: page.paperColor.isDark).draw(at: element.frame.origin)
            case .picture(let picture):
                if let image = media.flatMap({ Self.picture(named: picture.file, in: $0) }) {
                    (packing?.pack(image, at: element.frame.size) ?? image).draw(in: element.frame)
                } else {
                    // The file is not there: its place is shown, so that it is not taken for nothing.
                    page.paperColor.rule.setFill()
                    UIRectFill(element.frame)
                }
            }
        }
    }

    /// The colour a text is drawn in. Kept as it looks on light paper; on dark paper it is
    /// turned as PencilKit turns ink, so black writing is white there.
    static func colour(_ rgba: [CGFloat], dark: Bool) -> UIColor {
        let part = { (i: Int) in rgba.indices.contains(i) ? rgba[i] : (i == 3 ? 1 : 0) }
        let colour = UIColor(red: part(0), green: part(1), blue: part(2), alpha: part(3))
        return dark ? PKInkingTool.convertColor(colour, from: .light, to: .dark) : colour
    }

    /// A picture from the notebook's media. A file is named by the hash of its bytes, so it
    /// never changes under its name; the system drops entries when memory is short.
    /// ponytail: decoded whole, also for a small picture of the page; read it at the size
    /// drawn (ImageIO) if a page strip of photographs is slow.
    private static func picture(named file: String, in media: URL) -> UIImage? {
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
        let box = slide.bounds(for: .cropBox)
        // The size the slide is seen at: a page turned a quarter is as wide as it was tall.
        let size = slide.rotation % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
        guard size.width > 0, size.height > 0 else { return }
        let rect = background.slideRect
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.setFillColor(UIColor.white.cgColor) // a PDF page is white where it draws nothing
        ctx.fill(rect)
        // PDF space starts at the bottom left. Drawn as a PDF page, so it stays sharp at any zoom
        // and stays vector in an export.
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: rect.width / size.width, y: -rect.height / size.height)
        slide.draw(with: .cropBox, to: ctx)
        ctx.restoreGState()
    }

    private static func draw(_ page: Page, ink: PKDrawing, source: PDFDocument?, elements: [PageElement], media: URL?,
                             packing: Packing? = nil, in ctx: CGContext, inkScale: CGFloat) {
        drawBackground(page, source: source, elements: elements, media: media, packing: packing, in: ctx)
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

/// A typed text as it is laid out in a box `width` wide: its lines start at the side the text
/// says, and Hebrew, English and digits in one line take their places by the rules of
/// two-directional text. The box that edits the text shows it by the same rules (the same
/// font, no padding at the sides), so nothing moves when the editing ends.
nonisolated struct TextLayout {
    private let storage: NSTextStorage
    private let manager = NSLayoutManager()
    private let container: NSTextContainer

    init(_ text: TextBody, width: CGFloat, dark: Bool = false) {
        storage = NSTextStorage(string: text.string, attributes: Self.attributes(text, dark: dark))
        container = NSTextContainer(size: CGSize(width: max(1, width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    /// How the text is set: the system's font at the text's size, its colour, and lines that
    /// start, and are flush, at its side.
    static func attributes(_ text: TextBody, dark: Bool = false) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = text.rightToLeft ? .rightToLeft : .leftToRight
        paragraph.alignment = text.rightToLeft ? .right : .left
        return [.font: UIFont.systemFont(ofSize: text.size), .foregroundColor: PageImage.colour(text.colour, dark: dark),
                .paragraphStyle: paragraph]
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
