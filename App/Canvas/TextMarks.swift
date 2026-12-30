import PDFKit
import PencilKit
import UIKit

/// A highlighter that follows the words of the file a page lies on. It rests on the first word,
/// and from there marks from word to word, a straight mark for each line, until the pencil lifts.
/// The strokes after it do so at once, until another tool is taken. The marks are ink like any other.
final class TextMarks {
    /// The file's page under a place of the canvas, and the way from its space to the canvas'.
    var slide: (CGPoint) -> (page: PDFPage, way: CGAffineTransform)? = { _ in nil }
    /// The pencil lifted: the marks to put on the page; none when it marked nothing. Whoever is
    /// told lets PencilKit draw again.
    var onMade: ([PKStroke]) -> Void = { _ in }

    /// The stroke in hand became marks.
    var onBegan: () -> Void = {}

    private let canvas: PKCanvasView
    private let feeler: Feeler
    private let preview = CAShapeLayer()
    private var watching: Task<Void, Never>?
    /// Where it began, and with what: the marker may be out of the hand before the pencil lifts.
    private var from: (place: CGPoint, page: PDFPage, way: CGAffineTransform, tool: PKInkingTool)?
    private(set) var lines: [CGRect] = []
    /// Marks go along the words from the pencil's coming down.
    private(set) var goesOn = false

    /// How long the pencil rests on the first word.
    static let hold: Duration = .milliseconds(400)
    /// How far from a word, on the page, the pencil still means it.
    static let slack: CGFloat = 4

    init(canvas: PKCanvasView, over view: UIView, feeler: Feeler) {
        (self.canvas, self.feeler) = (canvas, feeler)
        preview.isHidden = true
        preview.opacity = 0.5
        preview.actions = ["path": NSNull(), "hidden": NSNull(), "fillColor": NSNull()]
        view.layer.addSublayer(preview)
    }

    var isOn: Bool { from != nil }

    /// A highlighter came down. `steps`: where it was since, in the canvas' own space, unzoomed.
    func watch(_ steps: @escaping () -> [HeldFigure.Step]) {
        watching?.cancel()
        let wait = goesOn ? .zero : Self.hold
        watching = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self, let first = steps().first?.place else { return }
            let moved = steps().contains { hypot($0.place.x - first.x, $0.place.y - first.y) * self.canvas.zoomScale > 2 * Rest.slack }
            guard goesOn || !moved, begin(at: first) else { return }
            if let last = steps().last { go(to: last.place) }
        }
    }

    func stopWatching() {
        watching?.cancel()
        watching = nil
    }

    /// Another tool is in the hand.
    func toolChanged() { goesOn = false }

    /// Begins on the word at `place`. False when there is none.
    @discardableResult
    func begin(at place: CGPoint) -> Bool {
        guard from == nil, let tool = canvas.tool as? PKInkingTool, let (page, way) = slide(place), Self.word(at: place, on: page, way) != nil else { return false }
        (from, goesOn) = ((place, page, way, tool), true)
        // PencilKit lets go of the stroke, and takes no other until the pencil has lifted.
        canvas.drawingGestureRecognizer.isEnabled = false
        onBegan()
        feeler.made(at: CGPoint(x: place.x * canvas.zoomScale, y: place.y * canvas.zoomScale))
        go(to: place)
        return true
    }

    func go(to place: CGPoint) {
        guard let from else { return }
        lines = Self.lines(from: from.place, to: place, on: from.page, from.way)
        show()
    }

    func finish() {
        stopWatching()
        guard let from else { return }
        let upright = abs(from.way.a) >= abs(from.way.b)
        let marks = lines.compactMap { Self.mark($0, tool: from.tool, upright: upright) }
        (self.from, lines, preview.isHidden) = (nil, [], true)
        onMade(marks)
    }

    /// Shows the marks where they are now.
    func show() {
        guard let tool = from?.tool else { return }
        let zoom = canvas.zoomScale, offset = canvas.contentOffset
        let path = CGMutablePath()
        path.addRects(lines, transform: CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: -offset.x, ty: -offset.y))
        preview.path = path
        preview.fillColor = tool.color.withAlphaComponent(1).cgColor
        preview.isHidden = false
    }

    // MARK: Words

    static func word(at place: CGPoint, on page: PDFPage, _ way: CGAffineTransform) -> PDFSelection? {
        guard let word = page.selectionForWord(at: place.applying(way.inverted())), !(word.string ?? "").allSatisfy(\.isWhitespace),
              word.bounds(for: page).applying(way).insetBy(dx: -slack, dy: -slack).contains(place) else { return nil }
        return word
    }

    /// The lines between two places, each from its first word to its last.
    static func lines(from a: CGPoint, to b: CGPoint, on page: PDFPage, _ way: CGAffineTransform) -> [CGRect] {
        words(from: a, to: b, on: page, way).map { lines(of: $0, on: page, way) } ?? []
    }

    /// The words between two places, the first and the last whole. Nil when the first is none.
    static func words(from a: CGPoint, to b: CGPoint, on page: PDFPage, _ way: CGAffineTransform) -> PDFSelection? {
        let back = way.inverted()
        guard let first = word(at: a, on: page, way) else { return nil }
        // One run of the page's letters: selections that are added to one another do not always become one.
        let parts = [first, page.selection(from: a.applying(back), to: b.applying(back)), word(at: b, on: page, way)].compactMap(\.self)
        let letters = parts.flatMap { part in (0..<part.numberOfTextRanges(on: page)).map { part.range(at: $0, on: page) } }.filter { $0.location != NSNotFound }
        guard let all = letters.first.map({ letters.reduce($0) { $0.union($1) } }) else { return first }
        return page.selection(for: all) ?? first
    }

    static func lines(of words: PDFSelection, on page: PDFPage, _ way: CGAffineTransform) -> [CGRect] {
        joined(words.selectionsByLine().map { $0.bounds(for: page).applying(way) }, upright: abs(way.a) >= abs(way.b))
    }

    /// Parts of one line are one mark; the columns of a page are not.
    nonisolated static func joined(_ parts: [CGRect], upright: Bool = true) -> [CGRect] {
        let flip = { (rect: CGRect) in upright ? rect : CGRect(x: rect.minY, y: rect.minX, width: rect.height, height: rect.width) }
        var lines: [CGRect] = []
        for part in parts.map(flip).filter({ $0.width > 0 && $0.height > 0 }).sorted(by: { ($0.midY, $0.minX) < ($1.midY, $1.minX) }) {
            let one = lines.firstIndex { line in
                let low = min(line.height, part.height)
                return min(line.maxY, part.maxY) - max(line.minY, part.minY) > low / 2 && max(line.minX, part.minX) - min(line.maxX, part.maxX) < 2 * low
            }
            if let one { lines[one] = lines[one].union(part) } else { lines.append(part) }
        }
        return lines.map(flip)
    }

    /// A straight stroke of the highlighter over one line of words, as high as the line is.
    static func mark(_ line: CGRect, tool: PKInkingTool, upright: Bool = true) -> PKStroke? {
        let (a, b) = upright ? (CGPoint(x: line.minX, y: line.midY), CGPoint(x: line.maxX, y: line.midY)) : (CGPoint(x: line.midX, y: line.minY), CGPoint(x: line.midX, y: line.maxY))
        let wide = Nib(tool, width: 1.5 * (upright ? line.height : line.width)) // its points are as large as the line is high
        return HeldFigure.stroke([.init(place: a, time: 0), .init(place: b, time: 0.1)], tool: wide).map { ShapeRecognizer.stroke(for: .line(a, b), like: $0) }
    }
}
