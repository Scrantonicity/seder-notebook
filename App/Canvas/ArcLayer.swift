import SwiftUI
import UIKit

/// What stands open in the arc around the pencil's tip, and what each of its keys does. It opens with the
/// tools alone. A tap on a tool takes it and opens what it has to choose, on a second arc around the first;
/// another tap on a pen opens the kinds of pen and of line. Nothing that is chosen closes it: a marker
/// and its colour are one visit. The page closes it, once the hand is back there.
@Observable
final class ArcState {
    /// What of the tool in hand stands open.
    enum More { case choices, kinds, slider, colours, pages }

    let tools: ToolState
    @ObservationIgnored private let canvas: CanvasHandle?
    let plan: ArcPlan
    private(set) var more: More?
    var heard: [String] = []
    /// How many times a key did what it does: each is felt.
    private(set) var picked = 0

    init(tools: ToolState, canvas: CanvasHandle?, around tip: CGPoint, in room: CGRect) {
        (self.tools, self.canvas) = (tools, canvas)
        plan = ArcPlan(count: PencilArc.own.count + 2, linesAfter: [0, PencilArc.own.count], around: tip, in: room)
    }

    var zoom: CGFloat { canvas?.zoom ?? 1 }

    /// The tools, between undo and redo.
    var inner: [ArcKey] {
        let pen = [tools.tool, tools.before].first { ToolKind.pens.contains($0) }
        return [.undo] + tools.arc.shown(bar: tools.kinds, pen: pen).enumerated().map { $1.map { .tool($0) } ?? .empty($0) } + [.redo]
    }

    /// What the tool in hand has to choose, while it is open.
    var outer: [ArcKey] {
        switch more {
        case nil, .slider, .pages: return []
        case .choices: return ArcKey.choices(of: tools.tool, tools.style)
        case .colours: return ArcKey.colours(of: tools.tool, tools.style)
        case .kinds:
            // The pencil itself may have changed the tool in the meantime.
            let kinds = ArcKey.kinds(of: tools.tool)
            return kinds.isEmpty ? ArcKey.choices(of: tools.tool, tools.style) : kinds
        }
    }

    /// Where that stands; nil while the tools are alone.
    var around: ArcPlan? {
        let keys = outer
        return more == .slider ? plan.outer(count: ArcPlan.most) : keys.isEmpty ? nil : plan.outer(count: keys.count, linesAfter: ArcKey.lines(in: keys))
    }

    func takes(_ point: CGPoint) -> Bool { plan.takes(point) || around?.takes(point) == true }

    /// The key under a tip, when it has something to do.
    func key(at point: CGPoint) -> ArcKey? {
        let key = plan.key(at: point).map { inner[$0] } ?? (more == .slider ? nil : around?.key(at: point).map { outer[$0] })
        return key.flatMap { isLive($0) ? $0 : nil }
    }

    func isLive(_ key: ArcKey) -> Bool {
        switch key {
        case .undo: canvas?.canUndo == true
        case .redo: canvas?.canRedo == true
        case .empty: false
        case .width: tools.tool != .eraser || tools.style.eraser == .part // whole lines go whatever its size
        default: true
        }
    }

    /// It is the one in hand, or the one the tool draws with.
    func isOn(_ key: ArcKey) -> Bool {
        let style = tools.style
        return switch key {
        case .undo, .redo, .empty, .allColours: false
        case .tool(let kind), .pen(let kind): tools.tool == kind
        case .width(let index): style.customWidth == nil && style.width == index
        case .colour(let index): style.customColour == nil && style.colour == index
        case .moreColours: style.usesOtherColour(of: tools.tool, most: ArcKey.firstColours)
        case .eraser(let mode): style.eraser == mode
        case .boxed(let boxed): style.boxed == boxed
        case .line(let line): style.draws(line, with: tools.tool)
        }
    }

    func choose(_ key: ArcKey) {
        guard isLive(key) else { return }
        switch key {
        case .undo: canvas?.view?.undo()
        case .redo: canvas?.view?.redo()
        case .empty: return
        case .tool(let kind):
            let again = isOn(key) && more == .choices && !ArcKey.kinds(of: kind).isEmpty
            tools.tap(kind)
            more = again ? .kinds : ArcKey.choices(of: kind, tools.style).isEmpty ? nil : .choices
        case .width(let index): if isOn(key) { more = .slider } else { tools.chooseWidth(index) }
        case .colour(let index):
            if isOn(key), more == .choices { more = .colours } else {
                tools.chooseColour(index)
                more = .choices
            }
        case .moreColours: more = .colours
        case .allColours: more = .pages
        case .eraser(let mode): tools.style.eraser = mode
        case .boxed(let boxed): tools.style.boxed = boxed
        case .pen(let kind):
            // The place of the pen is this one's from now on, unless it has a place of its own.
            if !tools.arc.followsBar, !tools.arc.slots.contains(kind), let place = tools.arc.slots.firstIndex(where: { $0.map { ToolKind.pens.contains($0) } == true }) {
                tools.arc.put(kind, at: place)
            }
            tools.tap(kind)
        case .line(let line): tools.style.penLine = line
        }
        picked += 1
    }

    /// The width under a tip that slides along the outer arc.
    func slide(to point: CGPoint) {
        guard more == .slider, let around else { return }
        tools.setWidth(tools.tool.width(at: around.share(at: point)))
    }

    /// From the pages of colours back to the arcs.
    func done() { more = .choices }

    /// For the pictures: "tools-palette" and what of it stands open.
    func pose(_ sample: String) {
        let keys: [ArcKey] = switch sample {
        case "tools-palette-width": [.tool(.ballPen)]
        case "tools-palette-kinds": [.tool(.ballPen), .tool(.ballPen)]
        case "tools-palette-slider": [.tool(.ballPen), .width(1)]
        case "tools-palette-marker": [.tool(.highlighter), .colour(2)]
        case "tools-palette-row": [.tool(.highlighter), .moreColours]
        case "tools-palette-colours": [.tool(.ballPen), .moreColours, .allColours]
        case "tools-palette-eraser", "tools-palette-corner": [.tool(.eraser), .eraser(.part)]
        case "tools-palette-lasso": [.tool(.lasso)]
        default: []
        }
        keys.forEach(choose)
    }
}

/// The arc around the pencil's tip, over the page. Only its bands take a touch: the page is written
/// on beside them and under them for as long as it is open. It springs open from the tip, and goes back
/// into it.
final class ArcLayer: UIView {
    let state: ArcState
    var plan: ArcPlan { state.plan }
    private let room: CGRect, close: () -> Void

    init(tools: ToolState, canvas: CanvasHandle?, around tip: CGPoint, in room: CGRect, close: @escaping () -> Void) {
        state = ArcState(tools: tools, canvas: canvas, around: tip, in: room)
        (self.room, self.close) = (room, close)
        super.init(frame: .zero)
        if let sample = Launch.sample { state.pose(sample) }
        let arc = PencilArcView(state: state, room: room, close: close)
        let view = UIHostingConfiguration { arc }.margins(.all, 0).makeContentView()
        view.backgroundColor = .clear
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        state.more == .pages ? plan.panel(PencilArcView.pages, in: room).contains(point) : state.takes(point)
    }

    /// Back into the pencil's tip, and gone. From here on it takes no touch.
    func leave() {
        isUserInteractionEnabled = false
        let tip = CGPoint(x: plan.centre.x - bounds.midX, y: plan.centre.y - bounds.midY), small = Motion.seed
        // From where it is on its way open.
        UIView.animate(springDuration: 0.18, bounce: 0) {
            self.alpha = 0
            // Around the tip, and not around the middle of the page.
            self.transform = CGAffineTransform(translationX: tip.x, y: tip.y).scaledBy(x: small, y: small).translatedBy(x: -tip.x, y: -tip.y)
        } completion: { _ in self.removeFromSuperview() }
    }

    override func accessibilityPerformEscape() -> Bool {
        close()
        return true
    }
}
