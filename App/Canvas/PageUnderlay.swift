import PDFKit
import UIKit

/// The pages behind the transparent ink canvas: each page's paper, its slide and the text and
/// pictures that lie on it, on a neutral ground.
/// It covers the visible screen only and shows the pages the canvas shows, at the canvas'
/// zoom and scroll.
///
/// A page is drawn once into a picture, off the main actor, and from then on scrolling only
/// moves that picture. Pictures are kept per page and per zoom step and within a bound of
/// memory (`BackgroundCache`). Until a page's picture is made, the page is drawn here as it is.
/// ponytail: a page whose picture would pass `BackgroundCache.largest` (zoomed far in) is drawn
/// as it is on every scroll step; cut such a page into tiles if scrolling there drops frames.
final class PageUnderlay: UIView {
    /// The PDF behind a slide page, by its name in the notebook's sources.
    var source: (String) -> PDFDocument? = { _ in nil }
    /// Where that PDF is: a picture is made from its own reading of the file.
    var sourceURL: (String) -> URL? = { _ in nil }
    /// The text and pictures that lie on a page, behind its ink.
    var elements: (UUID) -> [PageElement] = { _ in [] }
    /// The folder those pictures are kept in.
    var media: URL?
    /// Whether a moving picture plays here.
    var plays = true
    let films = MovingPictures()
    /// Called with a page whose picture just changed on screen.
    var onPicture: ((UUID) -> Void)?

    struct Key: Hashable {
        let page: UUID
        let bucket: Int
    }

    /// A page's background as a picture, with the page and what lay on it when the picture was
    /// made. One that shows an older text or picture stays on screen until the next one is made.
    private struct Picture {
        let look: Page
        let elements: [PageElement]
        let image: CGImage
    }

    private var layout = NotebookLayout(pages: [])
    /// With one page at a time: the pages before and after the one shown, whose pictures are made ready.
    private var beside: [Page] = []
    private var pages: [UUID: Page] = [:]
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    /// The zoom at which a page fills the width; 0 until the canvas has a size.
    private var fit: CGFloat = 0

    private var pictures: [Key: Picture] = [:]
    /// The pictures being made now, or waiting their turn.
    private var tasks: [Key: Task<Void, Never>] = [:]
    /// Those that could not be made: their pages are drawn as they are.
    private var failed: Set<Key> = []
    /// What the pictures were last chosen for.
    private var wanted: [UUID] = []
    private var plannedFor: Set<UUID>?
    private var bucket = 1
    /// The pictures on screen, a layer each.
    private var shown: [UUID: CALayer] = [:]
    /// Whether the last drawing held a page: then one more drawing is due to wipe it.
    private var drewPages = false
    private var reach = BackgroundCache.reach
    private let renderer = BackgroundRenderer()

    /// The pictures held and those being made, for the tests.
    var held: [Key] { Array(pictures.keys) }
    var making: Set<Key> { Set(tasks.keys) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = true
        // A page's picture is as large as the page, and most of a page is off screen.
        clipsToBounds = true
        backgroundColor = .desk
        contentMode = .redraw
        NotificationCenter.default.addObserver(self, selector: #selector(memoryIsShort),
                                               name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    /// The pages on the canvas and where each sits. `beside` are pages not on it that the
    /// student may turn to, the most likely first.
    func show(_ pages: [Page], layout: NotebookLayout, beside: [Page] = []) {
        self.beside = beside
        self.pages = Dictionary((pages + beside).map { ($0.id, $0) }) { first, _ in first }
        self.layout = layout
        // A page that is gone, or whose paper or slide changed, has no use for its picture.
        pictures = pictures.filter { self.pages[$0.key.page]?.look == $0.value.look }
        failed.removeAll()
        plannedFor = nil
        place()
        setNeedsDisplay()
    }

    /// What lies on a page changed, or what of it is drawn here: its picture is made again, and
    /// the one there is stays until then.
    func refresh() {
        plannedFor = nil
        place()
        setNeedsDisplay()
    }

    /// Whether the page is on screen as it is now, with everything that lies on it.
    func isCurrent(_ page: UUID) -> Bool {
        guard let picture = picture(of: page) else { return true } // drawn as it is
        return picture.elements == still(page)
    }

    private var canPlay: Bool { plays && MovingPictures.areWanted }

    /// What lies on a page without what plays over it.
    private func still(_ page: UUID) -> [PageElement] {
        canPlay ? PageElements.still(elements(page)) : elements(page)
    }

    /// The sharp picture, or until it is made one from another zoom step.
    private func picture(of page: UUID) -> Picture? {
        pictures[Key(page: page, bucket: bucket)] ?? pictures.first { $0.key.page == page }?.value
    }

    /// Follows the canvas: its scroll offset, its zoom, and the zoom at which a page fills the width.
    func sync(contentOffset: CGPoint, zoomScale: CGFloat, fit: CGFloat) {
        guard contentOffset != self.contentOffset || zoomScale != self.zoomScale || fit != self.fit else { return }
        if fit != self.fit {
            // Another width: every picture has the wrong number of pixels.
            pictures.removeAll()
            failed.removeAll()
            plannedFor = nil
        }
        (self.contentOffset, self.zoomScale, self.fit) = (contentOffset, zoomScale, fit)
        place()
    }

    /// The system asks for memory: every picture goes, and from here only the pages on screen
    /// get one.
    @objc private func memoryIsShort() {
        pictures.removeAll()
        reach = 0
        plannedFor = nil
        place()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        place() // another size shows other pages
    }

    private var visibleSlots: [NotebookLayout.Slot] {
        guard zoomScale > 0 else { return [] }
        let visible = CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
                             width: bounds.width / zoomScale, height: bounds.height / zoomScale)
        return layout.slots.filter { $0.frame.intersects(visible) }
    }

    /// Puts the picture of each page on screen where the page is. This is all that a scroll
    /// step costs once the pictures are made.
    private func place() {
        let slots = visibleSlots
        let visible = Set(slots.map(\.id))
        let step = BackgroundCache.bucket(zoom: zoomScale, fit: fit)
        if visible != plannedFor || step != bucket {
            let moving: [(page: UUID, element: PageElement)] = canPlay ? slots.flatMap { slot in
                PageElements.playing(elements(slot.id)).map { (page: slot.id, element: $0) }
            } : []
            films.show(moving, media: media)
            if moving.isEmpty { films.removeFromSuperview() } else if films.superview == nil { addSubview(films) }
            plan(visible, step)
        }
        films.frame = bounds
        films.place(zoom: zoomScale) { at, page in
            layout.frame(of: page).map { CGPoint(x: ($0.minX + at.x) * zoomScale - contentOffset.x, y: ($0.minY + at.y) * zoomScale - contentOffset.y) }
        }

        var drawsPages = false
        CATransaction.begin()
        CATransaction.setDisableActions(true) // a layer of its own would glide to its new place
        for slot in slots {
            guard let picture = picture(of: slot.id) else {
                shown.removeValue(forKey: slot.id)?.removeFromSuperlayer()
                drawsPages = true
                continue
            }
            let layer = shown[slot.id] ?? newLayer(for: slot.id)
            if layer.contents as AnyObject? !== picture.image { layer.contents = picture.image }
            layer.frame = CGRect(x: slot.frame.minX * zoomScale - contentOffset.x, y: slot.frame.minY * zoomScale - contentOffset.y,
                                 width: slot.frame.width * zoomScale, height: slot.frame.height * zoomScale)
        }
        for (id, layer) in shown where !visible.contains(id) {
            layer.removeFromSuperlayer()
            shown[id] = nil
        }
        CATransaction.commit()
        if drawsPages || drewPages { setNeedsDisplay() }
    }

    private func newLayer(for page: UUID) -> CALayer {
        let made = CALayer()
        made.isOpaque = true
        // A hairline, so a page stands out from the ground whatever its colour.
        made.borderColor = UIColor.pageEdge.resolvedColor(with: traitCollection).cgColor
        made.borderWidth = 1
        layer.addSublayer(made)
        shown[page] = made
        return made
    }

    /// Chooses the pages that have a picture at this zoom step, lets the others go, and has
    /// the missing ones made.
    private func plan(_ visible: Set<UUID>, _ step: Int) {
        (plannedFor, bucket, wanted) = (visible, step, [])
        guard fit > 0 else { return }
        let scale = max(1, traitCollection.displayScale)
        var sizes: [UUID: (width: Int, height: Int)] = [:]
        let shown = layout.slots.map { (id: $0.id, size: $0.frame.size) } + beside.map { (id: $0.id, size: $0.size) }
        let weights = shown.map { page -> (id: UUID, bytes: Int) in
            let size = BackgroundCache.pixels(page.size, fit: fit, bucket: step, screenScale: scale)
            sizes[page.id] = size
            return (page.id, BackgroundCache.bytes(width: size.width, height: size.height))
        }
        wanted = BackgroundCache.wanted(weights, visible: visible, reach: reach)
        let ready = Set(pictures.filter { $0.key.bucket == step && $0.value.elements == still($0.key.page) }.map(\.key.page))
        pictures = pictures.filter {
            BackgroundCache.keeps(page: $0.key.page, bucket: $0.key.bucket, current: step, wanted: wanted, visible: visible, ready: ready)
        }
        // By the time its turn comes the student may have scrolled on: then it is not made.
        for (key, task) in tasks where !wants(key) { task.cancel() }
        for id in wanted where !ready.contains(id) {
            if let page = pages[id], let size = sizes[id] { make(Key(page: id, bucket: step), of: page, size) }
        }
    }

    private func wants(_ key: Key) -> Bool {
        key.bucket == bucket && wanted.contains(key.page)
    }

    private func make(_ key: Key, of page: Page, _ size: (width: Int, height: Int)) {
        guard !failed.contains(key), tasks[key] == nil else { return }
        let look = page.look
        let file = page.background.flatMap { sourceURL($0.source) }
        let fit = fit
        let (drawn, media) = (still(page.id), media)
        tasks[key] = Task { [weak self, renderer] in
            let outcome = await renderer.picture(look, source: file, elements: drawn, media: media, width: size.width, height: size.height)
            guard let self else { return }
            tasks[key] = nil
            if wants(key), fit == self.fit {
                switch outcome {
                case .made(let image) where pages[key.page]?.look == look: pictures[key] = Picture(look: look, elements: drawn, image: image)
                case .made, .notWanted: break
                case .failed:
                    failed.insert(key)
                    pictures = pictures.filter { $0.key.page != key.page } // an old one would stay for good
                }
            }
            plannedFor = nil // choose again: a picture that stood in for this one can go
            place()
            onPicture?(key.page)
        }
    }

    /// Draws the ground, and the pages that have no picture, as they are.
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), zoomScale > 0 else { return }
        ctx.setFillColor(UIColor.desk.cgColor)
        ctx.fill(bounds)
        ctx.translateBy(x: -contentOffset.x, y: -contentOffset.y)
        ctx.scaleBy(x: zoomScale, y: zoomScale)
        drewPages = false
        for slot in visibleSlots where shown[slot.id] == nil {
            guard let page = pages[slot.id] else { continue }
            drewPages = true
            ctx.saveGState()
            ctx.translateBy(x: slot.frame.minX, y: slot.frame.minY)
            ctx.clip(to: CGRect(origin: .zero, size: page.size))
            PageImage.drawBackground(page, source: page.background.flatMap { source($0.source) }, elements: still(page.id), media: media, in: ctx)
            ctx.restoreGState()
            // A hairline, so a page stands out from the ground whatever its colour.
            ctx.setStrokeColor(UIColor.pageEdge.cgColor)
            ctx.setLineWidth(1 / zoomScale)
            ctx.stroke(slot.frame)
        }
    }
}

extension Page {
    /// The page as far as its paper and its slide go: its ink, what lies on it, its place in
    /// the trash and its mark (which the strip draws, not the page) left out.
    nonisolated var look: Page {
        var look = self
        look.revision = 0
        look.elementsRevision = nil
        look.deletedAt = nil
        (look.bookmarked, look.bookmarkName, look.waiting) = (nil, nil, nil)
        return look
    }
}

/// Makes one picture at a time, off the main actor, from the page and its PDF alone.
private actor BackgroundRenderer {
    enum Outcome: Sendable {
        case made(CGImage), notWanted, failed
    }

    /// Its own reading of each PDF: PDFKit is not known to be safe from two places at once.
    private var documents: [URL: PDFDocument] = [:]

    /// Nothing in here waits, so one picture is made from start to end before the next.
    func picture(_ page: Page, source: URL?, elements: [PageElement], media: URL?, width: Int, height: Int) -> Outcome {
        guard !Task.isCancelled else { return .notWanted }
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return .failed }
        var document: PDFDocument?
        if let source {
            document = documents[source] ?? PDFDocument(url: source)
            documents[source] = document
        }
        // The pixels are rounded up from the page's size: paper under the last row too.
        ctx.setFillColor(page.ground.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Page space: the origin at the top left, one unit a point of the page.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: CGFloat(width) / page.size.width, y: -CGFloat(height) / page.size.height)
        PageImage.drawBackground(page, source: document, elements: elements, media: media, in: ctx)
        return ctx.makeImage().map(Outcome.made) ?? .failed
    }
}
