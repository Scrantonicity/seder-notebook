import PDFKit
import PencilKit
import UIKit

/// A page as it looks: its paper, its slide, its ink. The screen, the thumbnails and the PDF
/// export all draw a page here, so they always match. Everything is in page space, with the
/// origin at the top left, and may be called off the main actor.
nonisolated enum PageImage {
    /// Paper, slide and ink. The ink is a picture at twice the page's size.
    /// ponytail: raster ink. Draw the strokes as paths if an exported PDF is zoomed or printed large.
    static func draw(_ page: Page, ink: PKDrawing, source: PDFDocument?, in ctx: CGContext) {
        draw(page, ink: ink, source: source, in: ctx, inkScale: 2)
    }

    /// The page as a picture `width` points wide.
    static func image(_ page: Page, ink: PKDrawing, source: PDFDocument?, width: CGFloat, scale: CGFloat) -> UIImage {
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
            draw(page, ink: ink, source: source, in: context.cgContext, inkScale: zoom * scale)
        }
    }

    /// Paper and slide, without ink: what lies behind the canvas on screen.
    static func drawBackground(_ page: Page, source: PDFDocument?, in ctx: CGContext) {
        PaperRenderer.draw(page.paper, color: page.paperColor, in: ctx, size: page.size)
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

    private static func draw(_ page: Page, ink: PKDrawing, source: PDFDocument?, in ctx: CGContext, inkScale: CGFloat) {
        drawBackground(page, source: source, in: ctx)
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
