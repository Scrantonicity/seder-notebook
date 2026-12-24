import PencilKit
import UIKit

/// What the screen says of a board besides the board itself.
@Observable
final class BoardSight {
    /// Nothing that is on the board is in sight: the screen offers the way back.
    fileprivate(set) var isAway = false
    /// The student asked for all of the board, and it reaches further than one screen shows.
    fileprivate(set) var isSpread = false

    /// It is said once, and goes.
    @ObservationIgnored private var saying: Task<Void, Never>?

    fileprivate func sayItIsSpread() {
        isSpread = true
        saying?.cancel()
        saying = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.isSpread = false }
        }
    }
}

/// Finding one's way on a board, which has no pages to turn to: everything on one screen, back
/// to what is written, and whether anything of it is in sight.
extension NotebookCanvasView {
    private var boardThings: [PageElement] { layout.isBoard ? layout.ids.first.map { things.elements(on: $0) } ?? [] : [] }

    /// Everything on the board, in the canvas' space. Nil for an empty one.
    var written: CGRect? {
        let ink = canvas.drawing
        let box = boardThings.reduce(ink.strokes.isEmpty ? CGRect.null : ink.bounds) {
            $0.union(ElementGeometry.bounds(of: $1).offsetBy(dx: Board.middle.x, dy: Board.middle.y))
        }
        return box.isNull || box.isInfinite ? nil : box
    }

    /// The whole board on the screen, and never larger than it is; a new one, where it begins.
    /// False when it is spread too far for that: then what was written last is on the screen, as
    /// small as it gets.
    @discardableResult func showAll() -> Bool {
        guard fit > 0 else { return true }
        guard let box = written else {
            go(to: CGPoint(x: Board.middle.x + Board.start.x, y: Board.middle.y + Board.start.y), zoom: Board.full)
            return true
        }
        let room = canvas.bounds.inset(by: canvas.contentInset)
        let needed = min(room.width / (box.width + 2 * Board.margin), room.height / (box.height + 2 * Board.margin))
        guard needed >= Board.least else {
            let last = canvas.drawing.strokes.last?.renderBounds ?? box
            go(to: CGPoint(x: last.midX, y: last.midY), zoom: Board.least)
            return false
        }
        go(to: CGPoint(x: box.midX, y: box.midY), zoom: min(needed, Board.full))
        return true
    }

    /// As asked for from the menu, which says so when it cannot be done.
    func showAllAsked() {
        if !showAll() { handle?.board.sayItIsSpread() }
    }

    /// Back to what is on the board, at the zoom of now: to its middle when all of it fits the
    /// screen, else to the thing closest to where the student is.
    func backToContent() {
        guard let box = written else {
            showAll()
            return
        }
        let here = visible
        var place = box
        if box.width > here.width || box.height > here.height {
            func far(_ frame: CGRect) -> CGFloat { hypot(frame.midX - here.midX, frame.midY - here.midY) }
            let frames = canvas.drawing.strokes.map(\.renderBounds)
                + boardThings.map { ElementGeometry.bounds(of: $0).offsetBy(dx: Board.middle.x, dy: Board.middle.y) }
            place = frames.min { far($0) < far($1) } ?? box
        }
        go(to: CGPoint(x: place.midX, y: place.midY), zoom: canvas.zoomScale, animated: window != nil && !UIAccessibility.isReduceMotionEnabled)
        lookForContent()
    }

    /// Puts a place of the canvas in the middle of what nothing covers.
    func go(to place: CGPoint, zoom: CGFloat, animated: Bool = false) {
        canvas.zoomScale = zoom
        let (inset, size) = (canvas.contentInset, canvas.contentSize)
        let room = canvas.bounds.inset(by: inset).size
        func offset(_ place: CGFloat, _ room: CGFloat, _ before: CGFloat, _ after: CGFloat, _ whole: CGFloat, _ screen: CGFloat) -> CGFloat {
            max(-before, min(place * zoom - room / 2 - before, whole - screen + after))
        }
        canvas.setContentOffset(CGPoint(x: offset(place.x, room.width, inset.left, inset.right, size.width, canvas.bounds.width),
                                        y: offset(place.y, room.height, inset.top, inset.bottom, size.height, canvas.bounds.height)), animated: animated)
        lookForContent()
    }

    /// Whether something of the board is in sight. Asked when a movement ends, not on its way.
    func lookForContent() {
        guard let sight = handle?.board else { return }
        var away = false
        if layout.isBoard, fit > 0, let box = written {
            let here = visible
            away = !box.intersects(here) || !(boardThings.contains { ElementGeometry.bounds(of: $0).offsetBy(dx: Board.middle.x, dy: Board.middle.y).intersects(here) }
                || canvas.drawing.strokes.contains { $0.renderBounds.intersects(here) })
        }
        // Not from inside a layout pass: the screen follows this.
        if sight.isAway != away { Task { sight.isAway = away } }
    }
}
