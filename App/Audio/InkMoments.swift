// A finished path is only read, which any thread may do.
@preconcurrency import CoreGraphics
import Foundation
import PencilKit

/// A stroke, a text or a picture that was put on a page while a recording ran or played.
nonisolated struct InkMark: Sendable {
    let recording: UUID
    /// Where in the recording it began, and how long writing it took.
    let second: Double
    let lasted: Double
    let page: UUID
    /// Where it is in the notebook, in the points of its pages.
    let path: CGPath
    /// How wide the ink is. Zero for a text or a picture, whose path is its box.
    let width: CGFloat
    /// The box around it, kept because asking a path for it reads the whole path.
    let box: CGRect

    init(recording: UUID, second: Double, lasted: Double, page: UUID, path: CGPath, width: CGFloat) {
        (self.recording, self.second, self.lasted, self.page, self.path, self.width) = (recording, second, lasted, page, path, width)
        box = path.boundingBoxOfPath.insetBy(dx: -width / 2, dy: -width / 2)
    }

    /// A finger is not a pencil: this near the ink is on it.
    static let reach: CGFloat = 12

    func isUnder(_ point: CGPoint) -> Bool {
        guard box.insetBy(dx: -Self.reach, dy: -Self.reach).contains(point) else { return false }
        if width == 0 { return path.contains(point) }
        return path.copy(strokingWithWidth: width + 2 * Self.reach, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(point)
    }
}

/// Finds the moment of everything on the pages.
nonisolated enum InkMoments {
    struct Element: Sendable {
        let id: UUID
        let page: UUID
        /// In the notebook's points.
        let frame: CGRect
    }

    /// Where a page lies among the others, in the notebook's points.
    struct PagePlace: Sendable {
        let id: UUID
        let frame: CGRect
    }

    /// Everything on the pages that has a moment, from the first to the last. Where the same
    /// sound is in two recordings, `first` is the one meant. Reads every stroke: away from the
    /// main actor, and once for each time the ink changed.
    @concurrent
    static func marks(ink: PKDrawing, elements: [Element], pages: [PagePlace], book: RecordingBook, map: TimeMap, first: UUID?) async -> [InkMark] {
        guard !map.isEmpty else { return [] }
        var marks: [InkMark] = []
        for stroke in ink.strokes {
            guard let moment = map.moment(at: stroke.path.creationDate), let place = book.place(of: moment, first: first) else { continue }
            if Task.isCancelled { return [] }
            let (path, width) = line(of: stroke)
            let middle = path.boundingBoxOfPath.midY
            guard let page = pages.first(where: { middle >= $0.frame.minY && middle <= $0.frame.maxY }) else { continue }
            marks.append(InkMark(recording: place.recording, second: place.second, lasted: stroke.path.last?.timeOffset ?? 0,
                                 page: page.id, path: path, width: width))
        }
        for element in elements {
            guard let date = book.added[element.id.uuidString], let moment = map.moment(at: date),
                  let place = book.place(of: moment, first: first) else { continue }
            marks.append(InkMark(recording: place.recording, second: place.second, lasted: 0, page: element.page,
                                 path: CGPath(rect: element.frame, transform: nil), width: 0))
        }
        return marks.sorted { $0.second < $1.second }
    }

    /// The middle of the stroke, and its width at the widest.
    private static func line(of stroke: PKStroke) -> (CGPath, CGFloat) {
        let path = CGMutablePath()
        var width: CGFloat = 0
        for point in stroke.path.interpolatedPoints(by: .distance(4)) {
            let at = point.location.applying(stroke.transform)
            if path.isEmpty {
                path.move(to: at)
                path.addLine(to: at) // a dot is a line too
            } else {
                path.addLine(to: at)
            }
            width = max(width, point.size.width, point.size.height)
        }
        return (path, max(1, width))
    }
}
