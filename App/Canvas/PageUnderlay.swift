import PDFKit
import UIKit

/// The pages behind the transparent ink canvas: each page's paper, its slide and the text and
/// pictures that lie on it, on a neutral ground.
/// It covers the visible screen only and shows the pages the canvas shows, at the canvas'
/// zoom and scroll.
///
/// A page is drawn once into a picture, off the main actor, and from then on scrolling only
/// moves that picture. Pictures are kept per page and per zoom step and within a bound of
/// memory (`BackgroundCache`). Until a page's picture is made, the page is drawn here as it is,
/// but for its slide: a scanned page takes a quarter of a second to draw, on every scroll step,
/// and the pen would wait for it. The paper is there at once and the slide comes with the picture.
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
    /// The first page's own paper above it, up to the top of the screen, under what floats there.
    let above = CALayer()
    /// The waiting pages that were written on, until the notebook has them as pages like the others.
    private var filled: Set<UUID> = []
    /// Whether the last drawing held a page: then one more drawing is due to wipe it.
    private var drewPages = false
    private var reach = BackgroundCache.reach
    private let renderer = BackgroundRenderer()
    /// Of a board, which is not one picture but many.
    private lazy var ground = BoardGround(host: self, renderer: renderer)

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
        above.zPosition = 1 // over the page's hairline too
        layer.addSublayer(above)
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
        let board = layout.isBoard ? pages.first { $0.id == layout.ids[0] } : nil
        ground.show(board)
        backgroundColor = board?.ground ?? .desk
        above.backgroundColor = layout.slots.first.flatMap { self.pages[$0.id] }?.ground.cgColor
        failed.removeAll()
        plannedFor = nil
        place()
        setNeedsDisplay()
    }

    /// What lies on a page changed, or what of it is drawn here: its picture is made again, and
    /// the one there is stays until then.
    func refresh() {
        plannedFor = nil
        ground.changed()
        place()
        setNeedsDisplay()
    }

    /// A stroke landed on the page. One that waited, pale, at the end of the notebook fills in.
    func fill(_ page: UUID) {
        guard strength(of: page) < 1 else { return }
        filled.insert(page)
        place()
    }

    /// The empty page that waits at the end is pale until something is on it.
    private func strength(of page: UUID) -> Float {
        pages[page]?.isWaiting == true && !filled.contains(page) ? Float(Motion.waitingPage) : 1
    }

    /// Whether the page is on screen as it is now, with everything that lies on it.
    func isCurrent(_ page: UUID) -> Bool {
        if layout.isBoard { return ground.isCurrent }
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
        ground.clear()
        reach = 0
        plannedFor = nil
        place()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        place() // another size shows other pages
    }

    /// The part of the canvas on screen.
    private var visible: CGRect {
        guard zoomScale > 0 else { return .null }
        return CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
                      width: bounds.width / zoomScale, height: bounds.height / zoomScale)
    }

    private var visibleSlots: [NotebookLayout.Slot] {
        layout.slots.filter { $0.frame.intersects(visible) }
    }

    /// A square of the board was made.
    func groundChanged() {
        place()
        if let board = layout.ids.first, layout.isBoard { onPicture?(board) }
    }

    /// Puts the picture of each page on screen where the page is. This is all that a scroll
    /// step costs once the pictures are made.
    private func place() {
        guard !layout.isBoard else {
            above.isHidden = true
            return ground.place(over: visible, offset: contentOffset, zoom: zoomScale)
        }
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
            layout.origin(of: page).map { CGPoint(x: ($0.x + at.x) * zoomScale - contentOffset.x, y: ($0.y + at.y) * zoomScale - contentOffset.y) }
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
            bring(layer, to: strength(of: slot.id))
        }
        for (id, layer) in shown where !visible.contains(id) {
            layer.removeFromSuperlayer()
            shown[id] = nil
        }
        // A page smaller than the screen is seen whole, with the desk around it.
        let top = (layout.slots.first?.frame.minY ?? 0) * zoomScale - contentOffset.y
        above.isHidden = top <= 0 || zoomScale < fit * 0.999
        bring(above, to: layout.slots.first.map { strength(of: $0.id) } ?? 1)
        above.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, top + 1))
        CATransaction.commit()
        if drawsPages || drewPages { setNeedsDisplay() }
    }

    /// A page that was pale becomes whole in a moment; one that is new here is as it should be at once.
    private func bring(_ layer: CALayer, to strength: Float) {
        if layer.opacity < strength {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
            fade.duration = Motion.fills
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "fills")
        }
        layer.opacity = strength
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
        ctx.setFillColor((backgroundColor ?? .desk).cgColor)
        ctx.fill(bounds)
        guard !layout.isBoard else { return }
        ctx.translateBy(x: -contentOffset.x, y: -contentOffset.y)
        ctx.scaleBy(x: zoomScale, y: zoomScale)
        drewPages = false
        for slot in visibleSlots where shown[slot.id] == nil {
            guard var page = pages[slot.id] else { continue }
            drewPages = true
            let slideComes = page.background != nil && tasks[Key(page: slot.id, bucket: bucket)] != nil
            if slideComes { page.paper = .blank } // no lines where the slide will be
            ctx.saveGState()
            ctx.translateBy(x: slot.frame.minX, y: slot.frame.minY)
            ctx.clip(to: CGRect(origin: .zero, size: page.size))
            let isPale = strength(of: slot.id) < 1
            if isPale {
                ctx.setAlpha(Motion.waitingPage)
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            }
            PageImage.drawBackground(page, source: slideComes ? nil : page.background.flatMap { source($0.source) }, elements: still(page.id), media: media, in: ctx)
            if isPale { ctx.endTransparencyLayer() }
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

/// Makes one picture at a time, off the main actor, from the page and its PDF alone, of the
/// whole page or of a `part` of a board.
actor BackgroundRenderer {
    enum Outcome: Sendable {
        case made(CGImage), notWanted, failed
    }

    /// Its own reading of each PDF: PDFKit is not known to be safe from two places at once.
    private var documents: [URL: PDFDocument] = [:]

    /// Nothing in here waits, so one picture is made from start to end before the next.
    func picture(_ page: Page, source: URL?, elements: [PageElement], media: URL?, width: Int, height: Int, part: CGRect? = nil) -> Outcome {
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
        let shown = part ?? CGRect(origin: .zero, size: page.size)
        ctx.scaleBy(x: CGFloat(width) / shown.width, y: -CGFloat(height) / shown.height)
        ctx.translateBy(x: -shown.minX, y: -shown.minY)
        PageImage.drawBackground(page, source: document, elements: elements, media: media, in: ctx, part: part)
        return ctx.makeImage().map(Outcome.made) ?? .failed
    }
}
