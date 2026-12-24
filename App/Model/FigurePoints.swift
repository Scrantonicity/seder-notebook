import CoreGraphics
import Foundation

/// A figure taken by its corners, one at a time, and the lines of the paper a thing can lie on.
nonisolated extension PageElement {
    /// The handles of a figure that is changed by its points: one for each corner, and the four
    /// sides of an ellipse. Nil for what has no such points, or too many of them to hold.
    var pointGrips: [ElementGeometry.Grip]? {
        guard let shape, !shape.isLine else { return nil }
        if shape.form == .ellipse { return ElementGeometry.sides }
        let corners = shape.placed(in: frame)
        guard (3...Self.mostHandles).contains(corners.count), frame.width > 0, frame.height > 0 else { return nil }
        return corners.enumerated().map { .point($0.offset, x: ($0.element.x - frame.midX) / (frame.width / 2), y: ($0.element.y - frame.midY) / (frame.height / 2)) }
    }

    private static let mostHandles = 12

    /// The figure with one of its corners moved by `by` on the page, and every other where it was.
    func moving(_ corner: Int, by: CGPoint) -> PageElement {
        guard var shape, !shape.isLine, shape.form != .ellipse else { return self }
        var corners = shape.placed(in: frame)
        guard corners.indices.contains(corner) else { return self }
        let pull = ElementGeometry.turned(by, by: -angle)
        corners[corner] = CGPoint(x: corners[corner].x + pull.x, y: corners[corner].y + pull.y)
        let (xs, ys) = (corners.map(\.x), corners.map(\.y))
        let (left, right, top, bottom) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
        // Pulled flat it would be nothing: it stays as it was.
        guard right - left >= Self.leastSide, bottom - top >= Self.leastSide else { return self }
        shape.points = corners.map { CGPoint(x: ($0.x - left) / (right - left), y: ($0.y - top) / (bottom - top)) }
        let edge = shape.edge(in: frame)
        let box = CGRect(x: left, y: top, width: right - left, height: bottom - top).insetBy(dx: -edge, dy: -edge)
        // It turns around its middle, which is another one now.
        let (old, new) = (ElementGeometry.centre(of: frame), ElementGeometry.centre(of: box))
        let away = ElementGeometry.turned(CGPoint(x: new.x - old.x, y: new.y - old.y), by: angle)
        var element = self
        element.frame = box.offsetBy(dx: old.x + away.x - new.x, dy: old.y + away.y - new.y)
        element.kind = .shape(shape)
        return element
    }

    private static let leastSide: CGFloat = 4

    /// Taken by two fingers: moved, sized evenly and turned. A thing that is not sized is as it was.
    func pinched(from: (CGPoint, CGPoint), to: (CGPoint, CGPoint)) -> PageElement {
        let box = PageElement(frame: frame, kind: kind, angle: angle)
        return FrameMove(from: box, to: PageSelection.pinched(box, from: from, to: to)).element(self)
    }
}

#if canImport(UIKit)
nonisolated extension Page {
    /// The lines its paper is ruled with, where a thing can lie: its left side on one down
    /// the page, its foot on one across it.
    var ruling: (x: [CGFloat], y: [CGFloat]) {
        guard background == nil else { return ([], []) }
        let line = lineSpacing.points(own: PaperRenderer.lineSpacing, on: size), square = lineSpacing.points(own: PaperRenderer.gridSpacing, on: size)
        switch paper {
        case .blank: return ([], [])
        case .lined, .cornell: return ([], Array(stride(from: PaperRenderer.topMargin, to: size.height, by: line)))
        case .grid, .dotted: return (Array(stride(from: square, to: size.width, by: square)), Array(stride(from: square, to: size.height, by: square)))
        }
    }
}
#endif
