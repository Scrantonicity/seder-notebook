import CoreGraphics
import Foundation

/// How the things on a page are placed, moved, sized, turned and piled: arithmetic alone, in the
/// page's own points.
nonisolated enum ElementGeometry {
    /// What a finger holds a chosen element by. A corner and a side are named by where they are
    /// before the element is turned: `x` and `y` are -1, 0 or 1 from its middle.
    enum Grip: Hashable, Sendable {
        case body, turn
        case edge(x: CGFloat, y: CGFloat)
        /// An end of a line, its start or its other end, where it stands in the line's frame.
        case end(first: Bool, x: CGFloat, y: CGFloat)
        /// A corner of a figure that is changed by its points, where it stands in the figure's frame.
        case point(Int, x: CGFloat, y: CGFloat)
    }

    /// The lines an element lies on while it is moved: shown until the finger lifts.
    struct Guides: Hashable, Sendable {
        var x: CGFloat?
        var y: CGFloat?
    }

    /// An element is never smaller than this in either direction, so it can be held.
    static let least: CGFloat = 32
    /// Between the page's edge and a text that was put near it.
    static let margin: CGFloat = 24

    // MARK: Where it is

    static func centre(of frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

    static func turned(_ vector: CGPoint, by degrees: CGFloat) -> CGPoint {
        let (sin, cos) = (sin(degrees * .pi / 180), cos(degrees * .pi / 180))
        return CGPoint(x: vector.x * cos - vector.y * sin, y: vector.x * sin + vector.y * cos)
    }

    /// A place inside the element, as parts of half its size from its middle, on the page.
    static func place(x: CGFloat, y: CGFloat, of element: PageElement) -> CGPoint {
        let (frame, at) = (element.frame, turned(CGPoint(x: x * element.frame.width / 2, y: y * element.frame.height / 2), by: element.angle))
        return CGPoint(x: frame.midX + at.x, y: frame.midY + at.y)
    }

    /// `point` of the page as the element's own space has it: the box as if it were not turned.
    static func local(_ point: CGPoint, in element: PageElement) -> CGPoint {
        let centre = centre(of: element.frame)
        let back = turned(CGPoint(x: point.x - centre.x, y: point.y - centre.y), by: -element.angle)
        return CGPoint(x: centre.x + back.x, y: centre.y + back.y)
    }

    /// The upright box around the element as it is turned.
    static func bounds(of element: PageElement) -> CGRect {
        let corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { place(x: $0.0, y: $0.1, of: element) }
        let (xs, ys) = (corners.map(\.x), corners.map(\.y))
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// The highest element under `point`. `slack` reaches a little past a small one's edge.
    static func element(at point: CGPoint, in elements: [PageElement], slack: CGFloat = 0) -> PageElement? {
        let pile = PageElements.pile(elements)
        // A figure is found by its line first: what stands inside an empty one is not hidden by it.
        return pile.last { touches(point, $0, slack: slack) } ?? pile.last { touches(point, $0, slack: slack, inside: true) }
    }

    /// Whether a place on the page touches what an element shows. `inside`: the empty middle of
    /// a figure counts as well.
    static func touches(_ point: CGPoint, _ element: PageElement, slack: CGFloat, inside: Bool = false) -> Bool {
        guard !element.isHidden else { return false }
        let place = local(point, in: element)
        return switch element.kind {
        case .text, .picture: element.frame.insetBy(dx: -slack, dy: -slack).contains(place)
        case .shape(let shape): shape.touches(place, in: element.frame, slack: slack, inside: inside)
        case .tape, .unknown: false
        }
    }

    // MARK: A new one

    /// Where a text starts that is typed from `point`: its first letter stands there, its lines
    /// run on to the page's margin, and it is on the page whole.
    static func textBox(from point: CGPoint, rightToLeft: Bool, lineHeight: CGFloat, page: CGSize) -> CGRect {
        if page.isEndless {
            let width = (page.sheet.width * 0.6).rounded()
            return CGRect(x: rightToLeft ? point.x - width : point.x, y: point.y - lineHeight / 2, width: width, height: lineHeight)
        }
        let least: CGFloat = 120
        let y = min(max(0, point.y - lineHeight / 2), max(0, page.height - lineHeight))
        let start = min(max(margin, point.x), page.width - margin)
        if rightToLeft {
            let right = max(start, margin + least)
            return CGRect(x: margin, y: y, width: right - margin, height: lineHeight)
        }
        let left = min(start, page.width - margin - least)
        return CGRect(x: left, y: y, width: page.width - margin - left, height: lineHeight)
    }

    /// `frame` moved by the least that puts it on the page; one larger than the page is at its start.
    static func onPage(_ frame: CGRect, page: CGSize) -> CGRect {
        page.isEndless ? frame : CGRect(x: max(0, min(frame.minX, page.width - frame.width)), y: max(0, min(frame.minY, page.height - frame.height)),
               width: frame.width, height: frame.height)
    }

    /// The side of a text's box that stays when the box follows the text: `x` as in `place`.
    static func anchor(of text: TextBody) -> CGFloat {
        switch text.alignment ?? (text.rightToLeft ? .right : .left) {
        case .right: 1
        case .middle: 0
        case .left: -1
        }
    }

    /// A text's box as wide as the page lets it be from the side its lines hold to: how it is
    /// typed in, so that a short line does not break at the end of the word it had.
    static func roomy(_ element: PageElement, page: CGSize) -> PageElement {
        guard let text = element.text, text.padding == 0, element.angle == 0 else { return element }
        let (frame, x) = (element.frame, anchor(of: text))
        let width = switch x {
        case _ where page.isEndless: page.sheet.width * 0.6
        case 1: frame.maxX - margin
        case -1: page.width - margin - frame.minX
        default: 2 * min(frame.midX - margin, page.width - margin - frame.midX)
        }
        return resized(element, to: CGSize(width: max(frame.width, width), height: frame.height), holding: x, -1)
    }

    // MARK: What a finger holds it by

    static let sides: [Grip] = [.edge(x: -1, y: 0), .edge(x: 1, y: 0), .edge(x: 0, y: -1), .edge(x: 0, y: 1)]
    static let corners: [Grip] = [.edge(x: -1, y: -1), .edge(x: 1, y: -1), .edge(x: 1, y: 1), .edge(x: -1, y: 1)]

    /// The handles of a chosen element. A text's height is that of its lines, so it is only
    /// made wider or narrower.
    static func grips(of element: PageElement) -> [Grip] {
        switch element.kind {
        case .text(let text): (text.isFree ? corners : [.edge(x: -1, y: 0), .edge(x: 1, y: 0)]) + [.turn]
        case .picture: corners + [.turn]
        case .shape(let shape):
            shape.isLine ? [.end(first: true, x: 2 * shape.start.x - 1, y: 2 * shape.start.y - 1), .end(first: false, x: 2 * shape.end.x - 1, y: 2 * shape.end.y - 1)]
                : corners + sides + [.turn]
        case .tape, .unknown: []
        }
    }

    /// Where a handle of `box` stands before the box is turned; the one that turns it, `stem` under it.
    static func point(of grip: Grip, on box: CGRect, stem: CGFloat) -> CGPoint {
        switch grip {
        case .body: centre(of: box)
        case .turn: CGPoint(x: box.midX, y: box.maxY + stem)
        case .edge(let x, let y), .end(_, let x, let y), .point(_, let x, let y): CGPoint(x: box.midX + x * box.width / 2, y: box.midY + y * box.height / 2)
        }
    }

    /// What a finger at `point` holds of `box`, before the box is turned: the nearest handle
    /// within `reach`, else the box itself. Inside a small box a handle reaches a third of it
    /// at most, so that there is always a middle to move it by.
    static func grip(at point: CGPoint, of box: CGRect, among grips: [Grip], reach: CGFloat, stem: CGFloat) -> Grip? {
        let inside = box.contains(point)
        // A level line's box is as low as the line: its ends are held by its length.
        let isLine = if case .end = grips.first { true } else { false }
        let reach = inside ? min(reach, (isLine ? max(box.width, box.height) : min(box.width, box.height)) / 3) : reach
        let near = grips.map { grip -> (grip: Grip, away: CGFloat) in
            let at = Self.point(of: grip, on: box, stem: stem)
            return (grip, hypot(at.x - point.x, at.y - point.y))
        }.filter { $0.away <= reach }.min { $0.away < $1.away }
        return near?.grip ?? (inside ? .body : nil)
    }

    // MARK: Moved, sized, turned

    /// The element moved by `by`. Within `reach` of the page's middle or its edges, or of the
    /// middle or an edge of another thing (`others`, their boxes), it goes the rest of the way,
    /// and says on which line it lies. Its middle never leaves the page. Where nothing else is near,
    /// its left side and its foot go to a line of the paper (`ruling`), from half as far.
    static func moved(_ element: PageElement, by: CGPoint, page: CGSize, reach: CGFloat, others: [CGRect] = [],
                      ruling: (x: [CGFloat], y: [CGFloat]) = ([], [])) -> (element: PageElement, guides: Guides) {
        var element = element, guides = Guides()
        element.frame.origin.x += by.x
        element.frame.origin.y += by.y
        let box = bounds(of: element)
        /// The nearest line of the page or of another thing, and how far it is.
        func snap(_ low: CGFloat, _ high: CGFloat, _ length: CGFloat, _ lines: [CGFloat]) -> (line: CGFloat, by: CGFloat)? {
            let middle = (low + high) / 2
            var ways: [(line: CGFloat, by: CGFloat)] = page.isEndless ? [] : [(length / 2, length / 2 - middle), (0, -low), (length, length - high)]
            for line in lines {
                for own in [middle, low, high] { ways.append((line, line - own)) }
            }
            return ways.filter { abs($0.by) <= reach }.min { abs($0.by) < abs($1.by) }
        }
        func near(_ side: CGFloat, _ lines: [CGFloat]) -> CGFloat? { lines.min { abs($0 - side) < abs($1 - side) }.flatMap { abs($0 - side) <= reach / 2 ? $0 : nil } }
        if let x = snap(box.minX, box.maxX, page.width, others.flatMap { [$0.midX, $0.minX, $0.maxX] }) {
            element.frame.origin.x += x.by
            guides.x = x.line
        } else if let line = near(box.minX, ruling.x) {
            element.frame.origin.x += line - box.minX
        }
        if let y = snap(box.minY, box.maxY, page.height, others.flatMap { [$0.midY, $0.minY, $0.maxY] }) {
            element.frame.origin.y += y.by
            guides.y = y.line
        } else if let line = near(box.maxY, ruling.y) {
            element.frame.origin.y += line - box.maxY
        }
        guard !page.isEndless else { return (element, guides) }
        element.frame.origin.x = min(max(element.frame.midX, 0), page.width) - element.frame.width / 2
        element.frame.origin.y = min(max(element.frame.midY, 0), page.height) - element.frame.height / 2
        return (element, guides)
    }

    /// The element sized by one of its corners or sides, dragged by `by` on the page; what is
    /// across from it stays where it was. `proportional`: the box keeps its shape (a picture).
    static func sized(_ element: PageElement, edge x: CGFloat, _ y: CGFloat, by: CGPoint, proportional: Bool) -> PageElement {
        let (old, pull) = (element.frame.size, turned(by, by: -element.angle))
        var size = CGSize(width: old.width + pull.x * x, height: old.height + pull.y * y)
        if proportional {
            // As far as the finger went along the corner's own diagonal.
            let along = (size.width * old.width + size.height * old.height) / (old.width * old.width + old.height * old.height)
            let scale = max(along, least / min(old.width, old.height), 0)
            size = CGSize(width: old.width * scale, height: old.height * scale)
        } else {
            // The side that is not dragged stays as it is, also one shorter than `least`: a text of one line.
            size = CGSize(width: x == 0 ? old.width : max(least, size.width), height: y == 0 ? old.height : max(least, size.height))
        }
        return resized(element, to: size, holding: -x, -y)
    }

    /// The element at another size, with one place of it (`holding`, as in `place`) kept where it is.
    static func resized(_ element: PageElement, to size: CGSize, holding x: CGFloat, _ y: CGFloat) -> PageElement {
        let held = place(x: x, y: y, of: element)
        let away = turned(CGPoint(x: x * size.width / 2, y: y * size.height / 2), by: element.angle)
        var element = element
        element.frame = CGRect(x: held.x - away.x - size.width / 2, y: held.y - away.y - size.height / 2, width: size.width, height: size.height)
        return element
    }

    /// The element turned so that what a finger took hold of at `start` lies towards `point`.
    /// Near a straight or a half-straight angle it takes that one.
    static func turned(_ element: PageElement, from start: CGPoint, to point: CGPoint) -> PageElement {
        let centre = centre(of: element.frame)
        func angle(_ point: CGPoint) -> CGFloat { atan2(point.y - centre.y, point.x - centre.x) * 180 / .pi }
        var element = element
        var degrees = element.angle + angle(point) - angle(start)
        let straight = (degrees / 45).rounded() * 45
        if abs(degrees - straight) < 4 { degrees = straight }
        element.angle = degrees - (degrees / 360).rounded(.down) * 360
        if element.angle >= 360 { element.angle = 0 }
        return element
    }

    // MARK: Cropped

    /// The whole picture as it would lie on the page, before it is turned, when `element` shows
    /// `crop` of it.
    static func whole(_ frame: CGRect, crop: CGRect?) -> CGRect {
        guard let crop, crop.width > 0, crop.height > 0 else { return frame }
        let size = CGSize(width: frame.width / crop.width, height: frame.height / crop.height)
        return CGRect(x: frame.minX - crop.minX * size.width, y: frame.minY - crop.minY * size.height, width: size.width, height: size.height)
    }

    /// The upright box on the page around `part` of a picture's file, given in parts of its width
    /// and height from its top left.
    static func box(of part: CGRect, in picture: PictureBody, of element: PageElement) -> CGRect {
        let whole = whole(element.frame, crop: picture.shown), seen = picture.turnedOver(part)
        let place = CGRect(x: whole.minX + seen.minX * whole.width, y: whole.minY + seen.minY * whole.height,
                           width: seen.width * whole.width, height: seen.height * whole.height)
        // It turns with the picture, around the middle of what is shown.
        let middle = centre(of: element.frame)
        let at = turned(CGPoint(x: place.midX - middle.x, y: place.midY - middle.y), by: element.angle)
        var small = element
        small.frame = CGRect(x: middle.x + at.x - place.width / 2, y: middle.y + at.y - place.height / 2, width: place.width, height: place.height)
        return bounds(of: small)
    }

    /// A picture that shows only `part`, a box in the element's own space inside `whole`. What
    /// stays is where it was on the page. All of it: no crop.
    static func cropped(_ element: PageElement, to part: CGRect, of whole: CGRect) -> PageElement {
        guard case .picture(var picture) = element.kind, whole.width > 0, whole.height > 0 else { return element }
        let part = part.intersection(whole)
        guard !part.isNull, part.width > 0, part.height > 0 else { return element }
        let crop = CGRect(x: (part.minX - whole.minX) / whole.width, y: (part.minY - whole.minY) / whole.height,
                          width: part.width / whole.width, height: part.height / whole.height)
        picture.shown = crop.width > 0.999 && crop.height > 0.999 ? nil : crop
        var element = element
        element.kind = .picture(picture)
        // Its middle turns around the middle it had.
        let old = centre(of: element.frame)
        let to = turned(CGPoint(x: part.midX - old.x, y: part.midY - old.y), by: element.angle)
        element.frame = CGRect(x: old.x + to.x - part.width / 2, y: old.y + to.y - part.height / 2, width: part.width, height: part.height)
        return element
    }

    /// The part of a picture to keep, after one of its corners or sides was dragged by `by` (in
    /// the element's own space).
    static func part(_ part: CGRect, edge x: CGFloat, _ y: CGFloat, by: CGPoint, in whole: CGRect) -> CGRect {
        var (left, right, top, bottom) = (part.minX, part.maxX, part.minY, part.maxY)
        let least = min(least, whole.width, whole.height)
        if x < 0 { left = min(max(whole.minX, left + by.x), right - least) }
        if x > 0 { right = max(min(whole.maxX, right + by.x), left + least) }
        if y < 0 { top = min(max(whole.minY, top + by.y), bottom - least) }
        if y > 0 { bottom = max(min(whole.maxY, bottom + by.y), top + least) }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

nonisolated extension PageElements {
    /// The lowest first; two at one height in the order they were put on the page.
    static func pile(_ elements: [PageElement]) -> [PageElement] {
        elements.enumerated().sorted { ($0.element.z, $0.offset) < ($1.element.z, $1.offset) }.map(\.element)
    }

    /// The elements with `id` one step higher in the pile, or lower: past the next one it
    /// touches, since past one that lies elsewhere nothing would be seen. Nil when there is none.
    static func moved(_ id: UUID, up: Bool, in elements: [PageElement]) -> [PageElement]? { moved([id], up: up, in: elements) }

    /// Several at once: each goes past what it touches, and none past another of them.
    static func moved(_ ids: Set<UUID>, up: Bool, in elements: [PageElement]) -> [PageElement]? {
        var pile = pile(elements), changed = false
        let order = pile.map(\.id).filter(ids.contains)
        for id in up ? order.reversed() : order {
            guard let from = pile.firstIndex(where: { $0.id == id }) else { continue }
            let boxes = pile.map(ElementGeometry.bounds)
            let next = up ? pile.indices.first { $0 > from && boxes[$0].intersects(boxes[from]) } : pile.indices.last { $0 < from && boxes[$0].intersects(boxes[from]) }
            guard let next, !ids.contains(pile[next].id) else { continue }
            pile.insert(pile.remove(at: from), at: next)
            changed = true
        }
        guard changed else { return nil }
        for i in pile.indices { pile[i].z = i }
        return pile
    }

    /// The elements with new ones over all of them.
    static func adding(_ new: [PageElement], to elements: [PageElement]) -> [PageElement] {
        let top = (elements.map(\.z).max() ?? -1) + 1
        return elements + new.enumerated().map { i, element in
            var element = element
            element.z = top + i
            return element
        }
    }
}

nonisolated extension ElementGeometry {
    /// Within this many degrees of a level, an upright or a half-straight line, a line is that one.
    static let straightReach: CGFloat = 5

    /// Where a line from `start` to `end` ends once it is straightened, if it is near enough.
    static func straightened(from start: CGPoint, to end: CGPoint, within reach: CGFloat = straightReach) -> CGPoint {
        let (dx, dy) = (end.x - start.x, end.y - start.y), length = hypot(dx, dy)
        guard length > 0 else { return end }
        let degrees = atan2(dy, dx) * 180 / .pi, straight = (degrees / 45).rounded() * 45
        guard abs(degrees - straight) <= reach else { return end }
        let along = length * cos((degrees - straight) * .pi / 180)
        return CGPoint(x: start.x + along * cos(straight * .pi / 180), y: start.y + along * sin(straight * .pi / 180))
    }
}
