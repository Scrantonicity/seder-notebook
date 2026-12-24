import PencilKit
import UIKit

/// The writing of one page, to be read as letters. Its strokes are where the canvas has them.
struct PageInk {
    let page: UUID
    let strokes: [PKStroke]
    /// All of it, with a little room around it.
    let box: CGRect

    init?(page: UUID, strokes: [PKStroke]) {
        guard !strokes.isEmpty else { return nil }
        (self.page, self.strokes, box) = (page, strokes, Self.box(of: strokes).insetBy(dx: -Space.s3, dy: -Space.s3))
    }

    static func box(of strokes: [PKStroke]) -> CGRect { strokes.reduce(CGRect.null) { $0.union($1.renderBounds) } }

    /// What is written inside a part of the box: a stroke belongs where its middle is.
    func strokes(in part: CGRect?) -> [PKStroke] {
        guard let part else { return strokes }
        let frame = CGRect(x: box.minX + part.minX * box.width, y: box.minY + part.minY * box.height, width: part.width * box.width, height: part.height * box.height)
        return strokes.filter { frame.contains(CGPoint(x: $0.renderBounds.midX, y: $0.renderBounds.midY)) }
    }

    /// The strokes in black, whatever they were written in, on white or on nothing.
    func picture(of strokes: [PKStroke], onWhite: Bool) -> UIImage {
        let black = PKDrawing(strokes: strokes.map { stroke in
            var stroke = stroke
            stroke.ink = PKInk(stroke.ink.inkType, color: .black)
            return stroke
        })
        let frame = onWhite ? Self.box(of: strokes).insetBy(dx: -Space.s5, dy: -Space.s5) : box
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (2, onWhite)
        return UIGraphicsImageRenderer(size: frame.size, format: format).image { context in
            if onWhite { context.fill(CGRect(origin: .zero, size: frame.size), blendMode: .normal) }
            // In the dark the system turns black ink white.
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                black.image(from: frame, scale: 2).draw(in: CGRect(origin: .zero, size: frame.size))
            }
        }
    }
}

/// Handwriting that becomes typed letters, a formula or a graph.
extension ElementLayer {
    /// What is written on the page the student looks at, without what was only marked in it; or
    /// what the lasso went around, when that is what was asked about.
    func writing() -> PageInk? {
        if let reads {
            self.reads = nil
            guard let first = reads.first, let page = layout.nearestPage(to: first.renderBounds.midY) else { return nil }
            return PageInk(page: page, strokes: reads)
        }
        guard let page = landing()?.page else { return nil }
        return PageInk(page: page, strokes: canvas.drawing.strokes.filter {
            $0.ink.inkType != .marker && layout.nearestPage(to: $0.renderBounds.midY) == page
        })
    }

    /// `text` where the strokes are, and the strokes gone, as one step to take back. Strokes that
    /// are no longer as they were read stay under it: writing is never lost to a reading of it.
    func put(_ text: TextBody, for strokes: [PKStroke], on page: UUID) {
        guard !strokes.isEmpty, let origin = layout.origin(of: page) else { return }
        let page = (id: page, size: size(of: page))
        let written = PageInk.box(of: strokes).offsetBy(dx: -origin.x, dy: -origin.y)
        let width = min(max(written.width, text.graph == nil ? 120 : 240), page.size.width)
        let frame = CGRect(x: written.minX, y: written.minY, width: width, height: text.height(in: width, now: (width * 0.75).rounded()))
        let steps = history()
        steps?.beginUndoGrouping()
        put([PageElement(frame: ElementGeometry.onPage(frame, page: page.size), kind: .text(text))], on: page.id)
        canvas.takeOut(strokes, manager: steps)
        steps?.endUndoGrouping()
    }
}

extension PKCanvasView {
    /// Tells one stroke from another: when and how it was drawn, and where it is now.
    private struct Mark: Hashable {
        let made: Date, seed: UInt32, points: Int, place: CGPoint

        init(_ stroke: PKStroke) {
            (made, seed, points, place) = (stroke.path.creationDate, stroke.randomSeed, stroke.path.count, stroke.renderBounds.origin)
        }

        func hash(into hasher: inout Hasher) { hasher.combine(made) }
    }

    /// Takes the strokes out of the drawing, all of them or none, as a step that can be taken back.
    @discardableResult
    func takeOut(_ gone: [PKStroke], manager: UndoManager?) -> Bool {
        let marks = Set(gone.map(Mark.init))
        var strokes = drawing.strokes
        let places = strokes.indices.filter { marks.contains(Mark(strokes[$0])) }
        guard !gone.isEmpty, places.count == gone.count else { return false }
        let taken = places.map { (place: $0, stroke: strokes[$0]) }
        for place in places.reversed() { strokes.remove(at: place) }
        // The manager is its own target, as in every exchange of strokes: it outlives the canvas.
        if let manager { manager.registerUndo(withTarget: manager) { [weak self] in self?.putBack(taken, manager: $0) } }
        drawing = PKDrawing(strokes: strokes)
        return true
    }

    /// The strokes where they were, whatever became of the others meanwhile.
    func putBack(_ taken: [(place: Int, stroke: PKStroke)], manager: UndoManager?) {
        var strokes = drawing.strokes
        for (place, stroke) in taken { strokes.insert(stroke, at: min(place, strokes.count)) }
        if let manager { manager.registerUndo(withTarget: manager) { [weak self] in self?.takeOut(taken.map(\.stroke), manager: $0) } }
        drawing = PKDrawing(strokes: strokes)
    }
}
