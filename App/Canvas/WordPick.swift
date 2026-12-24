import PDFKit
import PencilKit
import SwiftUI
import UIKit

/// Words of the file a page lies on, chosen by a finger: it rests on one, and goes along them to the
/// last. They are not the page's own, so all there is to do with them is to copy or to mark them.
final class WordPick {
    /// The file's page under a place of the canvas, and the way from its space to the canvas'.
    var slide: (CGPoint) -> (page: PDFPage, way: CGAffineTransform)? = { _ in nil }
    /// Asked for a mark over these lines, as the highlighter is set.
    var onMark: (_ lines: [CGRect], _ upright: Bool) -> Void = { _, _ in }

    private let canvas: PKCanvasView
    private let feeler: Feeler
    private let ground = CAShapeLayer()
    private var from: (place: CGPoint, page: PDFPage, way: CGAffineTransform)?
    /// Each line that is chosen, in the canvas' own space, unzoomed.
    private(set) var lines: [CGRect] = []
    private(set) var string = ""

    init(canvas: PKCanvasView, over view: UIView, feeler: Feeler) {
        (self.canvas, self.feeler) = (canvas, feeler)
        ground.isHidden = true
        ground.fillColor = UIColor(Color.accent).withAlphaComponent(0.28).cgColor
        ground.actions = ["path": NSNull(), "hidden": NSNull()]
        view.layer.addSublayer(ground)
    }

    var isOn: Bool { from != nil }

    /// Begins on the word at `place` of the canvas, unzoomed. False when there is none.
    @discardableResult
    func begin(at place: CGPoint) -> Bool {
        letGo()
        guard let (page, way) = slide(place), TextMarks.word(at: place, on: page, way) != nil else { return false }
        from = (place, page, way)
        feeler.made(at: CGPoint(x: place.x * canvas.zoomScale, y: place.y * canvas.zoomScale))
        go(to: place)
        return true
    }

    func go(to place: CGPoint) {
        guard let from, let chosen = TextMarks.words(from: from.place, to: place, on: from.page, from.way) else { return }
        lines = TextMarks.lines(of: chosen, on: from.page, from.way)
        string = chosen.string ?? ""
        show()
    }

    /// Shows the chosen words where they are now.
    func show() {
        guard isOn else { return }
        let zoom = canvas.zoomScale, offset = canvas.contentOffset
        let path = CGMutablePath()
        path.addRects(lines, transform: CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: -offset.x, ty: -offset.y))
        ground.path = path
        ground.isHidden = false
    }

    func mark() {
        guard let from else { return }
        onMark(lines, abs(from.way.a) >= abs(from.way.b))
        letGo()
    }

    func letGo() {
        (from, lines, string) = (nil, [], "")
        ground.isHidden = true
    }
}
