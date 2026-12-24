import PDFKit
import PencilKit
import UIKit

/// Lies over the ink while a recording is open in the player. What was not yet written at the
/// second that is heard is pale, and fills in at the pace it was written; a tap of a finger on
/// ink, on a text or on a picture goes to its moment.
///
/// The ink itself is not touched: the veil is the page's own paper, let through only where the
/// waiting strokes are. So nothing here can change what was written, the pencil writes under it
/// as it always does, and taking it away is removing a view.
///
/// It takes no touch. It costs the pen nothing while it writes: where every stroke is and when it
/// was made is worked out away from the main actor, after a pause in the writing.
/// ponytail: it follows the canvas from what the scroll view reports, so in the fifth of a
/// second a pinch springs back past a limit the veil is at the end before the ink; put it in the
/// view the canvas zooms, as the paper is, if that is seen.
final class InkVeil: UIView, UIGestureRecognizerDelegate {
    private let desk: SoundDesk
    private let notebook: UUID
    private weak var canvas: PKCanvasView?
    /// The finger's tap, which goes before drawing with a finger only where there is ink with a moment.
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped))

    /// Whether a finger is at work on a text or a picture now: its taps are not for the recording.
    var handIsBusy: () -> Bool = { false }

    /// All that has a moment, in every recording of the notebook.
    private(set) var marks: [InkMark] = []
    private var second = 0.0
    private var pages: [Page] = []
    private var layout = NotebookLayout(pages: [])
    /// The notebook's points; moved and zoomed as the canvas is.
    private let sheet = CALayer()
    private var covers: [UUID: PageVeil] = [:]
    private var visible = CGRect.zero
    private var work: Task<Void, Never>?
    /// When the next look at the ink is due.
    private var due = ContinuousClock.now

    init(desk: SoundDesk, notebook: UUID) {
        (self.desk, self.notebook) = (desk, notebook)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        clipsToBounds = true
        sheet.anchorPoint = .zero
        layer.addSublayer(sheet)
        tap.allowedTouchTypes = [UITouch.TouchType.direct, .indirectPointer].map { NSNumber(value: $0.rawValue) }
        tap.delegate = self
        second = desk.player.second
        desk.player.onSecond = { [weak self] in self?.move(to: $0) }
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    override func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil {
            work?.cancel()
            work = nil
            canvas?.removeGestureRecognizer(tap)
        }
    }

    // MARK: Following the canvas

    /// Called with every scroll, zoom and change of the pages.
    func follow(_ canvas: PKCanvasView, layout: NotebookLayout, pages: [Page]) {
        if self.canvas !== canvas {
            self.canvas = canvas
            canvas.addGestureRecognizer(tap)
            canvas.drawingGestureRecognizer.require(toFail: tap)
        }
        frame = canvas.frame
        let zoom = canvas.zoomScale
        guard zoom > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheet.position = CGPoint(x: -canvas.contentOffset.x, y: -canvas.contentOffset.y)
        sheet.transform = CATransform3DMakeScale(zoom, zoom, 1)
        CATransaction.commit()
        visible = CGRect(x: canvas.contentOffset.x / zoom, y: canvas.contentOffset.y / zoom, width: bounds.width / zoom, height: bounds.height / zoom)
        if layout != self.layout || pages != self.pages {
            (self.layout, self.pages) = (layout, pages)
            refresh(after: .zero)
        }
        cover()
    }

    /// The ink changed, or what is heard: where everything is and when it was made is worked
    /// out again, once the changes stop coming. A stroke only moves the time of a look that
    /// already waits, so the pen pays for nothing more.
    func refresh(after pause: Duration = .milliseconds(600)) {
        due = .now + pause
        guard work == nil || pause == .zero else { return }
        work?.cancel()
        work = Task { [weak self] in
            while let due = self?.due {
                if due > .now {
                    try? await Task.sleep(until: due, clock: .continuous)
                    guard !Task.isCancelled else { return }
                    continue // a stroke may have moved it on
                }
                guard let marks = await self?.look(), !Task.isCancelled else { return }
                self?.show(marks)
                if self?.due == due {
                    self?.work = nil
                    return
                }
            }
        }
    }

    /// All the ink of the notebook that was made while something was heard.
    private func look() async -> [InkMark] {
        guard let canvas else { return [] }
        let (store, book) = (desk.shelf.store, desk.shelf.book(notebook))
        var elements: [InkMoments.Element] = []
        if !book.added.isEmpty {
            let filled = Set(pages.filter { $0.elementsRevision != nil }.map(\.id))
            for slot in layout.slots where filled.contains(slot.id) {
                elements += store.elements(notebook: notebook, page: slot.id).map {
                    InkMoments.Element(id: $0.id, page: slot.id, frame: $0.frame.offsetBy(dx: slot.origin.x, dy: slot.origin.y))
                }
            }
        }
        return await InkMoments.marks(ink: canvas.drawing, elements: elements,
                                      pages: layout.slots.map { .init(id: $0.id, frame: $0.frame) },
                                      book: book, map: desk.player.map, first: desk.player.recording)
    }

    private func show(_ marks: [InkMark]) {
        self.marks = marks
        played = Dictionary(grouping: marks.filter { $0.recording == desk.player.recording }, by: \.page)
        for cover in covers.values { cover.layer.removeFromSuperlayer() }
        covers = [:]
        cover()
    }

    /// The marks of the recording that is open, by page.
    private var played: [UUID: [InkMark]] = [:]

    /// A veil for each page on screen that has ink of this recording.
    private func cover() {
        let near = layout.slots.filter { $0.frame.intersects(visible) }
        for id in Set(covers.keys).subtracting(near.map(\.id)) {
            covers.removeValue(forKey: id)?.layer.removeFromSuperlayer()
        }
        for slot in near where covers[slot.id] == nil {
            guard let page = pages.first(where: { $0.id == slot.id }) else { continue }
            let own = played[slot.id] ?? []
            // A board has no edge: only as much of it as the marks take is covered.
            let frame = page.isBoard ? own.reduce(CGRect.null) { $0.union($1.box) }.insetBy(dx: -8, dy: -8).intersection(slot.frame) : slot.frame
            guard !frame.isEmpty else { continue }
            let veil = PageVeil(frame: frame, paper: page.ground, marks: own)
            covers[slot.id] = veil
            sheet.addSublayer(veil.layer)
            veil.move(to: second)
            guard !own.isEmpty else { continue }
            let store = desk.shelf.store
            let tied = desk.shelf.book(notebook).added
            // The page as it was before what is still to come was put on it.
            let elements = store.elements(notebook: notebook, page: page.id).filter { tied[$0.id.uuidString] == nil }
            let source = page.background.map { store.sourceURL(notebook: notebook, source: $0.source) }
            let media = store.mediaFolder(notebook)
            let part = frame.offsetBy(dx: -slot.origin.x, dy: -slot.origin.y)
            Task { [weak veil] in
                let picture = await Self.paper(page, part: part, source: source, elements: elements, media: media)
                veil?.layer.contents = picture
            }
        }
    }

    @concurrent
    private static func paper(_ page: Page, part: CGRect, source: URL?, elements: [PageElement], media: URL) async -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = page.isBoard ? min(2, 2048 / max(part.width, part.height)) : 2
        format.opaque = true
        return UIGraphicsImageRenderer(size: part.size, format: format).image { context in
            context.cgContext.translateBy(x: -part.minX, y: -part.minY)
            PageImage.drawBackground(page, source: source.flatMap(PDFDocument.init(url:)), elements: elements, media: media,
                                     in: context.cgContext, part: page.isBoard ? part : nil)
        }.cgImage
    }

    // MARK: Time

    private func move(to second: Double) {
        self.second = second
        for cover in covers.values { cover.move(to: second) }
    }

    /// How much is still pale on the pages on screen.
    var waiting: Int { covers.values.reduce(0) { $0 + $1.waiting } }

    // MARK: A tap goes to the moment

    /// What a finger at this point of the notebook means: of all that is near, what the open
    /// recording has goes first, and then what was put there last.
    func mark(at point: CGPoint) -> InkMark? {
        let near = marks.filter { $0.isUnder(point) }
        return near.last { $0.recording == desk.player.recording } ?? near.last
    }

    private func place(of location: CGPoint) -> CGPoint {
        let zoom = canvas?.zoomScale ?? 1 // the canvas' own points already count its scroll
        return CGPoint(x: location.x / zoom, y: location.y / zoom)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !handIsBusy() && mark(at: place(of: touch.location(in: canvas))) != nil
    }

    /// While the player is open, a tap on a picture that has its moment goes there and does not choose it.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other is UITapGestureRecognizer && other.delegate is ElementLayer
    }

    @objc private func tapped() {
        guard let mark = mark(at: place(of: tap.location(in: canvas))) else { return }
        go(to: mark)
    }

    func go(to mark: InkMark) {
        Task { await desk.play(mark.recording, in: notebook, at: mark.second) }
    }
}

/// The veil of one page: its paper, seen only where strokes wait for their moment.
private final class PageVeil {
    let layer = CALayer()
    /// From the first to the last.
    private let marks: [InkMark]
    private let holes = CALayer()
    /// The strokes to come, a layer for each width of ink.
    private var toCome: [CGFloat: CAShapeLayer] = [:]
    /// The strokes being written, by their place in `marks`.
    private var underWay: [Int: CAShapeLayer] = [:]
    /// How many of the marks have begun. Nil before the first look.
    private var begun: Int?
    private let longest: Double

    /// The strokes drawn pale, counted in what is drawn.
    var waiting: Int {
        var count = 0
        for line in toCome.values {
            line.path?.applyWithBlock { if $0.pointee.type == .moveToPoint { count += 1 } }
        }
        return count
    }

    init(frame: CGRect, paper: UIColor, marks: [InkMark]) {
        self.marks = marks
        longest = marks.map(\.lasted).max() ?? 0
        layer.frame = frame
        layer.backgroundColor = paper.cgColor
        layer.opacity = Veil.strength
        layer.masksToBounds = true
        // The marks are in the notebook's points, the mask in the page's.
        holes.frame = layer.bounds
        holes.sublayerTransform = CATransform3DMakeTranslation(-frame.minX, -frame.minY, 0)
        layer.mask = holes
    }

    func move(to second: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        var (low, high) = (0, marks.count)
        while low < high {
            let middle = (low + high) / 2
            if marks[middle].second <= second { low = middle + 1 } else { high = middle }
        }
        if low != begun {
            begun = low
            showToCome()
        }
        // What began a moment ago and is not finished: the part not yet written.
        var now: Set<Int> = []
        for i in (0..<low).reversed() {
            guard marks[i].second + longest > second else { break }
            guard marks[i].lasted > 0, marks[i].second + marks[i].lasted > second else { continue }
            now.insert(i)
            let line = underWay[i] ?? shape(marks[i].width)
            if underWay[i] == nil {
                line.path = marks[i].path
                underWay[i] = line
            }
            // ponytail: as if the pencil kept one speed through the stroke, which is over in a second or two.
            line.strokeStart = (second - marks[i].second) / marks[i].lasted
        }
        for i in underWay.keys where !now.contains(i) { underWay.removeValue(forKey: i)?.removeFromSuperlayer() }
    }

    /// ponytail: all the strokes to come of a page are drawn again each time one begins; keep
    /// them in runs of fifty if a very full page stutters.
    private func showToCome() {
        var paths: [CGFloat: CGMutablePath] = [:]
        for mark in marks[(begun ?? 0)...] {
            let width = mark.width.rounded(.up)
            let path = paths[width] ?? CGMutablePath()
            path.addPath(mark.path)
            paths[width] = path
        }
        for width in toCome.keys where paths[width] == nil { toCome.removeValue(forKey: width)?.removeFromSuperlayer() }
        for (width, path) in paths {
            let line = toCome[width] ?? shape(width)
            toCome[width] = line
            line.path = path
        }
    }

    private func shape(_ width: CGFloat) -> CAShapeLayer {
        let line = CAShapeLayer()
        line.contentsScale = layer.contentsScale
        line.lineCap = .round
        line.lineJoin = .round
        // A little wider than the ink, whose edge would else show as a dark outline.
        line.lineWidth = width == 0 ? 0 : width + Veil.edge
        line.strokeColor = width == 0 ? nil : UIColor.black.cgColor
        line.fillColor = width == 0 ? UIColor.black.cgColor : nil
        holes.addSublayer(line)
        return line
    }
}
