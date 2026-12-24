import PDFKit
import PencilKit
import UIKit

/// One page at a time: a finger drawn sideways turns the page. Pages follow each other to the
/// left, as in a Hebrew book, so a finger that moves to the right brings the next one.
///
/// The page follows the finger, and the one beside it comes in with it. From the moment the
/// finger lets go the canvas holds the new page: the movement that is left is only a picture
/// over it, and a pencil that comes down ends it.
/// The pencil never turns a page. With finger writing on, a swipe takes two fingers.
final class PageTurn: NSObject, UIGestureRecognizerDelegate {
    private unowned let view: NotebookCanvasView
    private let canvas: PKCanvasView
    private let pan = UIPanGestureRecognizer()
    /// The way the finger goes: 1 to the next page, -1 to the one before.
    private var step = 0
    /// What moves over the canvas: the page that comes, and after the turn the page that went.
    private var coming: UIView?
    private var gone: UIView?
    /// The movements begun; the end of one that is not the last is not the end.
    private var moves = 0
    /// The pages beside the one on screen as pictures, each with the page as it was then.
    private var pictures: [UUID: (page: Page, width: CGFloat, image: UIImage)] = [:]
    private var making: Task<Void, Never>?
    private let painter = PagePainter()

    /// How much of the screen, or how fast in points a second, a finger has to pass to turn.
    private static let far: CGFloat = 0.3
    private static let fast: CGFloat = 450
    static let duration: CFTimeInterval = 0.25
    /// A finger that starts this close to the screen's edge is on its way back to the library.
    static let edge: CGFloat = 24

    init(on view: NotebookCanvasView, canvas: PKCanvasView) {
        (self.view, self.canvas) = (view, canvas)
        super.init()
        pan.addTarget(self, action: #selector(panned))
        pan.delegate = self
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        view.addGestureRecognizer(pan)
        canvas.panGestureRecognizer.require(toFail: pan) // it fails at once for anything but a sideways swipe
    }

    /// On while one page is shown at a time; `fingerDraws` when one finger writes.
    func set(on: Bool, fingerDraws: Bool) {
        pan.isEnabled = on
        view.clipsToBounds = on // a page that turns does not pass over what is beside the canvas
        let fingers = fingerDraws ? 2 : 1
        (pan.minimumNumberOfTouches, pan.maximumNumberOfTouches) = (fingers, fingers)
        if !on {
            settle()
            making?.cancel()
            pictures = [:]
        }
    }

    // MARK: The finger

    /// Whether a swipe that moves this way (its speed, or its way so far) turns a page from
    /// here, and which way: 1 the next, -1 the one before, nil for a scroll.
    /// `x` is how far the canvas is scrolled sideways, between `left` and `right`.
    static func step(moving: CGPoint, x: CGFloat, left: CGFloat, right: CGFloat) -> Int? {
        guard abs(moving.x) > abs(moving.y) else { return nil }
        // A page wider than the screen is first scrolled to its side.
        if moving.x > 0 { return x <= left + 1 ? 1 : nil }
        return x >= right - 1 ? -1 : nil
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let window = view.window else { return true }
        return touch.location(in: nil).x < window.bounds.width - Self.edge
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard view.mayTurn else { return false }
        let speed = pan.velocity(in: view)
        let ends = view.sideways
        guard let way = Self.step(moving: speed == .zero ? pan.translation(in: view) : speed,
                                  x: canvas.contentOffset.x, left: ends.lowerBound, right: ends.upperBound),
              view.neighbour(way) != nil else { return false }
        step = way
        return true
    }

    /// Without the animation the page does not follow the finger either: it is turned when the
    /// finger lets go.
    @objc private func panned() {
        let way = CGFloat(step)
        let x = max(0, pan.translation(in: view).x * way) // how far the way it began
        switch pan.state {
        case .began:
            settle()
            guard view.turnsAnimated, let page = view.neighbour(step) else { return }
            coming = sheet(of: page, step)
            coming?.frame.origin.x = -way * view.bounds.width
            slide(to: way * min(x, view.bounds.width))
        case .changed:
            if coming != nil { slide(to: way * min(x, view.bounds.width)) }
        case .ended:
            let speed = pan.velocity(in: view).x * way
            let turns = speed > -Self.fast / 3 && (x > view.bounds.width * Self.far || speed > Self.fast)
            turns ? turn(step, from: way * min(x, view.bounds.width), bringing: coming) : goBack(from: way * x)
        case .cancelled, .failed:
            goBack(from: way * x)
        default: break
        }
    }

    // MARK: The turn

    /// Turns to the page `step` after the one on screen. `offset` is how far the page has already
    /// followed the finger, and `dragged` the page that came in with it.
    func turn(_ step: Int, from offset: CGFloat = 0, bringing dragged: UIView? = nil) {
        if dragged == nil { settle() } // one turn is cut short by the next
        guard view.mayTurn, let page = view.neighbour(step) else { return settle() }
        guard view.turnsAnimated, view.window != nil, view.bounds.width > 0 else {
            settle()
            view.show(page.id, landing: step)
            return
        }
        let arriving = dragged ?? sheet(of: page, step)
        let old = canvas.snapshotView(afterScreenUpdates: false)
        view.show(page.id, landing: step)
        // From here the canvas lies where it stays, with the new page on it, under its picture.
        let side = CGFloat(step) * view.bounds.width
        (coming, gone) = (arriving, old)
        arriving.frame.origin.x = 0
        if let old {
            old.isUserInteractionEnabled = false
            old.frame = CGRect(origin: CGPoint(x: side, y: 0), size: view.bounds.size)
            view.addSubview(old)
        }
        animate(from: offset - side)
    }

    private func goBack(from offset: CGFloat) {
        guard coming != nil else { return }
        animate(from: offset)
    }

    /// The pencil came down: what moves is over, and a finger that was turning a page is not.
    func stop() {
        if coming == nil, pan.state == .possible { return }
        let on = pan.isEnabled
        pan.isEnabled = false // ends the swipe under way
        pan.isEnabled = on
        settle()
    }

    /// Ends every movement, with the page that is on the canvas in its place.
    func settle() {
        moves += 1
        coming?.removeFromSuperview()
        gone?.removeFromSuperview()
        (coming, gone) = (nil, nil)
        view.layer.removeAnimation(forKey: "turn")
        view.layer.sublayerTransform = CATransform3DIdentity
    }

    private func slide(to x: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer.sublayerTransform = CATransform3DMakeTranslation(x, 0, 0)
        CATransaction.commit()
    }

    private func animate(from x: CGFloat) {
        moves += 1
        let move = moves
        slide(to: 0)
        let animation = CABasicAnimation(keyPath: "sublayerTransform.translation.x")
        (animation.fromValue, animation.toValue) = (x, 0)
        animation.duration = Self.duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.moves == move else { return }
            self.settle()
        }
        view.layer.add(animation, forKey: "turn")
        CATransaction.commit()
    }

    // MARK: The pages beside

    /// The page beside, as it will look on the canvas: its picture when it is ready, else its paper.
    private func sheet(of page: Page, _ step: Int) -> UIView {
        let (offset, zoom) = (view.landing(on: page, step), canvas.zoomScale)
        let ground = UIView(frame: view.bounds)
        ground.backgroundColor = .desk
        ground.clipsToBounds = true
        ground.isUserInteractionEnabled = false
        let sheet = UIImageView(image: pictures[page.id].flatMap { $0.page.asDrawn == page.asDrawn ? $0.image : nil })
        sheet.backgroundColor = page.paperColor.fill
        sheet.frame = CGRect(x: -offset.x, y: -offset.y, width: page.size.width * zoom, height: page.size.height * zoom)
        sheet.layer.borderColor = UIColor.pageEdge.resolvedColor(with: view.traitCollection).cgColor
        sheet.layer.borderWidth = 1
        ground.addSubview(sheet)
        view.addSubview(ground)
        return ground
    }

    /// Makes the pictures of the pages beside the one on screen, once the student has rested on
    /// it for a moment: whoever turns page after page does not wait for them.
    func prepare(_ jobs: [PagePainter.Job]) {
        making?.cancel()
        pictures = pictures.filter { kept in jobs.contains { $0.page.id == kept.key } }
        let missing = jobs.filter { job in
            pictures[job.page.id].map { $0.page.asDrawn != job.page.asDrawn || $0.width != job.width } ?? true
        }
        guard pan.isEnabled, !missing.isEmpty else { return }
        making = Task { [weak self, painter] in
            try? await Task.sleep(for: .milliseconds(150))
            for job in missing {
                guard !Task.isCancelled else { return }
                let image = await painter.picture(job)
                guard let self, !Task.isCancelled else { return }
                self.pictures[job.page.id] = (job.page, job.width, image)
            }
        }
    }
}

private extension Page {
    /// The page as far as its picture goes: a mark or a name of its own does not change it.
    var asDrawn: Page {
        var page = look
        page.revision = revision
        return page
    }
}

/// Draws a whole page, ink too, off the main actor and from its files alone.
actor PagePainter {
    nonisolated struct Job: Sendable {
        let page: Page
        let width: CGFloat
        let scale: CGFloat
        let files: PageFiles
        let media: URL
        let source: URL?
    }

    /// Its own reading of the PDF it drew from last.
    private var open: (url: URL, document: PDFDocument)?

    func picture(_ job: Job) -> UIImage {
        let ink = (try? Data(contentsOf: job.files.url(.ink))).flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
        if let source = job.source, open?.url != source { open = PDFDocument(url: source).map { (source, $0) } }
        return PageImage.image(job.page, ink: ink, source: job.source == nil ? nil : open?.document,
                               elements: PageElements.read(job.files.url(.elements)), media: job.media,
                               width: job.width, scale: job.scale)
    }
}
