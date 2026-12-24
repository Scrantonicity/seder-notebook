import CoreGraphics
import Foundation
import PencilKit

/// What the lasso holds of one page, ink and things together, and the frame around it.
nonisolated struct PageSelection {
    let page: UUID
    /// The strokes, by their places in the canvas' drawing, the lowest first.
    var ink: [Int]
    var things: Set<UUID>
    /// The frame. It is an element that shows nothing, so it is held, sized and turned as one is.
    var box: PageElement

    static let margin: CGFloat = 4

    static func frame(_ box: CGRect, angle: CGFloat = 0) -> PageElement {
        PageElement(frame: box, kind: .unknown([:]), angle: angle)
    }

    /// The frame around all of these boxes, never smaller than a finger can hold.
    static func frame(around boxes: [CGRect]) -> PageElement? {
        guard let first = boxes.first else { return nil }
        let all = boxes.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -margin, dy: -margin)
        let least = ElementGeometry.least
        return frame(all.insetBy(dx: min(0, (all.width - least) / 2), dy: min(0, (all.height - least) / 2)))
    }

    /// The things of a page a loop takes: those whose outline comes into it. One that lies around
    /// the whole loop, as a picture under writing does, stays where it is, and so does the text
    /// that is typed straight on the page: it is as large as the page.
    static func things(in loop: [CGPoint], of elements: [PageElement]) -> [PageElement] {
        elements.filter { element in
            guard element.isKnown, !element.locked, !element.isHidden, element.text?.flow == nil else { return false }
            return outline(of: element).contains { Track.contains($0, in: loop) }
        }
    }

    static func outline(of element: PageElement) -> [CGPoint] {
        let frame = element.frame
        let places: [CGPoint] = switch element.kind {
        case .unknown: []
        case .shape(let shape): Track.dense(shape.traced(in: frame), spacing: 6)
        case .tape(let tape): Track.dense(tape.track(in: frame), spacing: 6)
        case .text, .picture:
            Track.dense([CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
                         CGPoint(x: frame.maxX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.maxY)], spacing: 6, closed: true)
        }
        guard element.angle != 0 else { return places }
        let centre = ElementGeometry.centre(of: frame)
        return places.map {
            let away = ElementGeometry.turned(CGPoint(x: $0.x - centre.x, y: $0.y - centre.y), by: element.angle)
            return CGPoint(x: centre.x + away.x, y: centre.y + away.y)
        }
    }

    /// The frame `box`, where it was `was`, kept on its page: moved back by the least that does it,
    /// and made smaller when it is larger than the page. What stuck out of the page before may go on
    /// sticking out as far.
    static func kept(_ box: PageElement, was: PageElement, page: CGSize) -> PageElement {
        guard !page.isEndless else { return box }
        let room = CGRect(origin: .zero, size: page).union(ElementGeometry.bounds(of: was))
        var box = box
        var bounds = ElementGeometry.bounds(of: box)
        let fits = min(1, room.width / max(bounds.width, 1), room.height / max(bounds.height, 1))
        if fits < 1 {
            box.frame = box.frame.insetBy(dx: box.frame.width * (1 - fits) / 2, dy: box.frame.height * (1 - fits) / 2)
            bounds = ElementGeometry.bounds(of: box)
        }
        box.frame.origin.x += max(0, room.minX - bounds.minX) - max(0, bounds.maxX - room.maxX)
        box.frame.origin.y += max(0, room.minY - bounds.minY) - max(0, bounds.maxY - room.maxY)
        return box
    }

    /// The frame as two fingers leave it that came down at `from` and are at `to`: moved, sized and
    /// turned with them.
    static func pinched(_ box: PageElement, from: (CGPoint, CGPoint), to: (CGPoint, CGPoint)) -> PageElement {
        let (old, new) = (CGPoint(x: from.1.x - from.0.x, y: from.1.y - from.0.y), CGPoint(x: to.1.x - to.0.x, y: to.1.y - to.0.y))
        let long = hypot(old.x, old.y)
        guard long > 1 else { return box }
        var scale = hypot(new.x, new.y) / long
        scale = max(scale, ElementGeometry.least / max(min(box.frame.width, box.frame.height), 1), 0.05)
        var turn = (atan2(new.y, new.x) - atan2(old.y, old.x)) * 180 / .pi
        // Sized with two fingers, a thing does not lean by a degree or two.
        let straight = ((box.angle + turn) / 45).rounded() * 45
        if abs(box.angle + turn - straight) < 4 { turn = straight - box.angle }
        let centre = ElementGeometry.centre(of: box.frame)
        let (held, at) = (CGPoint(x: (from.0.x + from.1.x) / 2, y: (from.0.y + from.1.y) / 2), CGPoint(x: (to.0.x + to.1.x) / 2, y: (to.0.y + to.1.y) / 2))
        let away = ElementGeometry.turned(CGPoint(x: (centre.x - held.x) * scale, y: (centre.y - held.y) * scale), by: turn)
        let size = CGSize(width: box.frame.width * scale, height: box.frame.height * scale)
        var box = box
        box.frame = CGRect(x: at.x + away.x - size.width / 2, y: at.y + away.y - size.height / 2, width: size.width, height: size.height)
        box.angle = (box.angle + turn).truncatingRemainder(dividingBy: 360)
        if box.angle < 0 { box.angle += 360 }
        return box
    }
}

/// The way from one place of a frame to another, for all that is in the frame.
nonisolated struct FrameMove {
    /// On the page.
    let way: CGAffineTransform
    /// How much longer everything is along the frame's own sides.
    private let scale: CGSize
    private let from: CGFloat, turn: CGFloat
    private var mirror: (across: Bool, down: Bool) = (false, false)

    init(from old: PageElement, to new: PageElement) {
        let (a, b) = (ElementGeometry.centre(of: old.frame), ElementGeometry.centre(of: new.frame))
        scale = CGSize(width: new.frame.width / max(old.frame.width, 0.01), height: new.frame.height / max(old.frame.height, 0.01))
        (from, turn) = (old.angle, new.angle - old.angle)
        way = CGAffineTransform(translationX: -a.x, y: -a.y)
            .concatenating(CGAffineTransform(rotationAngle: -old.angle * .pi / 180))
            .concatenating(CGAffineTransform(scaleX: scale.width, y: scale.height))
            .concatenating(CGAffineTransform(rotationAngle: new.angle * .pi / 180))
            .concatenating(CGAffineTransform(translationX: b.x, y: b.y))
    }

    /// Mirrored in its place, from side to side or from top to bottom.
    init(mirroring box: PageElement, across: Bool) {
        let centre = ElementGeometry.centre(of: box.frame)
        (scale, from, turn) = (CGSize(width: 1, height: 1), 0, 0)
        mirror = (across, !across)
        way = CGAffineTransform(translationX: -centre.x, y: -centre.y)
            .concatenating(CGAffineTransform(scaleX: across ? -1 : 1, y: across ? 1 : -1))
            .concatenating(CGAffineTransform(translationX: centre.x, y: centre.y))
    }

    private var isMirror: Bool { mirror.across || mirror.down }

    /// A stroke of the page whose top left corner lies at `page` in the canvas. Its ink, its points
    /// and the moment it was drawn stay as they are.
    func stroke(_ stroke: PKStroke, page: CGPoint) -> PKStroke {
        var stroke = stroke
        stroke.transform = stroke.transform
            .concatenating(CGAffineTransform(translationX: -page.x, y: -page.y))
            .concatenating(way)
            .concatenating(CGAffineTransform(translationX: page.x, y: page.y))
        return stroke
    }

    func element(_ element: PageElement) -> PageElement {
        var new = element
        let centre = ElementGeometry.centre(of: element.frame).applying(way)
        // How much longer it is along its own sides, which may lean in the frame.
        let lean = (element.angle - from) * .pi / 180
        let own = CGSize(width: hypot(scale.width * cos(lean), scale.height * sin(lean)), height: hypot(scale.width * sin(lean), scale.height * cos(lean)))
        let even = abs(scale.width - scale.height) < 0.001 * max(scale.width, scale.height)
        var size = CGSize(width: element.frame.width * own.width, height: element.frame.height * own.height)
        /// Letters grow with all of the frame, and stay as they are when it is only made wider or higher.
        func letters(_ text: inout TextBody) { if even { text = text.scaled(by: scale.width) } }
        switch element.kind {
        case .unknown: return element
        case .text(var text):
            if !even { size = element.frame.size }
            letters(&text)
            new.kind = .text(text)
        case .picture(var picture):
            if isMirror {
                var look = picture.look ?? PictureLook()
                look.mirrored.toggle()
                picture.look = look.orNil
            }
            new.kind = .picture(picture)
        case .shape(var shape) where shape.isLine:
            let (a, b) = shape.ends(in: element.frame)
            let (turned, middle) = (element.angle, ElementGeometry.centre(of: element.frame))
            func moved(_ p: CGPoint) -> CGPoint {
                let away = ElementGeometry.turned(CGPoint(x: p.x - middle.x, y: p.y - middle.y), by: turned)
                return CGPoint(x: middle.x + away.x, y: middle.y + away.y).applying(way)
            }
            if isMirror { shape.bend?.y *= -1 }
            if var text = shape.text { letters(&text); shape.text = text }
            let laid = shape.laid(from: moved(a), to: moved(b))
            (new.frame, new.kind, new.angle) = (laid.frame, .shape(laid.body), 0)
            return new
        case .shape(var shape):
            if var text = shape.text { letters(&text); shape.text = text }
            if isMirror { shape = shape.mirrored(across: mirror.across) }
            new.kind = .shape(shape)
        case .tape(let tape):
            let laid = TapeBody.laid(along: tape.track(in: element.frame).map { $0.applying(way) }, width: tape.width * (scale.width * scale.height).squareRoot(),
                                     colour: tape.colour, pattern: tape.pattern)
            guard let laid, case .tape(var body) = laid.kind else { return element }
            body.open = tape.open
            (new.frame, new.kind) = (laid.frame, .tape(body))
            return new
        }
        if isMirror {
            // Letters are never mirrored: a text keeps its lean as well.
            if element.text == nil { new.angle = -element.angle + (mirror.down && element.pictureFile != nil ? 180 : 0) }
        } else {
            new.angle = element.angle + turn
        }
        new.angle = new.angle.truncatingRemainder(dividingBy: 360)
        if new.angle < 0 { new.angle += 360 }
        new.frame = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
        return new
    }
}

nonisolated extension ShapeBody {
    /// A figure seen in a mirror. One that is the same on both its sides stays as it is.
    func mirrored(across: Bool) -> ShapeBody {
        guard !corners.isEmpty, form != .rectangle || points != nil else { return self }
        var new = self
        new.points = corners.map { CGPoint(x: across ? 1 - $0.x : $0.x, y: across ? $0.y : 1 - $0.y) }
        return new
    }
}
