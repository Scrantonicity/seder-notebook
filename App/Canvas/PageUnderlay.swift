import PDFKit
import UIKit

/// The pages behind the transparent ink canvas: each page's paper and slide on a neutral ground.
/// It covers the visible screen only and draws the pages the canvas shows, at the canvas'
/// zoom and scroll.
/// ponytail: redrawn on every scroll step; if scrolling drops frames, cache a bitmap per
/// page per zoom bucket (1, 2, 4, 8).
final class PageUnderlay: UIView {
    /// The PDF behind a slide page, by its name in the notebook's sources.
    var source: (String) -> PDFDocument? = { _ in nil }
    private var pages: [Page] = []
    private var layout = NotebookLayout(pages: [])
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = true
        backgroundColor = .secondarySystemBackground
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    /// The live pages and where each sits.
    func show(_ pages: [Page], layout: NotebookLayout) {
        self.pages = pages
        self.layout = layout
        setNeedsDisplay()
    }

    /// Follows the canvas: its scroll offset and zoom.
    func sync(contentOffset: CGPoint, zoomScale: CGFloat) {
        guard contentOffset != self.contentOffset || zoomScale != self.zoomScale else { return }
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), zoomScale > 0 else { return }
        ctx.setFillColor(UIColor.secondarySystemBackground.cgColor)
        ctx.fill(bounds)
        ctx.translateBy(x: -contentOffset.x, y: -contentOffset.y)
        ctx.scaleBy(x: zoomScale, y: zoomScale)
        let visible = CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
                             width: bounds.width / zoomScale, height: bounds.height / zoomScale)
        for page in pages {
            guard let frame = layout.frame(of: page.id), frame.intersects(visible) else { continue }
            ctx.saveGState()
            ctx.translateBy(x: frame.minX, y: frame.minY)
            ctx.clip(to: CGRect(origin: .zero, size: page.size))
            PageImage.drawBackground(page, source: page.background.flatMap { source($0.source) }, in: ctx)
            ctx.restoreGState()
            // A hairline, so a page stands out from the ground whatever its colour.
            ctx.setStrokeColor(UIColor.separator.cgColor)
            ctx.setLineWidth(1 / zoomScale)
            ctx.stroke(frame)
        }
    }
}
