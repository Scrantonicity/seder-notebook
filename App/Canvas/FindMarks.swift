import UIKit

/// The marks of what a search found, over the paper and under the ink. A layer for all of them
/// and one for the place the search stands on; a scroll only moves the layers.
final class FindMarks {
    /// What is marked: in each page's own space, all the places, and the one the search stands on.
    struct Marks: Equatable {
        var pages: [UUID: [CGRect]] = [:]
        var current: (page: UUID, rects: [CGRect])?

        static func == (a: Marks, b: Marks) -> Bool {
            a.pages == b.pages && a.current?.page == b.current?.page && a.current?.rects == b.current?.rects
        }
    }

    private let all = CAShapeLayer()
    private let one = CAShapeLayer()
    private var marks = Marks()

    /// Puts the layers in `host`, over whatever it shows.
    init(in host: UIView) {
        for layer in [all, one] {
            layer.anchorPoint = .zero
            layer.zPosition = 1
            layer.actions = ["path": NSNull(), "transform": NSNull(), "position": NSNull()]
            host.layer.addSublayer(layer)
        }
        // The colours of the marks lie over white slides and dark paper alike: they do not follow the screen's look.
        all.fillColor = UIColor.found.withAlphaComponent(0.35).cgColor
        one.fillColor = UIColor.found.withAlphaComponent(0.6).cgColor
        one.strokeColor = UIColor.found.cgColor
    }

    /// Shows `marks`, on the pages where they are now.
    func show(_ marks: Marks, layout: NotebookLayout) {
        self.marks = marks
        lay(out: layout)
    }

    /// The pages moved: the marks go with them.
    func lay(out layout: NotebookLayout) {
        let path = CGMutablePath()
        for (page, rects) in marks.pages {
            guard let origin = layout.frame(of: page)?.origin else { continue }
            for rect in rects { Self.add(rect, at: origin, to: path) }
        }
        all.path = path
        let mark = CGMutablePath()
        if let current = marks.current, let origin = layout.frame(of: current.page)?.origin {
            for rect in current.rects { Self.add(rect, at: origin, to: mark) }
        }
        one.path = mark
    }

    /// Follows the canvas, as the paper does.
    func sync(contentOffset: CGPoint, zoomScale: CGFloat) {
        guard zoomScale > 0 else { return }
        let place = CGAffineTransform(a: zoomScale, b: 0, c: 0, d: zoomScale, tx: -contentOffset.x, ty: -contentOffset.y)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [all, one] { layer.setAffineTransform(place) }
        one.lineWidth = 1.5 / zoomScale // the same line at any zoom
        CATransaction.commit()
    }

    private static func add(_ rect: CGRect, at origin: CGPoint, to path: CGMutablePath) {
        let rect = rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -2, dy: -1)
        path.addPath(CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: min(3, rect.height / 2), transform: nil))
    }
}
