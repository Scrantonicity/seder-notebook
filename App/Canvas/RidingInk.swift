import PencilKit
import UIKit

/// What was written on a picture, on a note or in a table goes where it goes, and what was marked in a text goes with it.
nonisolated extension PageElement {
    /// A picture that was sent back leaves the ink where it is, until it is brought forward again.
    var carriesInk: Bool { picture.map { $0.alone != true } ?? (text != nil) }

    /// The strokes that go with it, most of which lie on it, by their places. `page` is where its page begins in the canvas.
    func carried(of strokes: [PKStroke], page: CGPoint) -> [Int] {
        guard carriesInk else { return [] }
        // Only its highlights go with a text that is no note and no table: what is written beside short
        // lines is in its box as well, and is not about it.
        let marksAlone = text.map { $0.note == nil && $0.table == nil } ?? false
        let centre = ElementGeometry.centre(of: frame), here = frame.offsetBy(dx: page.x, dy: page.y)
        return strokes.indices.filter { at in
            guard !marksAlone || strokes[at].ink.inkType == .marker, InkPick.near(strokes[at], here) else { return false }
            var box = strokes[at].renderBounds.offsetBy(dx: -page.x, dy: -page.y)
            guard box.width > 0, box.height > 0 else { return false }
            let away = ElementGeometry.turned(CGPoint(x: box.midX - centre.x, y: box.midY - centre.y), by: -angle)
            box.origin = CGPoint(x: centre.x + away.x - box.width / 2, y: centre.y + away.y - box.height / 2)
            let on = box.intersection(frame)
            return !on.isNull && on.width * on.height > box.width * box.height / 2
        }
    }
}

nonisolated extension PageElements {
    /// One place up or down, or (`far`) all the way. Nil when nothing changes by it.
    static func ordered(_ id: UUID, up: Bool, far: Bool, in elements: [PageElement]) -> [PageElement]? {
        let piled = far ? sent(id, toFront: up, in: elements) : moved(id, up: up, in: elements)
        var all = piled ?? elements
        guard let at = all.firstIndex(where: { $0.id == id }), var picture = all[at].picture, (picture.alone == true) == up else { return piled }
        picture.alone = up ? nil : true
        all[at].kind = .picture(picture)
        return all
    }
}

extension ElementLayer {
    /// Ink that is in the hand with the thing it lies on.
    struct Riding {
        /// The canvas' ink when it was taken, and which of it was.
        let whole: PKDrawing
        let places: [Int]
        let page: UUID
        /// The thing as it was then.
        let start: PageElement
        let view: UIImageView
        /// Where the picture of the ink lay on the page.
        let bounds: CGRect
    }

    /// All the ink of the canvas while some of it is in the hand, and where in it that is. What was written or erased since
    /// is told by what is on the canvas now, and not by how many strokes there are.
    var wholeInk: (ink: PKDrawing, places: [Int])? {
        guard let riding else { return nil }
        let all = riding.whole.strokes, rides = Set(riding.places), left = all.indices.filter { !rides.contains($0) }
        let since = InkChange.between(left.map { all[$0] }, canvas.drawing.strokes)
        guard !since.isEmpty else { return (riding.whole, riding.places) }
        let gone = Set(since.out.map { left[$0.at] }), stays = all.indices.filter { !gone.contains($0) }
        let others = stays.indices.filter { !rides.contains(stays[$0]) }
        // A new stroke lies right under the one it is under on the canvas, and over all when there is none.
        let spots = since.put.enumerated().map { n, new in others.indices.contains(new.at - n) ? others[new.at - n] : stays.count }
        var ink = stays.map { all[$0] }
        for (new, spot) in zip(since.put, spots).reversed() { ink.insert(new.stroke, at: spot) }
        let places = stays.indices.filter { rides.contains(stays[$0]) }.map { at in at + spots.count { $0 <= at } }
        return (PKDrawing(strokes: ink), places)
    }

    /// All of the ink is on the canvas from here, also under a pencil that is down: for a step back, and for a tool of the
    /// app's own that is about to read it. The thing in the hand is let go of.
    func gatherInk() {
        guard riding != nil else { return }
        if drag != nil { drop(keeps: false) }
        putInkBack(now: true)
    }

    /// Sent back, the chosen picture would leave ink that lies on it.
    func leavesInk(_ chosen: Chosen) -> Bool {
        guard chosen.element.picture != nil, chosen.element.carriesInk, let origin = layout.origin(of: chosen.page) else { return false }
        return !chosen.element.carried(of: canvas.drawing.strokes, page: origin).isEmpty
    }

    /// The finger began to move the chosen thing: from here its ink goes with it.
    func takeInk(_ grip: ElementGeometry.Grip) {
        guard riding == nil, !penDown, let chosen, chosen.element.carriesInk, let origin = layout.origin(of: chosen.page) else { return }
        // A note made larger is more room for the same writing.
        if case .edge = grip, chosen.element.picture == nil { return }
        let all = canvas.drawing, strokes = all.strokes, places = chosen.element.carried(of: strokes, page: origin)
        guard !places.isEmpty else { return }
        let ink = PKDrawing(strokes: places.map { strokes[$0] }).transformed(using: CGAffineTransform(translationX: -origin.x, y: -origin.y))
        let bounds = ink.bounds.insetBy(dx: -2, dy: -2).integral
        let sharp = min(zoom * max(1, traitCollection.displayScale), LiftedElement.longestSide / max(bounds.width, bounds.height, 1))
        let look = LassoLayer.Look(ink: ink, things: [], paper: page(chosen.page)?.paperColor ?? .white, media: nil, bounds: bounds, scale: sharp, traits: canvas.traitCollection)
        let view = UIImageView(image: look.image())
        view.bounds.size = bounds.size
        insertSubview(view, belowSubview: tapes)
        riding = Riding(whole: all, places: places, page: chosen.page, start: chosen.element, view: view, bounds: bounds)
        let gone = Set(places)
        canvas.drawing = PKDrawing(strokes: strokes.indices.filter { !gone.contains($0) }.map { strokes[$0] })
        showInk()
    }

    /// The ink in the hand, where its thing now is.
    func showInk() {
        guard let riding else { return }
        let now = chosen.flatMap { $0.element.id == riding.start.id ? $0.element : nil } ?? riding.start
        let way = FrameMove(from: riding.start, to: now).way
        riding.view.center = onScreen(ElementGeometry.centre(of: riding.bounds).applying(way), of: riding.page)
        riding.view.transform = CGAffineTransform(a: way.a * zoom, b: way.b * zoom, c: way.c * zoom, d: way.d * zoom, tx: 0, ty: 0)
    }

    /// The thing was let go of: it and its ink lie where they now are, and one step takes both
    /// back. False when there is no ink with it, or it is where it was.
    func landInk() -> Bool {
        guard let riding, let whole = wholeInk, let new = chosen?.element, new.id == riding.start.id,
              new.frame != riding.start.frame || new.angle != riding.start.angle else {
            putInkBack()
            return false
        }
        self.riding = nil
        leave(riding.view)
        if withInk(riding.start, to: new, on: riding.page, whole.ink, whole.places) { return true }
        canvas.drawing = whole.ink
        return false
    }

    /// `old` becomes `new`, and the ink on it goes along, in one step back. False when there is none.
    func withInk(_ old: PageElement, to new: PageElement, on page: UUID, _ whole: PKDrawing? = nil, _ places: [Int]? = nil) -> Bool {
        guard let origin = layout.origin(of: page) else { return false }
        let strokes = (whole ?? canvas.drawing).strokes, places = places ?? old.carried(of: strokes, page: origin)
        guard !places.isEmpty else { return false }
        let way = FrameMove(from: old, to: new)
        let all = elements(on: page).map { $0.id == new.id ? new : $0 }
        let done = canvas.change(.swap(places, of: strokes, for: places.map { way.stroke(strokes[$0], page: origin) }), of: whole, undoManager: history()) { [self] in
            set(all, on: page)
        }
        if done { refreshChosen() }
        return done
    }

    /// The table `old` becomes `new`, and the ink in each cell goes with the cell, in one step back
    /// with `change`. `places`: where each cell now is, when they changed places. False, and
    /// nothing was done, when no ink has to move.
    func withCells(_ old: PageElement, to new: PageElement, _ places: [TableBody.Place: TableBody.Place]? = nil, on page: UUID,
                   and change: @escaping @MainActor () -> Void) -> Bool {
        guard !penDown, let was = old.text?.table, let now = new.text?.table, let origin = layout.origin(of: page) else { return false }
        let strokes = canvas.drawing.strokes, written = old.carried(of: strokes, page: origin)
        guard !written.isEmpty else { return false }
        let (from, to) = (TableLayout(was), TableLayout(now))
        /// The corner a cell is read from, on the page.
        func corner(_ cell: CGRect, of table: PageElement) -> CGPoint {
            let middle = ElementGeometry.centre(of: table.frame)
            let aside = ElementGeometry.turned(CGPoint(x: (now.rightToLeft ? cell.maxX : cell.minX) - table.frame.width / 2, y: cell.minY - table.frame.height / 2), by: table.angle)
            return CGPoint(x: middle.x + aside.x, y: middle.y + aside.y)
        }
        var (moved, ink) = ([Int](), [PKStroke]())
        for at in written {
            var stroke = strokes[at]
            let box = stroke.renderBounds
            let own = ElementGeometry.local(CGPoint(x: box.midX - origin.x, y: box.midY - origin.y), in: old)
            let cell = from.place(at: CGPoint(x: own.x - old.frame.minX, y: own.y - old.frame.minY))
            // The ink of a cell that was deleted stays where it was written.
            guard let goes = places == nil ? cell : places?[cell], now.has(goes) else { continue }
            let (a, b) = (corner(from.frame(of: cell), of: old), corner(to.frame(of: goes), of: new))
            guard abs(a.x - b.x) > 0.01 || abs(a.y - b.y) > 0.01 else { continue }
            stroke.transform = stroke.transform.concatenating(CGAffineTransform(translationX: b.x - a.x, y: b.y - a.y))
            moved.append(at)
            ink.append(stroke)
        }
        guard !moved.isEmpty else { return false }
        return canvas.change(.swap(moved, of: strokes, for: ink), undoManager: history(), and: change)
    }

    /// The ink goes back to where it was taken from. Not under a pencil that writes, unless it has to be `now`: what it
    /// writes is not in the drawing yet, and would not come into it.
    func putInkBack(now: Bool = false) {
        guard let riding else { return }
        guard now || !penDown else {
            Task { [weak self, view = riding.view] in
                while self?.penDown == true { try? await Task.sleep(for: .milliseconds(50)) }
                try? await Task.sleep(for: LassoLayer.settles)
                // It may be back by now, and other ink in the hand.
                if self?.riding?.view === view { self?.putInkBack() }
            }
            return
        }
        let whole = wholeInk
        self.riding = nil
        if let whole { canvas.drawing = whole.ink }
        leave(riding.view)
    }

    /// The canvas draws what it is given a moment later: until then the picture of it stays.
    private func leave(_ view: UIView) {
        Task {
            try? await Task.sleep(for: LassoLayer.settles)
            view.removeFromSuperview()
        }
    }
}
