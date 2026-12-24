import SwiftUI
import UIKit

/// A page on screen, and what of it was last looked at.
struct PageSeen: Equatable {
    let page: UUID
    let revision: Int?
}

/// What the figures, the tape and the eraser ask of the layer: the strips over the ink, the ends
/// of a line that hold on to things, and what an eraser takes besides the ink.
extension ElementLayer {
    /// The pen's mode, with nothing else in the canvas' place: a tool may draw.
    var isWriting: Bool { mode == .ink && !isLent && !windowIsOpen() }

    // MARK: Tape

    /// The strips of the pages on screen. They are looked up again only when the pages or what
    /// lies on them changed; a step of a scroll only moves them.
    func arrangeTapes() {
        guard zoom > 0 else { return }
        tapes.frame = bounds
        let seen = CGRect(x: offset.x / zoom, y: offset.y / zoom, width: bounds.width / zoom, height: bounds.height / zoom)
        let now = layout.slots.filter { $0.frame.intersects(seen) }.map { PageSeen(page: $0.id, revision: page($0.id)?.elementsRevision) }
        if now != tapesSeen { showTapes(on: now) }
        tapes.place(zoom: zoom) { onScreen($0, of: $1) }
    }

    func showTapes(on pages: [PageSeen]) {
        tapesSeen = pages
        tapes.show(pages.flatMap { seen in
            let paper = page(seen.page)?.paperColor ?? .white
            return shown(on: seen.page).filter { $0.tape != nil }.map { (seen.page, paper, $0) }
        })
    }

    /// The strip under a place of a page, the uppermost.
    func tape(at spot: Spot) -> PageElement? {
        PageElements.pile(elements(on: spot.page)).last { $0.tape?.touches(spot.at, in: $0.frame, slack: Space.s1 / zoom) ?? false }
    }

    /// Whether a strip hides what is at `point` of this view.
    func covers(at point: CGPoint) -> Bool { spot(point).flatMap(tape)?.tape?.open == false }

    /// A tap on a strip opens it, or covers what it covered. False where there is none.
    @discardableResult
    func toggleTape(at spot: Spot) -> Bool {
        guard let strip = tape(at: spot), let tape = strip.tape else { return false }
        setTapes(open: !tape.open, only: strip.id, on: spot.page)
        return true
    }

    /// The strips of a page, or one of them, open or cover. It is kept with the page and is no
    /// step to take back: nothing on the page changed.
    func setTapes(open: Bool, only id: UUID? = nil, on page: UUID) {
        let old = elements(on: page)
        let new = PageElements.opened(old, open, only: id)
        guard new != old else { return }
        write(new, on: page)
        arrangeTapes()
        underlay.refresh()
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    /// Every strip of the notebook.
    func setAllTapes(open: Bool) {
        for slot in layout.slots { setTapes(open: open, on: slot.id) }
    }

    /// Whether any strip of the notebook still covers something; nil when there is no strip.
    var tapesCover: Bool? {
        let all = layout.slots.flatMap { elements(on: $0.id) }.compactMap(\.tape)
        return all.isEmpty ? nil : all.contains { !$0.open }
    }

    // MARK: Lines that hold on to things

    /// An end of the chosen line, dragged to a place of the page: it holds what it comes near,
    /// or the line is straightened when it is nearly straight.
    func drag(_ first: Bool, end at: CGPoint, of line: PageElement, on page: UUID, at point: CGPoint) -> PageElement {
        guard var body = line.shape else { return line }
        let ends = body.ends(in: line.frame), other = first ? ends.end : ends.start
        let held = PageElements.hold(at: at, in: elements(on: page), but: first ? body.end.hold?.id : body.start.hold?.id, reach: PageElements.holdReach / zoom)
        let place = held?.at ?? ElementGeometry.straightened(from: other, to: at)
        if first { body.start.hold = held?.hold } else { body.end.hold = held?.hold }
        let laid = body.laid(from: first ? place : other, to: first ? other : place)
        var line = line
        (line.frame, line.kind) = (laid.frame, .shape(laid.body))
        showHolds(page, near: at)
        onSnap(held.map { AnyHashable($0.hold) } ?? (place == at ? nil : AnyHashable((atan2(place.y - other.y, place.x - other.x) * 4 / .pi).rounded())), point)
        return line
    }

    /// Whether a line can start at `point` of this view, on a side of the chosen thing.
    func startsLine(at point: CGPoint) -> Bool {
        guard let chosen, chosen.element.canBeHeld else { return false }
        return ShapeBody.Side.allCases.contains { side in
            let at = onScreen(PageElements.holdPoint(side, of: chosen.element), of: chosen.page)
            return hypot(at.x - point.x, at.y - point.y) <= Thing.handleReach / 2
        }
    }

    /// The places a line can hold on to, around the end that is dragged; none with `page` nil.
    func showHolds(_ page: UUID?, near place: CGPoint = .zero) {
        let dots = UIBezierPath()
        if let page {
            let around = CGRect(x: place.x, y: place.y, width: 0, height: 0).insetBy(dx: -ElementLayer.around / zoom, dy: -ElementLayer.around / zoom)
            for thing in elements(on: page) where thing.canBeHeld && ElementGeometry.bounds(of: thing).intersects(around) {
                for side in ShapeBody.Side.allCases {
                    let at = onScreen(PageElements.holdPoint(side, of: thing), of: page)
                    dots.append(UIBezierPath(ovalIn: CGRect(x: at.x, y: at.y, width: 0, height: 0).insetBy(dx: -Thing.handle / 2, dy: -Thing.handle / 2)))
                }
            }
            (holds.strokeColor, holds.fillColor) = (UIColor.objectLine(dark: isDark(page)).cgColor, UIColor.objectHandle(dark: isDark(page)).cgColor)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        holds.path = dots.cgPath
        CATransaction.commit()
    }

    private static let around: CGFloat = 120

    // MARK: The eraser

    /// The eraser of whole strokes is at `point` of this view: the figure or the strip it is on
    /// is gone from the screen at once. A locked one stays.
    func erase(at point: CGPoint) {
        guard let spot = spot(point) else { return }
        let taken = rubbed(at: spot)
        guard !taken.isEmpty else { return }
        erased[spot.page, default: []].formUnion(taken.map(\.id))
        if taken.contains(where: { $0.tape != nil }) { showTapes(on: tapesSeen); arrangeTapes() }
        if taken.contains(where: { $0.shape != nil }) { underlay.refresh() }
    }

    /// The figures and the tape an eraser takes at `spot`.
    func rubbed(at spot: Spot) -> [PageElement] {
        let slack = Space.s1 / zoom
        return shown(on: spot.page).filter { element in
            guard !element.locked else { return false }
            if let tape = element.tape { return tape.touches(spot.at, in: element.frame, slack: slack) }
            return element.shape != nil && ElementGeometry.touches(spot.at, element, slack: slack)
        }
    }

    /// The eraser lifted: what it went over leaves its page, in one step to take back.
    func eraserLifted() {
        let gone = erased
        erased = [:]
        for (page, ids) in gone { set(elements(on: page).filter { !ids.contains($0.id) }, on: page) }
        if !gone.isEmpty { arrangeTapes() }
    }
}

nonisolated extension PageElements {
    /// The strips open, or covering: all of them, or one.
    static func opened(_ elements: [PageElement], _ open: Bool, only id: UUID? = nil) -> [PageElement] {
        elements.map { element in
            guard var tape = element.tape, tape.open != open, id == nil || id == element.id else { return element }
            tape.open = open
            var element = element
            element.kind = .tape(tape)
            return element
        }
    }

    /// The elements with each strip as open as it is among `now`.
    static func opened(_ elements: [PageElement], as now: [PageElement]) -> [PageElement] {
        elements.map { element in
            guard element.tape != nil, let open = now.first(where: { $0.id == element.id })?.tape?.open else { return element }
            return opened([element], open)[0]
        }
    }
}

nonisolated extension PageElement {
    /// A line that holds nothing any more, with its ends where they are.
    var lettingGo: PageElement {
        guard var body = shape, body.isLine, body.start.hold != nil || body.end.hold != nil else { return self }
        let ends = body.ends(in: frame)
        (body.start.hold, body.end.hold) = (nil, nil)
        // It may bend another way now that it leaves no side.
        let laid = body.laid(from: ends.start, to: ends.end)
        var element = self
        (element.frame, element.kind) = (laid.frame, .shape(laid.body))
        return element
    }
}

extension ShapeBody {
    /// The figure as it is read aloud.
    var words: String {
        switch form {
        case .line: start.hold != nil && end.hold != nil ? "קו שמחבר בין שני דברים" : start.head == .none && end.head == .none ? "קו" : "חץ"
        case .rectangle: Figure.rectangle.name
        case .ellipse: Figure.ellipse.name
        case .triangle: Figure.triangle.name
        case .star: Figure.star.name
        case .diamond: Figure.diamond.name
        case .polygon: "\(Figure.polygon.name), \(sides) \(ToolWords.sides)"
        }
    }
}
