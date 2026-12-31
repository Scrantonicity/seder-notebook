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
    /// Paper, slide, elements and ink; of a board, its `part(of:)` alone. Text is drawn as text, so in a
    /// PDF it can be selected and searched. With `strokes` the ink is drawn stroke by stroke, for a file
    /// (`draw(strokesOf:)`); without, it is one picture at twice the page's size.
    /// `packing` is for a file that has to be light: how its pictures are packed.
    static func draw(_ page: Page, ink: PKDrawing, source: PDFDocument?, elements: [PageElement] = [], media: URL? = nil,
                     packing: Packing? = nil, strokes: Bool, in ctx: CGContext) {
        draw(page, ink: ink, source: source, elements: elements, media: media, packing: packing, strokes: strokes, in: ctx, inkScale: 2,
             part: part(of: page, ink: ink, elements: elements))
    }

    /// Pixels for each point of the page in the page's pictures, and how tightly they are packed.
    /// The ink is never packed.
    struct Packing: Sendable {
        let pictures: CGFloat, quality: CGFloat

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
        let part = part(of: page, ink: ink, elements: elements, sheet: page.size)
        let zoom = width / part.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let size = CGSize(width: width, height: (part.height * zoom).rounded())
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            // The picture's height is rounded to whole points: paper under the last row too.
            context.cgContext.setFillColor(page.ground.cgColor)
            context.cgContext.fill(CGRect(origin: .zero, size: size))
            context.cgContext.scaleBy(x: zoom, y: zoom)
            // The ink at the picture's own pixels: a thumbnail needs no more.
            draw(page, ink: ink, source: source, elements: elements, media: media, in: context.cgContext, inkScale: zoom * scale, part: part)
        }
    }

    /// The part of the page that is drawn: all of it, and of a board what is written on.
    static func part(of page: Page, ink: PKDrawing, elements: [PageElement], sheet: CGSize? = nil) -> CGRect {
        page.isBoard ? Board.part(ink: ink, elements: elements, sheet: sheet) : CGRect(origin: .zero, size: page.size)
    }

    /// Paper, slide and elements, without ink: what lies behind the canvas on screen. A picture
    /// made of this is good for one `Page.elementsRevision`. `part` is the part of a board to draw.
    static func drawBackground(_ page: Page, source: PDFDocument?, elements: [PageElement] = [], media: URL? = nil,
                               packing: Packing? = nil, in ctx: CGContext, part: CGRect? = nil) {
        if page.isBoard {
            PaperRenderer.draw(board: page, in: part ?? CGRect(origin: .zero, size: page.size), scale: hypot(ctx.ctm.a, ctx.ctm.b), on: ctx)
        } else {
            PaperRenderer.draw(page, in: ctx)
        }
        drawSlide(of: page, source: source, in: ctx)
        guard !elements.isEmpty else { return }
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        for element in PageElements.pile(elements) where element.tape == nil { draw(element, on: page.paperColor, media: media, packing: packing, in: ctx) }
    }

    /// One element, turned as it is, in the current context: its place is the page's own.
    static func draw(_ element: PageElement, on paper: PaperColor, media: URL?, packing: Packing? = nil, in ctx: CGContext) {
        guard !element.isHidden else { return }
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
                TextBody.Ground(pattern: text.ground?.pattern).draw(in: frame, dark: paper.isDark, on: ctx)
                UIColor.noteEdge(dark: paper.isDark).setStroke()
                ground.stroke()
            } else {
                text.ground?.draw(in: frame, dark: paper.isDark, on: ctx)
            }
            text.draw(in: frame, dark: paper.isDark, on: ctx)
        case .picture(let picture): picture.draw(in: frame, media: media, paper: paper, packing: packing, on: ctx)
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
    static func weight(of file: String, in media: URL) -> Int {
        guard file.hasSuffix(".png") else { return .max }
        return (try? media.appending(path: URL(fileURLWithPath: file).lastPathComponent).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
    }

    /// A colour under letters, chosen on light paper: on dark paper it keeps its kind and is as
    /// dark as the paper asks, or the light letters on it could not be read.
    static func ground(_ rgba: [CGFloat], dark: Bool) -> UIColor {
        let colour = Self.colour(rgba, dark: false)
        guard dark else { return colour }
        var (hue, much, light, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 1)
        colour.getHue(&hue, saturation: &much, brightness: &light, alpha: &alpha)
        // What is seen through is dim already.
        return UIColor(hue: hue, saturation: min(1, much * 1.6), brightness: alpha < 1 ? light : light * 0.38, alpha: alpha)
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
        ctx.saveGState()
        ctx.concatenate(place)
        slide.draw(with: .cropBox, to: ctx)
        ctx.restoreGState()
        if page.night == true {
            // Light and dark change over, and the slide's ground is the page's own.
            ctx.setBlendMode(.difference)
            ctx.fill(rect)
            ctx.setBlendMode(.lighten)
            ctx.setFillColor(page.ground.cgColor)
            ctx.fill(rect)
        }
        ctx.restoreGState()
    }

    private static func draw(_ page: Page, ink: PKDrawing, source: PDFDocument?, elements: [PageElement], media: URL?,
                             packing: Packing? = nil, strokes: Bool = false, in ctx: CGContext, inkScale: CGFloat, part: CGRect) {
        ctx.translateBy(x: -part.minX, y: -part.minY)
        drawBackground(page, source: source, elements: elements, media: media, packing: packing, in: ctx, part: part)
        // A strip that covers part of the page covers the writing too.
        defer { for tape in PageElements.pile(elements) where tape.tape != nil { draw(tape, on: page.paperColor, media: nil, in: ctx) } }
        guard !ink.strokes.isEmpty else { return }
        let dark = page.paperColor.isDark
        if strokes { return draw(strokesOf: ink, in: part, dark: dark, on: ctx) }
        for (rect, ink) in page.isBoard ? squares(of: ink, in: part, scale: inkScale) : [(part, ink)] {
            draw(pictureOf: ink, in: rect, scale: inkScale, dark: dark, on: ctx)
        }
    }

    private static func draw(pictureOf ink: PKDrawing, in rect: CGRect, scale: CGFloat, dark: Bool, on ctx: CGContext) {
        autoreleasepool {
            var picture = UIImage()
            // On dark paper PencilKit turns black ink white, as on screen.
            UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
                picture = ink.image(from: rect, scale: scale)
            }
            UIGraphicsPushContext(ctx)
            picture.draw(in: rect)
            UIGraphicsPopContext()
        }
    }

    /// Each stroke a shape of its own, in the order it was written, sharp at any size. They are what the
    /// page is made of and no notes laid on it: programs that take a page out of a PDF, as those that
    /// hand work in for marking do, leave such notes behind, and the writing with them.
    /// An ink that is a texture and no shape is a picture still, of the strokes that follow each other in it.
    private static func draw(strokesOf ink: PKDrawing, in part: CGRect, dark: Bool, on ctx: CGContext) {
        var textured: [PKStroke] = []
        func drawTextured() {
            defer { textured = [] }
            let box = textured.reduce(CGRect.null) { $0.union($1.renderBounds) }.insetBy(dx: -1, dy: -1).integral.intersection(part)
            guard !box.isEmpty else { return }
            for (rect, ink) in squares(of: PKDrawing(strokes: textured), in: box, scale: textureScale) {
                draw(pictureOf: ink, in: rect, scale: textureScale, dark: dark, on: ctx)
            }
        }
        // A marker darkens the ink it goes over, and not the paper or the slide under them: the ink is
        // put together by itself first.
        let isMarked = ink.strokes.contains { $0.ink.inkType == .marker }
        ctx.saveGState()
        // Without the name of a colour space a PDF puts it together in an older, smaller one, where red turns orange.
        // The name of the key is in no document: where it is not known the colours are as without it.
        if isMarked { ctx.beginTransparencyLayer(in: part, auxiliaryInfo: ["kCGContextColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!] as CFDictionary) }
        for stroke in ink.strokes {
            guard let outline = InkOutline(stroke) else {
                textured.append(stroke)
                continue
            }
            drawTextured()
            let colour = dark ? PKInkingTool.convertColor(stroke.ink.color, from: .light, to: .dark) : stroke.ink.color
            ctx.setBlendMode(stroke.ink.inkType == .marker ? .multiply : .normal)
            ctx.setFillColor(colour.cgColor.copy(alpha: colour.cgColor.alpha * outline.strength) ?? colour.cgColor)
            ctx.addPath(outline.path)
            ctx.fillPath()
        }
        ctx.setBlendMode(.normal)
        drawTextured()
        if isMarked { ctx.endTransparencyLayer() }
        ctx.restoreGState()
    }

    /// Pixels for each point in the picture of a textured ink: as many as a page has that goes out as a picture.
    private static let textureScale: CGFloat = 3

    /// The ink of a board in squares, each with the strokes that reach into it: a picture of all
    /// of it would take more memory than there is. Where nothing is written there is no square.
    static func squares(of ink: PKDrawing, in part: CGRect, scale: CGFloat) -> [(CGRect, PKDrawing)] {
        guard max(part.width, part.height) * scale > 4096 else { return [(part, ink)] }
        struct Place: Hashable { let column: Int, row: Int }
        let side = (2048 / scale).rounded(.up)
        var strokes: [Place: [PKStroke]] = [:]
        for stroke in ink.strokes {
            let box = stroke.renderBounds.intersection(part)
            guard !box.isEmpty else { continue }
            for row in Int((box.minY - part.minY) / side)...Int((box.maxY - part.minY) / side) {
                for column in Int((box.minX - part.minX) / side)...Int((box.maxX - part.minX) / side) {
                    strokes[Place(column: column, row: row), default: []].append(stroke)
                }
            }
        }
        return strokes.sorted { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }.map { place, strokes in
            (CGRect(x: part.minX + CGFloat(place.column) * side, y: part.minY + CGFloat(place.row) * side, width: side, height: side), PKDrawing(strokes: strokes))
        }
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
